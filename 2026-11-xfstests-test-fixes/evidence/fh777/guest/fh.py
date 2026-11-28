#!/usr/bin/python3
# fh.py encode <file> <path>...   : store file handles of the paths
# fh.py decode <file> <mntpoint>  : open_by_handle_at() each handle and
#                                   print the path the kernel connected it to
import ctypes, os, sys, json, errno
libc = ctypes.CDLL(None, use_errno=True)
class FH(ctypes.Structure):
    _fields_ = [('handle_bytes', ctypes.c_uint), ('handle_type', ctypes.c_int),
                ('f_handle', ctypes.c_ubyte * 128)]
if sys.argv[1] == 'encode':
    out = []
    for p in sys.argv[3:]:
        fh = FH(); fh.handle_bytes = 128; mid = ctypes.c_int()
        if libc.name_to_handle_at(-100, p.encode(), ctypes.byref(fh), ctypes.byref(mid), 0):
            raise OSError(ctypes.get_errno(), p)
        out.append((p, bytes(fh)[:8 + fh.handle_bytes].hex()))
    json.dump(out, open(sys.argv[2], 'w'))
else:
    mfd = os.open(sys.argv[3], os.O_RDONLY | os.O_DIRECTORY)
    for p, h in json.load(open(sys.argv[2])):
        raw = bytes.fromhex(h)
        buf = ctypes.create_string_buffer(raw, len(raw))
        fd = libc.open_by_handle_at(mfd, buf, os.O_RDONLY)
        if fd < 0:
            print("handle of %s: open_by_handle_at failed: %s" % (p, errno.errorcode[ctypes.get_errno()]))
        else:
            print("handle of %s: opened, path now %s" % (p, os.readlink('/proc/self/fd/%d' % fd)))
            os.close(fd)
