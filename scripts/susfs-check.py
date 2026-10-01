#!/usr/bin/env python3
import ctypes
import sys
class Version(ctypes.Structure):
    _fields_=[('version',ctypes.c_char*16),('err',ctypes.c_int)]
info=Version(); info.err=-999
libc=ctypes.CDLL('libc.so.6',use_errno=True)
libc.syscall.restype=ctypes.c_long
libc.syscall(ctypes.c_long(169),ctypes.c_int(0xDEADBEEF),ctypes.c_int(0xFAFAFAFA),ctypes.c_int(0x555e1),ctypes.byref(info))
version=info.version.decode(errors='replace')
print('SUSFS version=%s err=%d' % (version,info.err))
sys.exit(0 if version=='v2.3.0' and info.err==0 else 1)
