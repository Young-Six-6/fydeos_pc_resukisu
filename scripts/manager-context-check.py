#!/usr/bin/env python3
"""Check ReSukiSU manager access and app profiles in the ARC user namespace."""
import argparse
import ctypes
import errno
import fcntl
import os
import struct
import sys

SYS_REBOOT = 169
MAGIC1 = 0xDEADBEEF
MAGIC2 = 0xCAFEBABE
IOCTL_GET_INFO = 0x80104B02
IOCTL_GET_MANAGER_APPID = 0x80004B0A
IOCTL_GET_APP_PROFILE = 0xC0004B0B
APP_PROFILE_SIZE = 784
APP_PROFILE_UID_OFFSET = 260
APP_PROFILE_ALLOW_SU_OFFSET = 264
APP_PROFILE_NRP_USE_DEFAULT_OFFSET = 272
APP_PROFILE_NRP_UMOUNT_OFFSET = 273
class RootProfile(ctypes.Structure):
    _fields_ = [
        ("uid", ctypes.c_int32), ("gid", ctypes.c_int32),
        ("groups_count", ctypes.c_uint32), ("groups", ctypes.c_int32 * 32),
        ("capabilities", ctypes.c_uint64 * 3),
        ("selinux_domain", ctypes.c_char * 64), ("namespaces", ctypes.c_int32),
        ("flags", ctypes.c_uint64),
    ]


class RootConfig(ctypes.Structure):
    _fields_ = [("use_default", ctypes.c_bool),
                ("template_name", ctypes.c_char * 256),
                ("profile", RootProfile)]


class NonRootProfile(ctypes.Structure):
    _fields_ = [("umount_modules", ctypes.c_bool)]


class NonRootConfig(ctypes.Structure):
    _fields_ = [("use_default", ctypes.c_bool), ("profile", NonRootProfile)]


class ProfileConfig(ctypes.Union):
    _fields_ = [("rp_config", RootConfig), ("nrp_config", NonRootConfig)]


class AppProfile(ctypes.Structure):
    _fields_ = [("version", ctypes.c_uint32), ("key", ctypes.c_char * 256),
                ("curr_uid", ctypes.c_int32), ("allow_su", ctypes.c_bool),
                ("config", ProfileConfig)]


def enter_arc_namespaces(init_pid):
    libc = ctypes.CDLL(None, use_errno=True)
    flags = (("user", 0x10000000), ("pid", 0x20000000))
    for name, flag in flags:
        fd = os.open(f"/proc/{init_pid}/ns/{name}", os.O_RDONLY)
        try:
            if libc.setns(fd, flag) != 0:
                err = ctypes.get_errno()
                raise OSError(err, os.strerror(err), name)
        finally:
            os.close(fd)


def install_fd():
    libc = ctypes.CDLL(None, use_errno=True)
    libc.syscall.restype = ctypes.c_long
    out = ctypes.c_int(-1)
    ctypes.set_errno(0)
    ret = libc.syscall(ctypes.c_long(SYS_REBOOT), ctypes.c_int(MAGIC1),
                       ctypes.c_int(MAGIC2), ctypes.c_int(0), ctypes.byref(out))
    return out.value, ret, ctypes.get_errno()


def get_profile(fd, uid):
    buf = bytearray(APP_PROFILE_SIZE)
    struct.pack_into("<I", buf, 0, 4)
    struct.pack_into("<i", buf, APP_PROFILE_UID_OFFSET, uid)
    try:
        fcntl.ioctl(fd, IOCTL_GET_APP_PROFILE, buf, True)
    except OSError as exc:
        if exc.errno == errno.ENOENT:
            print(f"profile uid={uid}: absent (kernel default applies)")
            return
        raise
    version = struct.unpack_from("<I", buf, 0)[0]
    key = bytes(buf[4:260]).split(b"\0", 1)[0].decode("utf-8", "replace")
    returned_uid = struct.unpack_from("<i", buf, APP_PROFILE_UID_OFFSET)[0]
    allow_su = bool(buf[APP_PROFILE_ALLOW_SU_OFFSET])
    use_default = bool(buf[APP_PROFILE_NRP_USE_DEFAULT_OFFSET])
    umount = bool(buf[APP_PROFILE_NRP_UMOUNT_OFFSET])
    print("profile uid=%d returned_uid=%d version=%d key=%r allow_su=%s" %
          (uid, returned_uid, version, key, allow_su))
    if not allow_su:
        print(f"  nrp_use_default={use_default} umount_modules={umount}")


def run_as_manager(init_pid, manager_uid, requested_uids):
    print(f"outer uid={os.getuid()} euid={os.geteuid()} init_pid={init_pid} manager_uid={manager_uid}")
    enter_arc_namespaces(init_pid)
    child = os.fork()
    if child:
        _, status = os.waitpid(child, 0)
        return os.waitstatus_to_exitcode(status)

    try:
        os.setgid(manager_uid)
        os.setuid(manager_uid)
        print(f"manager-context uid={os.getuid()} euid={os.geteuid()}", flush=True)
        fd, syscall_ret, syscall_errno = install_fd()
        print(f"install_fd={fd} syscall_ret={syscall_ret} errno={syscall_errno}", flush=True)
        if fd < 0:
            return 3
        try:
            info = bytearray(16)
            fcntl.ioctl(fd, IOCTL_GET_INFO, info, True)
            version, flags, features, uapi = struct.unpack_from("<IIII", info)
            print(f"GET_INFO version={version} flags=0x{flags:x} features={features} uapi={uapi}", flush=True)
            if version != 35203 or uapi != 5 or not (flags & 2):
                raise RuntimeError("Manager context does not match ReSukiSU 35203 / UAPI 5")
            manager = bytearray(4)
            fcntl.ioctl(fd, IOCTL_GET_MANAGER_APPID, manager, True)
            manager_appid = struct.unpack_from("<i", manager)[0]
            print(f"GET_MANAGER_APPID={manager_appid}", flush=True)
            if manager_appid != manager_uid:
                raise RuntimeError(
                    f"manager appid {manager_appid} does not match PackageManager UID {manager_uid}"
                )
            for uid in requested_uids:
                get_profile(fd, uid)
        finally:
            os.close(fd)
        return 0
    except Exception as exc:  # diagnostic output includes permission and ABI failures
        print(f"ERROR {type(exc).__name__}: {exc}", file=sys.stderr, flush=True)
        return 1


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--init-pid", type=int, required=True)
    parser.add_argument("--manager-uid", type=int, required=True,
                        help="UID assigned by ARC PackageManager to com.resukisu.resukisu")
    parser.add_argument("uids", nargs="+", type=int,
                        help="ARC UIDs whose ReSukiSU profiles should be inspected")
    args = parser.parse_args()
    if args.manager_uid < 0 or any(uid < 0 for uid in args.uids):
        parser.error("UID values must be non-negative")
    actual = (ctypes.sizeof(AppProfile), AppProfile.curr_uid.offset,
              AppProfile.allow_su.offset, AppProfile.config.offset,
              NonRootConfig.profile.offset + AppProfile.config.offset)
    expected = (APP_PROFILE_SIZE, APP_PROFILE_UID_OFFSET, APP_PROFILE_ALLOW_SU_OFFSET,
                APP_PROFILE_NRP_USE_DEFAULT_OFFSET, APP_PROFILE_NRP_UMOUNT_OFFSET)
    if actual != expected:
        raise SystemExit(f"profile ABI mismatch: ctypes={actual}, expected={expected}")
    print("profile ABI: size=%d uid_offset=%d allow_su_offset=%d nrp=(%d,%d)" %
          (APP_PROFILE_SIZE, APP_PROFILE_UID_OFFSET, APP_PROFILE_ALLOW_SU_OFFSET,
           APP_PROFILE_NRP_USE_DEFAULT_OFFSET, APP_PROFILE_NRP_UMOUNT_OFFSET))
    return run_as_manager(args.init_pid, args.manager_uid, args.uids)


if __name__ == "__main__":
    sys.exit(main())
