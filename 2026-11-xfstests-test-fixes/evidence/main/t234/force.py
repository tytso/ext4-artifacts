#!/usr/bin/python3
# Force the interleaving suspected in generic/234: let setquota get as far as
# open(<tmpfs mountpoint>, O_PATH|O_DIRECTORY) in its mount table scan (i.e.
# after realpath() and statfs() of that mount point succeeded), then remove
# the mount the way systemd's user-runtime-dir@.service does, and let the
# open() proceed.  strace only serves to park setquota on entry to openat().
import ctypes, os, subprocess, sys, time
libc = ctypes.CDLL(None, use_errno=True)
d = "/run/user/99999"
os.makedirs(d, exist_ok=True)
assert libc.mount(b"tmpfs", d.encode(), b"tmpfs", 0, b"size=1m") == 0
p = subprocess.Popen(["strace", "-f", "-o", "/dev/null", "-e", "trace=openat",
                      "-e", "inject=openat:delay_enter=300000",
                      "setquota", "-u", "12345", "1", "1", "1", "1", "/mnt/q"],
                     stderr=subprocess.PIPE, text=True)
removed = False
while p.poll() is None:
    time.sleep(0.01)
    try:
        pid = int(subprocess.check_output(["pgrep", "-n", "-x", "setquota"]).split()[0])
        f = open("/proc/%d/syscall" % pid).read().split()
        if f[0] != "257":
            continue
        mem = open("/proc/%d/mem" % pid, "rb")
        mem.seek(int(f[2], 16))
        path = mem.read(64).split(b"\0")[0].decode()
        flags = int(f[3], 16)
    except Exception:
        continue
    if path == d and (flags & 0o10000000) and not removed:   # O_PATH
        print("setquota is entering openat(%s, 0x%x): removing the mount now" % (path, flags))
        libc.umount2(d.encode(), 2)   # MNT_DETACH
        os.rmdir(d)
        removed = True
err = p.stderr.read()
print("mount removed while setquota was scanning:", removed)
print("setquota exit status:", p.returncode)
print("setquota stderr:"); print(err)
