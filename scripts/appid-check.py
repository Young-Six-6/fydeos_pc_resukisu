#!/usr/bin/env python3
"""Query the kernel's idea of the manager appid, plus get_info flags."""
import ctypes
import fcntl
import os
import struct
import sys

SYS_reboot = 169
MAGIC1 = 0xDEADBEEF
MAGIC2 = 0xCAFEBABE

KSU_IOCTL_GET_INFO = 0x80104B02
KSU_IOCTL_GET_MANAGER_APPID = 0x80004B0A

libc = ctypes.CDLL("libc.so.6", use_errno=True)
libc.syscall.restype = ctypes.c_long


def install_fd():
    out = ctypes.c_int(-1)
    ctypes.set_errno(0)
    libc.syscall(ctypes.c_long(SYS_reboot), ctypes.c_int(MAGIC1),
                 ctypes.c_int(MAGIC2), ctypes.c_int(0), ctypes.byref(out))
    return out.value


def main():
    fd = install_fd()
    print("uid=%d  ksu fd=%d" % (os.getuid(), fd))
    if fd < 0:
        return 1

    healthy = False
    manager_ok = False
    buf = ctypes.create_string_buffer(16)
    try:
        fcntl.ioctl(fd, KSU_IOCTL_GET_INFO, buf, True)
        ver, flags, feats, uapi = struct.unpack("<IIII", buf.raw[:16])
        print("GET_INFO: version=%d flags=0x%x features=%d uapi=%d"
              % (ver, flags, feats, uapi))
        print("  MANAGER flag set : %s" % bool(flags & 2))
        print("  LKM flag set     : %s" % bool(flags & 1))
        healthy = ver == 35203 and uapi == 5
    except OSError as exc:
        print("GET_INFO failed: %s" % exc)

    print()
    out = ctypes.create_string_buffer(16)
    try:
        fcntl.ioctl(fd, KSU_IOCTL_GET_MANAGER_APPID, out, True)
        val = struct.unpack("<i", out.raw[:4])[0]
        print("GET_MANAGER_APPID: raw=%s -> %d" % (out.raw[:4].hex(), val))
        if val in (-1, 65535):
            print("  -> KSU_INVALID_APPID: the kernel has NOT resolved the manager")
        elif 0 <= val < 65535:
            manager_ok = True
            print("  -> manager appid is resolved; Android may assign a different UID on another guest")
        else:
            print("  -> unexpected negative manager appid")
    except OSError as exc:
        print("GET_MANAGER_APPID failed: %s" % exc)

    os.close(fd)
    return 0 if healthy and manager_ok else 1


if __name__ == "__main__":
    sys.exit(main())
