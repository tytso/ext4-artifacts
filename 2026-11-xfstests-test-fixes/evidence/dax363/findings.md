# generic/363 on ext4/dax (shard `al`) -- findings (dax363)

STATUS: complete.  Reproduction, root cause, regression check (v7.3) and fix
are done and tested, including a full `-c ext4/dax -g auto` run on the
patched kernel.

Everything is under `/tmp/ext4-triage/dax363/` (`$W` below);
`$S` = `/tmp/ext4-triage`.

## 1. Symptom (GCE artifacts)

`results-ltm-20261125221427/al/ext4/results-dax/generic/363.out.bad{,.rerun0..4}`
(config: `EXT_MKFS_OPTIONS: -b 4096`, `EXT_MOUNT_OPTIONS: -o block_validity,dax`,
`TEST_DEV: /dev/pmem0`).  All runs fail the same way, e.g.

```
fsx -q -S 0 -e 1 -N 100000
Mapped Read: non-zero data past EOF (0x30ee7) page offset 0xee8 is 0x726a
LOG DUMP (118 total operations):
```

| file | failing check | ops | last size-changing op before the failing check |
|---|---|---|---|
| 363.out.bad | Mapped Read, EOF 0x30ee7 | 118 | 114 COLLAPSE 0x0 thru 0x2fff (after 107 and 112 COLLAPSE) |
| rerun0 | Mapped Read, EOF 0x1cc18 | 254 | 251 INSERT 0xd000 thru 0x1bfff |
| rerun1 | Mapped Read, EOF 0x3f8bf | 57 | 56 INSERT 0x24000 thru 0x29fff |
| rerun2 | Mapped Write, EOF 0x30621 | 277 | 268 INSERT 0xb000 thru 0x11fff |
| rerun3 | Mapped Read, EOF 0x23272 | 25 | 24 COLLAPSE 0xd000 thru 0x10fff |
| rerun4 | byte-identical op log to 363.out.bad | | |

In every log the first non-zero byte is the byte right after EOF and the last
operation that changed the file size is a COLLAPSE or an INSERT range.  rerun0
is the cleanest: op 247 is TRUNCATE DOWN to 0xdc19, the MAPREAD at op 250
covers the EOF page and *passes*, op 251 is the INSERT, and the next mapped
read of the EOF page (op 254) fails.

## 2. Reproduction (base kernel `$S/bzImage`, HEAD 3ccf65b9a77a)

```
VMROOT=$W $S/runvm.sh dax363-a $S/bzImage -c ext4/dax -C 5 generic/363 > $W/base-363.log 2>&1
```

5 of 5 runs failed (each within 0-1 s), same signature
(`$W/base-363.log`).  kvm-xfstests gives a dax VM 4 CPUs / 26624 MB by default
(`memmap=4G!9G memmap=9G!14G`); I did not use the GCE size.

## 3. Root cause

**Kernel bug, long-standing gap in ext4's DAX support (not a regression of
this branch: v7.3 fails identically, see 3.4): `ext4_collapse_range()` and `ext4_insert_range()`
never zero the part of the EOF block that lies beyond i_size.  They depend on
page-cache writeback to do it, and a DAX inode has no page cache.**

### 3.1 What the test expects

`fsx -e 1` (xfstests `ltp/fsx.c`, commit 9e2b0f4c9 "fsx: support eof page
pollution for eof zeroing test coverage", 2024-08-28; generic/363 was added the
same day): before an operation that changes the file size, `pollute_eofpage()`
(fsx.c:1035) mmaps the EOF page MAP_SHARED and stores garbage from EOF towards
the end of the page; afterwards every mapped read/write that touches the EOF
page runs `check_eofpage()` (fsx.c:879), which requires all bytes of the page
beyond EOF to be zero.  For collapse (fsx.c:1503 "pollute current eof before
collapse truncates down") and insert (fsx.c:1557) the pollution goes to the
end of the page (`maxfilelen`); for extending writes/truncates/fallocates it
only goes up to the new EOF (`update_file_size()`, fsx.c:1092).

### 3.2 What ext4 does

Collapse and insert range do not free the EOF block, they only move it to a
different logical block, so the bytes stored beyond EOF travel with it and
are still "beyond EOF in the EOF block" afterwards.

* `ext4_collapse_range()` (fs/ext4/extents.c:5741): the only things done to
  the data are `filemap_write_and_wait_range(mapping, start, offset)` /
  `(mapping, end, LLONG_MAX)` (lines 5786/5788) and
  `truncate_pagecache(inode, start)` (5792), then the extents are shifted and
  i_size is reduced.
* `ext4_insert_range()` (extents.c:5850): `filemap_write_and_wait_range(mapping,
  start, LLONG_MAX)` (5892), `truncate_pagecache(inode, start)` (5896), then
  i_size += len and shift.
* Neither calls `ext4_block_zero_eof()`.  (The
  `ext4_iomap_sync_zeroed_eof()` call both have is a no-op unless
  `ext4_inode_buffered_iomap(inode)`, fs/ext4/inode.c:5054.)

With the page cache this is enough, as a side effect: the mmap store dirtied
the EOF folio, the forced writeback zeroes the part of the folio beyond i_size
before submitting it (`ext4_bio_write_folio()`, fs/ext4/page-io.c:494-501 "The
folio straddles i_size.  It must be zeroed out on each and every writepage
invocation because it may be mmapped"; fs/iomap/buffered-io.c:1991-2004 for the
iomap path), and then the page cache is dropped, so the next read gets the
zeroed on-disk block.

With DAX the store through the mapping goes straight to the media, there is
no dirty folio, `filemap_write_and_wait_range()` has nothing to write, and
`truncate_pagecache()` only removes the mappings.  Nothing zeroes the bytes.

All the other size-changing paths zero explicitly and therefore work on DAX
(`ext4_block_zero_eof()`, fs/ext4/inode.c:5084 -> `ext4_block_zero_range()`
-> `dax_zero_range()`, inode.c:4945): `ext4_truncate()` (inode.c:5567),
`ext4_truncate_up()` (inode.c:7035), `ext4_alloc_file_blocks()` for
fallocate/zero-range that extend (extents.c:4683), `ext4_write_checks()` for
writes starting beyond EOF (file.c:325).

XFS does zero explicitly in both operations, which is why it passes on DAX:
`xfs_falloc_collapse_range()` ends with `xfs_falloc_setsize(file, new_size)`
(fs/xfs/xfs_file.c:1265) and `xfs_falloc_insert_range()` calls
`xfs_falloc_setsize(file, isize + len)` before shifting (xfs_file.c:1310);
that is `xfs_setattr_size()`, which calls `xfs_truncate_page()` /
`xfs_zero_range()` (fs/xfs/xfs_iops.c:1011-1014), i.e. `dax_truncate_page()` /
`dax_zero_range()` for DAX inodes (fs/xfs/xfs_iomap.c).

### 3.3 Evidence

**(a) Per-operation reproducer** `$W/repro/eofz.c` (static binary
`$W/repro/eofz`, driver `$W/repro/matrix.sh`): for each operation it writes
0x8100 bytes of 'A', fsyncs, stores 'X' beyond EOF in the EOF page through a
shared mapping (like fsx: up to the end of the page, or up to the new EOF
for operations that extend the file), runs the operation, then checks that
the mapped EOF page is zero beyond the new EOF and that no 'X' became visible
below EOF.  Base kernel, `$W/matrix-base.out`:

| operation | ext4 dax (pmem0) | ext4, pmem0 without `dax` | ext4 virtio 4k | xfs dax (pmem1) | xfs virtio |
|---|---|---|---|---|---|
| truncate down, same block | ok | ok | ok | ok | ok |
| truncate down, other block | ok | ok | ok | ok | ok |
| truncate up, same block / 5 blocks | ok | ok | ok | ok | ok |
| pwrite past EOF, same block / 5 blocks | ok | ok | ok | ok | ok |
| fallocate past EOF (extending) | ok | ok | ok | ok | ok |
| zero range past EOF (extending) | ok | ok | ok | ok | ok |
| copy_file_range past EOF | ok | ok | ok | ok | ok |
| **collapse range** | **FAIL** 3840 non-zero bytes past EOF | ok | ok | ok | ok |
| **insert range** | **FAIL** 3840 non-zero bytes past EOF | ok | ok | ok | ok |

So exactly two operations leave non-zero bytes beyond EOF, and only on ext4
with DAX (same device without `-o dax`: ok).

Minimal xfs_io versions (ext4, `mkfs.ext4 -b 4096`, `mount -o dax`):

```
xfs_io -f -c "pwrite -q -S 0x41 0 0x8100" -c fsync \
  -c "mmap -rw 0x8000 0x1000" -c "mwrite -S 0x58 0x8100 0xf00" -c munmap \
  -c "fcollapse 0x2000 0x1000" \
  -c "mmap -r 0x7000 0x1000" -c "mread -v 0x70f8 0x10" /mnt/t/c
000000f8:  41 41 41 41 41 41 41 41 58 58 58 58 58 58 58 58  AAAAAAAAXXXXXXXX     <- base
000000f8:  41 41 41 41 41 41 41 41 00 00 00 00 00 00 00 00  AAAAAAAA........     <- with the fix

xfs_io ... same setup ... -c "finsert 0x2000 0x1000" \
  -c "mmap -r 0x9000 0x1000" -c "mread -v 0x90f8 0x10" /mnt/t/i
000000f8:  41 41 41 41 41 41 41 41 58 58 58 58 58 58 58 58  AAAAAAAAXXXXXXXX     <- base
```

**(b) Tracepoints** (`$W/repro/trace.sh`, `$W/trace-base.out`,
`$W/trace-fix.out`; events `ext4_collapse_range`, `ext4_insert_range`,
`ext4_block_zero_eof`).  Base kernel: collapse and insert produce only their
own event and no `ext4_block_zero_eof`, while the truncate-up control does:

```
--- collapse
xfs_io-444 ... ext4_collapse_range: dev 259,0 ino 16385 offset 8192 len 4096
--- insert
xfs_io-448 ... ext4_insert_range: dev 259,0 ino 16386 offset 8192 len 4096
--- truncup
xfs_io-452 ... ext4_block_zero_eof: dev 259:0 ino 16387 zero EOF from 33024 length 3840 i_size 33024 i_disksize 33024 did_zero 1 zero_written 0
```

**(c)** The fix in section 4, which does nothing except add that zeroing for
DAX inodes, makes generic/363 pass.

### 3.4 Regression or not

Not a regression in this branch.  Tested: v7.3 built with the same config
(`$W/build73`, `7.3.0-xfstests`) fails `-c ext4/dax -C 5 generic/363` 5 of 5
times with the same message (`$W/v73-363.log`, e.g. `Mapped Read: non-zero
data past EOF (0x277c8) page offset 0x7c9 is 0xd068`), and `eofz` on v7.3
gives the same table as in 3.3: collapse and insert FAIL on ext4 dax only
(`$W/matrix-v73.out`).

Code history, consistent with that:

* `ext4_collapse_range()` / `ext4_insert_range()` have the same
  flush + `truncate_pagecache()` and no EOF zeroing in v6.6, v6.13, v7.0 and
  v7.3 (checked with `git show <tag>:fs/ext4/extents.c`).  v7.3..HEAD only
  added the `ext4_iomap_sync_zeroed_eof()` calls (09e4d8701614, no-op for DAX)
  and `ext4_update_inode_size()` in insert range.
* `git log v7.3..HEAD -- fs/dax.c`: nothing that touches `dax_zero_range()`
  semantics (9e8fc16dc6b4 only changes how the iomap callback is passed).
* The test has polluted before collapse/insert since it was added in
  2024-08 (git blame of fsx.c:1503-1504 and 1557-1558 -> 9e2b0f4c9).

Inferred from the code history: ext4/dax has failed generic/363 ever since
the test exists.  Kernels older than v7.3 were not run.

### 3.5 Severity

Low.  The bytes are ones the application itself stored beyond EOF through a
mapping of the same file; they are not another file's data.  I found no way
to turn them into file contents: every operation that later moves EOF past
them zeroes first (the "ok" rows above include the check that no polluted
byte is visible below EOF).  What is violated is the rule that a mapping
shows zeros beyond EOF after the size was changed, which every other ext4
path and XFS honour.

## 4. Fix

Kernel patch `$W/fix.patch` (working-tree diff against 3ccf65b9a77a, in
`$W/src`; proposed commit message in `$W/fix-commit-msg.txt`):

```diff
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
```

Design notes:

* Placed after `truncate_pagecache(inode, start)`: `start <= offset < i_size`,
  so the EOF page is unmapped by then, and `ext4_fallocate()` holds i_rwsem and
  the invalidate lock, which `ext4_dax_huge_fault()` takes shared
  (fs/ext4/file.c), so the block cannot be dirtied again between the zeroing
  and the shift.  Zeroing before the unmap would leave a window for a racing
  store through an existing writable PTE.
* Done at the old i_size before the shift, while the block mapping is still
  the one the application dirtied; the block keeps its offset within the
  block after the shift (both operations are block/cluster aligned).
* It is called outside a transaction, in the same locking context in which
  `ext4_punch_hole()` and `ext4_zero_range()` already call
  `ext4_zero_partial_blocks()` -> `dax_zero_range()`.
* Restricted to DAX: for page-cache inodes the existing writeback already
  does it, and calling `ext4_block_zero_eof()` there would add ordered-data /
  DISKSIZE_GROW_PENDING handling for no benefit.

Results with the fix (`$W/build/arch/x86/boot/bzImage`,
`7.4.0-rc4-xfstests-00263-g3ccf65b9a77a-dirty`):

| test | base | patched |
|---|---|---|
| `-c ext4/dax -C 5 generic/363` | 5/5 fail (`base-363.log`) | 5/5 pass, 5 s each (`fix-363.log`) |
| `-c ext4/dax -C 20 generic/363` | not run | 20/20 pass (`fix-363x20.log`) |
| `eofz` collapse / insert on ext4 dax | FAIL / FAIL | ok / ok (`matrix-fix.out`), all other rows unchanged |
| tracepoints | no `ext4_block_zero_eof` in collapse/insert | `ext4_block_zero_eof ... from 33024 length 3840 ... did_zero 1` right after `ext4_collapse_range` / `ext4_insert_range` (`trace-fix.out`) |

| `-c ext4/dax -g auto` | GCE: 613 tests, 190 skipped, 1 failure (generic/363); not re-run locally | "Passed all 614 tests", 190 skipped, 0 failures, 3440 s (`fix-auto.log`) |

The full run has no `BUG:` / `WARNING:` / `Call Trace` lines in its console
log.  (I did not look into why the local run counts 614 tests and the GCE
run 613, and I did not run the full auto group on the base kernel locally:
the host was short of memory with everybody's VMs running, so the base
column for that row is the GCE result.)

Fallback if the kernel fix is not wanted now: add to
`test-appliance/files/root/fs/ext4/cfg/dax.exclude` (patch for xfstests-bld in
`$W/dax.exclude.patch`):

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

## 5. Confidence and open questions

Proven (observed here):

* 5/5 failure of generic/363 on ext4/dax with the base kernel, same signature
  as GCE.
* Collapse range and insert range, and only those two of the eleven
  operations tested, leave application-stored bytes beyond EOF in the EOF
  block; only on ext4 with DAX; XFS DAX and non-DAX ext4 do not.
* No `ext4_block_zero_eof()` happens in those two operations on the base
  kernel.
* With the three-hunk patch the reproducer and generic/363 (5/5 and 20/20)
  pass, and the whole ext4/dax auto group passes (614 tests, 0 failures).
* v7.3 fails the same way (5/5, and the same two reproducer rows), so this
  is not a regression introduced after v7.3.

Inferred, not proven:

* That the GCE failures are all this mechanism: the op logs agree (last size
  change is always COLLAPSE/INSERT, first bad byte is EOF+1), but I did not
  replay the GCE op logs.
* That it has failed ever since generic/363 was added (2024-08): from code
  history only; nothing older than v7.3 was run.

Not checked / caveats:

* The GCE config has no lockdep (`CONFIG_PROVE_LOCKING` is not set), so the
  patch was not run under lockdep.  The call is made in the same locking
  context as the existing partial-block zeroing in punch hole / zero range.
* No power-fail / crash-consistency testing of the patch.  It only stores
  zeros beyond i_size in a block that stays allocated, before the transaction
  starts.
* bigalloc + DAX and block size < page size were not tested (the dax config
  uses 4k blocks on 4k pages).
* Side observations from `eofz -s` (pollute to the end of the page even when
  the operation extends the file within the same block; fsx does not test
  this, and it is not part of this failure): after `pwrite`/`copy_file_range`
  starting beyond EOF in the same block, the bytes beyond the *new* EOF stay
  non-zero on every configuration tested (ext4 and xfs, DAX and page cache);
  after a truncate-up within the block they stay non-zero on xfs dax only.
* A web search for prior reports of this failure returned nothing usable; I
  do not know whether a fix is already posted upstream.
