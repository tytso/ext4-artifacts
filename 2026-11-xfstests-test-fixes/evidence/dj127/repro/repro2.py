#!/usr/bin/python3
# Stress reproducer: a real shrinking truncate followed by collapse range on a
# data=journal file, while another process keeps forcing journal commits.
# usage: repro2.py <dir> <iterations>
import os, sys, ctypes, signal
d = sys.argv[1]; n = int(sys.argv[2])
libc = ctypes.CDLL("libc.so.6", use_errno=True)
libc.fallocate.argtypes = [ctypes.c_int, ctypes.c_int, ctypes.c_longlong, ctypes.c_longlong]
FALLOC_FL_COLLAPSE_RANGE = 0x08
pid = os.fork()
if pid == 0:
    fd = os.open(d + "/other", os.O_RDWR | os.O_CREAT, 0o600)
    while True:
        os.pwrite(fd, b"x" * 4096, 0)
        os.fsync(fd)
bad_data = bad_tail = 0
first = None
for i in range(n):
    fd = os.open(d + "/f", os.O_RDWR | os.O_CREAT | os.O_TRUNC, 0o600)
    os.pwrite(fd, b"\x11" * 12288, 0)
    os.sync()                               # 0x11 reaches the final location
    os.pwrite(fd, b"\x22" * 8192, 4096)     # journalled new data
    os.ftruncate(fd, 6000)                  # shrink; EOF block 1 tail zeroed
    if libc.fallocate(fd, FALLOC_FL_COLLAPSE_RANGE, 0, 4096) != 0:
        print("collapse failed", os.strerror(ctypes.get_errno())); break
    buf = os.pread(fd, 4096, 0)
    if buf != b"\x22" * 1904:
        bad_data += 1
        if first is None:
            first = (i, len(buf), buf[:4].hex())
    os.close(fd)
os.kill(pid, signal.SIGKILL)
print("iterations=%d bad=%d first_bad(iter,len,bytes)=%s" % (n, bad_data, first))
