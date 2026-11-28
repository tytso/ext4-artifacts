# Notes: generic/791 on ext4/64k and generic/234 on ext4/adv

Working notes for the two failures investigated directly (not by a subagent).

## generic/791 on ext4/64k (5 of 5 in GCE) -- test bug

- GCE symptom: `791.out.bad` differs from `791.out` in one line only: after
  "Try buffered write" the test prints `pwrite: Input/output error` where the
  golden output has `fsync: Input/output error`.
- Reproduced locally (base kernel 3ccf65b9a77a, `-c ext4/64k`): 2 of 2 runs
  fail with the identical one-line diff (`run-before.log`,
  `791.out.bad.before`).
- Cause: the test writes with `xfs_io -c "pwrite -S 0x58 0 $((4 * file_blksz))"`.
  xfs_io's default I/O buffer is the file system block size only on XFS; for
  any other file system `init_cvtnum()` (xfsprogs `io/init.c`) uses 4096.
  GCE `791.full` confirms it: `256 KiB, 64 ops`.  With 64k blocks every 4k
  write is a partial-block write into a block that is not in the page cache
  (the test remounted), so the block has to be read first, the read hits the
  sector the test marked bad, and write(2) itself returns EIO.  With 4k (or
  1k) blocks the 4k writes cover whole blocks, nothing is read, and the error
  only shows up at fsync, which is what the golden output expects.
- Experiment: adding `-b $file_blksz` to the two buffered `pwrite` commands
  (and changing nothing else) makes the test pass on 64k, and it still passes
  on 4k and 1k: 1 run each (`run-after.log`, `791.diff`).  So the write size
  is the deciding variable.  The read-before-write itself was not traced; it
  is the explanation from the code, consistent with the experiment.
- Not checked: XFS with 64k blocks (expected to pass unmodified because
  xfs_io uses 64k buffers there), other file systems.

## generic/234 on ext4/adv (1 of 5 in GCE) -- test-appliance / quota-tools race

- GCE symptom (`234.out.bad.rerun0`): six lines
  `setquota: Unable to get a filedescriptor from mountpoint: /run/user/31415: No such file or directory`.
- GCE timeline (ag/syslog): generic/233's last `su fsgqa` session (c74) ends
  22:50:33.67; generic/234 runs 22:50:35.10 .. 22:50:48.39; systemd stops
  `user@31415.service` and `user-runtime-dir@31415.service` and unmounts
  `/run/user/31415` at 22:50:43.76 .. 43.97, i.e. 10 s after the last session
  ended and in the middle of generic/234.
- Code (quota-tools at b4a31bc, `quotasys.c`): `cache_mnt_table()` walks
  every entry of the mount table; for each it calls `realpath()`, `statfs()`,
  then `hasquota()` three times (user, group, project).  For tmpfs that ends
  in `do_quotactl()` which does `open(mnt, O_DIRECTORY | O_PATH)` and prints
  this message when the open fails.  strace in the VM shows exactly that for
  every tmpfs mount (`/dev/shm`, `/run`, ...), three opens each, although
  setquota was given one ext4 mount point.
- Forced interleaving (`force.py`: park setquota on entry to
  `openat("/run/user/99999", O_PATH|O_DIRECTORY)` with strace's delay
  injection, then `umount2(MNT_DETACH)` + `rmdir`, then let it continue):
  prints the message three times for that mount, exit status 0, and the
  limit on the ext4 file system is still set (`repquota -unv`).  Run 3 times
  with the appliance binary and once with an unpatched static rebuild, same
  result each time.  Six lines in GCE = two setquota processes (the test runs five loops
  in parallel).
- What did NOT reproduce:
  - the natural race: 10000 setquota invocations (5 parallel loops) against
    11252 create/remove cycles of a tmpfs gave 0 messages; an earlier,
    slower variant gave 0 of 3000.  I do not have an explanation for getting
    none at all, beyond the window being short.
  - the session lifecycle: in the kvm appliance `su fsgqa` does not create a
    logind session (`pam_systemd` is only in `/etc/pam.d/runuser-l`, not in
    `common-session`), so `/run/user/31415` never appears.  The GCE image
    evidently differs (its syslog shows `Session cNN of User fsgqa` for every
    `su`); I did not find out why.
- Side observation, local VM only: every forced run also printed one line for
  `/run/credentials/telnet-getty@ttyS[23].service`.  That getty restarts every
  10 s in my VMs because they are started without serial ports; GCE's syslog
  has no such unit.  It shows any short-lived tmpfs can trigger the message,
  not just `/run/user/<uid>`.
- Fix candidates:
  1. quota-tools patch (`quota-tools-vanished-mountpoint.patch`): do not
     print when `realpath()`, `statfs()` or the O_PATH open of a mount point
     taken from the mount table fails with ENOENT.  Tested once: static
     patched binary under the forced interleaving prints nothing and exits 0;
     static unpatched control prints the four lines; an explicitly named
     missing mount point is still an error (rc 2); normal use still sets the
     limit.  Only the open() site was exercised, not realpath()/statfs().
  2. Appliance: keep the fsgqa user manager alive
     (`loginctl enable-linger fsgqa`).  Locally, after enable-linger
     `/run/user/31415` was mounted and stayed mounted for the 16 s I
     watched.  Not tested on the GCE image, where the sessions actually
     occur, and it would not cover other transient tmpfs mounts.

## generic/791: combined test patch (nodalloc's extent lookup + my `-b $file_blksz`)

`$S/mine/xfstests-generic-791-combined.patch`; evidence
`$S/vm-t791/vtmp/out-combined.txt`.  All disks marked non-rotational, as on
GCE.  Base kernel 3ccf65b9a77a.

- Control, unmodified test: ext3 0/5, ext3conv 0/5, 64k 0/5 pass.
- Combined patch, 3 runs of each config: 4k, 1k, ext3, ext3conv, 64k,
  bigalloc_4k, bigalloc_1k, nojournal all 3/3 pass.  data_journal: not run in
  all 3 ("ext4 data journaling doesn't support O_DIRECT"), same as in the GCE
  run with the unmodified test.
- Not run: dax, encrypt, adv, dioread_nolock; other file systems (nodalloc
  ran its half of the patch on xfs and f2fs, not the combination).
