# Root-Cause Analysis and Fixes for `ltm-20261125221427` xfstests Failures

This report investigates every failing and flaky test reported in `test-summary.txt` from test run `ltm-20261125221427` (`results-ltm-20261125221427/`), determines the exact root cause of each failure mode from shard logs and source code, and proposes concrete fixes or mitigations.

## Test Run Metadata

- **Test run ID:** `ltm-20261125221427`
- **Kernel:** `7.4.0-rc4-xfstests-00263-g3ccf65b9a77a #9 SMP PREEMPT_DYNAMIC` (`HEAD` of `dev`: `3ccf65b9a77a`)
- **Command line:** `-c ext4/all,ext4/64k -g auto` (13 VM shards `aa`–`am`; 2 vCPUs / 7680 MiB RAM except `al` `ext4/dax` with 4 vCPUs)
- **Totals:** 8,087 tests run, 1,558 skipped, **56 failures** (across 13 `(config, test)` pairs / 9 unique test IDs), 0 errors, 57,892 s
- **Appliance / tool versions:** `xfstests v2026.09.22-13-g2703f25c0`, `e2fsck 1.47.2 (1-Jan-2025)`, `quota v4.05-79-gb4a31bc`, `xfsprogs v7.2.0`, `xfstests-bld gce-xfstests-202504292206-159-g611f43b`, Debian `trixie`

---

## Executive Summary

The 56 failures across 13 `(config, test)` pairs reduce cleanly to **11 distinct root causes** spanning five components:

- **5 Linux kernel `fs/ext4` bugs** (30 failures across 6 `(config, test)` pairs)
- **2 Linux kernel `mm` bugs** (10 failures across 3 `(config, test)` pairs)
- **1 `e2fsprogs` bug** (5 failures)
- **1 `quota-tools` + `xfstests-bld` appliance race** (1 failure)
- **2 `xfstests` (+ `xfstests-bld` config) bugs** (10 failures)

| # | Test | Config(s) & Shard(s) | Rate | Owner | Root Cause Summary | Primary Fix |
|---|---|---|---|---|---|---|
| 1 | `generic/127` | `ext4/data_journal` (`ai`) | 5/5 | Kernel (`fs/ext4`) | `ext4_dirty_journalled_data()` / `ext4_block_journalled_zero_range()` does not advance `i_datasync_tid`; `ext4_insert_range()`/`ext4_collapse_range()` skips committing the zeroing txn and `truncate_pagecache()` drops uncheckpointed data and tail zeroes | Update `i_sync_tid` & `i_datasync_tid` via `ext4_update_inode_fsync_trans(handle, inode, 1)` inside `ext4_dirty_journalled_data()` (`fs/ext4/inode.c:1327`) |
| 2 | `generic/363` | `ext4/dax` (`al`) | 5/5 | Kernel (`fs/ext4`) | `ext4_collapse_range()` and `ext4_insert_range()` rely on `filemap_write_and_wait_range()` + `truncate_pagecache()`, neither of which zeroes post-EOF bytes on DAX pmem before shifting extents | Call `ext4_block_zero_eof(inode, inode->i_size, LLONG_MAX)` for `IS_DAX(inode)` right after `truncate_pagecache()` in both functions (`fs/ext4/extents.c:5792,5896`) |
| 3 | `generic/791` | `ext4/ext3` (`ac`), `ext4/ext3conv` (`af`) | 5/5, 5/5 | Kernel (`fs/ext4`) | `ext4_mb_normalize_group_request()` sets `ac_g_ex.fe_len = s_mb_group_prealloc` (512) without updating `ac_orig_goal_len` (stays 1); `CR_BEST_AVAIL_LEN` -> `CR_GOAL_LEN_SLOW` resets `fe_len` back to 1, allocating 1 block with no PA and forcing Op 2 into a 512-aligned buddy chunk | Set `ac->ac_orig_goal_len = ac->ac_g_ex.fe_len;` in `ext4_mb_normalize_group_request()` (`fs/ext4/mballoc.c:4324`) |
| 4 | `generic/764` | `ext4/adv` (`ag`) | 5/5 | Kernel (`fs/ext4`) | `fast_commit` snapshots open-unlinked (`i_nlink == 0`) inode into `EXT4_FC_TAG_INODE`; on mount replay (`!EXT4_ORPHAN_FS`), `ext4_fc_replay_inode()` calls `ext4_iget()` -> `-ESTALE` -> `-EFSCORRUPTED` | Reject `i_nlink == 0` / `i_links_count == 0` in `ext4_fc_snapshot_inode()` with `-ECANCELED` (falling back to full JBD2 commit) + `ext4_fsync_journal()` fast path + replay-side hardening (`fs/ext4/fast_commit.c`, `fs/ext4/fsync.c`) |
| 5 | `generic/777` | `ext4/adv` (`ag`) | 5/5 | Kernel (`fs/ext4`) | `ext4_get_parent()` calls `ext4_find_entry(dir, "..", ...)`, which always returns `NULL` (`-ENOENT` -> `-ESTALE`) on `inline_data` directories because `..` is a raw 4-byte `le32` ino at `raw_inode->i_block` (same bug as `generic/477`) | Read inline parent ino under `xattr_sem` in `ext4_get_parent()` via new helper `ext4_inline_dir_get_parent()` (`fs/ext4/inline.c`, `fs/ext4/namei.c:1666`) |
| 6 | `generic/363` | `ext4/1k` (`ab`), `ext4/bigalloc_1k` (`ak`) | 4/5, 3/5 | Kernel (`mm`) | `pagecache_isize_extended()` (`mm/truncate.c:927`) skips `folio_zero_segment()` when `!folio_test_dirty(folio)`, racing with concurrent writeback (`RWF_DONTCACHE`/jbd2) that clears `PG_dirty` after `i_size_write()` and skips post-EOF zeroing | Remove the `if (folio_test_dirty(folio))` gate in `pagecache_isize_extended()` (starting at `rounded_from` if `!dirty && writeback` to avoid touching an in-flight partial block); move `pagecache_isize_extended()` outside jbd2 handles in `ext4_*write_end()` |
| 7 | `generic/251` | `ext4/64k` (`am`) | 3/5 | Kernel (`mm`) | Mandatory `min_order = 4` (64 KiB) folio allocations exceed `PAGE_ALLOC_COSTLY_ORDER` (3) but lack `__GFP_RETRY_MAYFAIL` in `mm/filemap.c`, and hit a `compaction_ready()` vs `compaction_deferred()` contradiction in `mm/vmscan.c`, returning `-ENOMEM` to `md5sum` with >5.5 GiB clean file cache available | Add `__GFP_RETRY_MAYFAIL` for mandatory `min_order > PAGE_ALLOC_COSTLY_ORDER` allocations in `mm/filemap.c`; fix `compaction_ready()` (`mm/vmscan.c:6575`) when deferred and allow `COMPACT_PRIO_SYNC_FULL` retry escalation |
| 8 | `generic/757` | `ext4/adv` (`ag`) | 5/5 | `e2fsprogs` | `e2fsck` runs `ext4_fc_replay()` inside `PASS_REPLAY` before reloading `ctx->fs`; `ext2fs_flush()` computes `s_checksum` on stale `ctx->fs->super` (`s_last_mounted == ""`) and `write_primary_superblock()` diffs against stale `orig_super`, leaving JBD2-replayed `s_last_mounted` on disk with a mismatched checksum | Refresh `ctx->fs` (`super`, `orig_super`, `csum_seed`, `group_desc`, cached bitmaps/inodes) from `ctx->fs->io` at the start of `PASS_REPLAY` in `e2fsck/journal.c:ext4_fc_replay()`, then update appliance `e2fsprogs` |
| 9 | `generic/234` | `ext4/adv` (`ag`) | 1/5 | `quota-tools` + `xfstests-bld` | `setquota` unconditionally probes every `tmpfs` mount in `/proc/mounts` via `do_quotactl()` (which prints `errstr()` on `open()` failure); 10 s after `generic/233` exits `fsgqa` (UID 31415), `systemd-logind` unmounts `/run/user/31415` mid-test, triggering a TOCTOU `ENOENT` stderr message | Fix `quotasys.c` (`do_quotactl()` silent on `open()` failure; `hasquota()` checks `usrquota`/`grpquota` mount opts for `tmpfs`); disable `pam_systemd.so` in appliance `/etc/pam.d/su` |
| 10 | `generic/563` | `ext4/ext3` (`ac`) | 5/5 | `xfstests` + `xfstests-bld` | `f5822b2bced6` doubled `iosize` (8 -> 16 MiB), doubling 1k indirect metadata reads from 33,792 to 66,560 bytes without updating line 141's tolerance; `83760720b81e` shrank the loop dev to 64 MiB (`mke2fs` `small` -> 1k blocks) because `cfg/ext3` omits `-b 4096` | Raise `tests/generic/563:141` read tolerance `33792` -> `66560`; add `-b 4096` to `xfstests-bld` `ext4/cfg/ext3` (and `ext3conv`, `inline`, `metacsum`) |
| 11 | `generic/791` | `ext4/64k` (`am`) | 5/5 | `xfstests` | `xfs_io pwrite` without `-b` defaults to 4 KiB on non-XFS (`io/init.c:36`); partial-block 4 KiB buffered writes into non-uptodate 64 KiB block 2 force synchronous RMW in `ext4_block_write_begin()`, returning `-EIO` from `pwrite()` instead of `fsync()` | Pass `-b $file_blksz` to `pwrite` (and optionally `pread`) in `tests/generic/791` (do **not** use `-b $((4 * file_blksz))` on `pread`) |

Passing shards with zero failures: `aa` (`ext4/4k`), `ad` (`ext4/encrypt`), `ae` (`ext4/nojournal`), `ah` (`ext4/dioread_nolock`), `aj` (`ext4/bigalloc_4k`).

---

## Part 1: Linux Kernel (`fs/ext4`) Bugs

### 1. `generic/127` on `ext4/data_journal` (shard `ai`, 5/5) — Missing `i_datasync_tid` update in `ext4_dirty_journalled_data()` / `ext4_block_journalled_zero_range()`

#### Observed Failure & Evidence
- **Config:** `EXT_MKFS_OPTIONS="-b 4096"`, `EXT_MOUNT_OPTIONS="-o block_validity,data=journal"`.
- **Artifacts:** `results-ltm-20261125221427/ai/ext4/results-data_journal/generic/127.out.bad{,.rerun0..4}` and `ai/syslog` (zero kernel warnings or ext4/jbd2 errors during any run).
- `tests/generic/127` spawns 6 concurrent `fsx` processes (`-S 191110531 -N 100000`). Both `fsx_lite_*` runs (`-L`, no size changes/inserts/collapses) pass all 100,000 ops. Across `rerun0`–`rerun4`, there are **13 unique data-corruption failures** across `fsx_std_nommap`, `fsx_std_nommap_flush`, `fsx_std_mmap`, and `fsx_std_mmap_flush`.
- **13/13 failures share the exact same triggering sequence**: an **unaligned `TRUNCATE DOWN`** followed by an **`INSERT` or `COLLAPSE` that shifts the EOF block**, followed by a `READ` or `MAPREAD`:
  - *Mode A — `READ BAD DATA` (9/13)*: e.g. `rerun4` `fsx_std_nommap` op `72731` reads `0x19000`:
    - Op `72722`: `INSERT 0xf000..0x11fff` (leaves hole at `0x11000`).
    - Op `72725` (`0x15 mod 256`): `WRITE 0xe527..0x11775` (allocates physical block `P` for `0x11000`).
    - Op `72727`: `TRUNCATE DOWN` to `0x11879` (unaligned inside `0x11000`).
    - Op `72728`: `READ 0x65f6..0x11878` (**succeeds** from page cache).
    - Op `72729`: `INSERT 0x4000..0xbfff` (shifts `0x11000` -> `0x19000` and invalidates page cache).
    - Op `72731`: `READ 0x12eb9..0x19878` reads stale pre-allocation data (`0x202c` from op `72480`, or `0x9628` from op `72598` in `fsx_std_nommap_flush`) — proving **neither op 72725's write nor op 72727's tail zeroing was ever checkpointed to block `P`**.
  - *Mode B — `Mapped Read: non-zero data past EOF` (4/13)*: e.g. `rerun0` `fsx_std_mmap_flush` op `15202` (`15197 TRUNCATE DOWN` to `0x147c9` -> `15198 INSERT` shifting `0x14000` -> `0x18000` -> `15202 MAPREAD` sees `0x935a` at page offset `0x7c9`): the block was checkpointed before `TRUNCATE DOWN`, but the post-EOF zeroing was lost.

#### Root Cause
Commits `1f1a55f0bf06` (*"ext4: Commit transaction before writing back pages in data=journal mode"*) and `c000dfec7e88` (*"ext4: Drop special handling of journalled data from extent shifting operations"*) dropped explicit `ext4_force_commit()` from `ext4_collapse_range()`/`ext4_insert_range()` and relied on `filemap_write_and_wait_range()` -> `ext4_do_writepages(WB_SYNC_ALL)` committing the inode's data transaction via `EXT4_I(inode)->i_datasync_tid` (`fs/ext4/inode.c:3046-3051`):

```c
	if (ext4_should_journal_data(inode)) {
		mpd->can_map = 0;
		if (wbc->sync_mode == WB_SYNC_ALL)
			ext4_fc_commit(sbi->s_journal,
				       EXT4_I(inode)->i_datasync_tid);
	}
```

For this invariant to hold, **every path that dirties a journalled data buffer must advance `i_datasync_tid` to `handle->h_transaction->t_tid`**. While `ext4_journalled_write_end()` (`fs/ext4/inode.c:1758`) and `ext4_journal_folio_buffers()` (`fs/ext4/inode.c:2772`) do so, **`ext4_block_journalled_zero_range()` (`fs/ext4/inode.c:4841-4881`) calls `ext4_dirty_journalled_data(handle, bh)` at line 4869 without updating `i_datasync_tid` or `i_sync_tid`**. (The error path `ext4_block_write_begin()` -> `ext4_journalled_zero_new_buffers()` at `fs/ext4/inode.c:1440` has the same omission.)

Step-by-step trace of all 13 failures:
1. Prior write (`T_a`) writes `0x11000` (`BH_JBDDirty = 1`, `i_datasync_tid = T_a`); physical block `P` still holds stale data.
2. `ext4_truncate_down()` (`fs/ext4/inode.c:7063-7119`) starts handle `H1` in transaction `T_b` (`>= T_a`), sets `i_size` and `i_disksize = newsize`, calls `ext4_mark_inode_dirty(H1, inode)` (`need_datasync = 1` -> **`i_datasync_tid = T_b`**), and stops `H1` (line 7105). It then runs `ext4_wait_for_tail_page_commit()` and `truncate_pagecache(inode, newsize)`.
3. **Window:** Between `ext4_journal_stop(H1)` and step 4's `ext4_journal_start()`, `T_b` commits (driven by concurrent `fsx` processes, `kjournald2`, or `ext4_wait_for_tail_page_commit()` on sub-page blocksizes). `bh` is now on `T_a`/`T_b`'s checkpoint list (`jh->b_cp_transaction != NULL`, `BH_Dirty = 1`), but not yet written to block `P`.
4. `ext4_truncate()` -> `ext4_block_zero_eof()` -> `ext4_block_journalled_zero_range()` (`fs/ext4/inode.c:4849-4879`) starts handle `H2` in **new transaction `T_c > T_b`**. `ext4_journal_get_write_access()` -> `do_get_write_access()` (`fs/jbd2/transaction.c:1055-1066`) calls **`test_clear_buffer_dirty(bh)`** (clearing `BH_Dirty` to `0`!), sets `BH_JBDDirty = 1`, and files `jh` onto `T_c` (preserving `b_cp_transaction`). It zeroes `[newsize, round_up(newsize, bs))` and calls `ext4_dirty_journalled_data(H2, bh)` — **leaving `i_datasync_tid == T_b`**.
5. The rest of `ext4_truncate()` (`fs/ext4/inode.c:5577-5629`) starts handle `H3` in `T_c`, truncates blocks beyond EOF, and calls `ext4_mark_inode_dirty(H3, inode)`. Because `ei->i_disksize == ext4_isize(sb, raw_inode)` already (`fs/ext4/inode.c:6803`), `need_datasync = 0` -> `i_sync_tid = T_c`, **`i_datasync_tid` stays `T_b`**.
6. `ext4_insert_range()` (`fs/ext4/extents.c:5892-5896`) or `ext4_collapse_range()` (`fs/ext4/extents.c:5786-5792`) calls `filemap_write_and_wait_range()`:
   - `ext4_do_writepages(WB_SYNC_ALL)` calls `ext4_fc_commit(journal, T_b)` — `T_b` is already committed, so `jbd2_complete_transaction()` returns `0` immediately without committing `T_c`.
   - `ext4_bio_write_folio()` (`fs/ext4/page-io.c:517-552`) sees `!buffer_dirty(bh)` and `buffer_jbd(bh) && buffer_jbddirty(bh)`, redirties the folio, submits **no BIO**, and returns.
   - `filemap_write_and_wait_range()` returns `0` with block `P` never written to disk!
7. `truncate_pagecache(inode, start)` calls `jbd2_journal_invalidate_folio()` -> `journal_unmap_buffer()` (`fs/jbd2/transaction.c:2399-2467`):
   - If `T_c` is running, `__dispose_buffer(jh, T_c)` clears `BH_Dirty`/`BH_JBDDirty` and files `jh` on `T_c`'s `BJ_Forget` (causing `T_c`'s commit at `fs/jbd2/commit.c:999-1003` to drop `jh` from `T_a`/`T_b`'s checkpoint list without ever writing `P`) or immediately unfiles it if `b_cp_transaction == NULL`.
   - If `T_c` is committing, `set_buffer_freed(bh)` causes Phase 6 (`fs/jbd2/commit.c:1020-1045`) to drop both the checkpoint and the zeroed data.
8. `ext4_ext_shift_extents()` moves physical block `P` to the new logical offset; the subsequent `READ`/`MAPREAD` reloads stale disk bytes from `P`.

*Note:* Commits `d3609a71b777` and `c4602a1d09ec` moved `ext4_block_journalled_zero_range()` into its own handle, exposing the same missing `i_datasync_tid` update in `ext4_punch_hole()` (`fs/ext4/inode.c:5397->5408`), `ext4_zero_range()` (`fs/ext4/extents.c:4877->4888/4946`), and `ext4_write_checks()` (`fs/ext4/file.c:325`).

#### Proposed Fix
Update `ext4_dirty_journalled_data()` (`fs/ext4/inode.c:1327-1336`) as the single choke point for all journalled data writes/zeroing to advance both `i_sync_tid` and `i_datasync_tid` before marking the folio dirty:

```c
static int ext4_dirty_journalled_data(handle_t *handle, struct buffer_head *bh)
{
	struct folio *folio = bh->b_folio;
	struct inode *inode = folio->mapping->host;
	int ret;

	ret = ext4_handle_dirty_metadata(handle, NULL, bh);
	if (ret)
		return ret;
	ext4_update_inode_fsync_trans(handle, inode, 1);
	/* only regular files have a_ops */
	if (S_ISREG(inode->i_mode))
		folio_mark_dirty(folio);
	return 0;
}
```

- `Fixes: 1f1a55f0bf06 ("ext4: Commit transaction before writing back pages in data=journal mode")` (widened by `c4602a1d09ec`).
- Ordering `ext4_handle_dirty_metadata()` and `ext4_update_inode_fsync_trans()` before `folio_mark_dirty()` guarantees `BH_JBDDirty`, `i_sync_tid`, and `i_datasync_tid` are visible before `PAGECACHE_TAG_DIRTY` is set (under `folio_lock` and an active handle), and avoids advancing tids if `ext4_handle_dirty_metadata()` fails on an aborted journal.
- **Verification:** Re-run `generic/127` on `ext4/data_journal` (and `ext4/1k` with `data=journal`, where `ext4_wait_for_tail_page_commit()` deterministically triggers `T_b -> T_c`), plus add a KUnit test verifying `ext4_block_journalled_zero_range()` advances `i_datasync_tid` and `i_sync_tid`.
- *(See also the secondary latent `data=journal` + `mmap` race in `fs/ext4/super.c:594` and the `tests/generic/127` `$tmp.output` harness bug in [Additional Latent Bugs](#additional-latent-bugs-discovered-during-investigation).)*

---

### 2. `generic/363` on `ext4/dax` (shard `al`, 5/5) — `ext4_collapse_range()` and `ext4_insert_range()` omit post-EOF zeroing on DAX

#### Observed Failure & Evidence
- **Config:** `EXT_MKFS_OPTIONS="-b 4096"`, `EXT_MOUNT_OPTIONS="-o block_validity,dax"`, `/dev/pmem0` & `/dev/pmem1`.
- **Artifacts:** `results-ltm-20261125221427/al/ext4/results-dax/generic/363.out.bad{,.rerun0..4}` (zero kernel warnings in `al/syslog`).
- Every rerun fails deterministically within 25–277 operations of `fsx -q -S 0 -e 1 -N 100000` immediately after an `INSERT` or `COLLAPSE`, with the corrupted bytes past EOF carrying the exact `op# % 256` stamp written by `pollute_eofpage()` immediately before that shift:
  - `rerun0`: op `251 (0xfb): INSERT 0xd000..0x1bfff` (`0xdc19 -> 0x1cc19`) -> op `254: MAPREAD` sees `page offset 0xc19 is 0xcbfb` (low byte `0xfb = 251`).
  - `rerun1`: op `56 (0x38): INSERT 0x24000..0x29fff` (`0x398c0 -> 0x3f8c0`) -> op `57: MAPREAD` sees `page offset 0x8c0 is 0x3865` (high byte `0x38 = 56`).
  - `rerun2`: op `268 (0x0c): INSERT 0xb000..0x11fff` (`0x29622 -> 0x30622`) -> op `277: MAPWRITE` sees `page offset 0x622 is 0x0ce3` (high byte `0x0c = 12`).
  - `rerun3`: op `24 (0x18): COLLAPSE 0xd000..0x10fff` (`0x27273 -> 0x23273`) -> op `25: MAPREAD` sees `page offset 0x273 is 0x3318` (low byte `0x18 = 24`).
  - `rerun4` (`out.bad`): op `114 (0x72): COLLAPSE 0x0..0x2fff` (`0x33ee8 -> 0x30ee8`) -> op `118: MAPREAD` sees `page offset 0xee8 is 0x726a` (high byte `0x72 = 114`).

#### Root Cause
1. Before `COLLAPSE` (`ltp/fsx.c:1504`) and `INSERT` (`ltp/fsx.c:1558`), `pollute_eofpage()` maps the EOF page `MAP_SHARED|PROT_WRITE`, writes non-zero bytes directly to persistent memory in `[old_size, PAGE_ALIGN(old_size))` via `ext4_dax_fault()`, and calls `munmap()`.
2. Both `ext4_collapse_range()` (`fs/ext4/extents.c:5785-5792`) and `ext4_insert_range()` (`fs/ext4/extents.c:5891-5896`) call `filemap_write_and_wait_range()` followed by `truncate_pagecache(inode, start)`, then shift extents via `ext4_ext_shift_extents()`.
3. On buffered (non-DAX) ext4, `filemap_write_and_wait_range()` enters `ext4_bio_write_folio()` (`fs/ext4/page-io.c:500-501`) / `iomap_writeback_handle_eof()`, which calls `folio_zero_segment(folio, len, folio_size(folio))` before writing the EOF block to disk.
4. On DAX, `ext4_dax_writepages()` (`fs/ext4/inode.c:3282`) -> `dax_writeback_mapping_range()` (`fs/dax.c:1229`) **only flushes CPU cachelines (`dax_flush()`)** without zeroing beyond `i_size`, and `truncate_pagecache()` only unmaps PTEs and removes DAX xarray entries (`dax_delete_mapping_entry()`) without zeroing pmem.
5. Neither `ext4_collapse_range()` nor `ext4_insert_range()` calls `ext4_block_zero_eof()` / `dax_zero_range()`. All other ext4 size-changing DAX paths (`ext4_truncate()`, `ext4_truncate_up()`, `ext4_write_checks()`, `ext4_alloc_file_blocks()`, `ext4_punch_hole()`) already zero post-EOF on pmem (and XFS does so via `xfs_falloc_setsize()` -> `dax_truncate_page()`).

#### Proposed Fix
In `fs/ext4/extents.c`, immediately **after** `truncate_pagecache(inode, start);` in both `ext4_collapse_range()` (line `5792`) and `ext4_insert_range()` (line `5896`), zero the post-EOF tail on DAX inodes:

```c
	truncate_pagecache(inode, start);

	/*
	 * Unlike pagecache writeback, DAX writeback only flushes cachelines
	 * without zeroing beyond i_size, and truncate_pagecache() only unmaps
	 * PTEs and DAX entries. Zero the post-EOF tail on persistent memory
	 * after unmapping PTEs (under invalidate_lock) so stale mmap writes
	 * past EOF are not shifted along with the block.
	 */
	if (IS_DAX(inode)) {
		ret = ext4_block_zero_eof(inode, inode->i_size, LLONG_MAX);
		if (ret)
			return ret;
	}
```

- **Placement & locking:** Must run *after* `truncate_pagecache(inode, start)` (which tears down writable PTEs while `ext4_fallocate()` holds `filemap_invalidate_lock(mapping)`, preventing concurrent CPU stores) and *must* be guarded by `if (IS_DAX(inode))` (otherwise non-DAX would re-instantiate a dirty EOF folio right before extent shifting). `ext4_block_zero_eof()` -> `dax_zero_range()` uses `IOMAP_DAX | IOMAP_ZERO` (read-only `ext4_map_blocks()`, `dax_memzero()` + `dax_flush()`, no journal handle, no pagecache/xarray allocation).

---

### 3. `generic/791` on `ext4/ext3` (shard `ac`, 5/5) and `ext4/ext3conv` (shard `af`, 5/5) — `ext4_mb_normalize_group_request()` fails to update `ac_orig_goal_len`

#### Observed Failure & Evidence
- **Configs:**
  - `ext4/ext3` (`ac`): `-O ^extents,^flex_bg,^uninit_bg,^64bit,^metadata_csum,^huge_file,^dir_nlink,^extra_isize,^orphan_file`, `-o block_validity,nodelalloc`.
  - `ext4/ext3conv` (`af`): `-O ^flex_bg`, `-o block_validity,nodelalloc`.
- **Artifacts:** `ac/.../791.out.bad` & `af/.../791.out.bad` both fail 5/5 on line 89–90 of `tests/generic/791`: `could not format a long enough extent on an empty fs??`.
- `791.full` shows extent 0 of the 4-block (16 KiB) file is only **1 block (8 sectors)** long:
  - `ext3`: `0: [0..7]: 137936..137943 8 0x1000` -> physical block `17242` (`dumpe2fs` confirms Group 0 `Free blocks: 17242-32767`).
  - `ext3conv`: `0: [0..7]: 11848..11855 8 0x0` -> physical block `1481` (`dumpe2fs` confirms Group 0 `Free blocks: 1481-32767`).

#### Root Cause
In `fs/ext4/mballoc.c:5923-5924` (`ext4_mb_initialize_context()`), `ac->ac_orig_goal_len` is initialized from the unnormalized request (`1` block for a 4 KiB `nodelalloc` write). In `ext4_mb_normalize_group_request()` (`fs/ext4/mballoc.c:4318-4326`), `ac_g_ex.fe_len` is normalized to `s_mb_group_prealloc` (`512`), **but `ac->ac_orig_goal_len` is never updated**:

```c
static void ext4_mb_normalize_group_request(struct ext4_allocation_context *ac)
{
	struct super_block *sb = ac->ac_sb;
	struct ext4_locality_group *lg = ac->ac_lg;

	BUG_ON(lg == NULL);
	ac->ac_g_ex.fe_len = EXT4_SB(sb)->s_mb_group_prealloc;
	/* BUG: ac->ac_orig_goal_len remains 1! */
	mb_debug(sb, "goal %u blocks for locality group\n", ac->ac_g_ex.fe_len);
}
```

Compare with `ext4_mb_normalize_request()` (`fs/ext4/mballoc.c:4665-4666`) for inode PAs, which properly executes `ac->ac_orig_goal_len = ac->ac_g_ex.fe_len;`. This omission was introduced by commit `7e170922f06b` (*"ext4: Add allocation criteria 1.5 (CR1_5)"*, refactored in `634755876491`).

Exact deterministic failure trace on a freshly mounted 5 GiB 4k filesystem (40 block groups >= `MB_DEFAULT_LINEAR_SCAN_THRESHOLD` 16 -> `MB_OPTIMIZE_SCAN` enabled; non-rotational dm device -> `s_mb_max_linear_groups = 0` at `mballoc.c:3842-3843`; empty `s_mb_largest_free_orders[]` / `s_mb_avg_fragment_size[]` xarrays):
1. Under `nodelalloc`, `xfs_io -f -c "pwrite -S 0x58 0 16384" -c "fsync" $victim` allocates 1 block per 4 KiB write (`ar.len = 1`).
2. **Block 0 (`lblk 0`, `ar.len = 1`):**
   - `ext4_mb_group_or_file()` selects `EXT4_MB_HINT_GROUP_ALLOC`; `ext4_mb_normalize_group_request()` sets `ac_g_ex.fe_len = 512`, leaving **`ac_orig_goal_len = 1`**.
   - `CR_POWER2_ALIGNED`, `CR_GOAL_LEN_FAST`, and `CR_BEST_AVAIL_LEN` all fail because `s_mb_max_linear_groups == 0` and the xarrays are empty.
   - At the end of `ext4_mb_scan_groups_best_avail()` (`fs/ext4/mballoc.c:1135`):
     ```c
     ac->ac_g_ex.fe_len = ac->ac_orig_goal_len; /* clobbers 512 -> 1! */
     ```
   - `CR_GOAL_LEN_SLOW` linearly scans Group 0, calls `ext4_mb_init_group(sb, 0)` (populating Group 0 into `s_mb_largest_free_orders[]`), and allocates **just 1 block** at `bb_first_free` (`17242` on `ext3`, `1481` on `ext3conv`).
   - Because `ac_o_ex.fe_len (1) == ac_b_ex.fe_len (1)`, `ext4_mb_use_best_found()` (`mballoc.c:2279`) discards the PA — **no locality group PA is created**.
3. **Block 1 (`lblk 1`, `ar.len = 1`):**
   - No group PA exists; `ext4_mb_normalize_group_request()` sets `ac_g_ex.fe_len = 512` (`ac_2order = 9`).
   - Group 0 is now in `s_mb_largest_free_orders[]`, so `CR_POWER2_ALIGNED` succeeds immediately and allocates a **512-aligned** buddy chunk (`17408` on `ext3`, `1536` on `ext3conv`), **leaving a gap after block 0** (`17242` vs `17408`, `1481` vs `1536`)!

*Cross-check:* Passing `ext4/4k` (`aa`, block `33409`) and `ext4/1k` (`ab`, block `8490`) hit this exact same `ac_orig_goal_len` bug (failing to create a 512-block group PA on first allocation after mount), and only passed `generic/791` because `delalloc` batched all 4 blocks into a single `ar.len = 4` allocation. This bug also causes `ext4_mb_collect_stats()` (`mballoc.c:4711`) to undercount `s_bal_len_goals` for locality group allocations.

#### Proposed Fix
1. **Kernel (`fs/ext4/mballoc.c:4324`, `ext4_mb_normalize_group_request()`):**
   ```c
   ac->ac_g_ex.fe_len = EXT4_SB(sb)->s_mb_group_prealloc;
   ac->ac_orig_goal_len = ac->ac_g_ex.fe_len;
   ```
   - `Fixes: 7e170922f06b ("ext4: Add allocation criteria 1.5 (CR1_5)")`.
   - With this fix, block 0 retains `fe_len = 512` in `CR_GOAL_LEN_SLOW`, creating a 512-block group PA at `17242`/`1481`, and blocks 1–3 allocate contiguously (`17243..17245` / `1482..1484`).
   - Note that fixing `tests/generic/791` with `-b $file_blksz` (Fix #11 below) does **not** fix `ext3`/`ext3conv` without this kernel fix: under `nodelalloc`, `ext4_block_write_begin()` allocates 1 block at a time even for a 16 KiB `pwrite()`, and `fallocate` is unsupported on `^extents` (`ext3`).
2. **KUnit test (`fs/ext4/mballoc-test.c:2007-2017`):** Add `KUNIT_EXPECT_EQ(test, ac.ac_orig_goal_len, sbi->s_mb_group_prealloc);` in the locality-group normalization test, plus a test for `MB_OPTIMIZE_SCAN` + `EXT4_MB_HINT_GROUP_ALLOC` fallback from `CR_BEST_AVAIL_LEN` to `CR_GOAL_LEN_SLOW`.

---

### 4. `generic/764` on `ext4/adv` (shard `ag`, 5/5) — `fast_commit` logs open-unlinked (`i_nlink == 0`) inode and fails replay with `-EFSCORRUPTED`

#### Observed Failure & Evidence
- **Config:** `EXT_MKFS_OPTIONS="-O inline_data,fast_commit"`, `EXT_MOUNT_OPTIONS="-o block_validity"`. (Reproduces on pure `fast_commit` without `inline_data` as well.)
- **Artifacts:** `ag/ext4/results-adv/generic/764.out.bad`, `764.mountfail`, `ag/syslog:19707-19708`:
  ```
  mount: /xt-vdc: fsconfig() failed: Structure needs cleaning.
  [ 5326.593435] JBD2: journal recovery failed
  [ 5326.593440] EXT4-fs (dm-7): error loading journal
  ```

#### Root Cause
1. `tests/generic/764` runs `multi_open_unlink -f $SCRATCH_MNT/testdir/foo -F -S -n 1 -s 0` (`xfstests-dev/src/multi_open_unlink.c:79-134`):
   - Creates `testdir/foo.1`, calls `syncfs(fd)` (full JBD2 commit with `i_links_count = 1`), then calls `unlink(".../testdir/foo.1")` **while `fd` remains open**.
   - `__ext4_unlink()` (`fs/ext4/namei.c:3084-3155`) drops `i_nlink` to `0`, calls `ext4_orphan_add(handle, inode)` (which does not mark fast commit ineligible), calls `ext4_mark_inode_dirty()` -> `ext4_fc_track_inode()` (queuing `foo.1` onto `sbi->s_fc_q[FC_Q_MAIN]` with on-disk `i_links_count == 0`), and calls `ext4_fc_track_unlink()`. Because `fd` is still open, `ext4_evict_inode()` -> `ext4_fc_del()` does not run.
   - `fsync(fd)` enters `ext4_fsync_journal()` (`fs/ext4/fsync.c:96-115`) -> `ext4_fc_commit()` -> `ext4_fc_snapshot_inode()` (`fs/ext4/fast_commit.c:1107-1165`), which snapshots `foo.1` with **`i_links_count == 0`** (no `i_nlink` check) and emits `[HEAD] [UNLINK testdir/foo.1] [INODE ino, i_links_count=0] [TAIL]`.
2. `_flakey_drop_and_remount` drops later writes (including `close(fd)` eviction) and remounts.
3. During journal replay (`EXT4_ORPHAN_FS` is **not** set until `ext4_fill_super()` line 5819, *after* `ext4_load_and_init_journal()` finishes):
   - `ext4_fc_replay_unlink()` unlinks `foo.1`, drops `i_nlink` to `0`, and `iput()` evicts and frees the inode.
   - `ext4_fc_replay_inode()` (`fs/ext4/fast_commit.c:1944-2020`) writes `raw_fc_inode` (`i_links_count == 0`) to disk (lines 1984–2006), calls `ext4_mark_inode_used(sb, ino)` (line 2009), and calls **`ext4_iget(sb, ino, EXT4_IGET_NORMAL)`** (line 2014).
   - `__ext4_iget()` (`fs/ext4/inode.c:6454-6465`) sees `inode->i_nlink == 0 && !(s_mount_state & EXT4_ORPHAN_FS)` and silently returns `-ESTALE`.
   - `ext4_fc_replay_inode()` line `2018` converts `-ESTALE` into **`-EFSCORRUPTED`**, aborting `jbd2_journal_recover()` and failing `mount` with `Structure needs cleaning`.
4. Fast commit has no TLV for orphan-list / orphan-file updates (`ext4_orphan_add()`), so any `fast_commit` that includes a still-open unlinked inode (or `O_TMPFILE` inode) cannot represent its orphan state.

#### Proposed Fix
1. **Commit-side fallback (`fs/ext4/fast_commit.c` + `fs/ext4/fsync.c`):**
   - Do **not** call `ext4_fc_mark_ineligible()` unconditionally inside `ext4_orphan_add()` — closed-file `unlink()` and normal truncates also call `ext4_orphan_add()`, so doing so would disable `EXT4_FC_TAG_UNLINK` for all unlinks.
   - Instead, in `ext4_fc_snapshot_inode()` (`fs/ext4/fast_commit.c:1107`), check `if (inode->i_nlink == 0)` at entry (and `le16_to_cpu(ext4_raw_inode(&iloc)->i_links_count) == 0` after `ext4_get_inode_loc_noio()`) and return **`-ECANCELED`**. `ext4_fc_commit()` (`fs/ext4/fast_commit.c:1644-1650`) already treats `-ECANCELED` as `EXT4_FC_STATUS_INELIGIBLE` and falls back to `jbd2_fc_end_commit_fallback()` (a full JBD2 commit that persists the orphan-file/`s_last_orphan` update, allowing `ext4_orphan_cleanup()` on crash recovery). This handles both `fsync()` on the open-unlinked fd, `fsync()` on an unrelated file that sweeps the open-unlinked inode from `s_fc_q[FC_Q_MAIN]`, and `O_TMPFILE`.
   - In `ext4_fsync_journal()` (`fs/ext4/fsync.c:107`), also add `if (!S_ISREG(inode->i_mode) || inode->i_nlink == 0) return ext4_force_commit(inode->i_sb);` as a fast path avoiding the `jbd2_fc_begin_commit()` roundtrip.
2. **Replay-side hardening (`fs/ext4/fast_commit.c:1944`, `ext4_fc_replay_inode()`):**
   - For backwards compatibility with fast-commit logs written by unpatched kernels, if `le16_to_cpu(raw_fc_inode->i_links_count) == 0`, skip `ext4_mark_inode_used()` and `ext4_iget()` after clearing any existing extents via `ext4_ext_clear_bb()` (ensuring the inode bitmap bit is cleared and `i_dtime` is set, matching `e2fsck/journal.c:1042-1046`), and return `0`.

---

### 5. `generic/777` on `ext4/adv` (shard `ag`, 5/5) — `ext4_get_parent()` fails with `-ENOENT` -> `-ESTALE` on `inline_data` directories

#### Observed Failure & Evidence
- **Config:** `EXT_MKFS_OPTIONS="-O inline_data,fast_commit"`, `EXT_MOUNT_OPTIONS="-o block_validity"`.
- **Artifacts:** `ag/ext4/results-adv/generic/777.out.bad`: `open_by_handle -N` (connectable file handles) returns `116` (`ESTALE`) on all 10 linked files (`file000000`–`file000009`) and on `testdir` across all 3 phases (`cycle mount`, `rename parent`, `rename grandparent`).
- `xfstests-bld`'s `test-appliance/files/root/fs/ext4/cfg/adv.exclude:17-20` already excludes the sibling test `generic/477` as `EXPFAIL` for this exact known `inline_data` defect.

#### Root Cause
1. In `tests/generic/777`, `$TEST_DIR/777-dir` (`testroot`) has only one child (`testdir`), so `testroot` is stored as an **inline directory** (`EXT4_INODE_INLINE_DATA`).
2. `open_by_handle -N` creates connectable file handles (`AT_HANDLE_CONNECTABLE`). After `_test_cycle_mount` drops the dcache, `open_by_handle_at()` sets `HANDLE_CHECK_SUBTREE` (`fs/fhandle.c:415-423`), requiring `exportfs_decode_fh_raw()` (`fs/exportfs/expfs.c:488,539`) -> `reconnect_path()` -> `reconnect_one()` -> **`ext4_get_parent()` (`fs/ext4/namei.c:1666-1687`)**:
   ```c
   bh = ext4_find_entry(d_inode(child), &dotdot_name, &de, NULL);
   if (IS_ERR(bh))
       return ERR_CAST(bh);
   if (!bh)
       return ERR_PTR(-ENOENT);
   ino = le32_to_cpu(de->inode);
   ```
3. For inline directories, `__ext4_find_entry()` dispatches to `ext4_find_inline_entry()` (`fs/ext4/inline.c:1634-1695`). However, inline directories do **not** store `"."` or `".."` as `ext4_dir_entry_2` records: `ext4_try_create_inline_dir()` (`fs/ext4/inline.c:1616-1622`) stores only the raw 4-byte `le32` parent inode number at the start of `raw_inode->i_block`, and `ext4_find_inline_entry()` (`fs/ext4/inline.c:1665-1669`) skips past `EXT4_INLINE_DOTDOT_SIZE` (4 bytes) before searching entries.
4. Consequently, `ext4_find_entry(dir, &dotdot_name, ...)` **always returns `NULL`** on inline directories -> `ext4_get_parent()` returns `-ENOENT` -> `do_handle_to_path()` / `exportfs_decode_fh()` translates `-ENOENT` to **`-ESTALE` (`116`)**.
5. The complementary reconnect half (`exportfs_get_name()` -> `ext4_readdir()` -> `ext4_read_inline_dir()`) already supports inline directories.

#### Proposed Fix
Handle inline directories directly in `ext4_get_parent()` (`fs/ext4/namei.c:1666`) via a helper `ext4_inline_dir_get_parent(struct inode *dir, __u32 *ino, int *has_inline_data)` in `fs/ext4/inline.c`, taking `down_read(&EXT4_I(dir)->xattr_sem)` to serialize against concurrent `ext4_inlinedir_to_tree()` conversion (since `ext4_get_parent()` does not hold exclusive `inode_lock`):

```c
/* fs/ext4/inline.c */
int ext4_inline_dir_get_parent(struct inode *dir, __u32 *ino,
			       int *has_inline_data)
{
	struct ext4_iloc iloc;
	int err;

	err = ext4_get_inode_loc(dir, &iloc);
	if (err)
		return err;

	down_read(&EXT4_I(dir)->xattr_sem);
	if (!ext4_has_inline_data(dir)) {
		*has_inline_data = 0;
		goto out;
	}
	*ino = le32_to_cpu(
		((struct ext4_dir_entry_2 *)ext4_raw_inode(&iloc)->i_block)->inode);
	*has_inline_data = 1;
out:
	up_read(&EXT4_I(dir)->xattr_sem);
	brelse(iloc.bh);
	return 0;
}
```

In `ext4_get_parent()`, if `ext4_has_inline_data(dir)`, call `ext4_inline_dir_get_parent()`; if `*has_inline_data` is still set, skip `ext4_find_entry()` and jump directly to `ext4_valid_inum()` and `d_obtain_alias(ext4_iget(...))`. (Do not special-case `".."` inside `ext4_find_inline_entry()`, since `raw_inode->i_block` only holds a 4-byte `inode` field rather than a valid `ext4_dir_entry_2`.)

- **Bonus:** Fixes **both `generic/777` and `generic/477`** (allowing `generic/477` to be removed from `xfstests-bld` `ext4/cfg/adv.exclude`) and fixes NFS export of inline directories. `ext4_get_parent` is already exported via `EXPORT_SYMBOL_FOR_EXT4_TEST(ext4_get_parent)` (`fs/ext4/namei.c:1688`), making a KUnit test straightforward.

---

## Part 2: Linux Kernel (`mm`) Bugs

### 6. `generic/363` on `ext4/1k` (shard `ab`, 4/5) and `ext4/bigalloc_1k` (shard `ak`, 3/5) — `pagecache_isize_extended()` / writeback race leaves polluted sub-page blocks non-zero

#### Observed Failure & Evidence
- **Configs:** `ext4/1k` (`-b 1024`), `ext4/bigalloc_1k` (`-b 1024 -O bigalloc`, `FSX_AVOID="-C -I"`).
- **Artifacts:** `ab/.../363.out.bad{,.rerun0,.rerun1,.rerun3,.rerun4}` (4/5) and `ak/.../363.out.bad{,.rerun0,.rerun1,.rerun4}` (3/5); zero kernel warnings in syslog.
- **7/7 failures share identical invariants:**
  1. An extending operation (`COPY`, `ZERO`, `FALLOC`, or `TRUNCATE UP`) starts past `old_size`, where `old_size` lies in 1 KiB sub-page block 0, 1, or 2 of a 4 KiB page.
  2. `[old_size, round_up(old_size, 1024))` (tail of the old EOF 1 KiB block) **was** properly zeroed by `ext4_block_zero_eof()`.
  3. The first bad offset is **always** `round_up(old_size, 1024)` (e.g. `ab rerun0`: `old_size=0x34030` -> bad at `0x34400`; `ab rerun4`: `0x2e015` -> `0x2e400`; `ak rerun4`: `0x24a17` -> `0x24c00`).
  4. The bad bytes carry the **exact** `testcalls % 256` stamp written by `pollute_eofpage()` (`ltp/fsx.c:1035-1083`) immediately before that extending syscall.
  5. Immediately preceding the extending op are one or more `WRITE` operations; `fsx` enables `dontcache_io = 1` (`RWF_DONTCACHE`) by default (`ltp/fsx.c:209`), and because ext4 advertises `FOP_DONTCACHE` (`fs/ext4/file.c:1081`), `RWF_DONTCACHE` writes kick async bdi writeback on the inode via `filemap_dontcache_kick_writeback()` (`fs/fs-writeback.c:2575-2596`).

#### Root Cause
Commit `52aecaee1c26` (*"mm: zero range of eof folio exposed by inode size extension"*, v6.13) added `if (folio_test_dirty(folio))` in `pagecache_isize_extended()` (`mm/truncate.c:927-933`), assuming that a non-dirty folio must have already been zeroed past EOF by writeback. That assumption is broken because `pagecache_isize_extended()` is called **after `i_size_write()`**:

1. `pollute_eofpage()` `mmap`s the 4 KiB EOF folio (e.g. `0x34000`, `old_size = 0x34030`), writes non-zero bytes to `[0x34030, 0x35000)`, dirtying `bh[0]` (`0x34000..0x343ff`) via `ext4_page_mkwrite()` while leaving `bh[1..3]` (`0x34400..0x34fff`) unmapped, and `munmap()`s it.
2. CPU 0 enters the extending op (`COPY`/`ZERO`/`FALLOC`/`TRUNCATE UP`), calls `ext4_block_zero_eof()` (zeroing only `[0x34030, 0x34400)` and unlocking the folio), and proceeds toward `i_size_write()`.
3. CPU 1's async writeback (`ext4_do_writepages()`) locks folio `0x34000` (without `i_rwsem`; wide window during delalloc block allocation in `mpage_map_and_submit_extent()`).
4. CPU 0 publishes the new `i_size` (`i_size_write(inode, new_size)` in `ext4_da_do_write_end()`, `ext4_alloc_file_blocks()`, `ext4_truncate_up()`, or `ext4_write_end()`), then calls `pagecache_isize_extended()` and blocks on `filemap_lock_folio()` (`mm/truncate.c:911`).
5. CPU 1 runs `mpage_submit_folio()` (`fs/ext4/inode.c:2258-2284`):
   - Line `2264`: `folio_clear_dirty_for_io(folio)` **clears `PG_dirty`**.
   - Line `2278-2280`: `i_size_read()` observes the **already-extended `i_size`**, so `folio_pos + len > size` is **FALSE** -> `len = folio_size(folio)` (`0x1000`).
   - `ext4_bio_write_folio()` (`fs/ext4/page-io.c:500`) skips `folio_zero_segment()` because `len == folio_size(folio)`, submits only mapped `bh[0]`, skips unmapped `bh[1..3]` (`0x34400..0x34fff`) without zeroing them, and unlocks the folio. *(Note: `iomap_writeback_folio()` / `iomap_writeback_handle_eof()` at `fs/iomap/buffered-io.c:1953-2040` has the exact same race.)*
6. CPU 0 acquires the folio lock in `pagecache_isize_extended()` (`mm/truncate.c:919-933`): `folio_mkclean()` returns `0`, **`if (folio_test_dirty(folio))` is FALSE**, and `folio_zero_segment()` is **skipped**. The folio is now clean and uptodate with polluted bytes in `[0x34400, 0x35000)`, which subsequent `READ`/`MAPREAD` returns directly from page cache.

#### Proposed Fix
1. **Primary fix (`mm/truncate.c:pagecache_isize_extended()`, lines `896-937`) — safe for all callers and backportable to stable:**
   - Several callers currently invoke `pagecache_isize_extended()` while holding an active filesystem transaction (`ext4_write_end()`, `ext4_journalled_write_end()`, `btrfs_setsize()`, `nilfs_write_end()` -> `generic_write_end()`), so adding `folio_wait_writeback()` / `folio_wait_stable()` inside `pagecache_isize_extended()` directly risks a `transaction -> writeback` deadlock.
   - At the same time, zeroing `[from, rounded_from)` while `folio_test_writeback(folio)` is set would modify an in-flight BIO block (hazarding DMA / T10-PI / RAID parity). Crucially, `[rounded_from, end)` consists strictly of whole unmapped blocks past `round_up(from, bsize)` that **cannot** be part of any in-flight BIO while `i_rwsem` is held exclusively.
   - Remove the `if (folio_test_dirty(folio))` gate; when `!folio_test_dirty(folio) && folio_test_writeback(folio)`, zero `[rounded_from - folio_pos(folio), end)`, and otherwise zero `[from - folio_pos(folio), end)` (without dirtying a clean folio):
   ```c
	if (!folio_test_dirty(folio) && folio_test_writeback(folio))
		offset = rounded_from - folio_pos(folio);
	else
		offset = from - folio_pos(folio);
	end = min_t(loff_t, to - folio_pos(folio), folio_size(folio));
	folio_zero_segment(folio, offset, end);
   ```
   - `Fixes: 52aecaee1c26 ("mm: zero range of eof folio exposed by inode size extension")`.
2. **Companion ext4 lock-ordering cleanup (`fs/ext4/inode.c`):** Move `pagecache_isize_extended()` outside the active jbd2 handle (immediately after `ext4_journal_stop(handle)`, still under `i_rwsem`) in `ext4_write_end()` (`fs/ext4/inode.c:1646`) and `ext4_journalled_write_end()` (`fs/ext4/inode.c:1763`), matching `ext4_truncate_up()`, `ext4_alloc_file_blocks()`, and `ext4_da_do_write_end()`. Once all transactional callers (`btrfs_setsize()`, `nilfs_write_end()`) are similarly moved outside transactions, `pagecache_isize_extended()` can also safely call `folio_wait_stable(folio)`.
3. **Sibling site (`fs/netfs/misc.c:652`):** `netfs_clear_stale_isize()` copied the `folio_test_dirty()` guard from `pagecache_isize_extended()` (with a comment to keep them in sync) and already calls `folio_wait_writeback()`; drop its `(!exclusive || folio_test_dirty(folio))` gate as well.

---

### 7. `generic/251` on `ext4/64k` (shard `am`, 3/5) — Order-4 folio allocation failure (`ENOMEM`) under fragmentation with >5.5 GiB clean file cache

#### Observed Failure & Evidence
- **Config:** `EXT_MKFS_OPTIONS="-b 65536"`, `EXT_MOUNT_OPTIONS="-o block_validity"`; 2 vCPUs, ~6.43 GiB managed RAM (`DMA32` 3,018 MiB, `Normal` 3,550 MiB), 0 swap.
- **Artifacts:** `am/ext4/results-64k/generic/251.out.bad.rerun{0,1,3}` (`md5sum: ...: Cannot allocate memory` -> checksum diff) and `am/syslog:5704-5759, 5775-5831, 5863-5919`:
  ```
  md5sum: page allocation failure: order:4, mode:0x140cca(GFP_HIGHUSER_MOVABLE|__GFP_COMP), nodemask=(null),cpuset=/,mems_allowed=0
  ...
   warn_alloc.cold+0x4a/0x5e
   ? try_to_compact_pages+0x132/0x2c0
   __alloc_pages_slowpath.constprop.0+0x985/0xf40
   __alloc_frozen_pages_noprof+0x38c/0x410
   alloc_pages_mpol+0xbc/0x180
   folio_alloc_noprof+0x45/0xb0
   filemap_get_pages+0x34f/0x470
   filemap_read+0x108/0x410
   vfs_read+0x296/0x360
  ```
- **Memory state at failure (`Mem-Info`):** No memory or slab leak (`slab_unreclaimable` ~52 MiB; `meminfo.after` returns to ~5.90 GiB `MemAvailable`). At the instant of failure, `active_file + inactive_file` held **~6.0 GiB of clean reclaimable 64 KiB pagecache** (`dirty` 140–286 MiB, `all_unreclaimable? no`), while:
  - **Zone Normal** had 71.8–126.1 MiB free (well above `high` watermark 54.9 MiB) fragmented into orders 0–3 (`0*64kB` in rerun1, `fragindex = 775 > 500`).
  - **Zone DMA32** had abundant 64 KiB–2 MiB blocks (`27*64kB 25*128kB 21*256kB ...`) but failed watermark checks against `min (30,844 kB) + lowmem_reserve[Normal] (13,864 kB) = 44,708 kB` after subtracting `__zone_watermark_unusable_free` (60 kB for order 4) — e.g. `44768 - 60 = 44708 <= 44708` (missed by 1 page!).

#### Root Cause
On x86_64 (`PAGE_SIZE = 4096`), `ext4/64k` sets `sbi->s_min_folio_order = get_order(65536) = 4` (`fs/ext4/super.c:5338`, `fs/ext4/inode.c:6302`), which **exceeds `PAGE_ALLOC_COSTLY_ORDER` (3)** (`include/linux/mmzone.h:63`). Unlike opportunistic large folios (`order > min_order`), a `min_order` allocation has **no smaller-order fallback**, yet `mm` treats it as an opportunistic costly allocation:

1. **Readahead bails without reclaim/compaction (`mm/filemap.c:2743`, `mm/page_alloc.c:4818`):** `readahead_gfp_mask()` adds `__GFP_NORETRY | __GFP_NOWARN`, and commit `0e05a469c294` strips `__GFP_DIRECT_RECLAIM` for costly `__GFP_NORETRY` allocations.
2. **Mandatory `min_order` fallback lacks `__GFP_RETRY_MAYFAIL` (`mm/filemap.c:2659`):** `filemap_create_folio()` calls `filemap_alloc_folio(mapping_gfp_mask(mapping), min_order, NULL)` (`0x140cca`, no `__GFP_RETRY_MAYFAIL`). The other two mandatory `min_order` pagecache sites — `__filemap_get_folio_mpol()` (`mm/filemap.c:2045-2047` when `order == min_order`) and `do_read_cache_folio()` (`mm/filemap.c:4152`) — have the same omission.
3. **Compounding `PAGE_ALLOC_COSTLY_ORDER` walls in `__alloc_pages_slowpath()` (`mm/page_alloc.c:4793`):**
   - **Pass 1 (`compact_first = true`):** Only runs `COMPACT_PRIO_ASYNC` compaction; fails.
   - **Pass 2 direct reclaim skips Zone Normal (`mm/vmscan.c:6575-6602, 6681-6686`):** For `sc->order > PAGE_ALLOC_COSTLY_ORDER`, `shrink_zones()` checks `compaction_ready(zone, sc)`. Because Normal has 71.8–126.1 MiB free (> `high + compact_gap + (low - min) = 64.1 MiB`), `compaction_ready()` returns `true` and **direct reclaim skips Normal without reclaiming a single folio** — even though reclaiming even **one** clean order-4 folio from Normal's 6 GiB LRU would immediately yield a free order-4 block!
   - **Pass 2 direct compaction skips deferred zones (`mm/compaction.c:2857-2897`):** `COMPACT_PRIO_SYNC_LIGHT` fails on a single pass and calls `defer_compaction(zone, 4)`, causing subsequent calls to skip Normal. Because `compaction_ready()` does **not** check `compaction_deferred()`, reclaim says "go compact" while compaction says "deferred".
   - **Immediate bailout (`mm/page_alloc.c:5027-5029`):**
     ```c
     if (costly_order && (!can_compact || !(gfp_mask & __GFP_RETRY_MAYFAIL)))
         goto nopage;
     ```
     Without `__GFP_RETRY_MAYFAIL`, `__alloc_pages_slowpath()` gives up after a single pass without calling `should_reclaim_retry()` or `should_compact_retry()` and returns `-ENOMEM` to `md5sum`.

#### Proposed Fixes & Mitigations
1. **Kernel Phase 1 (`mm/filemap.c`):** Add a helper applied to mandatory `min_order` allocations (when `order == min_order && min_order > PAGE_ALLOC_COSTLY_ORDER && (gfp & __GFP_DIRECT_RECLAIM) && !(gfp & __GFP_NORETRY)`) that ORs `__GFP_RETRY_MAYFAIL` at:
   - `filemap_create_folio()` (`mm/filemap.c:2659`)
   - `__filemap_get_folio_mpol()` (`mm/filemap.c:2045-2047`, `else` branch of `if (order > min_order)`)
   - `do_read_cache_folio()` (`mm/filemap.c:4152`)
   (Do *not* put `__GFP_RETRY_MAYFAIL` into `mapping->gfp_mask`, which would conflict with `readahead_gfp_mask()`'s `__GFP_NORETRY` and miss `filemap_fault()` / `do_read_cache_folio()`.)
2. **Kernel Phase 2 (`mm/vmscan.c`, `mm/page_alloc.c`):**
   - In `compaction_ready()` (`mm/vmscan.c:6575`), return `false` when `compaction_deferred(zone, sc->order)` is true so direct reclaim actually reclaims clean order-4 folios from Zone Normal instead of deferring to a skipped compactor.
   - In `should_compact_retry()` (`mm/page_alloc.c:4315`), allow costly `__GFP_RETRY_MAYFAIL` allocations to escalate `compact_priority` all the way to `COMPACT_PRIO_SYNC_FULL` (bypassing `compaction_deferred()` and skip hints) rather than capping at `MIN_COMPACT_COSTLY_PRIORITY` (`COMPACT_PRIO_SYNC_LIGHT`).
   - *(Alternative upstream MM option: raising `PAGE_ALLOC_COSTLY_ORDER` from 3 to 4 to natively cover 64 KiB LBS on 4 KiB pages, though broader slab/OOM impact makes targeted `filemap.c`/`vmscan.c`/`compaction` fixes less controversial.)*
3. **Short-term VM mitigation (workaround only):** Test `vm.defrag_mode=1` or higher `vm.compaction_proactiveness` (e.g. `50`) on `ext4/64k` test VMs.

---

## Part 3: `e2fsprogs` Bug

### 8. `generic/757` on `ext4/adv` (shard `ag`, 5/5) — `e2fsck` fast-commit replay uses stale pre-JBD2 `ctx->fs` and corrupts primary superblock checksum

#### Observed Failure & Evidence
- **Config:** `EXT_MKFS_OPTIONS="-O inline_data,fast_commit"`, `EXT_MOUNT_OPTIONS="-o block_validity"`. (Reproduces on pure `fast_commit` without `inline_data`.)
- **Artifacts:** `ag/ext4/results-adv/generic/757.out.bad` and `757.full`:
  ```
  /usr/sbin/e2fsck: Superblock checksum does not match superblock while trying to re-open /dev/mapper/thin-vol.757
  _check_generic_filesystem: filesystem on /dev/mapper/thin-vol.757 is inconsistent
  ```
- `757.full` shows `dm-log-writes` replay passed at FUA entries `984` (mount SB), `1067/1068` (JBD2 txn 1), `1104/1105` (JBD2 txn 2), and `1148/1149` (FC block 1 at sector `4587536`, written before FC block 0 at `4587528` flushed from the block plug, so `ext4_fc_replay_scan()` skipped FC replay), then **failed immediately at entry `1201`** (the very first replay point where both FC `HEAD` at sector `4587528` and FC `TAIL` at `4587536` were on disk and `e2fsck` actually executed `ext4_fc_replay()`).
- Present in both the appliance's `e2fsck 1.47.2` and current `e2fsprogs` `HEAD` (`2080baa6`).

#### Root Cause
1. For ext4, `tests/generic/757` does not mount before `_dmthin_check_fs`. `_check_generic_filesystem()` (`xfstests-dev/common/rc:3684`) runs `e2fsck -E journal_only -p` followed by `fsck -t ext4 -nf`.
2. `e2fsck -E journal_only -p` opens the fs (`ext2fs_open2()`, `lib/ext2fs/openfs.c:237-242,461`), caching the **pre-journal-replay** primary superblock (from entry `984`, with `s_last_mounted == ""`) into **both** `ctx->fs->super` and `ctx->fs->orig_super`, and caching the pre-journal-replay primary GDT (with `EXT2_BG_BLOCK_UNINIT`/`EXT2_BG_INODE_UNINIT` still set from mkfs) into `ctx->fs->group_desc`. `e2fsck/unix.c:1672` also sets `EXT2_FLAG_MASTER_SB_ONLY`.
3. `e2fsck_run_ext3_journal()` (`e2fsck/journal.c:1997`) runs `recover_ext3_journal()` -> `jbd2_journal_recover()` -> `do_one_pass(PASS_REPLAY)`. Regular JBD2 replay writes txns 1 & 2 directly to disk via `io_channel_write_blk64()` — including block 0 (primary superblock updated by `ext4_sample_last_mounted()` on first `fio` open with `s_last_mounted = "/xt-vdc"` and matching `s_checksum`), block 1 (updated GDT for groups 0–8), and allocation bitmaps.
4. For regular journals, `e2fsck` reloads `ctx->fs` *after* `recover_ext3_journal()` returns (`e2fsck/journal.c:2018-2033`). **However, `ext4_fc_replay()` (`e2fsck/journal.c:1105-1216`) runs inside `do_one_pass(PASS_REPLAY)` *before* `ctx->fs` is reloaded**, while `ctx->fs->super`, `ctx->fs->orig_super`, and `ctx->fs->group_desc` are all stale:
   - `ext2fs_read_bitmaps(ctx->fs)` (`journal.c:1132`) sees stale `EXT2_BG_*_UNINIT` flags in `group_desc` and zeroes groups instead of reading their JBD2-replayed bitmaps (`lib/ext2fs/rw_bitmaps.c:370-374,407-411`).
   - `ext4_fc_replay()` modifies `s_state` and calls **`ext2fs_flush(ctx->fs)`** (`journal.c:1147` and `1216`).
   - Inside `ext2fs_flush2()` (`lib/ext2fs/closefs.c:398-446`):
     1. Computes `s_checksum` over the **stale `ctx->fs->super`** (where `s_last_mounted == ""`).
     2. Calls **`write_primary_superblock()` (`lib/ext2fs/closefs.c:192-233`)**, which diffs `fs->super` against `fs->orig_super` 16 bits at a time (`if (old_super[check_idx] == new_super[check_idx]) continue;`) and writes only changed words via `unix_write_byte()`.
     3. Because **both** `fs->orig_super->s_last_mounted` and `fs->super->s_last_mounted` are `""`, `write_primary_superblock()` **skips writing `s_last_mounted`** — leaving JBD2-replayed `"/xt-vdc"` on disk while overwriting `s_wtime`, `s_state`, `s_free_blocks_count`, and **`s_checksum` (computed for `s_last_mounted == ""`)**!
5. `e2fsck_run_ext3_journal()` (`e2fsck/journal.c:2031-2038`) then re-opens the fs, fails `ext2fs_superblock_csum_verify()` (`Superblock checksum does not match superblock while trying to re-open`), and aborts without clearing `NEEDS_RECOVERY`. The subsequent `fsck -t ext4 -nf` falls back to the untouched backup superblock (block 32768), which clears `EXT2_BG_*_UNINIT` (`lib/ext2fs/openfs.c:513-525`) and triggers all the Pass 5 free-count and bitmap-checksum errors in `757.full`.

#### Proposed Fix
Fix strictly inside `e2fsprogs/e2fsck/journal.c` (leaving kernel-shared `e2fsck/recovery.c` untouched):
- At the start of `PASS_REPLAY` in `ext4_fc_replay()` (`e2fsck/journal.c:1127-1136`, immediately before `ext2fs_read_bitmaps(ctx->fs)`), call a new helper `e2fsck_fc_reload_fs(e2fsck_t ctx)` that refreshes `ctx->fs` **in-place** from `ctx->fs->io` (without closing `ctx->fs->io`, which is shared with `ctx->journal_io` and `journal->j_sb_buffer->b_io` for internal journals):
  1. `io_channel_flush(ctx->fs->io)` so all regular JBD2 replay writes are visible.
  2. Re-read the primary superblock (`SUPERBLOCK_OFFSET`, `SUPERBLOCK_SIZE`) from `ctx->fs->io` into `ctx->fs->super` (with `ext2fs_swap_super()` on big-endian), copy it to `ctx->fs->orig_super`, and refresh `ctx->fs->csum_seed` via `ext2fs_init_csum_seed(ctx->fs)`.
  3. Re-read all group descriptor blocks from `ctx->fs->io` into `ctx->fs->group_desc` (with `ext2fs_swap_group_desc2()` on big-endian, matching `lib/ext2fs/openfs.c:455-505`), and free any cached bitmaps or `ctx->fs->icache`.
  4. Proceed with `ext2fs_read_bitmaps(ctx->fs)` and normal FC tag replay.
- Rebuild/update `e2fsprogs` in the `xfstests-bld` test appliance image (currently `1.47.2`).

---

## Part 4: `quota-tools` & `xfstests-bld` Appliance Bug

### 9. `generic/234` on `ext4/adv` (shard `ag`, flaky 1/5) — `setquota` TOCTOU race against `systemd-logind` unmounting `/run/user/31415`

#### Observed Failure & Evidence
- **Artifacts:** `ag/ext4/results-adv/generic/234.out.bad.rerun0` (reruns 1–4 passed):
  ```
  setquota: Unable to get a filedescriptor from mountpoint: /run/user/31415: No such file or directory
  ```
  (printed 6 times during `rerun0`).
- **Exact timeline from `ag/syslog`:**
  - `22:50:31.726`–`22:50:33.666` (`ag/syslog:5604-5605`): Immediately preceding test **`generic/233`** runs `_su fsgqa` (UID `31415`) -> `session-c74.scope` starts and closes.
  - `22:50:35.098` (`ag/syslog:5616`): `generic/234` `rerun0` starts, running 5 parallel loops × 2,000 = 10,000 `setquota ... /xt-vdc` invocations over ~12 s.
  - `22:50:43.756`–`22:50:43.970` (`ag/syslog:5624-5643`), **~10.09 s** after `session-c74.scope` closed (`systemd-logind`'s default `UserStopDelaySec=10s`): `systemd[1]` stops `user@31415.service` and `user-runtime-dir@31415.service`, unmounting and removing `/run/user/31415`.
  - Because `generic/234` never invokes `su`/`fsgqa`, `/run/user/31415` was gone for reruns 1–4, so all four passed.

#### Root Cause
1. In `quota-tools` (`v4.05-79-gb4a31bc`, which includes Ted's diagnostic commit `b4a31bc` adding `strerror(errno)` to `quotasys.c:442`):
   - Even when `setquota` is given a single explicit mountpoint (`/xt-vdc`), `create_handle_list()` -> `init_mounts_scan()` (`quotasys.c:1257-1261`) calls **`cache_mnt_table(flags)` unconditionally BEFORE filtering to requested `dirs[]`**.
   - `cache_mnt_table()` (`quotasys.c:1007-1087`) reads `/etc/mtab` (`-> /proc/self/mounts`) and calls `hasquota()` **3 times** (`USRQUOTA`, `GRPQUOTA`, `PRJQUOTA`) on **every mounted filesystem on the host**.
   - `hasquota()` (`quotasys.c:602-604`, from upstream commit `00534e7` *"Enable support for tmpfs quotas"*) **unconditionally probes every `tmpfs` mount** via `hasvfsmetaquota(NULL, mnt, type, flags)` without checking whether `usrquota`/`grpquota` mount options are present (even though `mm/shmem.c:5163-5166` always emits them when enabled and tmpfs has no `PRJQUOTA`).
   - `hasvfsmetaquota()` -> `do_quotactl()` (`quotasys.c:434-449`) calls `open(mnt, O_DIRECTORY | O_PATH)`. Unlike block-device `quotactl()` (which fails silently), `do_quotactl()` prints `errstr("Unable to get a filedescriptor from mountpoint: ...")` directly inside the low-level syscall wrapper when `open()` fails.
   - **TOCTOU race:** 2 of the 5 concurrent `setquota` processes buffered `/run/user/31415` from `/proc/mounts` microseconds before `systemd-user-runtime-dir` unmounted and `rmdir()`'d it; each made 3 `hasquota()` calls -> **2 × 3 = 6** stderr lines.
2. In the `xfstests-bld` Debian Trixie appliance, `/etc/pam.d/su` uses default `@include common-session` -> `pam_systemd.so`, so every `_su $qa_user` spawns a transient `/run/user/<uid>` tmpfs + `systemd --user` instance (~380 ms cold start) and asynchronously tears it down 10 s later.

#### Proposed Fixes
1. **`quota-tools` upstream fix (`quotasys.c` — primary root fix):**
   - In `do_quotactl()` (`quotasys.c:434-449`), remove `errstr()` so it matches `quotactl(2)` semantics by silently returning `-1` with `errno` set (move user-facing error reporting to callers operating on selected mounts; this also fixes non-root `quota` probing mode-`0700` `/run/user/<uid>` dirs).
   - In `hasquota()` (`quotasys.c:602-604`), gate `MNTTYPE_TMPFS` probing on mount options before calling `hasvfsmetaquota()`:
     ```c
     if (!strcmp(mnt->mnt_type, MNTTYPE_TMPFS)) {
         if ((type == USRQUOTA && hasmntopt(mnt, MNTOPT_USRQUOTA)) ||
             (type == GRPQUOTA && hasmntopt(mnt, MNTOPT_GRPQUOTA)))
             return hasvfsmetaquota(NULL, mnt, type, flags);
         return QF_ERROR;
     }
     ```
   - *(Optional deeper cleanup)*: Skip probing unrelated mountpoints in `init_mounts_scan()` when `dcnt > 0`.
2. **`xfstests-bld` appliance fix (defense-in-depth + faster runs):**
   - Switch `/etc/pam.d/su` (and `su-l`) in `test-appliance/files/etc/pam.d/` (or `gen-image` / `gce-xfstests-bld.sh`) from `@include common-session` to `@include common-session-noninteractive` so `_su $qa_user` does not invoke `pam_systemd.so` or create/destroy `/run/user/<uid>` tmpfs mounts (also saves ~0.4 s per cold user switch across `fsgqa`, `fsgqa2`, and `www-data`).

---

## Part 5: `xfstests` & `xfstests-bld` Configuration Bugs

### 10. `generic/563` on `ext4/ext3` (shard `ac`, 5/5) — Stale read tolerance after `iosize` doubled + `cfg/ext3` missing `-b 4096`

#### Observed Failure & Evidence
- **Artifacts:** `ac/ext4/results-ext3/generic/563.out.bad` & `563.full`:
  ```
  write -> read/write
  read has value of 66560
  read is NOT in range -33792 .. 33792
  ```
- `563.full` shows `16 MiB, 16384 ops` for `pwrite -b $blksize` -> `blksize = 1024` (vs `4096 ops` on `ext4/4k`).

#### Root Cause
Three interacting changes:
1. **Stale hardcoded tolerance (`xfstests-dev` commit `f5822b2bced6`):** Commit `69db2233f357` added the `33792`-byte read tolerance at `tests/generic/563:141` when `iosize` was **8 MiB** (`12` direct + `256` single-indirect [1 blk] + `ceil((8192-268)/256) = 31` double-indirect leaves + 1 root = `33 × 1024 = 33792` bytes). Commit `f5822b2bced6` (*"generic/563: Increase the iosize to cover for btrfs higher node sizes"*) doubled `iosize` to **16 MiB** (`tests/generic/563:46`) without updating line 141. At 16 MiB on a 1 KiB indirect-mapped file: `16384 - 12 - 256 = 16116` -> `ceil(16116 / 256) = 63` leaves + 1 double-indirect root + 1 single-indirect = **`65 × 1024 = 66560` bytes** (exact match).
2. **64 MiB loop device (`xfstests-dev` commit `83760720b81e`) + `cfg/ext3` omitting `-b 4096`:** Commit `83760720b81e` shrank `loop_dev` from 5 GiB to `4 × iosize = 64 MiB` (`loop0: 131072 sectors` in `ac/syslog`). Per `/etc/mke2fs.conf`, filesystems `3 MiB <= size < 512 MiB` use the `small` profile (`blocksize = 1024`) unless `-b` is passed. `xfstests-bld`'s `ext4/cfg/ext3` advertises `TESTNAME="Ext4 4k block emulating ext3"` but omits `-b 4096`, silently formatting the loop device with 1 KiB blocks.
3. **Why `ext4/1k`, `ext4/ext3conv`, and `ext4/adv` passed despite also using 1 KiB blocks:** All three enable `extents`; a contiguous 16 MiB file fits in the inode's inline extent tree root (`eh_max = 4`), requiring 0 external metadata reads during overwrite. On `^extents` (`ext4/ext3`), `reset()` unmounts/remounts (evicting indirect blocks), so scenario 2's `pwrite` synchronously reads all 65 indirect blocks via `ext4_get_branch()` (`fs/ext4/indirect.c:173`), charging `66560` bytes to `$seq-cg`.

#### Proposed Fixes (Both Recommended)
1. **`xfstests-dev/tests/generic/563:137-141`:** Update the scenario-2 read tolerance from `33792` to `66560` and update the comment (`Fixes: f5822b2bced6 ("generic/563: Increase the iosize to cover for btrfs higher node sizes")`). Needed regardless of `cfg/ext3` because `generic/563` also runs on 1k/2k ext2/ext3.
2. **`xfstests-bld` (`test-appliance/files/root/fs/ext4/cfg/ext3`, plus `ext3conv`, `inline`, `metacsum`):** Add `-b 4096` to `EXT_MKFS_OPTIONS` for configs whose `TESTNAME` explicitly targets 4 KiB blocks so `< 512 MiB` test filesystems do not silently fall back to 1 KiB blocks.

---

### 11. `generic/791` on `ext4/64k` (shard `am`, 5/5) — `xfs_io pwrite` defaults to 4 KiB on non-XFS, causing partial-block RMW `-EIO`

#### Observed Failure & Evidence
- **Config:** `EXT_MKFS_OPTIONS="-b 65536"`, `EXT_MOUNT_OPTIONS="-o block_validity"`.
- **Artifacts:** `am/ext4/results-64k/generic/791.out.bad` vs `tests/generic/791.out`:
  ```diff
   Try buffered write
  -fsync: Input/output error
  +pwrite: Input/output error
  ```
- `am/.../791.full` shows `256 KiB, 64 ops` (64 × 4 KiB writes), and both `FAN_FS_ERROR` events still fired normally (from `iomap_dio_complete()` during direct I/O).

#### Root Cause
1. In `xfsprogs-dev/io/pwrite.c:286-287` and `io/init.c:30-42`, `xfs_io` sets the default `pwrite` buffer size to `file->geom.blocksize` for XFS, but hardcodes **`4096` bytes** for all non-XFS filesystems (`IO_FOREIGN`).
2. `tests/generic/791` line 158 runs `$XFS_IO_PROG -c "pwrite -S 0x58 0 $((4 * file_blksz))" -c fsync $victim` **without `-b`**.
3. On `ext4/64k`, `file_blksz = 65536`. Earlier buffered/direct reads on block 2 (offset `128K..192K`, bad sector `8257793`) failed with `-EIO`, leaving block 2's 64 KiB folio non-uptodate.
4. On the 33rd 4 KiB `pwrite()` call (`pos = 131072`, `len = 4096`), `ext4_da_write_begin()` -> `ext4_block_write_begin()` (`fs/ext4/inode.c:1423-1437`) sees `!buffer_uptodate(bh)` and **`block_end (65536) > to (4096)`** (a sub-block write), performs a synchronous read-modify-write via `ext4_read_bh_lock()` + `wait_on_buffer()`, hits the dm-error sector, and returns **`-EIO` directly from `pwrite()`** before dirtying the folio (so `-c fsync` then succeeds). *(The same synchronous RMW occurs under `-o buffered_iomap` in `__iomap_write_begin()` at `fs/iomap/buffered-io.c:895-943`.)*

#### Proposed Fix (`xfstests-dev/tests/generic/791`)
Pass **`-b $file_blksz`** to `pwrite` on lines 74, 154, 158, 200, 204 (and optionally to `pread` on lines 146, 150, 192, 196 so non-XFS matches XFS's `file->geom.blocksize` behavior):
- Full-block buffered overwrites (`from = 0, to = 65536`) skip RMW in both `ext4_block_write_begin()` and `__iomap_write_begin()`, dirtying block 2 in page cache so `-c fsync` triggers the expected `fsync: Input/output error`.
- **Caution:** Do **not** pass `-b $((4 * file_blksz))` to `pread` (lines 146/192): a single 4-block buffered `pread()` hitting `-EIO` on block 2 returns a short read (`2 * file_blksz`), causing `xfs_io`'s `read_forward()` (`xfsprogs-dev/io/pread.c:353`) to `break` silently without printing `pread: Input/output error`. `-b $file_blksz` avoids this across `1k`, `4k`, and `64k`.

---

## Additional Latent Bugs Discovered During Investigation

These did not directly cause the test failures above, but were uncovered in the logs/code audit and merit follow-up fixes:

1. **Secondary `data=journal` + `mmap` race (`fs/ext4/super.c:594`, `ext4_journalled_writepage_needs_redirty()`):**
   - During Phase 2 of JBD2 commit, `ext4_journalled_submit_inode_data_buffers()` calls `writeback_iter()` (clearing `PG_dirty`) and only redirties if `buffer_dirty(bh) || (jh && (jh->b_transaction != trans || jh->b_next_transaction))`. It was never updated for commit `265e72efa99f` (*"ext4: Keep pages with journalled data dirty"*): between Phase 2 and Phase 6, a folio with `BH_JBDDirty` buffers on `trans` temporarily lacks `PG_dirty`. A concurrent `filemap_write_and_wait_range()` can hit `!mapping_tagged(mapping, PAGECACHE_TAG_DIRTY)` at `fs/ext4/inode.c:2992`, skip `ext4_fc_commit()`, and let `truncate_pagecache()` call `set_buffer_freed(bh)` on the committing buffer — silently dropping `MAPWRITE` data.
   - **Fix:** Add `|| (buffer_jbd(bh) && buffer_jbddirty(bh))` to the condition at `fs/ext4/super.c:594-597`, matching `ext4_bio_write_folio()` (`fs/ext4/page-io.c:530-531`).
2. **ext4 mballoc PA accounting error on `ext4/64k` (`am/syslog:5927-5928`):**
   - Logged during `generic/251` rerun3 unmount (~5 s *after* the `md5sum` `ENOMEM` aborted the test):
     ```
     EXT4-fs (dm-1): pa 00000000b531e84c: logic 32, phys. 76696, len 32
     EXT4-fs error (device dm-1): ext4_mb_release_inode_pa:5464: group 1, free 29, pa_free 27
     ```
   - Indicates a separate ext4 mballoc inode-PA accounting mismatch under concurrent `fstrim` + buffered writes / abrupt teardown on 64 KiB blocksize worth investigating independently.
3. **`tests/generic/127` shared `$tmp.output` harness race (`xfstests-dev/tests/generic/127:34,47,61,75`):**
   - All 6 backgrounded `fsx` subshells redirect stdout/stderr to the same `$tmp.output` file, interleaving and overwriting failure logs when multiple `fsx` instances run concurrently. Fix by using per-process files (`$tmp.lite_nommap.out`, `$tmp.lite_mmap.out`, `$tmp.$1.out`).

---

## Action Plan by Repository

| Repository | Fixes |
|---|---|
| **Linux kernel (`fs/ext4`)** | 1. `fs/ext4/inode.c:1327`: call `ext4_update_inode_fsync_trans(handle, inode, 1)` in `ext4_dirty_journalled_data()` (`generic/127`) + KUnit test.<br>2. `fs/ext4/super.c:594`: preserve `PG_dirty` for `BH_JBDDirty` in `ext4_journalled_writepage_needs_redirty()` (latent `data=journal` + `mmap` race).<br>3. `fs/ext4/extents.c:5792,5896`: call `ext4_block_zero_eof()` for `IS_DAX(inode)` after `truncate_pagecache()` in `ext4_collapse_range()` and `ext4_insert_range()` (`generic/363` DAX).<br>4. `fs/ext4/mballoc.c:4324`: set `ac->ac_orig_goal_len = ac->ac_g_ex.fe_len;` in `ext4_mb_normalize_group_request()` (`generic/791` `ext3`/`ext3conv`) + KUnit test.<br>5. `fs/ext4/fast_commit.c:1107,1944` & `fs/ext4/fsync.c:107`: reject `i_nlink == 0` / `i_links_count == 0` in `ext4_fc_snapshot_inode()` with `-ECANCELED`, fast-path `ext4_fsync_journal()`, and harden `ext4_fc_replay_inode()` (`generic/764`).<br>6. `fs/ext4/inline.c` & `fs/ext4/namei.c:1666`: add `ext4_inline_dir_get_parent()` under `xattr_sem` for `ext4_get_parent()` (`generic/777` & `generic/477`) + KUnit test.<br>7. `fs/ext4/inode.c:1646,1763`: move `pagecache_isize_extended()` after `ext4_journal_stop()` in `ext4_write_end()` / `ext4_journalled_write_end()` (lock-order hardening).<br>8. *(Follow-up)* Investigate `ext4_mb_release_inode_pa:5464` PA mismatch seen on `ext4/64k` under `fstrim`. |
| **Linux kernel (`mm` / `netfs`)** | 1. `mm/truncate.c:927`: remove `if (folio_test_dirty(folio))` gate in `pagecache_isize_extended()`, starting at `rounded_from` when `!dirty && writeback` (`generic/363` `1k`/`bigalloc_1k`); sync `fs/netfs/misc.c:652`.<br>2. `mm/filemap.c:2045,2659,4152`: add `__GFP_RETRY_MAYFAIL` for mandatory `min_order > PAGE_ALLOC_COSTLY_ORDER` folio allocations (`generic/251` `64k`).<br>3. `mm/vmscan.c:6575` & `mm/page_alloc.c:4315`: return `false` in `compaction_ready()` when `compaction_deferred()` and allow `COMPACT_PRIO_SYNC_FULL` retry escalation for costly `__GFP_RETRY_MAYFAIL`. |
| **`e2fsprogs`** | 1. `e2fsck/journal.c:1127`: refresh `ctx->fs` (`super`, `orig_super`, `csum_seed`, `group_desc`, bitmaps/icache) in-place from `ctx->fs->io` at the start of `PASS_REPLAY` in `ext4_fc_replay()` (`generic/757`), then rebuild appliance `e2fsprogs`. |
| **`quota-tools`** | 1. `quotasys.c:442,602`: remove `errstr()` from `do_quotactl()` and check `usrquota`/`grpquota` mount options before probing `tmpfs` in `hasquota()` (`generic/234`). |
| **`xfstests`** | 1. `tests/generic/563:141`: update scenario-2 read tolerance `33792` -> `66560`.<br>2. `tests/generic/791`: pass `-b $file_blksz` to `pwrite` (and optionally `pread`) on lines 74, 146, 150, 154, 158, 192, 196, 200, 204.<br>3. `tests/generic/127`: give each backgrounded `fsx` process its own `$tmp.*.out` file. |
| **`xfstests-bld`** | 1. `test-appliance/files/root/fs/ext4/cfg/{ext3,ext3conv,inline,metacsum}`: add `-b 4096` to `EXT_MKFS_OPTIONS`.<br>2. `test-appliance`: switch `/etc/pam.d/su` (`su-l`) to `@include common-session-noninteractive` to eliminate `pam_systemd` `/run/user/<uid>` churn.<br>3. Once kernel `ext4_get_parent()` inline-dir fix lands, remove `generic/477` from `ext4/cfg/adv.exclude`. |
