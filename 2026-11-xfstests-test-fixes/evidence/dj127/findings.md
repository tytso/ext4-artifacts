# generic/127 on ext4/data_journal (shard `ai`) -- dj127

**Verdict: kernel bug, real data corruption in data=journal mode.  Not a
regression of the `dev` branch: v7.3 fails the same way.**  A truncate that
zeroes the tail of the EOF block journals that block without recording the
transaction in `i_datasync_tid`; a following collapse/insert range then drops
the page cache without having committed/checkpointed the block, and the
journalled contents are thrown away.  One-line fix in
`ext4_block_journalled_zero_range()`; tested (numbers in section 4).

Work area: `/tmp/ext4-triage/dj127/` (`fix.patch`, `repro/`, `trace2/`, `run-*.log`).

## 1. Symptom (GCE artifacts, `ai/ext4/results-data_journal/generic/127.out.bad*`)

Config: `EXT_MKFS_OPTIONS: -b 4096`, `EXT_MOUNT_OPTIONS: -o block_validity,data=journal`.
Failed 5 of 5 runs; several fsx instances fail in the same run.  Examples:

```
fsx -q -l 262144 -o 65536 -S 191110531 -N 100000 -R -W fsx_std_nommap
READ BAD DATA: offset = 0x12eb9, size = 0x69c0, fname = /xt-vdb/fsx_std_nommap
0x19000     0x15d0  0x202c  0x0
72727( 23 mod 256): TRUNCATE DOWN	from 0x3e8e8 to 0x11879
72728( 24 mod 256): READ     0x65f6 thru 0x11878
72729( 25 mod 256): INSERT 0x4000 thru 0xbfff	(0x8000 bytes)
72731( 27 mod 256): READ     0x12eb9 thru 0x19878	***RRRR***

fsx -f ... fsx_std_mmap
Mapped Read: non-zero data past EOF (0x187c8) page offset 0x7c9 is 0x935a
15197( 93 mod 256): TRUNCATE DOWN	from 0x26f9a to 0x147c9
15198( 94 mod 256): INSERT 0xe000 thru 0x11fff	(0x4000 bytes)
```

In every failing instance I looked at (7: first run x3, rerun0, rerun1, rerun2,
rerun3) the pattern is the same: a `TRUNCATE DOWN` to a size that is not block
aligned, followed within a few operations by `INSERT` or `COLLAPSE`, and then
the block that was the EOF block of the truncate (moved by the shift) reads
back wrong from its first byte: older file contents, or zeroes, or (mmap
instances) the bytes after EOF are not zero.

- first run: truncate to 0x11879, insert 0x8000 at 0x4000 -> bad at 0x19000 (= 0x11000 + 0x8000)
- rerun1: truncate to 0x28b0c, insert 0x1000 at 0x4000 -> bad at 0x29000
- rerun2: truncate to 0x20af7, insert 0x8000, collapse 0xd000 -> bad at 0x1b000
- rerun0/rerun3 (mmap): truncate to 0x147c9 + insert 0x4000 -> EOF 0x187c9; truncate to 0x36cf + collapse 0x2000 -> EOF 0x16cf; tail of the EOF block not zero

## 2. Reproduction

### 2a. generic/127 itself

`VMROOT=$W /tmp/ext4-triage/runvm.sh <vm> <kernel> [--cache unsafe] -r 7680 -c ext4/data_journal -C <n> generic/127`

| kernel | qemu disk cache | result | log |
|--------|-----------------|--------|-----|
| base `3ccf65b9a77a` (`/tmp/ext4-triage/bzImage`) | default (`cache=none`) | **3 failed / 5** (pass, pass, fail, fail, fail) | `run-head1.log` |
| base `3ccf65b9a77a` | `--cache unsafe` | **5 failed / 5** | `run-head3-unsafe.log` |
| v7.3 (`c03c1a14507d`, same config) | `--cache unsafe` | **5 failed / 5** | `run-v73a-unsafe.log` |

With the default `cache=none` every journal commit pays for a host flush, the
test takes ~425 s and fails only sometimes.  With `--cache unsafe` (flushes
are free, like on a GCE PD) commits are much more frequent, the test takes
roughly 35-70 s like on GCE (66-100 s there) and fails every time.  The local failures
have the same signatures as on GCE (`READ BAD DATA` starting in the former EOF
block, `Mapped Read: non-zero data past EOF`); one local failure
(`run-head1.log`, 4th iteration) is the same operation as on GCE
(`READ BAD DATA: offset = 0x12eb9, size = 0x69c0`).

### 2b. Deterministic minimal reproducer: `repro/repro1.sh`

In a `shell` VM, `/dev/vdc`, `mke2fs -t ext4 -b 4096`, `mount -o block_validity,data=journal`:

```
xfs_io -f -c "pwrite -q -S 0x11 0 6000" f ; sync          # 0x11 reaches the final location
xfs_io -c "pwrite -q -S 0x22 4096 1904" f                 # block 1 journalled in running transaction T
xfs_io -f -c "pwrite -q 0 4096" -c fsync other            # commits T; block 1 of f is not checkpointed yet
xfs_io -c "truncate 6000" f                               # same size: ext4_truncate() zeroes the EOF block tail in T+1
xfs_io -c "fcollapse 0 4096" f                            # block 1 becomes block 0
od -A n -t x1 -N 4 f                                      # must print 22222222
```

| kernel | "bug" variant | control (no `truncate` step) |
|--------|---------------|------------------------------|
| base `3ccf65b9a77a` | `11111111` 2/2 (still `11111111` after `sync; echo 3 > drop_caches`: the 0x22 data is lost for good) | `22222222` 2/2 |
| v7.3 | `11111111` 2/2 | `22222222` 2/2 |
| base + `fix.patch` | `22222222` 2/2 | `22222222` 2/2 |

Same reproducer on a 1k-block file system (`repro/repro1b.sh`, `BS=1024
OFF=1500`, checking bytes inside the former EOF block): base `11111111` 2/2,
base + fix `22222222` 2/2, controls good.

### 2c. Stress reproducer with a real shrinking truncate: `repro/repro2.py`

`pwrite 0x11 x 12288; sync; pwrite 0x22 at 4096 len 8192; ftruncate(6000);
fallocate(COLLAPSE_RANGE, 0, 4096); check` in a loop, while a second process
does `pwrite+fsync` on another file to force commits.

| kernel | bad iterations |
|--------|----------------|
| base `3ccf65b9a77a` | 1 / 600 (0/300 + 1/300) |
| v7.3 | 18 / 600 |
| base + `fix.patch` | 0 / 600 |

(The rate depends on timing/host load; the two base-kernel numbers are not
comparable with each other beyond "non-zero".)

## 3. Root cause

All line numbers are for `3ccf65b9a77a`.

1. In data=journal mode file data goes through the journal.  Callers that
   want to drop page cache and re-read from disk later (collapse range,
   insert range) rely on `filemap_write_and_wait_range()` to first commit the
   data and then write it to its final location ("checkpoint" it):
   `ext4_collapse_range()` `fs/ext4/extents.c:5786-5792`,
   `ext4_insert_range()` `fs/ext4/extents.c:5892-5896`, both followed by
   `truncate_pagecache(inode, start)`.
2. `ext4_do_writepages()` implements that for `WB_SYNC_ALL` by committing
   **only up to `EXT4_I(inode)->i_datasync_tid`** (`fs/ext4/inode.c:3047-3050`,
   `ext4_fc_commit(sbi->s_journal, EXT4_I(inode)->i_datasync_tid)`), and then
   writing the dirty buffers.  A buffer that is still `jbddirty` in a
   transaction that has not committed cannot be written and is skipped
   (`ext4_bio_write_folio()`, `fs/ext4/page-io.c:531`, comment "journalled
   data is not yet committed").
3. So every path that journals file data must set `i_datasync_tid` to the
   transaction it used.  `ext4_journalled_write_end()` (`inode.c:1758`) and
   `ext4_journal_folio_buffers()` (`inode.c:2772`) do.
   **`ext4_block_journalled_zero_range()` (`inode.c:4841-4881`) does not**: it
   starts its own handle (`inode.c:4849`), takes write access to the data
   block, zeroes part of it and calls `ext4_dirty_journalled_data()`, and
   nothing records the tid.
4. For most callers a later handle of the same operation calls
   `ext4_update_inode_fsync_trans(handle, inode, 1)` (punch hole, zero range,
   fallocate) or changes `i_disksize` so that `ext4_mark_inode_dirty()` sets
   it (truncate up, extending write).  **Truncate down is the exception**:
   `ext4_truncate_down()` updates i_size/i_disksize in a first handle
   (`inode.c:7075`, this one sets `i_datasync_tid = T`), then calls
   `truncate_pagecache()` and only then `ext4_truncate()`, whose
   `ext4_block_zero_eof()` (`inode.c:5567`) journals the EOF block in a
   *second* handle.  The final `ext4_mark_inode_dirty()` of `ext4_truncate()`
   does not touch `i_datasync_tid` (size unchanged since the first handle).
   If a commit of T starts between the two handles (any other task's fsync
   is enough; `truncate_pagecache()` sits in that window), the EOF block is
   journalled in T+1 while `i_datasync_tid` stays at T.  A truncate to the
   current size (`newsize == oldsize`) skips the first handle altogether,
   which is what the deterministic reproducer uses.
5. The next collapse/insert range calls `filemap_write_and_wait_range()`;
   `ext4_do_writepages()` waits for T only, skips the EOF block buffer
   (still part of T+1), and returns.  `truncate_pagecache()` then reaches
   `jbd2_journal_invalidate_folio()` -> `journal_unmap_buffer()`
   (`fs/jbd2/transaction.c:2305`), which is written for truncate, where the
   blocks are going away: a buffer on the running transaction is simply
   dropped (`transaction.c:2440-2441`, `__dispose_buffer()`), a buffer on the
   committing transaction is marked `BH_Freed` (`transaction.c:2423`) so that
   the commit clears its dirty state afterwards (`fs/jbd2/commit.c:1020`).
   Either way the new contents never reach the block's final location.  The
   block stays allocated (it is only shifted), so the next read gets whatever
   was last checkpointed: older data or zeroes, including a non-zero tail
   past EOF.  Without a crash the data is lost permanently (after a crash,
   journal replay could put back whatever had been committed).

### Evidence

- **Deterministic reproducer** (2b): fails on base and v7.3, control without
  the truncate passes, passes with the fix.
- **ftrace of the reproducer** on the base kernel (`repro/trace1-head.txt`):
  the truncate journals the block in tid 5 (`jbd2_handle_start ... tid 5 ...
  line_no 4849`, `ext4_block_zero_eof ... did_zero 1`); the collapse's
  `ext4_writepages sync_mode 1` calls `jbd2_complete_transaction` which
  returns without any `jbd2_log_start_commit`/`jbd2_start_commit`;
  `ext4_writepages_result ... pages_written 1 pages_skipped 1` but no block write request is issued;
  then `ext4_journalled_invalidate_folio ... folio_index 1` ->
  `journal_unmap_buffer` -> `__dispose_buffer`; the following read issues a
  disk read and returns the stale bytes.
- **ftrace of a real fsx failure** (generic/127's six fsx instances started by
  hand on the base kernel, `--cache unsafe`; `trace2/excerpt.txt`, fsx log in
  `trace2/fsx-fail.out`).  fsx: `20557 TRUNCATE DOWN from 0x30947 to 0x7c9f`,
  `20560 COLLAPSE 0x3000 thru 0x6fff`, `20562 READ 0x196a thru 0x3c9e` -> bad
  data in the former EOF block.  Trace of that fsx (pid 434) and kjournald:

  ```
  fsx-434 32.084535: sys_ftruncate(fd: 3, length: 0x7c9f)
  fsx-434 32.084537: jbd2_handle_start: tid 8211 type 1 line_no 7075      <- ext4_truncate_down(), sets i_datasync_tid = 8211
  fsx-434 32.084542: __dispose_buffer <-journal_unmap_buffer   (x28, truncate_pagecache)
  jbd2/vdc-8 32.084560: jbd2_end_commit: transaction 8210
  jbd2/vdc-8 32.084568: jbd2_start_commit: transaction 8211               <- commit of 8211 starts inside the truncate
  fsx-434 32.084586: jbd2_handle_start: tid 8212 type 0 line_no 4849      <- ext4_block_journalled_zero_range() lands in 8212
  fsx-434 32.084587: ext4_block_zero_eof: ino 16397 zero EOF from 31903 length 865 ... did_zero 1
  fsx-434 32.084979: sys_fallocate(fd: 3, mode: 8, offset: 0x3000, len: 0x4000)
  fsx-434 32.084983: jbd2_complete_transaction <-ext4_do_writepages       <- waits for 8211 only
  jbd2/vdc-8 32.085338: jbd2_end_commit: transaction 8211
  jbd2/vdc-8 32.085371: jbd2_start_commit: transaction 8212               (requested by another task)
  fsx-434 32.085519: jbd2_complete_transaction <-ext4_do_writepages       <- returns at once
  fsx-434 32.085524: __dispose_buffer <-journal_unmap_buffer              <- page cache dropped
  fsx-434 32.085697: sys_fallocate -> 0x0
  jbd2/vdc-8 32.086093: jbd2_end_commit: transaction 8212                 <- 8212 finishes only after the pages are gone
  ```

  The page cache was dropped while transaction 8212, which holds the zeroed
  EOF block, was still committing.
- **GCE logs**: all 7 failing fsx instances examined show the truncate-down +
  insert/collapse pattern on the former EOF block (section 1).
- **Fix** removes the failure (section 4).

### History (code reading only, not tested on old kernels)

- v7.3 has the same code and fails the same way (tested: 2a, 2b, 2c), so
  nothing in `v7.3..3ccf65b9a77a` introduced this.  No bisect was done because
  there is no good/bad pair in that range.
- `ext4_collapse_range()`/`ext4_insert_range()` used to call
  `ext4_force_commit()` for data=journal before writing the pages; that was
  removed by c000dfec7e88 ("ext4: Drop special handling of journalled data
  from extent shifting operations", v6.4-rc1) on the grounds that
  `filemap_write_and_wait()` now commits (1f1a55f0bf06 "ext4: Commit
  transaction before writing back pages in data=journal mode", same series),
  which is only true for data whose transaction is recorded in
  `i_datasync_tid`.  By code reading the bug therefore dates from v6.4; I did
  not test kernels older than v7.3.

## 4. Fix

`/tmp/ext4-triage/dj127/fix.patch` (against `3ccf65b9a77a`):

```diff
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
```

Suggested subject: `ext4: record the transaction of journalled partial block zeroing for fsync`
(Fixes: c000dfec7e88, Cc: stable -- per the history above, by code reading).

Results (same VM setup as section 2):

| test | base `3ccf65b9a77a` | base + fix |
|------|--------------------|------------|
| generic/127, data_journal, `--cache unsafe` | 5 failed / 5 | **0 failed / 10** (`run-fix1-unsafe.log`) |
| generic/127, data_journal, default cache | 3 failed / 5 | **0 failed / 5** (`run-fix2-default.log`) |
| `repro1.sh` bug variant | 2 bad / 2 | 0 bad / 2 |
| `repro1b.sh` bug variant, 1k blocks | 2 bad / 2 | 0 bad / 2 |
| `repro2.py` | 1 bad / 600 | 0 bad / 600 |

Sanity run on the fixed kernel (data_journal, `--cache unsafe`):
`generic/013 029 030 031 032 033 034 039 075 092 112 469 475 483 547` passed (15), `ext4/307 generic/091 130 263 552` not run (5), 0 failures (`run-fix3-sanity.log`).

No exclude-file entry is needed or recommended: the test is correct and the
failure is real data loss.

## 5. Confidence and open questions

Proven (by experiment):
- The mechanism in section 3 loses data deterministically on the base kernel
  and on v7.3 (`repro1.sh`), and the fix cures it.
- A real generic/127-style fsx failure on the base kernel went through
  exactly this path (trace in section 3).
- generic/127 on data_journal: base and v7.3 fail 5/5 with fast flushes, the
  fixed kernel passes (numbers above).

Inferred, not proven:
- That the GCE failures are this bug: the GCE op logs match the pattern in all
  7 instances examined and the local reproduction under GCE-like flush timing
  behaves the same, but I could not run the fixed kernel on GCE.
- That the bug dates from v6.4 (code reading; nothing older than v7.3 was
  built).  I do not know whether generic/127 was already failing on
  data_journal in earlier gce-xfstests runs; given the v7.3 result I would
  expect so.

Not explained / not checked:
- Some operations fail far more often than others (op 72731 of the fixed-seed
  sequence fails in 3 GCE instances and in one local run).  The race window is
  the `truncate_pagecache()` call between the two handles of
  `ext4_truncate_down()`, so truncates that drop many pages (72727 drops 45)
  have a wider window; I did not verify that this fully accounts for it.
- Other callers of `ext4_block_journalled_zero_range()` were only checked by
  reading (section 3, item 4); the fix covers them all because it is in the
  common function.
- The fix was tested only with the tests listed above, not with a full
  data_journal run; generic/127 itself only with 4k blocks (the minimal
  reproducer also with 1k blocks).
- `journal_unmap_buffer()` silently discarding journalled data of a block
  that stays allocated remains a trap for any future caller that drops page
  cache without a preceding commit; I did not try to harden that.

## Files (all under `/tmp/ext4-triage/dj127/`)

- `fix.patch` -- the fix (plain `git diff` against `3ccf65b9a77a`); `bzImage-fix` is the base config built with it.
- `repro/repro1.sh`, `repro/repro1b.sh` (block size/offset parameters), `repro/repro2.py` -- reproducers;
  `repro/trace1.sh` + `repro/trace1-head.txt` -- ftrace of the minimal reproducer on the base kernel;
  `repro/fsxtrace.sh` + `trace2/` -- ftrace of a real fsx failure (`excerpt.txt` is the part quoted above);
  `repro/shellrun.sh`, `repro/shellrun2.sh` -- expect wrappers used to run scripts in a `shell` VM.
- `run-*.log` -- generic/127 runs (table in 2a and 4); `shell-*.log` -- consoles of the shell VMs.
- Naming trap: `src-rc4/` and `build-rc4/` were started as a v7.4-rc4 build but were re-pointed to
  `3ccf65b9a77a` + fix before anything was tested; **v7.4-rc4 itself was never built or tested**.
  `src-v73/`, `build-v73/` are v7.3 with the GCE config (`olddefconfig`).
- `vm-*/` (sparse VM disks), `ccache/` and the build directories can be deleted.
