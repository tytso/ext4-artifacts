#!/usr/bin/python3
# Mount and remove a tmpfs the way systemd's user-runtime-dir@.service does
# on stop: umount2(MNT_DETACH) followed by rmdir().
import ctypes, os, sys
libc = ctypes.CDLL(None, use_errno=True)
d = b"/run/user/99999"
n = 0
while not os.path.exists("/tmp/stop"):
    try:
        os.mkdir(d, 0o700)
    except FileExistsError:
        pass
    if libc.mount(b"tmpfs", d, b"tmpfs", 0, b"size=1m") != 0:
        sys.exit("mount failed %d" % ctypes.get_errno())
    for _ in range(2000):   # stay mounted for a moment
        pass
    libc.umount2(d, 2)      # MNT_DETACH
    os.rmdir(d)
    n += 1
print("mount/umount cycles:", n)
