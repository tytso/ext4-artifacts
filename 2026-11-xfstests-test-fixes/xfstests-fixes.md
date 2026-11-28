# xfstests failures in ltm-20261125221427: root causes and fixes

Run: `-c ext4/all,ext4/64k -g auto`, kernel `7.4.0-rc4-xfstests-00263-g3ccf65b9a77a`
(ext4 `dev`, HEAD `3ccf65b9a77a`), xfstests `v2026.09.22-13-g2703f25c0`,
2 CPUs.  Summary file: `test-summary.txt`; artifacts:
`results-ltm-20261125221427/`.

Thirteen test/config pairs failed or were flaky.  They come down to ten
separate problems.  None of them is a regression that the `dev` branch
introduced relative to v7.3: every kernel-side failure was also run on v7.3
(same config) and fails there the same way, except generic/251, which was
checked by code history and by disabling the one recent suspect commit.
(One problem found while validating a fix, section 11a, is new on `dev`; it
did not occur in this run.)

| Test | Config | In the run | What it is | Fix | How far the fix was tested |
|---|---|---|---|---|---|
| generic/127 | data_journal | 5/5 fail | Kernel: data loss in `data=journal` | 1-line ext4 patch | 0/15 failures with the fix (was 8/10) |
| generic/764 | adv | 5/5 fail | Kernel: fast-commit replay rejects its own log, fs unmountable | ext4 patch, 2 hunks | 10/10 pass (was 0/5) |
| generic/757 | adv | 5/5 fail | e2fsprogs: three bugs in e2fsck's fast-commit replay | 3 e2fsprogs patches; exclude until the appliance has them | 6/6 pass with patched e2fsck |
| generic/777 | adv | 5/5 fail | Kernel: `ext4_get_parent()` fails on inline directories | ext4 patch | 12/12 pass (was 0/10) |
| generic/363 | 1k, bigalloc_1k | flaky 4/5, 3/5 | Kernel (mm): EOF folio not zeroed when writeback races with a size extension | `mm/truncate.c` patch | original failure gone in 50 runs; a second, unresolved problem still fails ~1 in 10 on 1k |
| generic/363 | dax | 5/5 fail | Kernel: collapse/insert range do not zero the EOF block on DAX | ext4 patch | 25/25 pass; full `-g auto` on dax clean |
| generic/251 | 64k | flaky 3/5 | Kernel (mm): order-4 page cache allocations may fail; plus an ext4 error-path bug this exposes | `mm/filemap.c` patch (partial); ext4 candidate; exclude meanwhile | 1/23 fail with the fix (was 25/26) |
| generic/791 | ext3, ext3conv | 5/5 fail | Minor mballoc bug plus an over-strict test | 1-line mballoc patch and/or test patch | both tested, each sufficient |
| generic/791 | 64k | 5/5 fail | Test bug (xfs_io write size) | test patch (same patch as above) | 3/3 pass (was 0/5) |
| generic/563 | ext3 | 5/5 fail | Test bug (tolerance not scaled) | test patch | 6/6 pass |
| generic/234 | adv | flaky 1/5 | Race between systemd and quota-tools in the test appliance | quota-tools patch and/or appliance change | forced-race test only |

Sections below are ordered by how much they matter, not by test number.

## How this was investigated, and what that does and does not show

- HEAD `3ccf65b9a77a` was rebuilt with the exact kernel config of the GCE run
  (`aa/config.gz`) and the failures were reproduced under `kvm-xfstests` with
  the same test appliance sources.  v7.3 (`c03c1a14507d`) was built with the
  same config as the baseline for "is it a regression".
- Seven of the problems were investigated in parallel by separate agent
  sessions; I checked each one's pass/fail counts against its raw logs and
  its code claims against the tree before using them.  Where a number below
  could not be traced to a log it is not quoted.
- **Nothing was re-run on GCE.**  "Fixed" below always means "in local KVM
  guests".  For each problem the link between the local reproduction and the
  GCE failure is stated; in most cases it rests on identical output and
  conditions, not on a trace taken on GCE.
- The GCE kernel config has no lockdep, KASAN or similar, so none of the
  patches has been through those.  Broad regression runs were limited to:
  full `-g auto` on ext4/dax (section 6), `-g quick` on ext4/1k (section 5),
  `-g quick` on 4k, ext3 and ext3conv (section 8a), and `-g log` on adv and
  fast_commit (section 2).  The other patches were run only against the
  failing test, its reproducers and a few neighbouring tests.
- All patches are drafts written by an AI assistant.  They carry no
  `Signed-off-by`; per `Documentation/process/coding-assistants.rst` they
  need human review, sign-off and the attribution that document asks for
  before they go anywhere.
- Evidence (per-problem write-ups, patches as files, reproducers, logs) is in
  `E=./evidence/`.
  Each section names its subdirectory; `findings.md` there has the detail.

---

## 1. generic/127 on data_journal: data loss in `data=journal` (kernel)

**Symptom.**  fsx reports `READ BAD DATA` with older contents of the same
file (or zeroes, or non-zero bytes past EOF) at a block boundary.  The seed
is fixed, yet the failing operation differs between runs, so it depends on
commit timing.

**Root cause.**  `ext4_block_journalled_zero_range()` journals the EOF block
when truncate zeroes its tail, but does not record that transaction in
`i_datasync_tid`.  If a commit starts between truncate's first handle and
the zeroing (or the truncate is to the current size), the zeroed block sits
in a transaction newer than `i_datasync_tid`.  A following collapse or
insert range calls `filemap_write_and_wait_range()`, which in `data=journal`
commits only up to `i_datasync_tid`, and then `truncate_pagecache()` drops
the journalled buffer that was never checkpointed.  The block is read back
from disk with its old contents.

Shown by a six-command reproducer (stale data 2/2 on the base kernel and on
v7.3, correct with the control that omits the truncate) and by a trace of a
real fsx failure with this sequence:

```
xfs_io -f -c "pwrite -q -S 0x11 0 6000" f ; sync
xfs_io -c "pwrite -q -S 0x22 4096 1904" f
xfs_io -f -c "pwrite -q 0 4096" -c fsync other
xfs_io -c "truncate 6000" f
xfs_io -c "fcollapse 0 4096" f
od -A n -t x1 -N 4 f          # must print 22222222; prints 11111111
```

**Fix.**  Record the transaction: one call to
`ext4_update_inode_fsync_trans()`.

<details>
<summary>Kernel patch: ext4_block_journalled_zero_range() (diff only, no commit message drafted) (<code>$E/dj127/fix.patch</code>)</summary>

````diff
diff --git a/fs/ext4/inode.c b/fs/ext4/inode.c
index 07a62d8569d3..4fe61e2ead39 100644
--- a/fs/ext4/inode.c
+++ b/fs/ext4/inode.c
@@ -4869,6 +4869,15 @@ static int ext4_block_journalled_zero_range(struct inode *inode, loff_t from,
 	err = ext4_dirty_journalled_data(handle, bh);
 	if (err)
 		goto out;
+	/*
+	 * The zeroed block is journalled data of the transaction this handle
+	 * belongs to.  Record it so that ext4_writepages() and fsync commit
+	 * that transaction: otherwise the block cannot be checkpointed and a
+	 * caller that drops the page cache after filemap_write_and_wait()
+	 * (e.g. collapse range or insert range) discards the journalled
+	 * buffer and exposes the stale on-disk block.
+	 */
+	ext4_update_inode_fsync_trans(handle, inode, 1);
 
 	if (did_zero)
 		*did_zero = true;
````

</details>

| generic/127, data_journal | base | v7.3 | base + fix |
|---|---|---|---|
| `--cache unsafe` (cheap flushes, like GCE) | 5/5 fail | 5/5 fail | 0/10 fail |
| default cache | 3/5 fail | not run | 0/5 fail |

Reproducers with the fix: 2/2 correct (4k and 1k blocks); stress variant 0
bad in 600 (base 1/600, v7.3 18/600).  A sanity set of 20 data_journal tests
on the fixed kernel: 15 pass, 5 not run, none failed.

**Mitigation.**  None recommended; the test is right and the bug loses data.

**Not established.**  That the GCE failures are this bug is inferred: all
seven failing fsx instances in the GCE logs show the pattern (unaligned
truncate down, then insert/collapse, then the former EOF block reads back
wrong), but the fixed kernel was not run there.  The claim that it dates
from v6.4 (`c000dfec7e88`) is from reading history; nothing older than v7.3
was built.  No full data_journal run with the fix.  Evidence: `$E/dj127/`.

---

## 2. generic/764 on adv: fast-commit replay fails, file system unmountable (kernel)

**Symptom.**  After the simulated power failure the mount fails with
"Structure needs cleaning"; the kernel log has `JBD2: journal recovery
failed`.

**Root cause.**  An fsync of an inode with no links left (unlinked while
open, or `O_TMPFILE`) after a full commit writes a fast commit containing an
inode tag with `i_links_count == 0`.  On replay `ext4_fc_replay_inode()`
rewrites the raw inode and marks it in use, then `ext4_iget()` rejects it
with `-ESTALE`, which becomes `-EFSCORRUPTED`.  The journal the kernel just
wrote cannot be replayed.  It needs only `fast_commit`; `inline_data` is
irrelevant.  Confirmed with ftrace of the replay and nine scenario variants,
all of which fail on the base kernel and on v7.3.

**Fix.**  In replay, skip inode tags with a zero link count; in create
replay, look the inode up before marking it used and skip on `-ESTALE`.

<details>
<summary>Kernel patch: ext4: fix fast commit replay of inodes with no links (<code>$E/fc/patches/kernel-0001-ext4-fix-fast-commit-replay-of-inodes-with-no-links.patch</code>)</summary>

````diff
Subject: [PATCH] ext4: fix fast commit replay of inodes with no links

If a file is fsynced after its last link has been removed, or if an
O_TMPFILE file is fsynced, and the fsync is done with a fast commit, the
fast commit contains an EXT4_FC_TAG_INODE whose on-disk inode has
i_links_count == 0.  The file system cannot be mounted after a crash:

  JBD2: journal recovery failed
  EXT4-fs (vdc): error loading journal
  mount: /mnt: fsconfig() failed: Structure needs cleaning.

ext4_fc_replay_inode() copies the logged inode into the inode table,
marks the inode as in use in the inode bitmap, and then calls ext4_iget()
on it, "which SHOULD succeed".  It does not, because __ext4_iget() returns
-ESTALE for an inode with no links unless orphan processing is running,
and the replay then fails with -EFSCORRUPTED.  This does not need an
fsync of the unlinked file itself; a fast commit triggered by an fsync of
any other file logs every inode that was modified in the transaction.

Such an inode was an orphan when the fast commit was written, and it must
not exist after the replay:

 - If its last link was removed in the transaction that the fast commit
   belongs to, the EXT4_FC_TAG_UNLINK which precedes the inode tag has
   already been replayed, and the final iput() in ext4_fc_replay_unlink()
   has deleted the inode.
 - If the link was removed in an earlier transaction, or if the inode was
   created by O_TMPFILE in an earlier transaction, the inode is on the
   orphan list in the journal, and ext4_orphan_cleanup() deletes it after
   the journal has been replayed.
 - If the inode was created in the same transaction, it has never been
   written to the inode table.

In all three cases there is nothing to replay, and replaying the tag
would at best resurrect a deleted inode with a zero link count in the
inode bitmap.  So skip inode tags with a zero link count.

In the third case, a file that is created and unlinked in the same
transaction while it is kept open, the fast commit also contains an
EXT4_FC_TAG_CREAT for the inode.  ext4_fc_replay_create() marks the inode
as in use and then fails with -EINVAL because ext4_iget() fails.  Look up
the inode first, and skip the tag if the inode has no links.

Reproducer (also xfstests generic/764 with -O fast_commit):

  mkfs.ext4 -O fast_commit /dev/vdc; mount /dev/vdc /mnt
  create and open /mnt/f; sync; unlink /mnt/f; fsync the open fd
  cut the power (e.g. dm-flakey drop_writes), mount again

Fixes: 8016e29f4362 ("ext4: fast commit recovery path")
Cc: stable@vger.kernel.org
---
 fs/ext4/fast_commit.c | 38 ++++++++++++++++++++++++++++++--------
 1 file changed, 30 insertions(+), 8 deletions(-)

diff --git a/fs/ext4/fast_commit.c b/fs/ext4/fast_commit.c
index 9beb423b208f..a5f9389bcb01 100644
--- a/fs/ext4/fast_commit.c
+++ b/fs/ext4/fast_commit.c
@@ -14,6 +14,7 @@
 
 #include <linux/lockdep.h>
 #include <linux/wait_bit.h>
+#include <linux/unaligned.h>
 #include <kunit/static_stub.h>
 /*
  * Ext4 Fast Commits
@@ -1958,6 +1959,24 @@ static int ext4_fc_replay_inode(struct super_block *sb,
 	ino = le32_to_cpu(fc_inode.fc_ino);
 	trace_ext4_fc_replay(sb, tag, ino, 0, 0);
 
+	raw_fc_inode = (struct ext4_inode *)
+		(val + offsetof(struct ext4_fc_inode, fc_raw_inode));
+
+	/*
+	 * An inode that was fsynced after its last link had been removed, or
+	 * an O_TMPFILE inode, is logged with a zero link count.  It was an
+	 * orphan when the fast commit was written, and it must not exist
+	 * after a crash.  If its last link was removed in this transaction,
+	 * the unlink tag has already been replayed, and that has deleted the
+	 * inode.  If it was removed in an earlier transaction, the inode is
+	 * on the orphan list and orphan cleanup will delete it.  And if the
+	 * inode was created in this transaction, it has never been written
+	 * to the inode table.  So there is nothing to replay; in particular
+	 * the inode must not be marked as in use again.
+	 */
+	if (!get_unaligned(&raw_fc_inode->i_links_count))
+		return 0;
+
 	inode = ext4_iget(sb, ino, EXT4_IGET_NORMAL);
 	if (!IS_ERR(inode)) {
 		ret = ext4_ext_clear_bb(inode);
@@ -1972,8 +1991,6 @@ static int ext4_fc_replay_inode(struct super_block *sb,
 	if (ret)
 		goto out;
 
-	raw_fc_inode = (struct ext4_inode *)
-		(val + offsetof(struct ext4_fc_inode, fc_raw_inode));
 	ret = ext4_get_fc_inode_loc(sb, ino, &iloc);
 	if (ret)
 		goto out;
@@ -2066,19 +2083,24 @@ static int ext4_fc_replay_create(struct super_block *sb,
 	trace_ext4_fc_replay(sb, EXT4_FC_TAG_CREAT, darg.ino,
 			darg.parent_ino, darg.dname_len);
 
-	/* This takes care of update group descriptor and other metadata */
-	ret = ext4_mark_inode_used(sb, darg.ino);
-	if (ret)
-		goto out;
-
 	inode = ext4_iget(sb, darg.ino, EXT4_IGET_NORMAL);
 	if (IS_ERR(inode)) {
 		ext4_debug("inode %d not found.", darg.ino);
+		/*
+		 * -ESTALE means that the inode had no links left when it was
+		 * logged, so ext4_fc_replay_inode() did not create it and
+		 * there is nothing to link.
+		 */
+		ret = PTR_ERR(inode) == -ESTALE ? 0 : -EINVAL;
 		inode = NULL;
-		ret = -EINVAL;
 		goto out;
 	}
 
+	/* This takes care of update group descriptor and other metadata */
+	ret = ext4_mark_inode_used(sb, darg.ino);
+	if (ret)
+		goto out;
+
 	if (S_ISDIR(inode->i_mode)) {
 		/*
 		 * If we are creating a directory, we need to make sure that the
````

</details>

| generic/764 | base | v7.3 | base + fix |
|---|---|---|---|
| adv | 3/3 fail | 2/2 fail | 5/5 pass |
| fast_commit | 2/2 fail | 2/2 fail | 5/5 pass |

With the fix all nine scenarios mount with the right contents and are clean
under `e2fsck -fn`; ext4 KUnit 562/562; `-g log` on adv and fast_commit
fails only generic/757 (section 3) and, on fast_commit, generic/455 (which
fails just as often without the fix, see section 11).

**Mitigation** if the fix is not taken (`adv.exclude`, `fast_commit.exclude`):

```
// An fsync of a file with no links left (unlinked while open, or
// O_TMPFILE) writes a fast commit which the kernel cannot replay
// (ext4_fc_replay_inode() fails with EFSCORRUPTED), so the file
// system cannot be mounted after the simulated power failure.
// Kernel bug; remove once the replay fix is merged.
generic/764	// EXPFAIL
```

**Not established.**  That kernels before v7.3 behave the same (code
reading; the path dates from `8016e29f4362`).  The patch fixes replay only;
it does not stop the commit side from logging such inodes.  Evidence:
`$E/fc/`.

---

## 3. generic/757 on adv: e2fsck's fast-commit replay (e2fsprogs, not kernel)

**Symptom.**  `e2fsck: Superblock checksum does not match superblock while
trying to re-open ...`.

**Root cause.**  The test never mounts the replayed images; its fsck step
runs `e2fsck -E journal_only -p`, i.e. userspace replay.  The kernel replays
the same crash image correctly and the result is fsck-clean.  e2fsck 1.47.2
(the appliance), 1.47.4 and `maint` HEAD all get it wrong, through three
separate bugs, each reproduced on its own:

1. Fast-commit replay calls `ext2fs_flush()` with the superblock it read
   before the regular journal replay rewrote block 0.
   `write_primary_superblock()` writes only the words that changed, so the
   stored checksum no longer matches.  Checked byte for byte.
2. `ext2fs_count_blocks()` counts a depth-1 extent tree as one block, giving
   a wrong `i_blocks`.
3. The fast-commit scan returns `-EINVAL` for a stale fast-commit area (head
   with an old tid) where the kernel stops quietly.  Stock e2fsck then
   prints "Invalid argument while recovering journal", exits 0 and discards
   the whole journal, losing fsynced files.  This is a data-loss bug in
   e2fsck in its own right.

**Fix.**  Three e2fsprogs patches against `maint` (`788af8d5`).

<details>
<summary>e2fsprogs patch 1/3: reread the superblock and group descriptors before fast commit replay (<code>$E/fc/patches/e2fsprogs-0001-e2fsck-reread-sb-and-gdt-before-fast-commit-replay.patch</code>)</summary>

````diff
Subject: [PATCH 1/3] e2fsck: reread the superblock and group descriptors before fast commit replay

The regular journal replay writes the journalled blocks straight to the
device.  If one of them is the superblock or a group descriptor block,
the copies which libext2fs read when the file system was opened are
stale by the time the fast commit replay starts.

The fast commit replay calls ext2fs_flush() when it starts and when it
finishes.  That writes the stale group descriptors back, and
write_primary_superblock() only writes the 16-bit words of the
superblock that differ from fs->orig_super.  The superblock on disk then
has the fields which the journal replay changed, the fields which e2fsck
changed, and a checksum that was calculated over the stale copy:

  /dev/vdc: recovering journal
  e2fsck: Superblock checksum does not match superblock while trying to
          re-open /dev/vdc

The kernel journals the superblock when it records s_last_mounted on the
first open for writing after a mount (ext4_sample_last_mounted()), so
this happens whenever a file system crashes with a fast commit to
replay and before that first transaction has been checkpointed.

Reproducer: mkfs.ext4 -O fast_commit, mount, create a file and write to
it, fsync() the root directory (full commit), write to the file again,
fsync() the file (fast commit), cut the power, e2fsck -E journal_only.
This is also what makes xfstests generic/757 fail on ext4 with
fast_commit.

Reread the primary superblock and the group descriptors before the fast
commit replay starts to use them.  A replayed resize, which changes the
geometry that the ext2_filsys was set up for, is not handled; it fails
the replay.
---
diff --git a/e2fsck/journal.c b/e2fsck/journal.c
index b906b201..87c35926 100644
--- a/e2fsck/journal.c
+++ b/e2fsck/journal.c
@@ -1097,6 +1109,104 @@ static int ext4_fc_handle_del_range(e2fsck_t ctx, struct ext4_fc_tl *tl,
 		&ctx->fc_replay_state.fc_extent_list, &extent);
 }
 
+/*
+ * The regular journal replay writes the journalled blocks straight to the
+ * device.  If one of them was the superblock or a group descriptor block
+ * (the kernel journals the superblock when it records s_last_mounted or
+ * updates the orphan list, for example), the copies which libext2fs read
+ * when the file system was opened are now stale.  Fast commit replay calls
+ * ext2fs_flush(), which would write the stale group descriptors back, and
+ * which only writes the superblock fields that differ from fs->orig_super;
+ * the result is a superblock that mixes the replayed fields with a checksum
+ * calculated over the stale copy.  So reread the primary superblock and the
+ * group descriptors before fast commit replay starts to use them.
+ */
+static errcode_t ext4_fc_reload_sb_and_gdt(ext2_filsys fs)
+{
+	struct ext2_super_block *sb;
+	blk64_t blk;
+	unsigned long i, first_meta_bg;
+	errcode_t retval;
+	char *buf, *dest;
+#ifdef WORDS_BIGENDIAN
+	dgrp_t group;
+#endif
+
+	/* Nothing to do if we are running off a backup superblock */
+	if (!fs->orig_super)
+		return 0;
+
+	retval = ext2fs_get_mem(fs->blocksize, &buf);
+	if (retval)
+		return retval;
+	retval = io_channel_read_blk64(fs->io, SUPERBLOCK_OFFSET / fs->blocksize,
+				       1, buf);
+	if (retval)
+		goto out;
+	sb = (struct ext2_super_block *)(buf +
+					 SUPERBLOCK_OFFSET % fs->blocksize);
+	if (!ext2fs_superblock_csum_verify(fs, sb)) {
+		retval = EXT2_ET_SB_CSUM_INVALID;
+		goto out;
+	}
+	memcpy(fs->orig_super, sb, SUPERBLOCK_SIZE);
+#ifdef WORDS_BIGENDIAN
+	ext2fs_swap_super(sb);
+#endif
+	/*
+	 * The in-memory layout of the ext2_filsys depends on the geometry of
+	 * the file system; we cannot cope with a replayed resize here.
+	 */
+	if (sb->s_magic != EXT2_SUPER_MAGIC ||
+	    ext2fs_blocks_count(sb) != ext2fs_blocks_count(fs->super) ||
+	    sb->s_inodes_count != fs->super->s_inodes_count ||
+	    sb->s_log_block_size != fs->super->s_log_block_size ||
+	    sb->s_blocks_per_group != fs->super->s_blocks_per_group ||
+	    sb->s_inodes_per_group != fs->super->s_inodes_per_group ||
+	    sb->s_first_meta_bg != fs->super->s_first_meta_bg ||
+	    EXT2_DESC_SIZE(sb) != EXT2_DESC_SIZE(fs->super) ||
+	    ext2fs_has_feature_meta_bg(sb) !=
+	    ext2fs_has_feature_meta_bg(fs->super)) {
+		retval = EXT2_ET_CORRUPT_SUPERBLOCK;
+		goto out;
+	}
+	memcpy(fs->super, sb, SUPERBLOCK_SIZE);
+
+	if (!fs->group_desc)
+		goto out;
+	dest = (char *) fs->group_desc;
+	if (ext2fs_has_feature_meta_bg(fs->super)) {
+		first_meta_bg = fs->super->s_first_meta_bg;
+		if (first_meta_bg > fs->desc_blocks)
+			first_meta_bg = fs->desc_blocks;
+	} else
+		first_meta_bg = fs->desc_blocks;
+	if (first_meta_bg) {
+		retval = io_channel_read_blk64(fs->io,
+				SUPERBLOCK_OFFSET / fs->blocksize + 1,
+				first_meta_bg, dest);
+		if (retval)
+			goto out;
+		dest += fs->blocksize * first_meta_bg;
+	}
+	for (i = first_meta_bg; i < fs->desc_blocks; i++) {
+		blk = ext2fs_descriptor_block_loc2(fs,
+				fs->super->s_first_data_block, i);
+		retval = io_channel_read_blk64(fs->io, blk, 1, dest);
+		if (retval)
+			goto out;
+		dest += fs->blocksize;
+	}
+#ifdef WORDS_BIGENDIAN
+	for (group = 0; group < fs->group_desc_count; group++)
+		ext2fs_swap_group_desc2(fs, ext2fs_group_desc(fs,
+						fs->group_desc, group));
+#endif
+out:
+	ext2fs_free_mem(&buf);
+	return retval;
+}
+
 /*
  * Main recovery path entry point. This function returns JBD2_FC_REPLAY_CONTINUE
  * to indicate that it is expecting more fast commit blocks. It returns
@@ -1127,6 +1237,12 @@ static int ext4_fc_replay(journal_t *journal, struct buffer_head *bh,
 	if (state->fc_current_pass != pass) {
 		/* Starting replay phase */
 		state->fc_current_pass = pass;
+		ret = errcode_to_errno(ext4_fc_reload_sb_and_gdt(ctx->fs));
+		if (ret) {
+			jbd_debug(1, "Error %d while rereading superblock\n",
+				  ret);
+			return ret;
+		}
 		/* We will reset checksums */
 		ctx->fs->flags |= EXT2_FLAG_IGNORE_CSUM_ERRORS;
 		ret = errcode_to_errno(ext2fs_read_bitmaps(ctx->fs));
````

</details>
<details>
<summary>e2fsprogs patch 2/3: count all the extent tree blocks in ext2fs_count_blocks() (<code>$E/fc/patches/e2fsprogs-0002-libext2fs-fix-ext2fs_count_blocks.patch</code>)</summary>

````diff
Subject: [PATCH 2/3] libext2fs: count all the extent tree blocks in ext2fs_count_blocks()

ext2fs_count_blocks() is used by the fast commit replay in e2fsck to set
i_blocks.  To count each extent tree block once, it remembers
path[i].end_blk for every level above the leaf and counts a block
whenever that value changes.  But path[0] is the root of the tree in the
inode, which is not a block and whose end_blk never changes, and the
node at the lowest level, path[handle->level], is never looked at.  So a
tree of depth 1 is always counted as one block, however many leaf blocks
it has, and the remembered values start out uninitialized.

After replaying a fast commit for a file with more than one leaf block,
e2fsck -fn reports:

  Inode 16385, i_blocks is 2097160, should be 2097168.  Fix? no

Use the block number of the node at each level below the root instead.
---
diff --git a/lib/ext2fs/extent.c b/lib/ext2fs/extent.c
index 3628326c..8235c6d6 100644
--- a/lib/ext2fs/extent.c
+++ b/lib/ext2fs/extent.c
@@ -1857,8 +1857,8 @@ errcode_t ext2fs_count_blocks(ext2_filsys fs, ext2_ino_t ino,
 	if (errcode)
 		goto out;
 
-	errcode = ext2fs_get_array(handle->max_depth, sizeof(blk64_t),
-				   &intermediate_nodes);
+	errcode = ext2fs_get_arrayzero(handle->max_depth, sizeof(blk64_t),
+				       &intermediate_nodes);
 	if (errcode)
 		goto out;
 
@@ -1866,12 +1866,18 @@ errcode_t ext2fs_count_blocks(ext2_filsys fs, ext2_ino_t ino,
 	while (!errcode) {
 		if (extent.e_flags & EXT2_EXTENT_FLAGS_LEAF) {
 			blkcount += extent.e_len;
+			/*
+			 * Count each tree block on the path to this leaf
+			 * once.  path[0] is the root in the inode, which is
+			 * not a block; the block of the node at level i + 1
+			 * is path[i + 1].blk.
+			 */
 			for (i = 0; i < handle->level; i++) {
 				if (intermediate_nodes[i] !=
-					handle->path[i].end_blk) {
+					handle->path[i + 1].blk) {
 					blkcount++;
 					intermediate_nodes[i] =
-						handle->path[i].end_blk;
+						handle->path[i + 1].blk;
 				}
 			}
 		}
````

</details>
<details>
<summary>e2fsprogs patch 3/3: don't fail journal recovery on a stale or incomplete fast commit (<code>$E/fc/patches/e2fsprogs-0003-e2fsck-stale-or-incomplete-fast-commit.patch</code>)</summary>

````diff
Subject: [PATCH 3/3] e2fsck: don't fail journal recovery on a stale or incomplete fast commit

The fast commit blocks are not erased when the transaction that they
belong to is committed to the regular journal.  If the file system
crashes before the next fast commit is written, the fast commit area
starts with a head tag that has the tid of the previous transaction.
The kernel has always ended the scan there (JBD2_FC_REPLAY_STOP), but
e2fsck returns -EINVAL, and the journal recovery fails:

  e2fsck: Invalid argument while recovering journal of /dev/vdc

e2fsck then resets the journal, so the transactions which were
committed to the regular journal are not replayed either.

Similarly, if the system crashes while the first fast commit after a
full commit is being written, the fast commit area can hold the head of
that fast commit followed by blocks which still hold zeroes or a fast
commit of an older transaction.  e2fsck treats the unknown tag or the
tail that does not match as an error as long as it has not seen a valid
tail.  The tail is written last and fsync() does not return before it
is on disk, so such a fast commit was never reported as durable.  The
kernel drops it since commit ff06f373c1d7 ("ext4: don't fail journal
recovery on an incomplete fast commit"); do the same.

Tags which fail validation before a valid tail has been seen are still
reported as a corrupted journal.
---
diff --git a/e2fsck/journal.c b/e2fsck/journal.c
index b906b201..87c35926 100644
--- a/e2fsck/journal.c
+++ b/e2fsck/journal.c
@@ -449,6 +449,20 @@ static void ext4_fc_replay_cleanup(e2fsck_t ctx)
 	memset(state, 0, sizeof(*state));
 }
 
+/*
+ * Scan the fast commit area, like ext4_fc_replay_scan() in the kernel.
+ *
+ * A head tag with an unexpected tid, an unknown tag, or a tail that does not
+ * match ends the scan without an error.  The first is what the fast commit
+ * area looks like after the transaction which the fast commits belonged to
+ * has been committed to the regular journal: the fast commit blocks are not
+ * erased.  The others are what a fast commit that was only partially written
+ * before a crash looks like: its last blocks still hold zeroes, or a fast
+ * commit of an older transaction.  The tail is written last and fsync() does
+ * not return before the tail is on disk, so such a fast commit was never
+ * reported as durable and is simply dropped, like a transaction without a
+ * commit block.
+ */
 static int ext4_fc_replay_scan(journal_t *j, struct buffer_head *bh,
 				int off, tid_t expected_tid)
 {
@@ -597,8 +611,7 @@ chksum_tag:
 			    le32_to_cpu(tail.fc_crc) == state->fc_crc) {
 				state->fc_replay_num_tags = state->fc_cur_tag;
 			} else {
-				ret = state->fc_replay_num_tags ?
-					JBD2_FC_REPLAY_STOP : -EFSBADCRC;
+				ret = JBD2_FC_REPLAY_STOP;
 			}
 			state->fc_crc = 0;
 			break;
@@ -615,7 +628,7 @@ chksum_tag:
 				break;
 			}
 			if (le32_to_cpu(head.fc_tid) != expected_tid) {
-				ret = -EINVAL;
+				ret = JBD2_FC_REPLAY_STOP;
 				break;
 			}
 			state->fc_cur_tag++;
@@ -623,8 +636,7 @@ chksum_tag:
 					sizeof(tl) + tag_len);
 			break;
 		default:
-			ret = state->fc_replay_num_tags ?
-				JBD2_FC_REPLAY_STOP : -ECANCELED;
+			ret = JBD2_FC_REPLAY_STOP;
 		}
 		if (ret < 0 || ret == JBD2_FC_REPLAY_STOP)
 			break;
````

</details>

| generic/757, base kernel | adv | fast_commit |
|---|---|---|
| stock e2fsck 1.47.2 | 3/3 fail | 2/2 fail |
| e2fsck with patches 1 and 2 only | 10 runs across both configs, all fail (now on bug 3) | |
| e2fsck with all three | 3/3 pass | 3/3 pass |

The e2fsprogs test suite passes with the patches except `d_rdump_safe`,
which fails in the sandbox for an unrelated reason.

**Mitigation** until the appliance ships a fixed e2fsprogs (`adv.exclude`,
`fast_commit.exclude`):

```
// This test lets e2fsck replay the journal ("e2fsck -E journal_only",
// run by _check_scratch_fs) instead of the kernel.  e2fsck's fast
// commit replay (e2fsprogs up to at least 1.47.4) writes a superblock
// with a bad checksum when the journal also holds a newer copy of the
// superblock, miscounts i_blocks, and fails on a stale fast commit
// area.  The kernel replays the same images correctly.  Remove once
// the appliance has an e2fsprogs with the fast commit replay fixes.
generic/757	// EXPFAIL
```

**Not established.**  The patched e2fsck was built from `maint` (1.47.4
based), not from the appliance's 1.47.2.  Patch 1 returns an error rather
than coping if the regular journal replayed a resize.  No regression test
was added to e2fsprogs.  e2fsprogs `master` was not built.  Evidence:
`$E/fc/`.

---

## 4. generic/251 on 64k: read() returns ENOMEM, and an ext4 allocator error (kernel, two problems)

**Symptom.**  `md5sum: ...: Cannot allocate memory`, then the test's checksum
comparison fails because those lines are missing.  Kernel log: `md5sum: page
allocation failure: order:4, mode:0x140cca(GFP_HIGHUSER_MOVABLE|__GFP_COMP)`
from `filemap_read`.  Every file md5sum could read had the right checksum.

In the fourth GCE run the kernel also logged, at unmount of the scratch
device:

```
EXT4-fs error (device dm-1): ext4_mb_release_inode_pa:5464: group 1, free 29, pa_free 27
```

### 4a. Order-4 page cache allocations are allowed to fail (mm)

**Root cause.**  With a 64k block size on 4k pages every page cache folio is
at least order 4, which is above `PAGE_ALLOC_COSTLY_ORDER`.  Without
`__GFP_RETRY_MAYFAIL` or `__GFP_NOFAIL` the page allocator makes one
compaction attempt, one small direct-reclaim pass and one more compaction
attempt, then returns NULL; `filemap_create_folio()` and
`__filemap_get_folio_mpol()` pass that to user space as `-ENOMEM`, with
gigabytes of clean page cache available.  It is not specific to ext4 (XFS
and block-device mappings with large blocks take the same path) and not new:
the code is from the introduction of minimum folio orders.

**Reproduction.**  It needs the state the GCE VM was in.  The GCE kernel saw
6.58 GB of RAM (not 7680 MB) with a particular zone split.  With the VM
sized to match, the Normal zone watermarks matched, and the 212 tests that
preceded generic/251 in the GCE run executed first, the base kernel fails
25 of 26 runs with the same signature and the same free-list picture as GCE
(free memory above the high watermark, no free block of 64k or larger).
With any one ingredient missing it does not fail (0 of 49).

**Fix (partial).**  Ask the allocator to retry for minimum-order
allocations above the costly order.

<details>
<summary>Draft commit message for the mm/filemap.c patch (<code>$E/mm251/fix-commit-message.txt</code>)</summary>

````text
mm/filemap: retry minimum-order folio allocations above the costly order

When a mapping has a minimum folio order (block size > page size, e.g. a
64k block ext4 or XFS file system on a 4k page machine), the page cache
cannot use anything smaller than a folio of that order.
filemap_create_folio(), __filemap_get_folio_mpol() and
do_read_cache_folio() allocate such a folio with the caller's gfp mask
and return -ENOMEM if that fails, which read(2), write(2) and
sb_getblk_gfp() callers then see.

The page allocator treats orders above PAGE_ALLOC_COSTLY_ORDER as
optional: without __GFP_RETRY_MAYFAIL or __GFP_NOFAIL,
__alloc_pages_slowpath() does a single round of direct reclaim and
compaction and gives up, without invoking the OOM killer.  For a mapping
with a minimum order of 4 that means every page cache allocation can fail
on a machine that has gigabytes of clean, reclaimable page cache:

  md5sum: page allocation failure: order:4, mode:0x140cca(GFP_HIGHUSER_MOVABLE|__GFP_COMP)
   __alloc_pages_slowpath
   __alloc_frozen_pages_noprof
   alloc_pages_mpol
   folio_alloc_noprof
   filemap_get_pages
   filemap_read
   vfs_read
  Node 0 Normal free:126112kB min:36580kB low:45724kB high:54868kB ...
  Node 0 Normal: 5051*4kB 3711*8kB 1769*16kB 1452*32kB 0*64kB 0*128kB ...
  1511295 total pagecache pages

This makes xfstests generic/251 fail intermittently on ext4 with a 64k
block size ("md5sum: ...: Cannot allocate memory"), and a simple stress
test (three readers of sparse files, two buffered writers, 7.5G of RAM)
gets 77 to 172 ENOMEM errors from read() and write() in two minutes.

A folio of the minimum order is the smallest unit the page cache can use
for the mapping, so there is nothing to fall back to.  Ask the page
allocator to retry reclaim and compaction for these allocations by adding
__GFP_RETRY_MAYFAIL when the minimum order is above
PAGE_ALLOC_COSTLY_ORDER.  Allocations of larger than minimum order keep
__GFP_NORETRY, readahead keeps failing fast (it falls back to
filemap_create_folio()), and __GFP_NORETRY callers are left alone.

With this change the stress test no longer sees any ENOMEM with the
default watermarks, and generic/251 on an aged 6.5G VM fails 1 of 23
runs instead of 25 of 26.  This is not a complete fix: the allocation
can still fail when all 16 reclaim retries find nothing reclaimable
(dirty folios at the tail of the inactive list, compaction deferred);
making minimum-order allocations as reliable as order-0 ones needs
further work in the allocator and reclaim.

Fixes: ab95d23bab22 ("filemap: allocate mapping_min_order folios in the page cache")
````

</details>
<details>
<summary>Kernel patch: mm/filemap.c, retry minimum-order page cache allocations (<code>$E/mm251/fix.patch</code>)</summary>

````diff
diff --git a/mm/filemap.c b/mm/filemap.c
index a1b2ca5b933c..053aa6a5e580 100644
--- a/mm/filemap.c
+++ b/mm/filemap.c
@@ -1956,6 +1956,21 @@ void *filemap_get_entry(struct address_space *mapping, pgoff_t index)
 	return folio;
 }
 
+/*
+ * A folio of the mapping's minimum order is the smallest unit the page cache
+ * can use for this mapping, so there is no smaller order to fall back to and
+ * a failed allocation is reported to userspace as -ENOMEM.  The page allocator
+ * gives up on orders above PAGE_ALLOC_COSTLY_ORDER after a single round of
+ * reclaim and compaction, which happens easily on a fragmented system that
+ * has plenty of reclaimable memory.  Ask it to try harder in that case.
+ */
+static gfp_t filemap_min_order_gfp(gfp_t gfp, unsigned int min_order)
+{
+	if (min_order > PAGE_ALLOC_COSTLY_ORDER && !(gfp & __GFP_NORETRY))
+		gfp |= __GFP_RETRY_MAYFAIL;
+	return gfp;
+}
+
 /**
  * __filemap_get_folio_mpol - Find and get a reference to a folio.
  * @mapping: The address_space to search.
@@ -2044,6 +2059,9 @@ struct folio *__filemap_get_folio_mpol(struct address_space *mapping,
 			err = -ENOMEM;
 			if (order > min_order)
 				alloc_gfp |= __GFP_NORETRY | __GFP_NOWARN;
+			else
+				alloc_gfp = filemap_min_order_gfp(alloc_gfp,
+								  min_order);
 			folio = filemap_alloc_folio(alloc_gfp, order, policy);
 			if (!folio)
 				continue;
@@ -2652,11 +2670,13 @@ static int filemap_create_folio(struct kiocb *iocb, struct folio_batch *fbatch)
 	int error;
 	unsigned int min_order = mapping_min_folio_order(mapping);
 	pgoff_t index;
+	gfp_t gfp;
 
 	if (iocb->ki_flags & (IOCB_NOWAIT | IOCB_WAITQ))
 		return -EAGAIN;
 
-	folio = filemap_alloc_folio(mapping_gfp_mask(mapping), min_order, NULL);
+	gfp = filemap_min_order_gfp(mapping_gfp_mask(mapping), min_order);
+	folio = filemap_alloc_folio(gfp, min_order, NULL);
 	if (!folio)
 		return -ENOMEM;
 	if (iocb->ki_flags & IOCB_DONTCACHE)
@@ -4149,7 +4169,10 @@ static struct folio *do_read_cache_folio(struct address_space *mapping,
 repeat:
 	folio = filemap_get_folio(mapping, index);
 	if (IS_ERR(folio)) {
-		folio = filemap_alloc_folio(gfp, mapping_min_folio_order(mapping), NULL);
+		unsigned int min_order = mapping_min_folio_order(mapping);
+
+		folio = filemap_alloc_folio(filemap_min_order_gfp(gfp, min_order),
+					    min_order, NULL);
 		if (!folio)
 			return ERR_PTR(-ENOMEM);
 		index = mapping_align_index(mapping, index);
````

</details>

| generic/251, GCE-like setup | failed / runs |
|---|---|
| base | 25 / 26 |
| with the patch | 1 / 23 |
| experiment: `__GFP_NOFAIL` instead | 0 / 22 |
| experiment: patch + a direct-reclaim change | 0 / 22 |

The patch is not a complete cure: in the remaining failure all retries
finished within a millisecond, found only dirty folios, and compaction was
deferred.  The two experiments are not distinguishable from 1/23 on these
numbers, and each has a cost (`__GFP_NOFAIL` turns real memory exhaustion
into an unkillable loop; the reclaim change affects every
`__GFP_RETRY_MAYFAIL` user).  What the page cache should do here is a
question for the mm list.

### 4b. `ext4_mb_release_inode_pa: free N, pa_free M` (ext4)

Reproduced locally 4 times in the 26 base runs above, only in runs that had
allocation failures, never with the mm patch.

**Probable cause (code reading and timing; not proven).**  Writeback gets
`-ENOMEM` from `ext4_ext_grow_indepth()` (an order-4 `sb_getblk_gfp()`)
after the data blocks were taken from the inode preallocation.  Since
`5422fe71d26d`, `ext4_ext_map_blocks()` frees the just-allocated blocks only
for `-ENOSPC`/`-EDQUOT`.  The writeback retry then gets the same blocks from
the same preallocation and `pa_free` is decremented twice.  If that is
right, nothing on disk is damaged, but the file system's error flag is set,
and `errors=remount-ro` or `errors=panic` would fire on a transient
allocation failure.

<details>
<summary>Candidate (not a reviewed proposal): treat -ENOMEM like -ENOSPC when undoing the allocation (<code>$E/mm251/v4-experiment-ext4-enomem-free-blocks.patch</code>)</summary>

````diff
diff --git a/fs/ext4/extents.c b/fs/ext4/extents.c
index b65b0261ee5c..24535b308e1b 100644
--- a/fs/ext4/extents.c
+++ b/fs/ext4/extents.c
@@ -4527,7 +4527,8 @@ int ext4_ext_map_blocks(handle_t *handle, struct inode *inode,
 		 * is inconsistent, we'll just leak allocated blocks to avoid
 		 * causing even more damage.
 		 */
-		if (allocated_clusters && (err == -EDQUOT || err == -ENOSPC)) {
+		if (allocated_clusters && (err == -EDQUOT || err == -ENOSPC ||
+					   err == -ENOMEM)) {
 			int fb_flags = 0;
 			/*
 			 * free data blocks we just allocated.
````

</details>

With the candidate: 0 such errors in 26 runs (base: 4 in 26).  That is
consistent with the explanation but does not prove it, and the change needs
review against the case `5422fe71d26d` was written for.

**Mitigation** (`64k.exclude`):

```
// generic/251 fails intermittently on a 4k page size kernel: md5sum's
// read() returns ENOMEM ("md5sum: page allocation failure: order:4" in
// the kernel log) and the test then reports "Checksums has changed"
// because of the missing md5sum lines.  With a 64k block size every
// page cache folio is at least order 4, and the page allocator gives up
// on an order > 3 allocation after a single reclaim pass even though
// almost all memory is reclaimable page cache.  The allocation failures
// can also trigger an ext4_mb_release_inode_pa "free N, pa_free M"
// error.  Remove this once the page cache retries minimum-order folio
// allocations (mm/filemap.c).
generic/251
```

Excluding the test hides only this test: any 64k test that fills the page
cache can get a spurious ENOMEM, and generic/251 on 64k is the only known
reproducer of 4b.  Raising `vm.min_free_kbytes` in the VM reduced errors in
a stress script but was not tried against the real failure.

**Not established.**  That GCE failed by exactly the traced sequence (the
memory picture is identical; the trace is from the local reproduction).  The
mechanism of 4b.  No performance measurement and no broad test run with the
mm patch.  Evidence: `$E/mm251/`.

---

## 5. generic/363 on 1k and bigalloc_1k: stale data exposed past the old EOF (kernel, mm)

**Symptom.**  fsx (`-e 1`, EOF pollution) reports `READ BAD DATA`: expected
zeroes, got the bytes it had stored through mmap beyond EOF, starting at the
first 1k block boundary after the old EOF and running to the end of that 4k
page.

**Root cause.**  ext4 extends a file in three steps: `ext4_block_zero_eof()`
zeroes to the end of the EOF block, `i_size` is raised, and
`pagecache_isize_extended()` zeroes the rest of the EOF folio, but only `if
(folio_test_dirty(folio))`.  If writeback of that folio runs between the
second and third step it samples the new `i_size`, zeroes nothing, and
leaves the folio clean; the third step then skips the zeroing.  The
concurrent writeback is the flusher that fsx's `RWF_DONTCACHE` writes kick
(`e1bf79628453`, v7.2-rc1).  Captured in traces, both in a reduced
reproducer and inside the real fsx run.  With 4k blocks there is no window
of this kind, because the only pollutable page is the EOF block, which the
first step zeroes completely.

**Fix.**  Zero the range regardless of the dirty flag, and mark the folio
dirty if it was clean and the range was not already zero (so that on ext4's
iomap buffered path, where the racing writeback can have written the stale
bytes to preallocated blocks, the zeroes reach the disk too).

<details>
<summary>Draft commit message for the mm/truncate.c patch (<code>$E/eof1k/fix-commit-message.txt</code>)</summary>

````text
mm/truncate: zero the exposed range of a clean folio in pagecache_isize_extended()

pagecache_isize_extended() zeroes the part of the folio straddling the
old i_size that a size extension exposes, but only if the folio is
dirty.  Commit 52aecaee1c26 ("mm: zero range of eof folio exposed by
inode size extension") reasoned that a clean folio "has either not been
written or the post-eof portion was zeroed by writeback".

Writeback only zeroes the part of the folio beyond the i_size it
samples, and the callers increase i_size before they call
pagecache_isize_extended().  Writeback of the folio that runs in
between samples the new i_size, zeroes nothing, and still clears the
dirty flag.  pagecache_isize_extended() then skips the zeroing, and
data that was stored through a shared mapping beyond the old i_size is
exposed as file data.  The window is wide for ext4 with delayed
allocation, because the flusher locks the folio, allocates blocks, and
samples i_size only when it submits the folio:

  extending task                        flusher
  --------------                        -------
  ext4_truncate_up()
    ext4_block_zero_eof()
      zeroes up to the end of the
      EOF block, unlocks the folio
                                        mpage_prepare_extent_to_map()
                                          folio_lock()
                                        mpage_map_and_submit_extent()
                                          allocates blocks
    ext4_set_inode_size()
    pagecache_isize_extended()
      filemap_lock_folio() blocks
                                        mpage_submit_folio()
                                          folio_clear_dirty_for_io()
                                          i_size_read()  /* new size */
                                          no tail zeroing
                                          folio_unlock()
      folio is clean, nothing zeroed

With the buffer_head based ext4 paths the stale bytes are only in the
page cache, as the buffers behind them are not mapped.  They are read
back until the folio is dropped, and a later write into one of those
blocks writes them to disk.  With ext4's iomap buffered I/O path
(buffered_iomap) blocks preallocated beyond the old i_size are written
under the new i_size with the stale bytes in them.

It takes no second thread to hit this: a write with RWF_DONTCACHE kicks
the flusher since commit e1bf79628453 ("mm: kick writeback flusher for
IOCB_DONTCACHE with targeted dirty tracking"), which then runs while
the task goes on to extend the file.  On ext4 with a 1k block size:

  pwritev2(fd, 8k ending at EOF, RWF_DONTCACHE)
  mmap() the EOF page, fill [EOF, end of page) with 0x5a, munmap()
  ftruncate(fd, EOF + 10k)
  pread() of [EOF, end of page)

returns 0x5a from the first block boundary after the old EOF to the end
of the page, typically within a few thousand iterations of this loop,
and also when the file is extended by a write, fallocate() or
FALLOC_FL_ZERO_RANGE instead of ftruncate().  This is what makes fstests
generic/363 (fsx -e 1) fail on ext4 with 1k blocks, with or without
bigalloc.

Zero the range whether or not the folio is dirty.  The range is beyond
the old i_size, so it must read back as zeroes in any case, and the
folio is locked and its mappings were write-protected just above.  If
the folio was clean and the range was not zero, writeback has run under
the new i_size and may have written part of the range, so mark the
folio dirty to have the zeroes written as well.

Fixes: 52aecaee1c26 ("mm: zero range of eof folio exposed by inode size extension")
Cc: stable@vger.kernel.org
````

</details>
<details>
<summary>Kernel patch: mm/truncate.c, pagecache_isize_extended() (<code>$E/eof1k/fix.patch</code>)</summary>

````diff
diff --git a/mm/truncate.c b/mm/truncate.c
index 9e9bf029635c..f34f0199b67e 100644
--- a/mm/truncate.c
+++ b/mm/truncate.c
@@ -874,6 +874,22 @@ void truncate_setsize(struct inode *inode, loff_t newsize)
 }
 EXPORT_SYMBOL(truncate_setsize);
 
+/* Return true if the bytes [@start, @end) of @folio are all zero. */
+static bool folio_range_is_zero(struct folio *folio, size_t start, size_t end)
+{
+	while (start < end) {
+		size_t len = min(end - start, PAGE_SIZE - offset_in_page(start));
+		char *kaddr = kmap_local_folio(folio, start);
+		bool zero = mem_is_zero(kaddr, len);
+
+		kunmap_local(kaddr);
+		if (!zero)
+			return false;
+		start += len;
+	}
+	return true;
+}
+
 /**
  * pagecache_isize_extended - update pagecache after extension of i_size
  * @inode:	inode for which i_size was extended
@@ -896,6 +912,7 @@ EXPORT_SYMBOL(truncate_setsize);
 void pagecache_isize_extended(struct inode *inode, loff_t from, loff_t to)
 {
 	int bsize = i_blocksize(inode);
+	unsigned int offset, end;
 	loff_t rounded_from;
 	struct folio *folio;
 
@@ -923,14 +940,20 @@ void pagecache_isize_extended(struct inode *inode, loff_t from, loff_t to)
 	 * The post-eof range of the folio must be zeroed before it is exposed
 	 * to the file. Writeback normally does this, but since i_size has been
 	 * increased we handle it here.
+	 *
+	 * This must not depend on the folio being dirty. The caller has
+	 * already increased i_size, so writeback of this folio that ran since
+	 * then sampled the new i_size: it did not zero the range, it left the
+	 * folio clean, and it wrote out whatever part of the range is mapped.
+	 * Redirty the folio in that case so that the zeroes reach the disk
+	 * as well.
 	 */
-	if (folio_test_dirty(folio)) {
-		unsigned int offset, end;
-
-		offset = from - folio_pos(folio);
-		end = min_t(loff_t, to - folio_pos(folio), folio_size(folio));
-		folio_zero_segment(folio, offset, end);
-	}
+	offset = from - folio_pos(folio);
+	end = min_t(loff_t, to - folio_pos(folio), folio_size(folio));
+	if (!folio_test_dirty(folio) && folio_test_uptodate(folio) &&
+	    !folio_range_is_zero(folio, offset, end))
+		folio_mark_dirty(folio);
+	folio_zero_segment(folio, offset, end);
 
 	folio_unlock(folio);
 	folio_put(folio);
````

</details>

| generic/363 `READ BAD DATA` | base | v7.3 | zero-only variant | final patch |
|---|---|---|---|---|
| 1k | 10/18 runs | 5/10 | 0/20 | 0/10 |
| bigalloc_1k | 0/10 | not run | 0/10 | 0/10 |

Reduced reproducer: hits in every extension mode on the base kernel, none
in 40000 iterations per mode with either variant.  `-g quick` on 1k passes
all 498 tests with either variant.

**The test is not yet clean on 1k with this fix.**  3 of the 30 patched runs
on 1k failed with a different signature, described in section 11a; it is a
separate problem that this branch reports to user space and v7.3 does not.

**Mitigation.**  None recommended (the failure is a real stale-data
exposure, if a narrow one).  If the noise has to go before the fix lands,
exclude generic/363 on `1k` and `bigalloc_1k` with a comment pointing at
`pagecache_isize_extended()`.

**Not established.**  bigalloc_1k never failed locally with the test itself,
only with the reproducer, so "fixed on bigalloc_1k" rests on the reproducer.
That the GCE failures are this race is inferred from the identical
signature and operation pattern.  A second thread with a live writable
mapping storing between the first two steps is a remaining window at any
block size (reasoned, not produced).  Evidence: `$E/eof1k/`.

---

## 6. generic/363 on dax: collapse and insert range leave data past EOF (kernel)

**Symptom.**  `Mapped Read: non-zero data past EOF`, within the first few
hundred operations of every run.

**Root cause.**  `ext4_collapse_range()` and `ext4_insert_range()` never
zero the part of the EOF block beyond `i_size`; they flush and drop the page
cache and rely on writeback having zeroed the folio tail.  A DAX inode has
no writeback, so what was stored beyond EOF through a mapping survives.
Every other size-changing path calls `ext4_block_zero_eof()`.  A
per-operation reproducer (11 operations on 5 setups) fails only for collapse
and insert range and only on ext4 with `-o dax`; XFS with DAX passes.

**Fix.**  For DAX inodes, zero the EOF block tail in both functions after
`truncate_pagecache()`.

<details>
<summary>Draft commit message for the DAX patch (<code>$E/dax363/fix-commit-msg.txt</code>)</summary>

````text
ext4: zero the EOF block beyond i_size in collapse/insert range on DAX

Collapse range and insert range do not free the block that contains EOF,
they only move it to another logical block.  The part of that block
beyond i_size may contain data that was stored through a shared mapping,
and like every other operation that changes i_size they have to leave it
zeroed.

For inodes using the page cache this happens as a side effect: both
operations write back the EOF folio before dropping the page cache, and
writeback zeroes the part of the folio beyond i_size.  A DAX inode has no
page cache and no writeback, the store went straight to the media, and
neither operation zeroes it, so the data remains visible beyond EOF
through a mapping of the EOF block after the operation:

  xfs_io -f -c "pwrite -q -S 0x41 0 0x8100" -c fsync \
	 -c "mmap -rw 0x8000 0x1000" -c "mwrite -S 0x58 0x8100 0xf00" \
	 -c munmap -c "fcollapse 0x2000 0x1000" \
	 -c "mmap -r 0x7000 0x1000" -c "mread -v 0x70f8 0x10" /mnt/dax/f
  000000f8:  41 41 41 41 41 41 41 41 58 58 58 58 58 58 58 58

This makes generic/363 (fsx with EOF pollution) fail on ext4 with -o dax
within the first few hundred operations:

  Mapped Read: non-zero data past EOF (0x30ee7) page offset 0xee8 is 0x726a

Truncate, extending writes and extending fallocate already zero the EOF
block explicitly with ext4_block_zero_eof(), which uses dax_zero_range()
for DAX inodes.  Do the same in collapse range and insert range for DAX
inodes, after the mappings have been torn down so that the block cannot
be dirtied again before the extents are shifted.
````

</details>
<details>
<summary>Kernel patch: ext4_collapse_range()/ext4_insert_range() on DAX (<code>$E/dax363/fix.patch</code>)</summary>

````diff
diff --git a/fs/ext4/extents.c b/fs/ext4/extents.c
index b65b0261ee5c..6fa892c1d5aa 100644
--- a/fs/ext4/extents.c
+++ b/fs/ext4/extents.c
@@ -5733,6 +5733,25 @@ ext4_ext_shift_extents(struct inode *inode, handle_t *handle,
 	return ret;
 }
 
+/*
+ * Collapse range and insert range do not free the block containing EOF, they
+ * only move it, so the part of that block beyond i_size must end up zeroed as
+ * after any other operation that changes i_size.  With the page cache this is
+ * a side effect of writing back the EOF folio, which both operations do before
+ * they drop the page cache.  A DAX inode has no page cache and no writeback,
+ * so whatever was stored beyond EOF through a shared mapping would stay on the
+ * media and remain visible through a mapping of the new EOF block.  Zero it
+ * explicitly.  The caller must have unmapped the EOF block already (and must
+ * hold the invalidate lock) so that it cannot be dirtied again.
+ */
+static int ext4_dax_zero_eof_before_shift(struct inode *inode)
+{
+	if (!IS_DAX(inode))
+		return 0;
+
+	return ext4_block_zero_eof(inode, inode->i_size, LLONG_MAX);
+}
+
 /*
  * ext4_collapse_range:
  * This implements the fallocate's collapse range functionality for ext4
@@ -5791,6 +5810,10 @@ static int ext4_collapse_range(struct file *file, loff_t offset, loff_t len)
 
 	truncate_pagecache(inode, start);
 
+	ret = ext4_dax_zero_eof_before_shift(inode);
+	if (ret)
+		return ret;
+
 	credits = ext4_chunk_trans_extent(inode, 0);
 	handle = ext4_journal_start(inode, EXT4_HT_TRUNCATE, credits);
 	if (IS_ERR(handle))
@@ -5895,6 +5918,10 @@ static int ext4_insert_range(struct file *file, loff_t offset, loff_t len)
 
 	truncate_pagecache(inode, start);
 
+	ret = ext4_dax_zero_eof_before_shift(inode);
+	if (ret)
+		return ret;
+
 	credits = ext4_chunk_trans_extent(inode, 0);
 	handle = ext4_journal_start(inode, EXT4_HT_TRUNCATE, credits);
 	if (IS_ERR(handle))
````

</details>

| ext4/dax | base | v7.3 | base + fix |
|---|---|---|---|
| generic/363 | 5/5 fail | 5/5 fail | 5/5 and 20/20 pass |
| full `-g auto` | GCE: 613 tests, 1 failure | | 614 tests, 0 failures, nothing in the console log |

**Mitigation** if the fix is not taken (`dax.exclude`):

```
// generic/363 runs fsx with EOF pollution (-e 1): before an operation
// that changes the file size it stores garbage beyond EOF in the EOF
// page through a shared mapping, and it expects the bytes beyond the
// new EOF to read back as zeros afterwards.  ext4's collapse range and
// insert range rely on writeback of the EOF page to zero them, and with
// DAX there is no page cache and no writeback, so the test fails within
// the first few hundred operations with "Mapped Read: non-zero data
// past EOF".  Drop this entry once ext4_collapse_range() and
// ext4_insert_range() zero the tail of the EOF block for DAX inodes.
generic/363
```

**Not established.**  Severity looks low (the bytes are the application's
own, and no way was found to make them file contents), but that is an
absence of a counter-example.  Crash consistency of the patch and bigalloc
with DAX were not checked.  The local base-kernel full run was cancelled, so
the "before" column for `-g auto` is the GCE result.  Evidence:
`$E/dax363/`.

---

## 7. generic/777 on adv: file handles under inline directories (kernel)

**Symptom.**  After a mount cycle every `open_by_handle_at()` of a
connectable handle returns ESTALE.

**Root cause.**  This is the bug `adv.exclude` already lists generic/477 for
("file handles for inline directories doesn't work").  Reconnecting a dentry
calls `ext4_get_parent()`, which looks up ".." with `ext4_find_entry()`.  An
inline directory has no ".." entry (the parent inode number is in a 4-byte
header), so the lookup returns nothing and the decode fails.  In the test
the inline directory is `$TEST_DIR/777-dir`.  Shown with trace output and a
control (small inline grandparent fails; the same directory padded to a
block passes).  `fast_commit` is not involved.

**Fix.**  Read the parent inode number from the inline header.

<details>
<summary>Kernel patch: ext4: make ext4_get_parent() work for inline directories (<code>$E/fh777/0001-ext4-make-ext4_get_parent-work-for-inline-dirs.patch</code>)</summary>

````diff
ext4: make ext4_get_parent() work for directories with inline data

ext4_get_parent() finds the parent of a directory by looking up ".."
with ext4_find_entry().  A directory with inline data has no "." and
".." entries: the inode number of the parent is stored in the first
four bytes of i_block, and ext4_find_inline_entry() only searches the
real entries behind it.  So for an inline directory the lookup never
finds anything and ext4_get_parent() returns -ENOENT.

exportfs uses ->get_parent() to connect a disconnected directory dentry
to the root of the file system (reconnect_path()).  Decoding a file
handle therefore fails with ESTALE if the directory which has to be
reconnected, or one of its ancestors which is not in the dcache, is an
inline directory.  This is easy to hit after a mount cycle:

  # mkfs.ext4 -O inline_data /dev/vdc
  # mount /dev/vdc /mnt
  # mkdir -p /mnt/A/testdir
  # open_by_handle -cwp -o /tmp/handles /mnt/A/testdir 10
  # umount /mnt; mount /dev/vdc /mnt
  # open_by_handle -rp -i /tmp/handles /mnt 10
  open_by_handle(/mnt) returned 116 incorrectly on a linked dir!

(open_by_handle is from xfstests; A is the inline directory here.)  With
connectable file handles (AT_HANDLE_CONNECTABLE) the handles of the
regular files fail in the same way, because their parent directory has
to be reconnected as well.

Fix this by reading the inode number of the parent from the inode if
the directory has inline data.  This is done under xattr_sem, like the
other inline directory operations, so that it can not race with the
conversion to a block based directory; if the directory has been
converted, fall back to looking up "..".

This makes xfstests generic/477 and generic/777 pass on file systems
with the inline_data feature.

Fixes: e8e948e7802a ("ext4: let ext4_find_entry handle inline data")
---
diff --git a/fs/ext4/ext4.h b/fs/ext4/ext4.h
index dc2c181337a1..f91dd2079425 100644
--- a/fs/ext4/ext4.h
+++ b/fs/ext4/ext4.h
@@ -4091,6 +4091,8 @@ extern bool empty_inline_dir(struct inode *dir, int *has_inline_data);
 extern struct buffer_head *ext4_get_first_inline_block(struct inode *inode,
 					struct ext4_dir_entry_2 **parent_de,
 					int *retval);
+extern int ext4_get_inline_dir_parent(struct inode *dir, __u32 *parent_ino,
+				      int *has_inline_data);
 extern void *ext4_read_inline_link(struct inode *inode);
 
 struct iomap;
diff --git a/fs/ext4/inline.c b/fs/ext4/inline.c
index acdc65ce4796..e7763dd86e83 100644
--- a/fs/ext4/inline.c
+++ b/fs/ext4/inline.c
@@ -1593,6 +1593,43 @@ struct buffer_head *ext4_get_first_inline_block(struct inode *inode,
 	return iloc.bh;
 }
 
+/*
+ * Get the inode number of the parent of an inline directory.
+ *
+ * An inline directory has no "." and ".." entries.  The inode number of
+ * the parent is stored in the first EXT4_INLINE_DOTDOT_SIZE bytes of
+ * i_block, in front of the real entries, so ".." can not be found by
+ * ext4_find_inline_entry().
+ *
+ * Returns 0 and sets *parent_ino on success.  If the directory has been
+ * converted to a block based directory in the meantime, *has_inline_data
+ * is cleared and the caller must look up ".." in the first directory block.
+ */
+int ext4_get_inline_dir_parent(struct inode *dir, __u32 *parent_ino,
+			       int *has_inline_data)
+{
+	struct ext4_dir_entry_2 *de;
+	struct ext4_iloc iloc;
+	int ret;
+
+	ret = ext4_get_inode_loc(dir, &iloc);
+	if (ret)
+		return ret;
+
+	down_read(&EXT4_I(dir)->xattr_sem);
+	if (!ext4_has_inline_data(dir)) {
+		*has_inline_data = 0;
+		goto out;
+	}
+
+	de = (struct ext4_dir_entry_2 *)ext4_raw_inode(&iloc)->i_block;
+	*parent_ino = le32_to_cpu(de->inode);
+out:
+	up_read(&EXT4_I(dir)->xattr_sem);
+	brelse(iloc.bh);
+	return 0;
+}
+
 /*
  * Try to create the inline data for the new dir.
  * If it succeeds, return 0, otherwise return the error.
diff --git a/fs/ext4/namei.c b/fs/ext4/namei.c
index b2753daad49f..e51dd9a2f98f 100644
--- a/fs/ext4/namei.c
+++ b/fs/ext4/namei.c
@@ -1665,17 +1665,31 @@ static struct dentry *ext4_lookup(struct inode *dir, struct dentry *dentry, unsi
 
 struct dentry *ext4_get_parent(struct dentry *child)
 {
-	__u32 ino;
+	struct inode *dir = d_inode(child);
+	__u32 ino = 0;
 	struct ext4_dir_entry_2 * de = NULL;
 	struct buffer_head *bh;
+	int has_inline_data = 0;
 
-	bh = ext4_find_entry(d_inode(child), &dotdot_name, &de, NULL);
-	if (IS_ERR(bh))
-		return ERR_CAST(bh);
-	if (!bh)
-		return ERR_PTR(-ENOENT);
-	ino = le32_to_cpu(de->inode);
-	brelse(bh);
+	/* An inline directory has no ".." entry which could be looked up */
+	if (ext4_has_inline_data(dir)) {
+		int err;
+
+		has_inline_data = 1;
+		err = ext4_get_inline_dir_parent(dir, &ino, &has_inline_data);
+		if (err)
+			return ERR_PTR(err);
+	}
+
+	if (!has_inline_data) {
+		bh = ext4_find_entry(dir, &dotdot_name, &de, NULL);
+		if (IS_ERR(bh))
+			return ERR_CAST(bh);
+		if (!bh)
+			return ERR_PTR(-ENOENT);
+		ino = le32_to_cpu(de->inode);
+		brelse(bh);
+	}
 
 	if (!ext4_valid_inum(child->d_sb, ino)) {
 		EXT4_ERROR_INODE(d_inode(child),
````

</details>

| generic/477 and generic/777 | base | v7.3 | base + fix |
|---|---|---|---|
| adv | both fail | both fail | 6/6 pass |
| inline | both fail | both fail | 6/6 pass |
| fast_commit, 4k | pass | 4k: pass | pass |

The exportfs group (426, 467, 477, 756, 777) passes on adv, inline,
fast_commit and 4k with the fix, one run each; ext4 KUnit 562/562.

**Mitigation** if the fix is not taken: add `generic/777 // EXPFAIL` next
to generic/477 in `adv.exclude`.  With the fix, the existing generic/477
entry can go.

**Not established.**  The fallback for a directory converted from inline to
block form during the call was not stressed.  The `Fixes:` tag is from
history, not from building an old kernel.  Evidence: `$E/fh777/`.

---

## 8. generic/791: three configs, two causes

### 8a. ext3 and ext3conv: first block allocated away from the rest (minor mballoc bug, strict test)

**Symptom.**  `could not format a long enough extent on an empty fs??`.  The
new 16k file is laid out as `(0):17242, (1-3):17408-17410` on ext3 and
`(0):1481, (1-3):1536-1538` on ext3conv.

**Root cause.**  With `nodelalloc` each `write()` allocates one block.  The
first data allocation after mount is a locality-group request normalized to
512 blocks, but no buddy bitmap is loaded yet, the cheap criteria skip the
groups, and on the fall to `CR_GOAL_LEN_SLOW` the goal length is reset from
`ac_orig_goal_len`, which `ext4_mb_normalize_group_request()` never set, so
it is the caller's one block.  Block 0 is allocated bare with no
preallocation; the second write creates the 512-block preallocation
elsewhere.  Present since `7e170922f06b` (v6.5); v7.3 behaves identically.
ext3conv fails only on a non-rotational disk, which is why plain
kvm-xfstests passes it; marking the disks non-rotational reproduces the GCE
result.  The test, for its part, requires four one-block allocations to be
contiguous, which no file system promises.

**Fix.**  Either is sufficient.  The kernel one-liner:

<details>
<summary>Kernel patch: ext4: keep locality group goal length in CR_GOAL_LEN_SLOW (<code>$E/nodalloc/kernel-mballoc-lg-orig-goal-len.patch</code>)</summary>

````diff
Subject: [PATCH] ext4: keep locality group goal length in CR_GOAL_LEN_SLOW

For small files ext4_mb_normalize_group_request() raises the goal length
of an allocation request to s_mb_group_prealloc, so that the allocation
creates a locality group preallocation which the following small
allocations on that CPU are served from.

Commit 7e170922f06b ("ext4: Add allocation criteria 1.5 (CR1_5)") added
ac_orig_goal_len so that the goal length, which CR_BEST_AVAIL_LEN trims,
can be restored before the scan falls back to CR_GOAL_LEN_SLOW.
ext4_mb_normalize_request() stores the normalized length there for inode
preallocations, but it returns early for locality group requests, so for
those ac_orig_goal_len keeps the value that ext4_mb_initialize_context()
gave it, which is the length the caller asked for.  When a locality group
request reaches CR_GOAL_LEN_SLOW, its goal length is therefore cut from
s_mb_group_prealloc down to the original request: the allocator takes
just the requested blocks from the first free extent it finds and no
locality group preallocation is created.

This is easy to hit.  Right after mount no buddy is initialized, and the
cheaper criteria skip every uninitialized group that is neither the
first group of a flex_bg nor BLOCK_UNINIT.  So without flex_bg and
uninit_bg, or whenever there is no linear scan (mb_max_linear_groups is
0 on non-rotational devices) and the goal group is not such a group,
the first data allocation after mount always ends up in
CR_GOAL_LEN_SLOW.  With nodelalloc the first block of the first small
file written after mount is then placed away from the rest of the file:

  # mkfs.ext4 -O ^flex_bg /dev/vdc
  # mount -o nodelalloc /dev/vdc /mnt
  # echo 0 > /sys/fs/ext4/vdc/mb_max_linear_groups
  # xfs_io -f -c "pwrite 0 16k" -c fsync /mnt/a
  # umount /mnt; debugfs -R "stat /a" /dev/vdc
  (0):1481, (1-3):1536-1538

  ext4_mballoc_alloc: orig 0/16384/1@0 goal 0/16384/1@0
                      result 0/1481/1@0 cr CR_GOAL_LEN_SLOW
  ext4_mb_new_group_pa: pstart 1536 len 512 lstart 1536
  ext4_mballoc_alloc: orig 0/1482/1@1 goal 0/1482/512@1
                      result 0/1536/512@1 cr CR_POWER2_ALIGNED

This is what makes xfstests generic/791 fail with "could not format a
long enough extent on an empty fs??" on file systems that are mounted
with nodelalloc and made without flex_bg.

Record the normalized goal length for locality group requests too.  With
that the first allocation creates the preallocation:

  (0-3):1481-1484

  ext4_mb_new_group_pa: pstart 1481 len 512 lstart 1481
  ext4_mballoc_alloc: orig 0/10240/1@0 goal 0/10240/512@0
                      result 0/1481/512@0 cr CR_GOAL_LEN_SLOW

Fixes: 7e170922f06b ("ext4: Add allocation criteria 1.5 (CR1_5)")
---
 fs/ext4/mballoc.c | 1 +
 1 file changed, 1 insertion(+)

diff --git a/fs/ext4/mballoc.c b/fs/ext4/mballoc.c
index 81a4f45906d3..a80f53bfa625 100644
--- a/fs/ext4/mballoc.c
+++ b/fs/ext4/mballoc.c
@@ -4322,6 +4322,7 @@ static void ext4_mb_normalize_group_request(struct ext4_allocation_context *ac)
 
 	BUG_ON(lg == NULL);
 	ac->ac_g_ex.fe_len = EXT4_SB(sb)->s_mb_group_prealloc;
+	ac->ac_orig_goal_len = ac->ac_g_ex.fe_len;
 	mb_debug(sb, "goal %u blocks for locality group\n", ac->ac_g_ex.fe_len);
 }
 
````

</details>

With it the unmodified test passes 5/5 on ext3 and 5/5 on ext3conv
(non-rotational disks).  `-g quick` on the patched kernel: 4k clean; ext3
fails only generic/563 (section 9); ext3conv fails only generic/371, which
fails equally often without the patch (section 11).

The test change is part of the patch in 8b.

### 8b. 64k: the buffered write fails in pwrite instead of fsync (test bug)

**Symptom.**  One line differs: `pwrite: Input/output error` where
`fsync: Input/output error` is expected.

**Root cause.**  The test writes with `xfs_io -c "pwrite ..."` and no `-b`.
On a non-XFS file system xfs_io uses 4096-byte buffers.  With 64k blocks
each 4k write is a partial-block write into a block that is not cached, so
the block is read first, the read hits the sector the test made bad, and
`write()` itself fails.  With 4k blocks the writes cover whole blocks and
the error only surfaces at fsync.  The read-before-write was not traced; it
is the explanation from the code, and it is consistent with the experiment:
changing only the write size changes the outcome.

**Fix (xfstests).**  One patch for both 8a and 8b: find the extent that
maps the third block with a ranged fiemap instead of requiring one
four-block extent, and write whole blocks in the buffered-write steps.

<details>
<summary>xfstests patch: generic/791 (<code>$E/main/xfstests-generic-791-combined.patch</code>)</summary>

````diff
--- a/tests/generic/791	2026-11-28 06:46:00.718370296 -0500
+++ b/tests/generic/791	2026-11-28 06:46:00.753699026 -0500
@@ -27,7 +27,7 @@
 _require_scratch
 _require_dm_target error
 _require_test_program fs-monitor
-_require_xfs_io_command "fiemap"
+_require_xfs_io_command "fiemap" "ranged"
 _require_odirect
 _require_fanotify_ioerrors
 
@@ -73,25 +73,33 @@
 file_blksz=$(_get_file_block_size $SCRATCH_MNT)
 $XFS_IO_PROG -f -c "pwrite -S 0x58 0 $((4 * file_blksz))" -c "fsync" $victim >> $seqres.full
 
-awk_len_prog='{print $4}'
-bmap_str="$($XFS_IO_PROG -c "fiemap -v" $victim | grep "^[[:space:]]*0:")"
-echo "$bmap_str" >> $seqres.full
-
-phys="$(echo "$bmap_str" | $AWK_PROG '{print $3}')"
-len="$(echo "$bmap_str" | $AWK_PROG "$awk_len_prog")"
-
 fs_blksz=$(_get_block_size $SCRATCH_MNT)
 echo "file_blksz:$file_blksz:fs_blksz:$fs_blksz" >> $seqres.full
 kernel_sectors_per_fs_block=$((fs_blksz / 512))
 
-# Did we get at least 4 fs blocks worth of extent?
-min_len_sectors=$(( 4 * kernel_sectors_per_fs_block ))
-test "$len" -lt $min_len_sectors && \
-	_fail "could not format a long enough extent on an empty fs??"
+# Find the extent that maps the third fs block of the file.  Do not assume
+# that the whole file is a single extent: a filesystem that allocates blocks
+# at write() time (e.g. ext4 mounted with nodelalloc) does not necessarily
+# place them contiguously, not even on an empty filesystem.
+$XFS_IO_PROG -c "fiemap -v" $victim >> $seqres.full
+target_off=$((2 * fs_blksz))
+bmap_str="$($XFS_IO_PROG -c "fiemap -v $target_off $fs_blksz" $victim | \
+		grep "^[[:space:]]*0:")"
+echo "$bmap_str" >> $seqres.full
 
+# fiemap -v prints "EXT: [first..last]: first..last TOTAL FLAGS", all in units
+# of 512b; the extent may start before the block that we asked for.
+ext_off="$(echo "$bmap_str" | $AWK_PROG '{print $2}' | sed -e 's/^\[//' -e 's/\.\..*//')"
+phys="$(echo "$bmap_str" | $AWK_PROG '{print $3}')"
+len="$(echo "$bmap_str" | $AWK_PROG '{print $4}')"
 phys_start=$(echo "$phys" | sed -e 's/\.\..*//g')
+echo "$phys_start" | grep -q '^[0-9][0-9]*$' || \
+	_fail "could not find the extent mapping the third block of $victim"
+
+# 512b sector on the device where the third fs block of the file starts
+target_sector=$(( phys_start + (target_off / 512) - ext_off ))
 
-echo "$phys:$len:$fs_blksz:$phys_start" >> $seqres.full
+echo "$phys:$len:$fs_blksz:$phys_start:$target_sector" >> $seqres.full
 echo "victim file:" >> $seqres.full
 od -tx1 -Ad -c $victim >> $seqres.full
 
@@ -110,10 +118,10 @@
 logical_block_size=`$here/src/min_dio_alignment $SCRATCH_MNT $SCRATCH_DEV`
 kernel_sectors_per_device_lba=$((logical_block_size / 512))
 
-# Mark as bad one of the device LBAs in the middle of the extent.  Target the
-# second LBA of the third block of the four-block file extent that we allocated
-# earlier, but without overflowing into the fourth file block.
-bad_sector=$(( phys_start + (2 * kernel_sectors_per_fs_block) ))
+# Mark as bad one of the device LBAs in the middle of the file.  Target the
+# second LBA of the third block of the four-block file that we wrote earlier,
+# but without overflowing into the fourth file block.
+bad_sector=$target_sector
 bad_len=$kernel_sectors_per_device_lba
 if (( kernel_sectors_per_device_lba < kernel_sectors_per_fs_block )); then
 	bad_sector=$((bad_sector + kernel_sectors_per_device_lba))
@@ -155,7 +163,7 @@
 
 # See if buffered writes pick it up
 echo "Try buffered write"
-$XFS_IO_PROG -c "pwrite -S 0x58 0 $((4 * file_blksz))" -c fsync $victim >> $seqres.full
+$XFS_IO_PROG -c "pwrite -b $file_blksz -S 0x58 0 $((4 * file_blksz))" -c fsync $victim >> $seqres.full
 
 # Now mark the bad range good so that unmount won't fail due to IO errors.
 echo "Fix device"
@@ -201,7 +209,7 @@
 
 # See if buffered writes pick it up
 echo "Try buffered write again"
-$XFS_IO_PROG -c "pwrite -S 0x58 0 $((4 * file_blksz))" -c fsync $victim >> $seqres.full
+$XFS_IO_PROG -c "pwrite -b $file_blksz -S 0x58 0 $((4 * file_blksz))" -c fsync $victim >> $seqres.full
 
 # Unmount fs and kill fsnotify, then wait for it to finish
 echo "Kill fsnotify again"
````

</details>

Base kernel, disks marked non-rotational as on GCE:

| generic/791 | ext3 | ext3conv | 64k | 4k, 1k, bigalloc_4k, bigalloc_1k, nojournal |
|---|---|---|---|---|
| unmodified | 0/5 pass | 0/5 pass | 0/5 pass | (pass in the GCE run) |
| patched | 3/3 pass | 3/3 pass | 3/3 pass | 3/3 pass each |

On data_journal the test is skipped with or without the patch (no O_DIRECT).

**Mitigation** if neither fix is in (`ext3.exclude`, `ext3conv.exclude`):

```
// generic/791 writes a four-block file with four write() calls and insists
// that the four blocks form one extent.  With nodelalloc each write()
// allocates its block immediately, and the first allocation after mount does
// not create a locality group preallocation (ac_orig_goal_len is not set for
// group requests, so the goal length is reset to one block when the scan
// falls back to CR_GOAL_LEN_SLOW); the first block therefore ends up away
// from the other three and the test fails with "could not format a long
// enough extent on an empty fs??".  Remove this once the mballoc fix or the
// fix to the test is in.
generic/791
```

and `generic/791` in `64k.exclude` with a pointer to the xfs_io buffer size.

**Not established.**  The combined test patch was not run on dax, encrypt,
adv or dioread_nolock, nor on other file systems (the extent-lookup half
alone was run on xfs and f2fs).  That kernels before v6.5 allocate
contiguously is from history.  Evidence: `$E/nodalloc/`, `$E/main/`.

---

## 9. generic/563 on ext3: tolerance not scaled (test bug)

**Symptom.**  `read has value of 66560` / `read is NOT in range -33792 ..
33792`, identical in all five runs.

**Root cause.**  The test's loop file system has 1k blocks (the loop device
is 64 MiB since xfstests `83760720b` and the ext3 config sets no block
size).  Overwriting a 16 MiB block-mapped file reads its 65 indirect blocks:
65 x 1024 = 66560 bytes, and a bio trace shows exactly those blocks and
nothing else.  The 33792-byte tolerance was exact for the 8 MiB file the
test used before xfstests `f5822b2bc` doubled the size without scaling it.
The kernel is not involved; v7.3 and plain ext2 fail the same way.

**Fix (xfstests).**  Compute the tolerance from the file size and block
size.

<details>
<summary>xfstests patch: generic/563 (<code>$E/nodalloc/xfstests-generic-563.patch</code>)</summary>

````diff
--- a/tests/generic/563	2026-11-28 06:21:11.379285838 -0500
+++ b/tests/generic/563	2026-11-28 06:21:32.877888218 -0500
@@ -136,9 +136,14 @@
 $XFS_IO_PROG -c fsync $SCRATCH_MNT/file
 # Use a fixed value tolerance for the expected value of zero here
 # because filesystems might perform a small number of metadata reads to
-# complete the write. On ext2/3 with 1k block size, the read bytes is
-# as large as 33792.
-check_cg $cgdir/$seq-cg 0 $iosize 33792 5%
+# complete the write.  The worst case is a file that is mapped with ext2/3
+# style indirect blocks: overwriting it reads every indirect block of the
+# file, i.e. one block for every (blksize / 4) data blocks plus the single
+# and double indirect blocks.  With a 1k block size that is 33 blocks (33792
+# bytes) for an 8MiB file and 65 blocks (66560 bytes) for a 16MiB file.
+meta_read_tol=$(( (iosize / blksize / (blksize / 4) + 2) * blksize ))
+(( meta_read_tol < 33792 )) && meta_read_tol=33792
+check_cg $cgdir/$seq-cg 0 $iosize $meta_read_tol 5%
 check_cg $cgdir/$seq-cg-2 0 0 0 0
 
 # Read from one cgroup, read & write from a second. Both reads and writes are
````

</details>

With the patch: ext3 6/6 pass (was 0/3 locally, 0/5 on GCE); the other ext4
configs, ext2, xfs, btrfs and f2fs still pass.

**Mitigation** (`ext3.exclude`):

```
// generic/563 allows the first cgroup 33792 bytes of metadata reads when it
// overwrites the test file, which is what it takes to read the indirect
// blocks of an 8MiB file with a 1k block size.  Since xfstests f5822b2bc the
// file is 16MiB, and since 83760720b the test file system is only 64MiB, so
// mke2fs makes it with 1k blocks; the 65 indirect blocks (66560 bytes) are
// then over the limit.  This is a test bug; remove this once the tolerance in
// the test is fixed.
generic/563
```

**Not established.**  "It used to pass on ext3" is inferred from the
xfstests history and the absence of an exclude entry, not from old results.
Evidence: `$E/nodalloc/`.

---

## 10. generic/234 on adv: systemd removes a tmpfs while setquota scans the mount table (appliance)

**Symptom.**  Six lines of `setquota: Unable to get a filedescriptor from
mountpoint: /run/user/31415: No such file or directory` in one run.

**Root cause.**  setquota walks every entry of the mount table even when
given one mount point, and probes each tmpfs with
`open(mnt, O_DIRECTORY | O_PATH)` three times (user, group, project); a
failed open prints this message.  `/run/user/31415` is the systemd runtime
directory of `fsgqa`.  The GCE syslog shows generic/233's last `su fsgqa`
session ending at 22:50:33.7, generic/234 running from 22:50:35 to 22:50:48,
and systemd stopping `user-runtime-dir@31415.service` and unmounting the
directory at 22:50:43.8 to 43.97, in the middle of the test.  At three lines per
process, six lines would be two setquota processes (the test runs five
loops in parallel).

Parking setquota on that open (with strace's delay injection) and removing
the mount the way systemd does reproduces the message exactly, three times
per process, in each of four tries (three with the appliance's binary, one
with an unpatched rebuild); setquota still exits 0 and still sets the limit,
so the test fails on the output alone.

**Fix.**  Either, or both:

1. quota-tools: do not report a mount point that has vanished since the
   mount table was read.

<details>
<summary>quota-tools patch: quotasys.c (<code>$E/main/quota-tools-vanished-mountpoint.patch</code>)</summary>

````diff
diff --git a/quotasys.c b/quotasys.c
index 26aaf2b..7fefba1 100644
--- a/quotasys.c
+++ b/quotasys.c
@@ -439,7 +439,13 @@ int do_quotactl(int cmd, const char *dev, const char *mnt, int id, caddr_t addr)
 		int fd = open(mnt, O_DIRECTORY | O_PATH);
 
 		if (fd < 0) {
-			errstr(_("Unable to get a filedescriptor from mountpoint: %s: %s\n"), mnt, strerror(errno));
+			/*
+			 * The mount table we scan is only a snapshot; a
+			 * mount point which has been removed in the mean
+			 * time (e.g. /run/user/<uid>) is not worth a message.
+			 */
+			if (errno != ENOENT)
+				errstr(_("Unable to get a filedescriptor from mountpoint: %s: %s\n"), mnt, strerror(errno));
 			return fd;
 		}
 
@@ -1087,13 +1093,16 @@ alloc:
 		}
 			
 		if (!realpath(mnt->mnt_dir, mntpointbuf)) {
-			errstr(_("Cannot resolve mountpoint path %s: %s\n"), mnt->mnt_dir, strerror(errno));
+			/* Unmounted and removed since we read the mount table? */
+			if (errno != ENOENT)
+				errstr(_("Cannot resolve mountpoint path %s: %s\n"), mnt->mnt_dir, strerror(errno));
 			free((char *)devname);
 			continue;
 		}
 		
 		if (statfs(mntpointbuf, &fsstat) != 0) {
-			errstr(_("Cannot statfs() %s: %s\n"), mntpointbuf, strerror(errno));
+			if (errno != ENOENT)
+				errstr(_("Cannot statfs() %s: %s\n"), mntpointbuf, strerror(errno));
 			free((char *)devname);
 			continue;
 		}
````

</details>

   Tested once under the forced race: the patched binary prints nothing and
   exits 0, an unpatched build of the same source prints the errors, an
   explicitly named missing mount point is still an error, and normal use
   still sets the limit.  Only the `open()` site was exercised, not the
   `realpath()`/`statfs()` sites the patch also changes.

2. Test appliance: keep the `fsgqa` user manager alive
   (`loginctl enable-linger fsgqa`, i.e. create
   `/var/lib/systemd/linger/fsgqa` and `fsgqa2` in the image) so the
   directory is never torn down mid-run.  Locally the directory then stayed
   mounted for the 16 seconds watched.  This covers `/run/user/<uid>` only;
   any other short-lived tmpfs can trigger the same message.

**Not established.**  The natural race did not reproduce: 10000 setquota
invocations against 11252 create/remove cycles of a tmpfs printed nothing,
and I cannot fully explain getting none.  The session lifecycle could not be
replayed locally either: in the kvm image `su fsgqa` creates no logind
session (`pam_systemd` is not in its `common-session`), while the GCE image
evidently does; I did not find out why the images differ, and the linger
change is therefore untested where it matters.  The GCE link rests on the
syslog timing and the path in the message.  Evidence: `$E/main/`.

---

## 11. Other problems found along the way

These did not cause any failure in `test-summary.txt` (except where noted),
were not asked for, and are mostly not root-caused.  They are listed so they
are not lost.

**a. "failed to convert unwritten extents ... potential data loss" on 1k
(dev branch only).**  While validating the generic/363 fix, 3 of 30 runs on
1k failed with `ext4_convert_unwritten_extents: ... ext4_map_blocks returned
0`, `failed to convert unwritten extents to written extents -- potential
data loss! (error -22)`, and fsx then failing in msync (EINVAL) or fallocate
(EIO).  It happens at the same rate with and without the generic/363 patch
and does not appear in any GCE syslog.  Traced in a reproducer: the flusher
allocates blocks for dirty delalloc folios as an unwritten extent, a
truncate lowers `i_size`, the flusher submits nothing, the truncate frees
the blocks, and the end-of-I/O conversion finds a hole.  No data was lost or
wrong in what was observed (0 errors in 160000 verified iterations
containing 4 hits, e2fsck clean); what is wrong is that fsync afterwards
returns EINVAL.  v7.3 gave 0 warnings in 160000 iterations: the warning
comes from `244392197bb9` and the error reaching user space from
`7b42853f32d9`, both in `dev` and not in v7.3, on top of an older race.  So
on this branch generic/363 on 1k can flake for this reason even with section
5 fixed.  A candidate that treats a hole in the buffer_head writeback
conversion as "truncated, nothing to convert" removed the messages (0 in
180000 iterations; generic/363 on 1k 20/20 with both patches), but it only
silences the report and gives up the check on that path; a proper fix was
not attempted.  For the fsx hits themselves the mechanism is inferred.

<details>
<summary>Candidate only: do not report a hole in the buffer_head writeback conversion (<code>$E/eof1k/side-fix-convert-hole.patch</code>)</summary>

````diff
diff --git a/fs/ext4/extents.c b/fs/ext4/extents.c
index b65b0261ee5c..beee8433490d 100644
--- a/fs/ext4/extents.c
+++ b/fs/ext4/extents.c
@@ -5222,11 +5222,13 @@ EXPORT_SYMBOL_FOR_EXT4_TEST(ext4_convert_unwritten_extents_atomic);
  * success or failure. The number of blocks converted is returned via
  * @converted.
  */
-int ext4_convert_unwritten_extents(handle_t *handle, struct inode *inode,
-				   loff_t offset, ssize_t len,
-				   ext4_lblk_t *converted)
+static int __ext4_convert_unwritten_extents(handle_t *handle,
+					    struct inode *inode, loff_t offset,
+					    ssize_t len, ext4_lblk_t *converted,
+					    bool truncate_ok)
 {
 	ext4_lblk_t max_blocks, conv_blocks = 0;
+	bool truncated = false;
 	int ret = 0, ret2 = 0, ret3 = 0;
 	struct ext4_map_blocks map;
 	unsigned int blkbits = inode->i_blkbits;
@@ -5268,7 +5270,18 @@ int ext4_convert_unwritten_extents(handle_t *handle, struct inode *inode,
 		ret = ext4_map_blocks(handle, inode, &map,
 				      EXT4_GET_BLOCKS_IO_CONVERT_EXT |
 				      EXT4_EX_NOCACHE);
-		if (ret <= 0) {
+		if (ret == 0 && truncate_ok) {
+			/*
+			 * Buffered writeback can find a hole here. If the file
+			 * is truncated after the flusher has allocated blocks
+			 * but before it submits the folios, the folios beyond
+			 * the new i_size are not written and not put under
+			 * writeback, so truncate does not wait for this
+			 * conversion and removes the blocks first. Nothing was
+			 * written there, so there is nothing to convert.
+			 */
+			truncated = true;
+		} else if (ret <= 0) {
 			ext4_warning(inode->i_sb,
 				     "inode #%llu: block %u: len %u: ext4_map_blocks returned %d",
 				     inode->i_ino, map.m_lblk, map.m_len, ret);
@@ -5280,7 +5293,7 @@ int ext4_convert_unwritten_extents(handle_t *handle, struct inode *inode,
 
 		ret2 = ext4_mark_inode_dirty(handle, inode);
 		ret = ret < 0 ? ret : ret2;
-		if (ret)
+		if (ret || truncated)
 			break;
 
 		map.m_lblk += map.m_len;
@@ -5299,6 +5312,14 @@ int ext4_convert_unwritten_extents(handle_t *handle, struct inode *inode,
 
 	return ret;
 }
+
+int ext4_convert_unwritten_extents(handle_t *handle, struct inode *inode,
+				   loff_t offset, ssize_t len,
+				   ext4_lblk_t *converted)
+{
+	return __ext4_convert_unwritten_extents(handle, inode, offset, len,
+						converted, false);
+}
 EXPORT_SYMBOL_FOR_EXT4_TEST(ext4_convert_unwritten_extents);
 
 int ext4_convert_unwritten_io_end_vec(handle_t *handle, ext4_io_end_t *io_end)
@@ -5319,9 +5340,10 @@ int ext4_convert_unwritten_io_end_vec(handle_t *handle, ext4_io_end_t *io_end)
 	}
 
 	list_for_each_entry(io_end_vec, &io_end->list_vec, list) {
-		ret = ext4_convert_unwritten_extents(handle, io_end->inode,
-						     io_end_vec->offset,
-						     io_end_vec->size, NULL);
+		ret = __ext4_convert_unwritten_extents(handle, io_end->inode,
+						       io_end_vec->offset,
+						       io_end_vec->size, NULL,
+						       true);
 		if (ret)
 			break;
 	}
````

</details>

**b. Fast commit: blocks submitted after the tail's flush.**  The
dm-log-writes logs of generic/757 (GCE and local) show non-tail fast-commit
blocks logged after the tail block's FLUSH|FUA, so a multi-block fast commit
may not be durable when fsync returns.  Loss of data was not demonstrated.
An experimental change that waits before the tail restores the ordering
(`$E/fc/patches/experiment-fc-wait-before-tail.diff`); it is not a proposed
patch.

**c. generic/455 on fast_commit.**  Fails 8 of 10 on the base kernel (and 7
of 7 on adv).  `adv.exclude` lists it as an expected failure;
`fast_commit.exclude` does not.  Not investigated.

**d. generic/371 on ext3conv.**  Fails about 17% of the time locally on the
base kernel (pwrite ENOSPC; 12 of 70, and 11 of 70 with the mballoc patch).
It passed on GCE.  Not investigated.

**e. The `inline` config.**  generic/477 and generic/777 fail there too
(same cause as section 7); `inline.exclude` lists neither and `inline` is
not in `all.list`.

**f. VM size.**  The GCE kernel reports 6583268 kB of memory, not the
7680 MB in the summary header; reproducing memory-sensitive failures needs
`-r 6656`, not `-r 7680`.

## Suggested order

1. Sections 1 and 2: small ext4 patches for data loss and an unmountable
   file system; both reproduce on demand.
2. Section 4b and 11a: two places where a transient condition sets an error
   or returns EINVAL from fsync; neither is fully understood yet.
3. Sections 5, 6, 7 and 8a: kernel patches with tested fixes and no known
   regressions in the runs made.
4. Sections 8b, 9: xfstests patches.  Section 3: e2fsprogs patches, and the
   exclude entry until the appliance has them.  Section 10: quota-tools
   and/or the appliance.
5. Section 4a: take the question to the mm list; exclude generic/251 on 64k
   meanwhile.
