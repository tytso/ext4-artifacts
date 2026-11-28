# generic/363 on ext4/1k and ext4/bigalloc_1k (agent eof1k)

Kernel under test: `3ccf65b9a77a` ("base").  Work area `W=/tmp/ext4-triage/eof1k/`;
raw outputs in `W/results/`.  Status: complete (last update 13:12Z).

**Short version.**  Kernel bug, in `pagecache_isize_extended()`
(mm/truncate.c), present since v6.13 and in plain v7.3; not a regression of the
dev branch.  When a file is extended, the part of the old EOF folio beyond the
EOF block is zeroed only if the folio is dirty.  Writeback that runs between
the i_size update and that check samples the new i_size, zeroes nothing and
cleans the folio, so the bytes fsx stored there through mmap survive.  fsx's
`RWF_DONTCACHE` writes provide the concurrent writeback (they wake the flusher
since v7.2).  Fix: `W/fix.patch` (zero regardless of the dirty flag, and
redirty the folio when it was clean but not zero).  A second, unrelated
failure of the same test showed up during validation and is analysed
separately in section 5 (truncate racing with the unwritten-extent conversion
of folios that writeback did not submit; false "potential data loss" error
that now reaches user space).

## 1. Symptom (GCE artifacts)

`results-ltm-20261125221427/ab/ext4/results-1k/generic/363.out.bad*` and
`.../ak/ext4/results-bigalloc_1k/generic/363.out.bad*`: every failure is

```
READ BAD DATA: offset = 0x328f0, size = 0xc4d9, fname = /xt-vdd/junk
OFFSET      GOOD    BAD     RANGE
0x34400     0x0000  0x3d65  0x0
operation# (mod 256) for the bad data may be 61
```

GOOD is always 0 and the first bad offset is always a 1k block boundary inside
a 4k page.  Matching each failure with the fsx op log in `363.full*` (old EOF
= file size before the op whose number is encoded in the bad data):

| run | old EOF | first bad byte | op that extended the file | op before it |
|---|---|---|---|---|
| 1k rerun0 | 0x34030 | 0x34400 | COPY to 0x36803..0x3edc8 | WRITE 0x2a862..0x3402f HOLE |
| 1k rerun1 | 0x3228d | 0x32400 | ZERO 0x3acf4..0x3b0ca | WRITE 0x2fd8d..0x3228c HOLE |
| 1k rerun3 | 0x20ae0 | 0x20c00 | FALLOC 0x25e13..0x2b8d9 EXTENDING | WRITE 0x1a6ec..0x20adf EXTEND |
| 1k rerun4 | (not traced back) | 0x2e400 | COPY to 0x2f01d..0x3703a | SKIPPED |
| bigalloc_1k rerun0 | 0x1771d | 0x17800 | COPY to 0x1ba30..0x24523 | WRITE 0x153ee..0x1771c HOLE |
| bigalloc_1k rerun1 | 0x275fc | 0x27800 | ZERO 0x370b5..0x3ffff | WRITE 0x232b5..0x275fb HOLE |
| bigalloc_1k rerun4 | 0x24a17 | 0x24c00 | TRUNCATE UP 0x24a17 -> 0x2d5f5 | SKIPPED |

In every case fsx's EOF pollution (`pollute_eofpage()`, `ltp/fsx.c:1035`: mmap
the EOF page, store garbage from EOF to the end of the page, munmap, then do
the size-extending op) was cleared in the EOF *block* but survived in the
following blocks of the same page, which the extension then exposed.  In 5 of
7 cases the op right before the failing one is a `WRITE` that ends exactly at
the old EOF.  fsx logs its `write_dontcache` op (`pwritev2(RWF_DONTCACHE)`,
on by default, `dontcache_io = 1` at `ltp/fsx.c:209`) as plain `WRITE`
(`ltp/fsx.c:439`), so the log cannot tell which of these were dontcache writes.

`363.out.bad` and `363.out.bad.rerun4` in `ab` are byte-identical, i.e.
`363.out.bad` is a copy of the last rerun.  On 1k rerun0, 1, 3, 4 failed and
rerun2 passed.

## 2. Reproduction

All with 2 CPUs and `-r 7680`.  The host was heavily loaded by other builds
and VMs the whole time, and the hit rate moved with the load.

The test itself,
`VMROOT=$W /tmp/ext4-triage/runvm.sh <vm> <bzImage> -r 7680 -c ext4/1k -C 10 generic/363`:

| kernel | config | runs | READ BAD DATA failures | file |
|---|---|---|---|---|
| base | ext4/1k | 8 (VM killed in run 9 by my mistake) | 3 (first bad 0xa400, 0xa400, 0x3c400) | `run-base-1k.log` |
| base | ext4/1k | 10 | 7 | `run-base-1k-2.log` |
| base | ext4/bigalloc_1k | 10 | 0 | `run-base-bigalloc1k.log` |
| plain v7.3 (same config) | ext4/1k | 10 | 5 (0x1bc00, 0x1c800, 0x24c00, 0x36c00, 0x9400) | `run-v73-1k.log` |

So ext4/1k reproduces locally (10 of 18 on base).  I did **not** reproduce the
bigalloc_1k failure with the test itself, only with the reduced reproducer.

fsx alone (`fsx -q -S 0 -e 1 -N 100000`, the test's command line) on a 1k ext4
on top of dm-delay with 1 ms per I/O, kernel = base + `CONFIG_DM_DELAY=y`
(`d1-base-dmdelay-fsx.txt`): 4 of 8 runs failed with the same signature.
(This was meant to imitate the slower GCE disk; it did not raise the rate
above the plain runs and made each run take 4-9 minutes.)

Reduced reproducer `W/eofrace.c` (static binary `W/eofrace`): one fsx-style
step in a loop, **single-threaded**: write N bytes ending at an EOF that is
not block aligned, pollute [EOF, end of page) through mmap, extend the file
past that page (`-m t` ftruncate, `-m w` pwrite, `-m f` fallocate, `-m z` zero
range), `pread()` the exposed range and require zeroes.  Base kernel,
`-o block_validity`, stops after 5 hits (`sh2-base-eofrace-dontcache.txt`):

| setup write | mke2fs -b 1024 | -b 1024 -O bigalloc | -b 4096 |
|---|---|---|---|
| plain `pwrite` of 8k | 0 stale in 20000, each of the 4 modes | 0 in 20000, each mode | 0 in 20000, each mode |
| `pwritev2(RWF_DONTCACHE)` of 8k (`-d -s 0x2000`) | 5 hits within 2492 (t), 15627 (w), 1096 (f), 1868 (z) iterations | 5 hits within 19832 (t), 19246 (w), 1731 (f), 1386 (z) | 0 in 20000, each mode |
| `RWF_DONTCACHE` write of only 0x30 bytes | 0 in 20000, each mode | 0 in 20000, each mode | 0 in 20000, each mode |

Each hit prints e.g. `stale data 0x5a at 0x103400..0x103fff (old EOF 0x103030,
new size 0x105833)`: the EOF block is clean, the rest of the page is stale --
the fsx signature.  Later runs on a less loaded host, without the 5-hit limit
(`sh8-base-1k-convert-warn.txt`, 1k): 2772 (t), 6376 (w), 10656 (f), 10014 (z)
stale reads in 40000 iterations each.

Without RWF_DONTCACHE the same thing happens as soon as another thread causes
writeback (`sh1-base-eofrace-threads.txt`, 1k): with a thread looping on
`sync_file_range(SYNC_FILE_RANGE_WRITE)` (`-w 1`) all 8 mode/variant
combinations hit it (e.g. `-m t`: 5 hits in 12735 iterations); with a thread
looping on `syncfs()` (`-j`, journal commits) 3 of 4 modes did (not `-m w`, 0
in 5000); with no helper thread (`-w 0`) none did (0 in 20000 / 5000 for every
mode).

## 3. Root cause

Kernel bug: a race between a size-extending operation and writeback of the
folio that contains the old EOF, when block size < page size.  The faulty
assumption is in `pagecache_isize_extended()` (mm/truncate.c:896).

### 3.1 Mechanism

ext4 extends a file in three steps that are not atomic with respect to
writeback of the old EOF folio (truncate: `ext4_truncate_up()`,
fs/ext4/inode.c:7021; buffered write: `ext4_write_checks()` fs/ext4/file.c:325
then `ext4_da_do_write_end()` fs/ext4/inode.c:3446; fallocate / zero range:
`ext4_alloc_file_blocks()` fs/ext4/extents.c:4683..4830):

1. `ext4_block_zero_eof()` (inode.c:5084) zeroes from the old EOF to the end
   of the EOF **block** only, under the folio lock, then unlocks.
2. i_size is raised (`ext4_set_inode_size()` at inode.c:7048,
   `i_size_write()` at inode.c:3486, `ext4_update_inode_size()` at
   extents.c:4820), without the old EOF folio lock.
3. `pagecache_isize_extended(inode, old_size, new)` locks the old EOF folio
   and zeroes `[old_size, min(new, end of folio))`, **but only
   `if (folio_test_dirty(folio))`** (mm/truncate.c:927).  The rest of the EOF
   page beyond the EOF block is zeroed nowhere else.

The dirty test comes from 52aecaee1c26 ("mm: zero range of eof folio exposed
by inode size extension", v6.13-rc1), whose changelog states the assumption:
"If non-dirty, the folio has either not been written or the post-eof portion
was zeroed by writeback."  Writeback does zero the part of the folio beyond
i_size (`mpage_submit_folio()` inode.c:2258 samples i_size at line 2278 and
`ext4_bio_write_folio()` page-io.c:500 zeroes from there), but only beyond the
i_size *it samples*.  If writeback of the old EOF folio runs between step 2
and step 3, it samples the already raised i_size, zeroes nothing, and clears
the dirty flag (`folio_clear_dirty_for_io()`).  Step 3 then finds a clean
folio and skips the zeroing, and whatever was stored through mmap beyond the
old EOF block is now file data inside i_size.

The window is wider than the few instructions between steps 2 and 3: with
delayed allocation the flusher locks the dirty folios first
(`mpage_prepare_extent_to_map()`, inode.c:2815), allocates blocks, and only
then calls `mpage_submit_folio()` for each of them
(`mpage_map_and_submit_buffers()`, inode.c:2486).  (That the flusher took the
folio lock between step 1 and step 3 is inferred from the code -- step 1 would
otherwise have waited for it -- the trace below shows only the order of step
1, the flusher's i_size sample and step 3.)

### 3.2 Evidence

Debug patch `W/debug-v2.patch` (trace_printk in `mpage_submit_folio()` and
`pagecache_isize_extended()`, plus a check in the latter that reports
`STALE-EOF` and stops tracing when the folio is clean and uptodate but the
range it would have zeroed is not zero; behaviour otherwise unchanged).

(a) Reproducer, `eofrace -m t -d -s 0x2000`, full trace in
`trace-eofrace-truncate.txt`, last iteration:

```
eofrace-417  [000] 15.141762: ext4_da_write_end: ino 1025 pos 1134592 len 48 copied 48          <- RWF_DONTCACHE write, EOF = 1134640
eofrace-417  [000] 15.141791: sys_munmap(...)                                                   <- pollution done
kworker/u8:3 [001] 15.141794: writeback_start: ... reason=dontcache
eofrace-417  [000] 15.141795: sys_ftruncate(fd: 3, length: 0x117833)
kworker/u8:3 [001] 15.141796: ext4_writepages: ino 1025 ... sync_mode 0
eofrace-417  [000] 15.141797: ext4_block_zero_eof: ino 1025 zero EOF from 1134640 length 976 ... did_zero 1   <- step 1
kworker/u8:3 [001] 15.141811: mpage_submit_folio: wb_submit ino 1025 folio 275 isize 1144883 len 4096 can_map 1
kworker/u8:3 [001] 15.141813: mpage_submit_folio: wb_submit ino 1025 folio 276 isize 1144883 len 4096 can_map 1
kworker/u8:3 [001] 15.141814: mpage_submit_folio: wb_submit ino 1025 folio 277 isize 1144883 len 4096 can_map 1   <- EOF folio, NEW i_size sampled, nothing zeroed
eofrace-417  [000] 15.141843: pagecache_isize_extended: isize_ext ino 1025 from 1134640 to 1144883 isize 1144883 folio 277 dirty 0 wb 1 caller ext4_truncate_up+0x1b8/0x1f0   <- step 3 skipped
eofrace-417  [000] 15.141845: pagecache_isize_extended: STALE-EOF ino 1025 from 1134640 to 1144883 folio 277 clean, nonzero in [48,4096)
```

and user space then reported `iter 15: stale data 0x5a at 0x115400..0x115fff
(old EOF 0x115030, new size 0x117833)`.  The iteration before it in the same
trace shows the harmless order (`wb_submit ... folio 274 isize 1122352 len 48`
before the truncate, then `isize_ext ... dirty 1`).  The buffered-write case
is the same (`trace-eofrace-write.txt`: `wb_submit ino 1025 folio 274 isize
1132695 len 4096`, then `isize_ext ... folio 274 dirty 0 wb 1 caller
ext4_da_do_write_end`).

(b) The real test workload: `fsx -q -S 0 -e 1 -N 100000` on a 1k ext4 with the
same debug kernel, 5 runs (`tr5-fsx-debug2.txt`): the check fired 5 times (0,
2, 1, 2, 0 per run), from all three callers
(`ext4_truncate_up` x2, `ext4_da_do_write_end` x2, `ext4_alloc_file_blocks`
x1), each time with the folio under writeback (`wb 1`).  Trace of the first
one (`trace-fsx-default.tail.txt`):

```
fsx-544      [001] 330.131879: ext4_da_write_end: ino 1025 pos 233472 len 2924 copied 2924      <- end of a multi-page write
kworker/u8:3 [000] 330.131898: writeback_start: ... reason=dontcache
kworker/u8:3 [000] 330.131929: ext4_writepages: ino 1025 ... sync_mode 0
...
fsx-544      [001] 330.132044: sys_munmap(...)
fsx-544      [001] 330.132049: sys_ftruncate(fd: 3, length: 0x3bdec)
fsx-544      [001] 330.132050: ext4_block_zero_eof: ino 1025 zero EOF from 241830 length 858 ...
kworker/u8:3 [000] 330.132056: mpage_submit_folio: wb_submit ino 1025 folio 59 isize 245228 len 3564 can_map 1    <- new i_size (0x3bdec)
fsx-544      [001] 330.132161: pagecache_isize_extended: isize_ext ino 1025 from 241830 to 245228 isize 245228 folio 59 dirty 0 wb 1 caller ext4_truncate_up+0x1b8/0x1f0
fsx-544      [001] 330.132162: pagecache_isize_extended: STALE-EOF ino 1025 from 241830 to 245228 folio 59 clean, nonzero in [166,3564)
```

All 5 of these fsx runs still exited 0: fsx only notices if it reads the range
before it is overwritten, truncated or dropped from the page cache, so the
test's failure rate understates how often the race happens.

(c) Same 5 runs with `fsx -T` (dontcache I/O disabled), same kernel
(`tr6-fsx-T-debug2.txt`): the check fired 0 times.

### 3.3 Where the concurrent writeback comes from, and since when

fsx is single-threaded, but since e1bf79628453 ("mm: kick writeback flusher
for IOCB_DONTCACHE with targeted dirty tracking", v7.2-rc1)
`generic_write_sync()` (include/linux/fs.h:2704) no longer writes a
RWF_DONTCACHE write back inline; it calls
`filemap_dontcache_kick_writeback()` (fs/fs-writeback.c:2575), which wakes the
flusher (`reason=dontcache` above).  The flusher then works on the file in a
kworker while fsx pollutes the EOF page and runs its next operation.  A/B on
exactly that commit, reproducer on 1k
(`e1-e1bf79628453-parent-eofrace.txt`, `e2-e1bf79628453-eofrace.txt`):

| kernel | plain setup write | RWF_DONTCACHE setup write, single thread | plain + `-w 1` thread |
|---|---|---|---|
| 88d6f128d06d (parent of e1bf79628453) | 0 in 20000, 4 modes | **0 in 40000, each of 4 modes** | 5 hits within 4275 / 1228 / 446 / 118 |
| e1bf79628453 | 0 in 20000, 4 modes | **5 hits within 80 / 55 / 43 / 63 iterations** | 5 hits within 1033 / 4016 / 299 / 413 |
| v7.3 (`sh5-v7.3-eofrace.txt`, 1k) | 0 in 20000 | 5 hits within 554 / 279 / 225 / 118 | 5 hits within 8937 / 9611 / 951 / 1244 |

So:
- the race itself is older than e1bf79628453 (the `-w 1` column) -- by the
  code it exists since 52aecaee1c26 (v6.13); before that commit nothing zeroed
  these bytes at all.  I did not run anything older than 88d6f128d06d
  (v7.1-rc1 based).
- e1bf79628453 is what lets a single-threaded program (fsx) hit it.
- It is **not a regression of the dev branch**: plain v7.3 fails generic/363
  on ext4/1k (5 of 10) and the reproducer the same way.

Classification: kernel bug (data integrity); not a test bug.  The stale bytes
are the process's own mmap data of the same file, so I see no cross-user
exposure.

### 3.4 Block size == page size

`pagecache_isize_extended()` returns early for `bsize >= PAGE_SIZE`
(mm/truncate.c:904), and no such window exists there for a single-threaded
polluter: the only page that can be polluted is the EOF page (pages wholly
beyond EOF cannot be faulted in), with 4k blocks that page is the EOF block,
and step 1 zeroes the EOF block to its end under the folio lock while i_size
is still the old one.  Writeback after that has nothing left to zero whichever
i_size it samples.  Observed: reproducer on `-b 4096` 0 hits in 12 runs of
20000 iterations (table in section 2), and generic/363 passes on ext4/4k in
the GCE run.  What remains for every block size (inferred, not tested): a
*second* thread that keeps the EOF page mapped writable can store beyond EOF
after step 1 and before step 2; that is a store racing with the extension and
is not changed by the patch.

### 3.5 Consequence beyond the test

With the buffer_head paths the stale bytes are only in the page cache at first
(next section), but they are inside i_size in an uptodate folio, so a later
write into one of those blocks writes them out.  `eofrace -P` on the base
kernel (`sh4-base-eofrace-persist.txt`): after a hit, a 1-byte `pwrite` into
the stale block + `fsync` + `posix_fadvise(DONTNEED)`, the block reads back
with `63 of 63 bytes ... still 0x5a` (12 of 12 hits, all four modes).  Not
checked across a remount.

## 4. Fix

### 4.1 Does the race also put the stale bytes on disk?  (review question)

Checked with `eofrace -k 1|2 -D`: preallocate the EOF page and the two pages
after it with `fallocate(FALLOC_FL_KEEP_SIZE)` after (`-k 1`) or before
(`-k 2`) the setup write, so that the blocks beyond EOF are unwritten extents
instead of holes; after every extension read the EOF page with `O_DIRECT`
(which writes back and waits for the range first) and compare with the
buffered read.  20000 iterations per run, 1k, RWF_DONTCACHE setup write.

buffer_head paths (the GCE configs), `k1-base-...`, `k2-fix1-...`,
`k3-fix2-eofrace-prealloc-disk.txt`:

| kernel | runs (1k) | buffered read stale | O_DIRECT read stale |
|---|---|---|---|
| base | t/w/f/z x `-k 1`, `-k 2` | 518, 1233, 761, 886, 785, 1440, 1032, 1001 | **0 in every run** |
| base | t/w/f/z, no preallocation | 963, 2089, 5062, 5471 | **0 in every run** |
| zero-only patch (v1) | same 12 | 0 | 0 |
| final patch (v2) | same 12 | 0 | 0 |

bigalloc_1k, same script, the 8 preallocation runs: base 919, 1850, 1121,
1295, 454, 1148, 732, 752 stale buffered reads and 0 on disk in every run; v1
0 / 0 in all 8; v2 0 / 0 in the 7 that finished (the VMs hit my 1700 s limit
there, so the last v2 run and the no-preallocation runs on bigalloc_1k were
not done).

So on the configs that failed, the race never put the pollution on disk (0 of
21241 racy extensions on 1k on the unpatched kernel, where the page cache copy
is not touched afterwards; 7656 of them with preallocated blocks behind the
EOF page).  Reason, from the code: ext4's bh writeback writes only
buffers that are dirty **and mapped** (`ext4_bio_write_folio()`,
page-io.c:517; `mpage_add_bh_to_extent()`, inode.c:2309, never adds an
unmapped buffer to the extent to allocate),
and the buffers of the EOF folio beyond the EOF block are never mapped: every
path that maps buffers is bounded by i_size (`block_page_mkwrite()` clamps to
i_size, write_begin maps only the written blocks, `ext4_load_tail_bh()`
(inode.c:4746) only the EOF block) and every i_size reduction discards the buffers beyond it
(`block_invalidate_folio()`).  Preallocation does not touch the buffers.

ext4's iomap buffered path (`-o block_validity,buffered_iomap`; **not** used
by any failing config), `ki1-base-...`, `ki2-fix1-...`,
`ki3-fix2-iomap-prealloc-disk.txt`, same 8 runs (t/w/f/z x `-k 1`, `-k 2`),
160000 iterations per kernel:

| kernel | buffered read stale | O_DIRECT read stale |
|---|---|---|
| base | 725, 161, 515, 586, 793, 172, 695, 648 | **the same counts** (every hit is also on disk) |
| zero-only patch (v1) | 0 in every run | 0, 0, 0, 0, **1**, 0, **2**, **1** |
| final patch (v2) | 0 in every run | **0 in every run** |

Without preallocation the iomap path does not put anything on disk either
(base: 549, 518, 204, 117 stale buffered reads, 0 on disk; v1 and v2 0 / 0).

So the concern is real there: with preallocated blocks behind the EOF page,
iomap writeback under the new i_size writes them with the pollution (shown by
the O_DIRECT reads; I did not read the iomap writeback code to confirm how),
and with a patch that only zeroes the page cache 4 iterations in 160000 were
left with zeroes in the page cache and 0x5a on disk.  (Usually the zeroing
still lands in time because the folio's I/O has not been issued yet -- that
part is my explanation, not something I traced.)  This is why the final patch
also redirties the folio.

### 4.2 The patch

`W/fix.patch` (= `W/fix-v2-zero-and-redirty.patch`), proposed commit message
in `W/fix-commit-message.txt` (no Signed-off-by; `Fixes: 52aecaee1c26`).
checkpatch clean, no new build warnings.  `scripts/get_maintainer.pl -f
mm/truncate.c`: Matthew Wilcox, Jan Kara, Andrew Morton, linux-fsdevel,
linux-mm.

```diff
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
```

Notes on the design:
- The zeroing is always valid: the range is beyond the old i_size, the folio
  is locked and `folio_mkclean()` has just write-protected its mappings.
- The redirty is limited to "clean, uptodate, and not zero".  That state can
  only come from writeback under the new i_size, so the common case (clean
  folio that writeback zeroed earlier) costs one scan of at most a page and no
  extra I/O.  A folio that is not uptodate is not redirtied, because its
  contents are not file data (ext4 leaves such a folio behind when
  `ext4_load_tail_bh()` creates the EOF folio over a hole) and dirtying it
  would get never-read buffers written.  `folio_mark_dirty()` on a locked
  folio is what this function already does a few lines earlier.
- A smaller variant that only drops the dirty test
  (`W/fix-v1-zero-only.patch`) fixes the test equally well on the failing
  configs (4.3) but leaves the on-disk window of 4.1 on the iomap path.
- Alternatives I did not implement: zeroing to the end of the page in
  `ext4_block_zero_eof()` before i_size is raised (ext4 only; would cover fsx,
  but every other user of `pagecache_isize_extended()` keeps the hole), or
  making the i_size update atomic with the old EOF folio lock (invasive).

### 4.3 Test results

"v1" = `fix-v1-zero-only.patch`, "v2" = `fix.patch`.  The v2 kernel (and the
two dm-delay kernels) was built with `CONFIG_DM_DELAY=y` in addition to
`gce-config`; v1 with exactly `gce-config`.

Reproducer, 40000 iterations per mode with RWF_DONTCACHE and 20000 with `-w 1`
(base: hits in every one of these, section 2):

| kernel | 1k | bigalloc_1k | file |
|---|---|---|---|
| v1 | 0 stale in all 16 runs (4 modes x {-d, -w 1, -p -w 1, -p -j}) | 0 in all 8 runs (4 modes x {-d, -w 1}) | `sh3-fix-eofrace.txt`, `sh6-fix-eofrace-bigalloc.txt` |
| v1 | 0 in 4 x 40000 (base in the same script: 2772 / 6376 / 10656 / 10014) | | `sh9-fix-1k-convert-warn.txt` |
| v2 | 0 in all 8 `-d` / `-w 1` runs | 0 in all 8 `-d` / `-w 1` runs | `sh10-fix2-eofrace.txt` |
| v1, v2 | `-p -j`, 4 x 10000: 0 (base 321 / 32 / 65 / 78) | | `s1-base-...`, `s2-fix1-...`, `s3-fix2-presync-commit.txt` |

generic/363 (`-C 10`), counting the READ BAD DATA signature:

| kernel | ext4/1k | ext4/bigalloc_1k |
|---|---|---|
| base | 10 of 18 | 0 of 10 |
| v1 | **0 of 20** (`run-fix-1k.log`, `run-fix-1k-2.log`) | 0 of 10 (`run-fix-bigalloc1k.log`) |
| v2 | **0 of 10** (`run-fix2-1k.log`) | 0 of 10 (`run-fix2-bigalloc1k.log`) |
| v1 + dm-delay 1 ms, fsx alone | 0 of 8 (base: 4 of 8) (`d2-fix-dmdelay-fsx.txt`) | |

But 2 of the 20 v1 runs and 1 of the 10 v2 runs on ext4/1k failed with a
different signature that is not related to the patch -- see section 5.

Regression check `-c ext4/1k -g quick`:
- v1 (`run-fix-1k-quick.log`): `Passed all 498 tests`, `ext4/1k: 498 tests, 63
  skipped, 3868 seconds`, 0 failures.
- v2, the final patch (`run-fix2-1k-quick.log`): `Passed all 498 tests`,
  `ext4/1k: 498 tests, 63 skipped, 3497 seconds`, 0 failures.

## 5. Side finding: "ext4_map_blocks returned 0" / "failed to convert unwritten extents (error -22)"

Separate from the generic/363 READ BAD DATA failure; it neither causes it nor
is caused by the fix.  It is a second way for generic/363 (and any fsx test)
to fail on this branch on ext4/1k.

### 5.1 Symptom and hit counts

```
EXT4-fs warning (device vdd): ext4_convert_unwritten_extents:5272: inode #1025: block 253: len 3: ext4_map_blocks returned 0
EXT4-fs (vdd): failed to convert unwritten extents to written extents -- potential data loss!  (inode 1025, error -22)
```

after which fsx fails with `domapwrite: msync: Invalid argument`,
`do_insert_range: fallocate: Input/output error` or `do_collapse_range:
fallocate: Input/output error` (no READ BAD DATA).

| workload | base | v1 (zero only) | v2 (final patch) |
|---|---|---|---|
| generic/363, ext4/1k, runs failing this way | 0 of 18 (10 of those ended early on READ BAD DATA) | 2 of 20 | 1 of 10 |
| `fsx -q -S 0 -N 100000` (no `-e 1`, so no READ BAD DATA) in a shell VM, 1k (`c1-base-fsx-nopollute.txt`) | **1 of 20** (`do_collapse_range: fallocate: Input/output error`, message for block 210 len 4) | - | - |
| `eofrace -d`, 1k, 4 x 40000 iterations: `ext4_map_blocks returned 0` messages (`sh8`, `sh9`, `sf1`) | 12 | 17 | 4 |
| `eofrace`, bigalloc_1k, 240000 iterations (`sh7`, `sh6`) | at least 12 | 3 | - |
| `eofrace`, 1k + bigalloc_1k together, 480000 iterations (`sh10`) | - | - | 35 |
| `eofrace -p -j -E`, 1k, 4 x 10000 (`s1`..`s3`) | 0 | 0 | 0 |
| plain v7.3, `eofrace -d`, 1k, 4 x 40000 (`v73c-v7.3-1k-convert-warn.txt`) | **0** | | |
| GCE run, all 13 syslogs | 0 occurrences of `ext4_map_blocks returned 0` | | |

So it happens on the unmodified base kernel (fsx without EOF pollution, and
the reproducer), at a rate that does not depend on the generic/363 patch.

### 5.2 Mechanism (traced)

Debug kernel `W/bzImage.debug3` = final patch + `W/debug3-convert.patch`
(trace_printk when writeback maps an extent, when it submits a folio, when an
io_end vector is converted, and `tracing_off()` at the failing conversion).
`eofrace -m t -d -s 0x2000 -V`, tail of the trace
(`trace-convert-fail-truncate.txt`; kworker = flusher, `reason=dontcache`):

```
eofrace  26.973763: sys_pwritev2 -> 0x2000                         RWF_DONTCACHE write of blocks 1064..1072, kicks the flusher
kworker  26.973770: writeback_start ... reason=dontcache
eofrace  26.973772: sys_ftruncate(length 0x10e833) ... -> 0        (extend; not relevant here)
eofrace  26.973794: sys_ftruncate(fd: 3, length: 0)                next iteration: truncate to 0
kworker  26.973795: ext4_da_write_pages_extent: ino 1025 lblk 1064 len 9
kworker  26.973822: wb_map ino 1025 lblk 1064 len 9 flags 0x830 isize 1108019 io_end ...7007   9 delalloc blocks allocated as an unwritten extent
kworker  26.973823: wb_submit ino 1025 folio 266 isize 0 len 0 ... io_end ...7007              i_size is 0 by now: nothing submitted,
kworker  26.973838: wb_submit ino 1025 folio 268 isize 0 len 0 ... io_end ...7007              no folio goes under writeback
eofrace  26.973840: ext4_invalidate_folio: folio_index 266 ... / 268                           truncate has nothing to wait for
eofrace  26.973865: ext4_truncate_enter: ino 1025 blocks 18
kworker  26.973865: convert_vec ino 1025 io_end ...7007 offset 1089536 size 9216 isize 0       conversion of the 9 blocks starts
eofrace  26.973868: ext4_ext_remove_space: ino 1025 since 0 ...
eofrace  26.973869: ext4_free_blocks: ino 1025 block 3866665 count 9                           truncate frees them first
eofrace  26.973872: ext4_truncate_exit
kworker  26.973873: CONVERT-FAIL ino 1025 lblk 1064 len 9 ret 0 isize 0 disksize 0             ext4_map_blocks() finds a hole
```

followed by the two kernel messages for `block 1064: len 9`.  The same
sequence in zero-range mode (`trace-convert-fail-zerorange.txt`: `wb_map ...
lblk 1016 len 8 ... isize 0`, `wb_submit ... len 0`, truncate frees the
blocks, `CONVERT-FAIL ... lblk 1016 len 8`).  In words:

1. The flusher (here the one kicked by an RWF_DONTCACHE write) locks dirty
   delalloc folios and allocates their blocks as an unwritten extent; the
   io_end records that range for conversion after the I/O
   (`mpage_map_and_submit_extent()`, inode.c:2653).
2. Meanwhile the file is truncated below that range.  `i_size` is lowered
   before the page cache is truncated.
3. The flusher submits the folios: `mpage_submit_folio()` samples the new
   i_size, gets `len == 0` and `ext4_bio_write_folio()` writes nothing and
   does not leave the folio under writeback.
4. The truncate therefore does not wait (it only waits for the folio lock and
   for writeback), drops the folios and frees the blocks.
5. The flusher drops its io_end reference; as no bio holds one, the
   conversion runs right there (`ext4_put_io_end()` -> `ext4_end_io_end()`),
   races with step 4, and when it loses, `ext4_map_blocks()` returns 0 for
   the range.

This contradicts the assumption written into 244392197bb9 ("ext4: skip block
allocation for holes in the data submission path"): "In the ioend extent
conversion path, holes are also not expected because we should wait for folio
writeback before punching hole."  There is no folio under writeback to wait
for when the range is beyond the new i_size.

Not traced: the fsx occurrences.  They fit the same picture (the reported
ranges are tails such as block 253 len 3, 255 len 1, 210 len 4, i.e. the part
of an extent beyond a new, smaller EOF, where the folios below it were
submitted and the ones above were not), but I only traced the reproducer,
where the truncate is to 0.

### 5.3 Is data lost or wrong?

Not in what I observed; the message is about a range that no longer exists.
- In the trace the failed range is beyond the i_size set by the truncate, was
  never written to disk, and its blocks were freed by the truncate.
- `eofrace -V` (verifies after every extension that the bytes of the setup
  write read back correctly): 0 data errors in 160000 iterations that contained 4 conversion
  failures (`sf1`), and 0 in the 15000 traced iterations with 2 failures
  (`ct1`).  The O_DIRECT variant of the check could not run after a failure,
  see the next item.
- `e2fsck -fn` after runs with hits: clean (`ct1`, `ct2`, `sf1`).
- What does go wrong is the error itself: since 7b42853f32d9 the -EINVAL is
  stored in the mapping, so a later `msync()`/`fsync()` returns EINVAL and
  `fallocate()` (collapse/insert, which sync first) returns EIO although no
  data was lost.  After the `sf1` run an unrelated `fsync()` of the same file
  returned: `fsync: Invalid argument`; and the O_DIRECT
  verification run started right after the four runs died on its first read
  with `pread O_DIRECT verify: Input/output error`.
- Inferred only, not observed: the stale conversion could also hit blocks
  that a new write allocated at the same file offsets after the truncate, and
  mark them written before that write's I/O has completed (stale data after a
  crash).  I did not try to produce this.

### 5.4 Since when

- v7.3 (`v73c`): 0 messages in 160000 iterations of the script that gives 12
  to 17 on the dev branch.  v7.3 has the same warning code, but there the
  map call does not return 0 for a hole: `EXT4_GET_BLOCKS_IO_CONVERT_EXT` contains
  `EXT4_GET_BLOCKS_CREATE`, and without 244392197bb9 `ext4_map_blocks()`
  simply allocates new blocks for the hole.  Observed with an event filter on
  `ext4_ext_map_blocks_exit` (`flags & CONVERT` and `mflags & NEW`,
  `v73d-v7.3-convert-allocates.txt`): 118 conversion calls in 160000
  iterations returned freshly allocated blocks, e.g. `flags
  CREATE|UNWRIT|CONVERT|IO_SUBMIT|EX_NOCACHE lblk 1076 ... len 9 mflags NMU
  ret 9` from a kworker, with 0 warnings.  So on v7.3 the same race
  silently allocates a new unwritten extent beyond EOF for the truncated
  range.
- 244392197bb9 (dev, not in v7.3) makes `ext4_map_blocks()` return 0 for a
  hole on `EXT4_GET_BLOCKS_IO_SUBMIT` paths; from then on the race produces
  the warning and -EINVAL.
- 7b42853f32d9 (dev, not in v7.3) records that error in the mapping; from
  then on user space sees it.
- The underlying race (truncate not waiting for a conversion whose folios
  were not submitted) is older than both; I did not look for its origin.

So for the dev branch this is a regression in behaviour (spurious
EINVAL/EIO) from the combination of those two commits, exposing an older
race.

### 5.5 Candidate mitigation (tested with the reproducer and 20 runs of generic/363)

`W/side-fix-convert-hole.patch` (on top of the generic/363 patch; kernel
`W/bzImage.fix2-sidefix`): for the buffered-writeback io_end conversion only
(`ext4_convert_unwritten_io_end_vec()`), treat a hole as "truncated, nothing
to convert" and stop converting that vector without warning or error; other
callers of `ext4_convert_unwritten_extents()` (direct I/O, fallocate
write-zeroes, the iomap ioend path) keep the warning and -EINVAL.

Same script on both kernels (`sf1-fix2-convert-hole.txt`,
`sf2-fix2-sidefix-convert-hole.txt`), 4 x 40000 iterations plus 20000 with
O_DIRECT verification:

| kernel | `ext4_map_blocks returned 0` / `failed to convert` messages | data errors (`-V`) | later fsync of the file | e2fsck -fn |
|---|---|---|---|---|
| final patch only | 4 / 4 in 160000 | 0 (buffered); the O_DIRECT run aborted with EIO on its first read | `fsync: Invalid argument` | clean |
| final patch + mitigation | **0 / 0 in 180000** | 0 (buffered), 0 (O_DIRECT, 20000 iterations) | succeeds | clean |

Limits, stated plainly:
- It silences the false alarm; it does not make truncate and the conversion
  exclusive, so the inferred stale-conversion hazard of 5.3 stays.
- It gives up the check that 244392197bb9 wanted for the buffer_head
  writeback path (a hole there can now also mean a real bug and would go
  unreported).
- With fsx it was only run as generic/363 on ext4/1k (`-C 10`, two VMs,
  `run-fix2-sidefix-1k-a.log`, `-b.log`): 20 of 20 runs passed, with no READ
  BAD DATA and no conversion message.  At the rate seen without the
  mitigation (3 of 30 runs, 1 of 20 on base) 20 clean runs are weak evidence
  on their own; no other xfstests were run with it.
- The iomap ioend conversion (page-io.c:700) was not looked at and may need
  the same treatment.
- A cleaner fix would be to not request conversion for blocks whose folios
  were not submitted (trim the io_end vector to what `mpage_submit_folio()`
  actually put under writeback), or to have truncate wait for such io_ends.
  I did not attempt that in the time box.

## 6. Confidence and open questions

Proven (observed):
- The signature, and that ext4/1k reproduces locally on base (10 of 18) and on
  v7.3 (5 of 10).
- The interleaving: writeback samples the raised i_size, the folio is clean
  when `pagecache_isize_extended()` runs, the range is not zero -- traced in
  the reproducer and in the real fsx workload, for all three ext4 callers.
- The writeback involved is the one kicked by RWF_DONTCACHE writes
  (`reason=dontcache` in the traces; 0 events with `fsx -T`; A/B on
  e1bf79628453).
- Both patch variants remove the READ BAD DATA failure and all reproducer hits
  on 1k and bigalloc_1k; on the buffer_head paths the race does not write the
  pollution to disk; on the iomap path it does, and there v1 left 4 on-disk
  hits in 160000 iterations where v2 left none.

Inferred, not directly observed:
- That GCE's failures are this race (same signature, same op patterns, same
  kernel; I could not trace the GCE VMs).
- That bigalloc_1k fails for the same reason: the test itself did not fail
  locally on bigalloc_1k (0 of 10); the reproducer does, with the same
  signature and the same fix.
- Why the local rate varied with host load and why 5 passing fsx runs
  contained 5 race events (my explanation: fsx must read the range before the
  folio is overwritten or dropped).
- "Since v6.13": from the code and the changelog of 52aecaee1c26; oldest
  kernel actually run is 88d6f128d06d (v7.1-rc1 based).

Not done / open:
- Regression testing of the patch is limited to `-g quick` on ext4/1k (498
  tests, passed with v1 and with v2) plus the generic/363 loops; no full
  `auto` run, no other configs.
- v2's on-disk benefit was measured only on ext4's iomap path (4 hits vs 0 in
  160000 iterations); on the configs that failed in GCE v1 and v2 behave the
  same in every test I ran.
- No test of other filesystems that call `pagecache_isize_extended()`, of
  data=journal, or of ext4/64k (returns early there).
- `folio_wait_stable()` is not called before the zeroing (neither does the
  existing code for a dirty folio under writeback); devices that need stable
  pages were not considered.
- Section 5: mechanism traced in the reproducer only (not in fsx); the
  mitigation there is a candidate, not a reviewed fix.
- Whether upstream already has a fix: one web search, nothing reliable found.

Things that did not work / mistakes on the way:
- The first version of the debug check (`W/debug.patch`) had no uptodate test
  and reported 34-50 "hits" per fsx run, also with `fsx -T`: false positives
  from never-read folios that `ext4_load_tail_bh()` leaves behind.  Those runs
  were discarded; `debug-v2.patch` is the one used above.
- The first 5 local runs of the test all passed (host load ~100); I only got
  failures from run 6 on.
- One VM (base 1k, run 9 of 10) and the first fix runs were started as shell
  background jobs and died with the parent command; the tables count only
  completed runs.
- dm-delay made fsx 5-10 times slower without raising the failure rate.

## Files

- `W/fix.patch` (recommended, = `fix-v2-zero-and-redirty.patch`),
  `W/fix-v1-zero-only.patch`, `W/fix-commit-message.txt`
- `W/eofrace.c`, `W/eofrace` (reproducer; options in the header comment)
- `W/debug-v2.patch` (tracing + detector), `W/debug.patch` (first, flawed one)
- section 5: `W/debug3-convert.patch` (tracing), `W/side-fix-convert-hole.patch`
  (candidate mitigation), kernels `W/bzImage.debug3`, `W/bzImage.fix2-sidefix`
- `W/results/` (all logs and traces named above)
- kernels: `W/bzImage.fix` (v1), `W/bzImage.fix2-dmdelay` (v2),
  `W/bzImage.debug2`, `W/bzImage.v7.3`, `W/bzImage.e1bf`,
  `W/bzImage.e1bf-parent`, `W/bzImage.base-dmdelay`, `W/bzImage.fix-dmdelay`
