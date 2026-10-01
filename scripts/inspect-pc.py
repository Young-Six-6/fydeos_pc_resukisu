#!/usr/bin/env python3
"""Verify a PC kernel and its own module archive without a target device."""
import argparse
import gzip
import hashlib
import json
from pathlib import Path
import re
import struct
import tarfile
import zlib

KREL = '6.12.54-01180-gb4e10020ba49-dirty'
PKG = Path(__file__).resolve().parent.parent

def config_values(text):
    result = {}
    for line in text.splitlines():
        if line.startswith('CONFIG_') and '=' in line:
            key, value = line.split('=', 1)
            result[key] = value
        elif line.startswith('# CONFIG_') and line.endswith(' is not set'):
            result[line[2:-11]] = 'n'
    return result

def inspect(variant):
    folder = PKG / 'artifacts' / variant
    image = (folder / 'vmlinuz.A').read_bytes()
    errors = []
    def check(value, message):
        if not value:
            errors.append(message)
    check(image[:2] == b'MZ', 'Missing EFI stub')
    pe = struct.unpack_from('<I', image, 0x3c)[0]
    check(image[pe:pe+4] == b'PE\0\0', 'Invalid PE header')
    check(struct.unpack_from('<H', image, pe+4)[0] == 0x8664, 'Wrong kernel machine')
    check(image[0x202:0x206] == b'HdrS', 'Invalid bzImage header')
    base = (image[0x1f1] + 1) * 512
    start = base + struct.unpack_from('<I', image, 0x248)[0]
    blob = zlib.decompress(image[start:], 16 + zlib.MAX_WBITS)
    check(blob[:4] == b'\x7fELF', 'Kernel payload is not ELF')
    check(b'Linux version ' + KREL.encode() in blob, 'Wrong kernel release')
    check(b'KernelSU' in blob, 'Missing KernelSU/ReSukiSU core fingerprint')
    check(b'v2.3.0' in blob, 'Missing SUSFS version fingerprint')
    prefix = 'lib/modules/' + KREL + '/'
    archive = folder / f'modules-{variant}.tar.gz'
    with tarfile.open(archive, 'r:gz') as tf:
        members = tf.getmembers()
        check(all(m.name.startswith(prefix) or m.name.rstrip('/') == prefix.rstrip('/') for m in members), 'Unexpected archive root')
        check(all('..' not in m.name.split('/') and (m.isdir() or m.isfile()) for m in members), 'Unsafe archive entry')
        kos = [m for m in members if m.name.endswith('.ko')]
        names = {m.name[len(prefix):] for m in kos}
        check(len(names) == len(kos), 'Duplicate kernel modules')
        expected = set((PKG / 'configs' / f'reference-{variant}.modules').read_text().splitlines())
        check(names == expected, 'Module inventory changed: missing=%s added=%s' % (sorted(expected-names), sorted(names-expected)))
        vermagic = set()
        for member in kos:
            data = tf.extractfile(member).read()
            check(data[:4] == b'\x7fELF' and data[4] == 2 and struct.unpack_from('<H', data, 18)[0] == 62, 'Wrong module architecture: ' + member.name)
            magic = re.search(rb'vermagic=([^\x00]+)\x00', data)
            check(magic is not None, 'Missing vermagic: ' + member.name)
            if magic:
                vermagic.add(magic.group(1).decode())
        check(len(vermagic) == 1 and all(v.startswith(KREL + ' ') for v in vermagic), 'Module vermagic mismatch')
        ko = tf.extractfile(prefix + 'kernel/kernel/configs.ko').read()
        begin, end = ko.index(b'IKCFG_ST') + 8, ko.index(b'IKCFG_ED')
        embedded = gzip.decompress(ko[begin:end])
        check(embedded == (folder / 'build.config').read_bytes(), 'Module embedded config differs from delivered build.config')
        cfg = config_values(embedded.decode())
        for key in ('CONFIG_KSU', 'CONFIG_KSU_SUSFS', 'CONFIG_KSU_X86_PATCH_SYSCALL_DISPATCHER', 'CONFIG_KALLSYMS_ALL'):
            check(cfg.get(key) == 'y', key + ' is not enabled')
        gpu = ['i915/i915'] if variant == 'iris' else ['amd/amdgpu/amdgpu', 'radeon/radeon']
        for path in gpu:
            check('kernel/drivers/gpu/drm/' + path + '.ko' in names, 'Missing GPU driver: ' + path)
        check('kernel/drivers/net/ethernet/intel/e1000/e1000.ko' in names, 'Missing e1000 driver')
        check(cfg.get('CONFIG_DRM_VMWGFX', 'n') == 'n', 'VMware graphics config enabled in PC artifact')
    for line in (folder / 'SHA256SUMS').read_text().splitlines():
        digest, filename = line.split(None, 1)
        check(hashlib.sha256((folder / filename.strip()).read_bytes()).hexdigest() == digest, 'Checksum mismatch: ' + filename)
    result = dict(variant=variant, kernelrelease=KREL, kernel_bytes=len(image), modules=len(kos),
                  vermagic=sorted(vermagic), kallsyms_all=cfg.get('CONFIG_KALLSYMS_ALL'),
                  susfs=cfg.get('CONFIG_KSU_SUSFS'), errors=errors, passed=not errors)
    return result

if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('variant', choices=['iris', 'apu'])
    args = parser.parse_args()
    try:
        result = inspect(args.variant)
    except Exception as exc:
        result = dict(variant=args.variant, passed=False, errors=[str(exc)])
    print(json.dumps(result, indent=2))
    raise SystemExit(0 if result['passed'] else 1)
