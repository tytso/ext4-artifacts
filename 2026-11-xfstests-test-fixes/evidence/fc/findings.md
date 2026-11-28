# fc: generic/757 and generic/764 on ext4/adv and ext4/fast_commit

## Summary

| | generic/764 | generic/757 |
|---|---|---|
| What is broken | **kernel**: fast commit replay fails on an inode logged with `i_links_count == 0` | **e2fsprogs**: `e2fsck -E journal_only` (userspace fast commit replay), three bugs |
| Needs inline_data? | no, fast_commit alone | no, fast_commit alone |
| Regression? | no: v7.3 fails the same way; the code is from 8016e29f4362 (v5.10) | not a kernel problem; v7.3 fails the same way; bugs are in 1.47.2, 1.47.4 and e2fsprogs `maint` HEAD 788af8d5 |
| Fix | `patches/kernel-0001-*.patch` (= `kernel-fix-764.patch`), tested | `patches/e2fsprogs-000[123]-*.patch` (= `e2fsprogs-fix.patch`), tested; interim: exclude the test |

The two tests do not share a root cause.  Two side findings are at the end
(one is a probable kernel durability problem in the fast commit write path;
the write ordering is observed, the consequence is inferred).  Also noted in
passing: generic/455 fails on ext4/fast_commit as it does on adv (where it
is excluded as EXPFAIL), on the base kernel too; not investigated.

Reproduction on the base kernel (`logs/base-run1.log`,
`runvm.sh base bzImage -r 7680 -c ext4/adv,ext4/fast_commit -C 3 generic/757 generic/764`):
ext4/adv 757 3/3 failed, 764 3/3 failed; ext4/fast_commit 757 2/2 failed, 764
2/2 failed (I killed that VM by mistake during the third fast_commit
iteration).  v7.3 (`logs/v73-run1.log`, `-C 2`, plus generic/509): 757 and
764 failed 2/2 on both configs, 509 passed 2/2 on both.

---------------------------------------------------------------------------

## generic/764

### 1. Symptom (GCE, shard ag, 5 of 5 runs)

`764.out.bad`:

    mount: /xt-vdc: fsconfig() failed: Structure needs cleaning.
    mount -o acl,user_xattr -o block_validity /dev/mapper/flakey-test.764 /xt-vdc failed

syslog: `JBD2: journal recovery failed` / `EXT4-fs (dm-7): error loading journal`,
with no `EXT4-fs error` line before it.

### 2. Reproduction

- The test itself: see above (base 5/5 failures over both configs).
- By hand, deterministic (`scripts/m764.sh`, `scripts/crash.sh`): mkfs
  `-O fast_commit`, mount over dm-flakey, `mkdir testdir; sync`,
  `multi_open_unlink -f foo -F -S -n 1 -s 0` (create+open, syncfs, unlink,
  fsync of the open fd, exit), switch flakey to `drop_writes`, umount, mount
  the raw device.  The fast commit area then holds
  (`debugfs logdump -a`, `vm-sh1/vtmp/764-fc.logdump`):

      tag HEAD, features 0x0, tid 3
      tag DEL_ENTRY, parent 32385, ino 34409, name "foo.1"
      tag INODE, inode 34409
      tag TAIL, tid 3

  and the mount fails with the two kernel messages above.  A saved crash
  image is `vm-sh1/vtmp/764-fc.img`.

### 3. Root cause (kernel bug, proven)

The fsync of the unlinked-but-open file is done as a fast commit (the
preceding syncfs made a full commit, so the journal is not empty).  The fast
commit logs the unlink and then the inode, whose raw inode has
`i_links_count == 0`.  On replay, in `fs/ext4/fast_commit.c`:

1. `EXT4_FC_TAG_UNLINK` -> `ext4_fc_replay_unlink()` (line 1814) ->
   `__ext4_unlink()` drops the link count to 0, and the `iput()` evicts and
   frees the inode (`ext4_evict_inode()` -> `ext4_free_inode()`).  Correct so
   far.
2. `EXT4_FC_TAG_INODE` -> `ext4_fc_replay_inode()` (line 1944): the first
   `ext4_iget()` fails (inode is deleted; ignored), then the function copies
   the logged raw inode into the inode table (`sync_dirty_buffer()`), calls
   `ext4_mark_inode_used()` (sets the bit in the inode bitmap again), and
   then (line 2013) does

       /* Given that we just wrote the inode on disk, this SHOULD succeed. */
       inode = ext4_iget(sb, ino, EXT4_IGET_NORMAL);
       if (IS_ERR(inode)) { ... ret = -EFSCORRUPTED; goto out_brelse; }

   `__ext4_iget()` (`fs/ext4/inode.c:6454`) returns -ESTALE for any inode
   with `i_nlink == 0` unless `EXT4_ORPHAN_FS` is set, so this fails, the
   replay callback returns -EFSCORRUPTED, `fc_do_one_pass()` /
   `jbd2_journal_recover()` fail, and the mount fails with EFSCORRUPTED
   without any ext4 error message.

Evidence:

- function_graph trace of `jbd2_journal_recover` while mounting the saved
  image (`scripts/r764.sh`, `vm-sh1/vtmp/r764-fc.trace`, around lines
  39985-41960): `ext4_fc_replay: tag 5 (UNLINK), ino 34409` -> `__ext4_iget`
  x2, `__ext4_unlink`, `ext4_evict_inode`, `ext4_free_inode`; then
  `ext4_fc_replay_inode { ext4_fc_replay: tag 6 (INODE), ino 34409;
  __ext4_iget { ... iget_failed }; ext4_fc_record_modified_inode;
  ext4_get_fc_inode_loc; sync_dirty_buffer; ext4_mark_inode_used;
  __ext4_iget { ... iget_failed }; __brelse; iput }` and the replay ends
  there.  (The kernel has no `funcgraph-retval`, so the -ESTALE itself is from
  reading `__ext4_iget()`; that the logged link count is 0 is confirmed by
  the fix, which tests exactly that field.)
- It is not specific to this test.  `scripts/crash.sh` runs 12 workloads
  (`vm-sh1/vtmp/crash-base2-fc.out` for the base kernel,
  `crash-v73-fc.out` for v7.3, `crash-fix-fc.out` / `crash-fix-adv.out` with
  the fix).  On the base kernel **and on v7.3**, all 9 workloads whose fast
  commit contains an inode with no links make the file system unmountable:
  764; `xfs_io -T -c pwrite -c fsync` (generic/509 after a `sync`);
  O_TMPFILE + sync + write + fsync; create + unlink + fsync;
  create, sync, unlink, sync, write, fsync; unlink + fsync with the file
  still open at the crash; create + fsync + unlink + fsync; rename over an
  open file + fsync of the victim; and create + unlink of one file followed
  by fsync of an **unrelated** file.  The controls (unlink one of two links,
  plain create+write+fsync) mount fine.  (A 12th workload, O_TMPFILE +
  linkat, was invalid: the linkat failed with EXDEV in my script.)
- Not a regression: v7.3 behaves identically (test and scenarios), and
  `ext4_fc_replay_inode()`/`__ext4_iget()` have had this logic since
  8016e29f4362 ("ext4: fast commit recovery path").  I did not run anything
  older than v7.3.
- Why generic/509 (fsync of an O_TMPFILE file, then crash) passes although it
  is the same pattern: on a freshly mounted file system that fsync is not
  done as a fast commit (`scripts/c509.sh`, `vm-sh1/vtmp/c509.out`:
  `0 commits, 1 ineligible`), so there is nothing to replay.  With a `sync`
  before it, it fails like 764.

### 4. Fix (kernel, tested)

`$W/kernel-fix-764.patch` (same as `patches/kernel-0001-ext4-fix-fast-commit-replay-of-inodes-with-no-links.patch`;
against 3ccf65b9a77a, checkpatch clean, no Signed-off-by):

- `ext4_fc_replay_inode()`: return 0 for an inode tag whose raw inode has
  `i_links_count == 0`.  Such an inode was an orphan when the fast commit was
  written and must not exist after the replay: either the unlink tag has just
  deleted it, or it is on the orphan list in the regular journal and
  `ext4_orphan_cleanup()` deletes it, or it was created in the same
  transaction and never reached the inode table.
- `ext4_fc_replay_create()`: look the inode up before calling
  `ext4_mark_inode_used()`, and skip the tag on -ESTALE.  Needed for a file
  that is created and unlinked in the same transaction while open (the fast
  commit then has INODE + CREAT + UNLINK for it); otherwise the replay fails
  with -EINVAL after having marked the inode in use.

```diff
@@ static int ext4_fc_replay_inode(struct super_block *sb,
 	ino = le32_to_cpu(fc_inode.fc_ino);
 	trace_ext4_fc_replay(sb, tag, ino, 0, 0);
 
+	raw_fc_inode = (struct ext4_inode *)
+		(val + offsetof(struct ext4_fc_inode, fc_raw_inode));
+
+	/* (comment, see patch) */
+	if (!get_unaligned(&raw_fc_inode->i_links_count))
+		return 0;
+
 	inode = ext4_iget(sb, ino, EXT4_IGET_NORMAL);
@@ static int ext4_fc_replay_create(struct super_block *sb,
-	/* This takes care of update group descriptor and other metadata */
-	ret = ext4_mark_inode_used(sb, darg.ino);
-	if (ret)
-		goto out;
-
 	inode = ext4_iget(sb, darg.ino, EXT4_IGET_NORMAL);
 	if (IS_ERR(inode)) {
 		ext4_debug("inode %d not found.", darg.ino);
+		/* (comment, see patch) */
+		ret = PTR_ERR(inode) == -ESTALE ? 0 : -EINVAL;
 		inode = NULL;
-		ret = -EINVAL;
 		goto out;
 	}
 
+	/* This takes care of update group descriptor and other metadata */
+	ret = ext4_mark_inode_used(sb, darg.ino);
+	if (ret)
+		goto out;
```

Results with the fix (`$W/bzImage-fix764`):

- generic/764, `-C 5`: ext4/adv 5/5 pass, ext4/fast_commit 5/5 pass
  (`logs/fix-764-run1.log`); base kernel: 3/3 and 2/2 failures.
- `scripts/crash.sh`: all workloads mount, the directory contents are right
  (the unlinked file is gone, `g`/`f`/`other` survive where they should),
  "1 orphan inode deleted" where the orphan was in the journal, and
  `e2fsck -fn` is clean after every one of them, with `-O fast_commit` and
  with `-O inline_data,fast_commit`.  Base and v7.3: 9 of the same workloads
  fail to mount.
- ext4 KUnit suite (`kunit.py run --kunitconfig=fs/ext4/.kunitconfig`, which
  includes `fast_commit-test.c`): 562/562 pass (`logs/kunit-fix.log`).
- Regression run `-c ext4/adv,ext4/fast_commit -g log` with the fixed kernel:
  ext4/adv 70 tests run, 1 failure (generic/757, the e2fsprogs problem
  below; stock e2fsck); ext4/fast_commit 71 run, 2 failures: generic/757
  and generic/455 ("testfileN.markM md5sum mismatched")
  (`logs/fix-glog-run1.log`).  generic/455 is not caused by the fix: with
  `-a -C 10 generic/455` the base kernel fails it 8/10 on fast_commit and
  7/7 on adv (`logs/base-455.log`; that VM was killed together with the
  command that had started it, after 7 adv iterations), the fixed kernel
  9/10 and 10/10
  (`logs/fix764-455.log`).  It is the known failure for which adv.exclude
  already has an EXPFAIL entry; fast_commit.exclude has no entry for it.  I
  did not investigate it.

### 5. Confidence / open questions

- Proven: the failing replay step, that it needs only fast_commit, that v7.3
  has it, that the patch fixes the test and the scenario set without fsck
  complaints.
- Inferred from code, not run: that kernels older than v7.3 behave the same.
- Not done: a commit-side change (not logging inode/create tags for inodes
  with no links at all).  It would save log space but does not help with
  journals written by existing kernels, so the replay fix is needed anyway.
- Interim exclude entry, only needed if the kernel fix is not applied
  (`adv.exclude` and `fast_commit.exclude`):

      // An fsync of a file with no links left (unlinked while open, or
      // O_TMPFILE) writes a fast commit which the kernel cannot replay
      // (ext4_fc_replay_inode() fails with EFSCORRUPTED), so the file
      // system cannot be mounted after the simulated power failure.
      // Kernel bug; remove once the replay fix is merged.
      generic/764	// EXPFAIL

---------------------------------------------------------------------------

## generic/757

### 1. Symptom (GCE, shard ag, 5 of 5 runs)

`757.out.bad`:

    /usr/sbin/e2fsck: Superblock checksum does not match superblock while trying to re-open /dev/mapper/thin-vol.757
    _check_generic_filesystem: filesystem on /dev/mapper/thin-vol.757 is inconsistent

`757.full`: seven replay points pass, the eighth ("replay to 1201") fails;
the following `fsck -nf` says `ext2fs_open2: Superblock checksum does not
match superblock`, falls back to the backup superblock and then reports the
(stale) group summary information.

The first line does not come from the `fsck -nf` of the test.  It comes from
`_pre_fsck_prepare` (`common/rc:3652`, called from
`_check_generic_filesystem` at line 3684), which runs
`e2fsck -E journal_only -p $device` first, i.e. it lets **e2fsck** replay
the journal, including the fast commits, in userspace.  generic/757 never
mounts the replayed image, so the kernel's replay code is not involved in
this test at all.

### 2. Reproduction

- The test: see the summary (fails on base and on v7.3, both configs).
- By hand (`scripts/m757.sh`, output `vm-sh2/vtmp/757-fc.out`): the same
  sequence without dm-thin (dm-log-writes over a 2 GiB device, mkfs
  `-O fast_commit`, the test's fio job, then for every FUA entry: zero the
  replay device, `replay-log --limit`, `e2fsck -E journal_only -p`,
  `fsck -nf`).  FUA points 1-7 pass, point 8 fails exactly like GCE:

      /dev/vdd: recovering journal
      e2fsck: Superblock checksum does not match superblock while trying to re-open /dev/vdd

  The crash image at that point is saved as `vm-sh2/vtmp/757-fc.img` (2 GiB
  sparse, 224 MB used).
- 10-second reproducer without dm-log-writes (`scripts/e757min.sh`, output
  `vm-sh1/vtmp/e757min.out`): mkfs `-O fast_commit` (64M), mount over
  dm-flakey, create a file and write to it, `fsync()` the root directory
  (full commit), write again, `fsync()` the file (fast commit),
  `drop_writes`, umount, `e2fsck -E journal_only -p`.  Stock 1.47.2: same
  "Superblock checksum does not match" error; patched e2fsck: clean.

### 3. Root cause (e2fsprogs, proven; not a kernel bug)

The kernel is fine here: on the saved crash image, `e2fsck -fn` without
journal replay is clean, the kernel mounts it (`EXT4-fs (vdd): recovery
complete`), the 1 GiB file is there, and `e2fsck -fn` after the kernel's
replay is clean (`757-fc.out`, "kernel replay" section).  e2fsck 1.47.2
(appliance), the host's 1.47.4 and a build of e2fsprogs `maint` HEAD
(788af8d5, v1.47.4-145) all fail on the same image.

The failing replay point is the first one at which the fast commit area
holds a complete fast commit (`757-fc.logdump`: transactions 2 and 3 in the
regular journal, then `HEAD tid 4 ... TAIL`); at the earlier points e2fsck
only replays regular transactions, which it does correctly.  Getting the
test to pass needs three fixes in e2fsprogs:

**(a) Stale superblock/group descriptors in the fast commit replay (the
reported symptom).**  The regular journal contains a copy of the superblock
(`757-fc.logdump`: `FS block 0 logged at journal block 8`) because the
kernel journals it when it records `s_last_mounted` on the first open for
writing after a mount (`ext4_sample_last_mounted()`, `fs/ext4/file.c:938`).
e2fsck replays the regular journal by writing the blocks to the device, and
then, in the same `jbd2_journal_recover()` call, starts the fast commit
replay (`e2fsck/journal.c`, `ext4_fc_replay()`), which calls
`ext2fs_flush(ctx->fs)` at its start and end.  `ctx->fs->super`,
`fs->orig_super` and `fs->group_desc` are still the copies that were read
before the journal replay.  `write_primary_superblock()`
(`lib/ext2fs/closefs.c:192`) only writes the 16-bit words that differ from
`fs->orig_super`, so the result on disk is the journal's superblock, plus
the words e2fsck changed, plus a checksum computed over e2fsck's stale copy.

Byte-level proof on the saved image (`$W/work/{P,J,A}.sb` = primary
superblock before e2fsck, the journalled copy, primary after e2fsck):
P and J differ only in bytes 136-147 (`s_last_mounted` = "/mnt/scratch") and
the checksum; A equals J except for bytes 12-19 (free blocks/inodes), 48-49
(wtime) and the checksum; A's checksum is invalid, and it is exactly the
crc32c of A with `s_last_mounted` replaced by P's (empty) value:

    A stored csum f79ee242 computed 99e823c0 MISMATCH ... last_mounted b'/mnt/scratch'
    A with s_last_mounted taken from P: computed f79ee242 stored f79ee242

This needs a journalled superblock that has not been checkpointed yet (a
`sync()` writes it in place, which is why my first minimal reproducer with
`sync()` did not fail) plus a fast commit to replay.

**(b) `ext2fs_count_blocks()` undercounts extent tree blocks.**  With (a)
fixed, `fsck -nf` after the userspace replay of the same image says
`Inode 16385, i_blocks is 2097160, should be 2097168`.  The fast commit
replay sets `i_blocks` with `ext2fs_count_blocks()`
(`lib/ext2fs/extent.c:1842`), which tries to count each tree block once by
watching `path[i].end_blk` for `i < handle->level`: that is the root in the
inode (never changes, not a block) and it never looks at the lowest level,
so a depth-1 tree with two leaf blocks (this file has about 380 extents) is
counted as one block.  The array it compares against is also uninitialized.

**(c) e2fsck fails the recovery on a stale fast commit area.**  With (a) and
(b) fixed, the test gets past the first fast commit and then fails with
`e2fsck: Invalid argument while recovering journal of /dev/mapper/thin-vol.757`
(10 of 10 runs, `vm-sh2/vtmp/t757-patched.out`).  Fast commit blocks are not
erased when their transaction is committed to the regular journal, so after
the next full commit the area starts with a HEAD tag carrying the previous
tid.  The kernel's scan has always returned `JBD2_FC_REPLAY_STOP` for that
(since 8016e29f4362); e2fsck's copy returns `-EINVAL`
(`e2fsck/journal.c:617`, from the original 81a6b010).  Reproduced in
isolation with stock 1.47.2 (`scripts/e757stale.sh`,
`vm-sh1/vtmp/e757stale.out`: fast commit in tid 3, then tid 3 fully
committed, crash): e2fsck prints the error, **exits 0, and has thrown the
whole journal away** - the file and the directory that were committed by
`fsync()` are gone (root directory contains only `lost+found`, 12 inodes in
use), while the kernel and the patched e2fsck both recover `a` and `newdir`.
The same function also still treats an incomplete (torn) first fast commit
as an error (unknown tag / tail mismatch before any valid tail), which the
kernel stopped doing in ff06f373c1d7; I changed that too, since the test
replays to the PREFLUSH entry of a fast commit tail, where that state can
occur (I did not observe that particular state failing).

### 4. Fix / mitigation

e2fsprogs patches against `maint` 788af8d5 (`$W/e2fsprogs-fix.patch` is the
combined diff; with commit messages, no Signed-off-by):

- `patches/e2fsprogs-0001-e2fsck-reread-sb-and-gdt-before-fast-commit-replay.patch`:
  new `ext4_fc_reload_sb_and_gdt()` in `e2fsck/journal.c`, called when the
  fast commit replay pass starts; rereads the primary superblock (into
  `fs->super` and `fs->orig_super`) and the group descriptors through
  `fs->io`.  Limitation: if the regular journal replayed a resize (geometry
  changed), it returns an error instead of rebuilding the `ext2_filsys`.
- `patches/e2fsprogs-0002-libext2fs-fix-ext2fs_count_blocks.patch`: use
  `path[i + 1].blk` and a zeroed array.
- `patches/e2fsprogs-0003-e2fsck-stale-or-incomplete-fast-commit.patch`:
  HEAD with an unexpected tid, unknown tag, and tail mismatch end the scan
  with `JBD2_FC_REPLAY_STOP`.  Tags that fail validation are still reported
  as a corrupted journal (the `j_fc_*` tests depend on that; my first,
  broader version of this patch broke four of them).

Results:

- Saved crash image, `e2fsck -E journal_only -p` then `e2fsck -fn`:
  unpatched (1.47.2, 1.47.4, maint HEAD): rc 12 / bad superblock; patched:
  rc 0 / clean, same file and block counts as after the kernel's replay
  (13 files, 288686 blocks).
- `e757min.sh` and `e757stale.sh`: stock fails / loses the committed files,
  patched is clean and keeps them.
- e2fsprogs test suite with the patches (all tests except the two-hour
  `t_ext_jnl_rm`, slow tests skipped): 428 ok, 1 failure, `d_rdump_safe`,
  which fails in this sandbox for unrelated reasons (chown in a single-uid
  namespace) (`logs/e2fs-tests3.log`).
- The real generic/757 with the patched (static) e2fsck copied over
  `/usr/sbin/{e2fsck,fsck.ext[234]}` in the guest, base kernel:
  with only fixes (a)+(b): 10/10 failures, now with "Invalid argument while
  recovering journal" (bug (c), `vm-sh2/vtmp/t757-patched.out`); with all
  three fixes: ext4/adv 3/3 pass, ext4/fast_commit 3/3 pass
  (`vm-sh2/vtmp/t757-patched3.out`; a passing run takes 65-245 s here because
  the test then walks all FUA points).  Stock e2fsck 1.47.2 on the same
  kernel: 5/5 failures.

Until an e2fsprogs with these fixes is in the test appliance, the test
cannot pass on any fast_commit config; exclude entry for `adv.exclude` and
`fast_commit.exclude`:

    // This test lets e2fsck replay the journal ("e2fsck -E journal_only",
    // run by _check_scratch_fs) instead of the kernel.  e2fsck's fast
    // commit replay (e2fsprogs up to at least 1.47.4) writes a superblock
    // with a bad checksum when the journal also holds a newer copy of the
    // superblock, miscounts i_blocks, and fails on a stale fast commit
    // area.  The kernel replays the same images correctly.  Remove once
    // the appliance has an e2fsprogs with the fast commit replay fixes.
    generic/757	// EXPFAIL

### 5. Confidence / open questions

- Proven: which program writes the bad checksum and how (byte-level), that
  the kernel's own replay of the same image is correct, bugs (b) and (c) by
  isolated reproduction, that the bugs are still in e2fsprogs `maint`.
- I only built `maint` (788af8d5).  `master` has the same code at the three
  places (checked with `git show master:...`: the `ext2fs_flush()` calls in
  `ext4_fc_replay()` with no reload, `path[i].end_blk` in
  `ext2fs_count_blocks()`, `-EINVAL` for the HEAD tid), and
  `git log maint..master` has no commit touching those files, so it should
  have the same bugs; not run.
- The reload helper is the smallest fix I could test; re-opening the file
  system between the regular replay and the fast commit replay (what
  `e2fsck_run_ext3_journal()` does after the whole recovery) would also
  cover a replayed resize, but needs a restructuring of the recovery code.
- No regression test was added to e2fsprogs; `e757min.sh`/`e757stale.sh`
  produce 64M images that could be turned into `j_*` tests.
- Other tests that let e2fsck replay a fast commit journal
  (`_check_scratch_fs` without a prior mount, e.g. the dm-log-writes tests
  455/457/482) can hit the same e2fsprogs bugs; I did not survey them.

---------------------------------------------------------------------------

## Side findings

### A. Kernel: the non-tail blocks of a multi-block fast commit are not covered by the tail's cache flush

Seen in the dm-log-writes logs of generic/757, both in GCE and locally.
GCE `757.full` (journal at sector 4456448, 16640 blocks, so the fast commit
area starts at journal block 16385 = sector 4587528):

    1148@142910: sector 4587536, size 0,    flags 0x13(FLUSH|FUA|METADATA)
    1149@142911: sector 4587536, size 4096, flags 0x12(FUA|METADATA)     <- tail (fc block 1)
    1151@142929: sector 4587528, size 4096, flags 0x10(METADATA)         <- fc block 0, logged after the tail

(the same in my run on the base kernel: `757-fc.replay`, entries 702/703 for
the tail and 710 for block 0).  dm-log-writes logs a normal write at the
next flush that arrives after the write has completed; so block 0 had not
completed when the tail's PREFLUSH|FUA bio was issued.  That is what the
code does: `ext4_fc_submit_bh()` (`fs/ext4/fast_commit.c:677`) submits the
non-tail blocks as plain writes and `ext4_fc_write_tail()` submits the tail
with `REQ_PREFLUSH | REQ_FUA` right behind them; `jbd2_fc_wait_bufs()` waits
for all of them only afterwards, and nothing flushes the cache after that
(`ext4_fsync_journal()` leaves `needs_barrier` false when the transaction is
still running).  A PREFLUSH only covers writes that have completed, so on a
device with a volatile write cache fsync() can return with the tail durable
and an earlier block of the same fast commit still in the cache; after a
power failure the tail's checksum does not match and the fast commit, i.e.
the fsynced change, is dropped.  jbd2 avoids this for regular commits by
waiting for the journal blocks before it submits the commit block.

What is shown and what is not:

- The write ordering is observed (GCE log and my log).
- With an experimental change that waits for the already submitted fast
  commit buffers before submitting the tail
  (`patches/experiment-fc-wait-before-tail.diff`, kernel
  `$W/bzImage-fix764-fcwait`), the same manual run logs block 0 (entry 707)
  before the tail's FLUSH|FUA (717/718) (`vm-sh2/vtmp/757-fcw.replay`), and
  e2fsck's replay bug then triggers one FUA point earlier, at the tail
  itself, as expected when the fast commit is complete at that point.  One
  run each.
- The data loss itself is inferred; I did not construct a test that loses an
  fsynced change.  I suspected that this was the reason for the generic/455
  md5sum mismatches, but the experimental change does not make generic/455
  pass (fast_commit 9/10 failures, adv 7/10, `logs/fcwait-455.log`), so
  generic/455 has (at least also) another cause.
- The experiment is not a proposed patch: it waits under `ext4_fc_lock()`
  and reads `journal->j_fc_wbuf` from ext4; a real fix wants a jbd2 helper
  and a look at the KUnit mocks.  Only the 757 ordering run and generic/455
  were run with it.

### B. e2fsck silently discards the journal on a stale fast commit area

This is bug (c) above, listed again because it is a data loss bug in
e2fsprogs independent of the test: after "fast commit, then full commit of
the same transaction, then crash", `e2fsck -p` / `-E journal_only` with
1.47.2 prints "Invalid argument while recovering journal", exits 0, and the
committed transactions are gone (`vm-sh1/vtmp/e757stale.out`).

## Files

- `findings.md` (this file), `kernel-fix-764.patch`, `e2fsprogs-fix.patch`,
  `patches/` (the same with commit messages, split).
- `scripts/`: `m764.sh`, `r764.sh`, `crash.sh`, `c509.sh` (764);
  `m757.sh`, `t757.sh`, `e757min.sh`, `e757stale.sh` (757); `shellvm.sh` /
  `shellvm.exp` run one of them in a kvm-xfstests shell VM.
- `logs/`: `base-run1.log`, `v73-run1.log`, `fix-764-run1.log`,
  `fix-glog-run1.log`, `kunit-fix.log`, `e2fs-tests3.log`, `base-455.log`,
  `fix764-455.log`, `fcwait-455.log`.
- `vm-sh1/vtmp/`, `vm-sh2/vtmp/`: guest outputs, traces and crash images
  named above.  `work/`: the superblock copies.  `e2fs-src/`, `e2fs-build/`:
  patched e2fsprogs clone and build.
