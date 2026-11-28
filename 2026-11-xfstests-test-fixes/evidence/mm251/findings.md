# generic/251 on ext4/64k (shard am) -- flaky ENOMEM from read(2)

STATUS: FINAL (2026-11-28).

Paths: `S=/tmp/ext4-triage`, `W=$S/mm251`; kernel tree = the read-only dev
tree at 3ccf65b9a77a, all line numbers refer to it.  "base" =
`$S/bzImage`.

## Summary

- `read(2)` in md5sum fails with ENOMEM because the page cache must allocate
  an order-4 (64k) folio for a block size > page size mapping, the page
  allocator treats every order above `PAGE_ALLOC_COSTLY_ORDER` (3) as an
  optional allocation that gets one reclaim/compaction pass and no retry,
  and `filemap_create_folio()` passes the failure to userspace because there
  is no smaller folio to fall back to.  Generic mm design gap of
  large-block-size support (applies equally to XFS and block devices with
  bs > ps); not a regression of the ext4 dev branch and not caused by
  0e05a469c294 (v7.4-rc2).
- Reproduced faithfully: with the GCE memory size (the GCE kernel had
  6.28 GiB, not 7680 MB), the GCE Normal-zone watermarks and the 212 tests
  that ran before generic/251, generic/251 fails **25 of 26** runs on the
  base kernel with the GCE signature and the GCE Mem-Info picture.  With any
  one of the three missing (and otherwise default settings) it passed all
  49 runs.
- `$W/fix.patch` (mm/filemap.c: `__GFP_RETRY_MAYFAIL` for minimum-order folio
  allocations when the minimum order is > 3) is a large improvement but
  **not a complete fix**: GCE-like state 25/26 failing runs -> 1/23; stress script
  77/172 ENOMEMs per 2 min -> 0.  Two stronger experimental
  variants (`__GFP_NOFAIL`; fix + a direct reclaim change) went 0/22 each,
  which these numbers cannot distinguish from 1/23; a complete fix is an mm
  design question (4.3).
- **The "no data corruption" part of the triage needs a correction:** the GCE
  log has an `EXT4-fs error ... ext4_mb_release_inode_pa: group 1, free 29,
  pa_free 27` inside a failing generic/251 run (am/syslog line 5928), and I
  reproduced that error 7 times on the base kernel, always in generic/251
  runs with allocation failures.  It is an in-memory preallocation
  accounting mismatch (no evidence of on-disk damage), most likely a
  separate ext4 bug in the -ENOMEM error path of `ext4_ext_map_blocks()`
  (section 3.6).  A one-line candidate for it had
  0 such errors in 26 runs versus 4 in 26 on base: consistent, not conclusive.
- Interim: exclude generic/251 for the 64k configs (text in 4.5).

## 1. Symptom (GCE artifacts, observed)

- `am/ext4/results-64k/generic/251.out.bad.rerun{0,1,3}`: 7, 6 and 6 lines
  `md5sum: ./pN/...: Cannot allocate memory`, then the diff of the checksum
  list shows only *missing* lines (`50d49 < 4b14...  ./p2/d3f/d66/d98/f9d`), and
  `!!!Checksums has changed - Filesystem possibly corrupted!!!`.  No changed
  checksum, only missing ones.  All 19 errors are from `md5sum`; none from `cp`.
- `am/syslog`: exactly 3 `page allocation failure` reports in the whole log
  (lines 5704, 5776, 5864), one per failing run, all identical:
  `md5sum: page allocation failure: order:4, mode:0x140cca(GFP_HIGHUSER_MOVABLE|__GFP_COMP)`
  with stack `folio_alloc_noprof <- filemap_get_pages <- filemap_read <- vfs_read <- ksys_read`
  (`filemap_create_folio()` inlined; `? try_to_compact_pages` is a stale frame).
  Only one report per run although 6-7 reads failed, because `warn_alloc()` is
  rate-limited to 1 report per 10 s (`mm/page_alloc.c:4023`); so failures at
  other call sites in the same 10 s would not have been reported, and
  readahead failures never are (`__GFP_NOWARN`).
- No OOM kill.
- Mem-Info in all three reports has the same shape (6 GB page cache of 6.5 GB):
  - `Node 0 Normal free:126112kB|71772kB|75940kB  min:36580kB low:45724kB high:54868kB`,
    i.e. above the high watermark, but all of it in blocks smaller than 64 kB:
    `5051*4kB 3711*8kB 1769*16kB 1452*32kB 0*64kB 0*128kB ...`
  - `Node 0 DMA32 free:44768kB|45360kB|44720kB min:30844kB`, `lowmem_reserve[]: 0 0 3466 3466`:
    min + lowmem_reserve = 30844 + 13864 = 44708 kB, i.e. DMA32 sits exactly at
    the level below which a movable allocation may not use it (it has free
    64 kB+ blocks, but they are off limits).
- am/syslog line 5927-5928, 22:54:11, 5 s after the third allocation failure
  report, inside the 4th generic/251 run:
  `EXT4-fs (dm-1): pa 00000000b531e84c: logic 32, phys. 76696, len 32` /
  `EXT4-fs error (device dm-1): ext4_mb_release_inode_pa:5464: group 1, free 29, pa_free 27`.
- The GCE VM is described as 7680 MB, but its kernel reported
  `MemTotal: 6583268 kB` (am/meminfo.before; `1702988 pages RAM` in the
  Mem-Info dumps), DMA32 = 3.0 GB, Normal = 3.5 GB.

## 2. Reproduction

All VMs: 2 CPUs, base kernel unless stated.  generic/251 on ext4/64k,
failed runs / runs:

| VM memory | min_free_kbytes | VM state before generic/251 | base |
|---|---|---|---|
| `-r 7680` (MemTotal 7.4 GB) | default (67584) | fresh boot | 0/15 |
| `-r 7680` | default | after the 212 preceding GCE tests | 0/18 (3 VMs) |
| `-r 7680` | 8192 | fresh boot | 8/48 (2/6, 0/12, 6/30) |
| `-r 6656` (MemTotal 6586356 kB) | default | fresh boot | 0/8 |
| `-r 6656` | 53000 | fresh boot | 0/8 |
| **`-r 6656`** | **53000** | **after the 212 preceding GCE tests ("GCE-like")** | **25/26 (3 VMs)** |

GCE-like details: `-r 6656` gives the GCE MemTotal; `min_free_kbytes=53000`
makes the Normal zone watermarks min/low/high = 37.0/46.2/55.5 MB (GCE:
36.6/45.7/54.9 MB; kvm puts 2.0 GB in DMA32 and 4.5 GB in Normal, GCE 3.0 and
3.5 GB, so the default sysctl gives different zone watermarks); the test
list is the sequence of `run xfstest` markers in am/syslog up to generic/251
(`$W/tests-upto-251.txt`), run by one `runtests.sh` invocation (`check -L 4`
reruns a failing test 4 times, as in GCE), followed by 5 more runs.  On the
base kernel: VM d and f failed in the sequence (5/5 including the reruns) and
5/5 afterwards; VM h passed in the sequence and failed 5/5 afterwards.
Failure signature = GCE: `md5sum: ... Cannot allocate memory`, checksum diff,
`md5sum: page allocation failure: order:4, mode:0x140cca(GFP_HIGHUSER_MOVABLE|__GFP_COMP)`,
and the same Mem-Info picture, e.g. (`$W/out-d-base-gcelike-seq-1/dmesg-seq.txt`):

```
Node 0 DMA32 free:34112kB boost:0kB min:15872kB low:19840kB high:23808kB    (lowmem_reserve 4490 pages: min+reserve = 33832kB)
Node 0 Normal free:59008kB boost:0kB min:37000kB low:46248kB high:55496kB
Node 0 Normal: 1766*4kB (UME) 1042*8kB (UM) 1013*16kB (UM) 855*32kB (UM) 0*64kB 0*128kB 0*256kB 0*512kB 0*1024kB 0*2048kB 0*4096kB = 58968kB
```

Besides md5sum (21 reports), `cp` (write path, 2 reports) and a writeback
kworker (2 reports) failed in these runs, and the `ext4_mb_release_inode_pa`
error appeared 4 times.

Commands (the VM drivers are small wrappers around `$S/runvm.sh`):

```
# GCE-like reproduction, ~40 min per VM; results appear in $W/vm-<name>/vtmp/out/
mkdir -p $W/vm-x/vtmp; cp $W/guest-seq3.sh $W/vm-x/vtmp/; cp $W/tests-upto-251.txt $W/vm-x/vtmp/tests.txt
$W/shellvm.exp x $S/bzImage 9000 "/vtmp/guest-seq3.sh 5 'echo 53000 > /proc/sys/vm/min_free_kbytes'" -r 6656 > $W/x.log 2>&1
# quick variants (fresh VM): N runs of generic/251 with a pre-command, or the stress script
$W/shellvm.exp x $S/bzImage 3600 "/vtmp/guest-trace2.sh 30 'echo 8192 > /proc/sys/vm/min_free_kbytes'" -r 7680
$W/shellvm.exp x $S/bzImage 900 "/vtmp/guest-stress.sh 120 true default" -r 7680
```

Stress script `$W/guest-stress.sh <secs> <pre-cmd> <tag>`: mkfs `-b 65536`
on /dev/vdc, mount `-o block_validity`, then for `<secs>` seconds 3 readers
`dd if=<6G sparse file> of=/dev/null bs=32k` (reading holes = pure page cache
allocation, like md5sum on fsstress's sparse files), 2 writers
`dd if=/dev/zero of=w bs=64k count=8000; rm`, and a
`find /root/xfstests /usr/lib | xargs md5sum` loop for order-0 churn; it
counts dd's `Cannot allocate memory` lines.  On a fresh `-r 7680` VM with
default sysctls the base kernel gives 77 and 172 ENOMEMs per 120 s
(32 per 60 s with tracing), i.e. the underlying failure needs no aged VM and
no fstrim; results in `$W/stress-results/*/summary`.

## 3. Root cause

Kind: kernel design gap in the page cache's large-block-size support (generic
mm code; ext4 is merely the user), plus (3.6) what looks like a separate ext4
error-path bug that the ENOMEM exposes.  Not a regression in the commits
under test; the page cache min-order allocations date from ab95d23bab22
("filemap: allocate mapping_min_order folios in the page cache", v6.12), the
ext4 bs > ps support from 2025-11 (e.g. 8611e608a8fa).

### 3.1 Why the allocation is allowed to fail (proven: code + traces)

1. `mkfs -b 65536` on a 4k-page machine makes ext4 set the mapping's minimum
   folio order to 4 (`ext4_set_inode_mapping_order()`, fs/ext4/inode.c:6302);
   the mapping gfp mask stays `GFP_HIGHUSER_MOVABLE`.
2. On a page cache miss `filemap_get_pages()` first tries readahead, whose
   allocations use `readahead_gfp_mask()` = mapping mask `| __GFP_NORETRY |
   __GFP_NOWARN` (include/linux/pagemap.h:669).  Since 0e05a469c294 ("mm/page_alloc:
   avoid direct reclaim and compaction for costly __GFP_NORETRY allocations",
   v7.4-rc2) an order > 3 `__GFP_NORETRY` allocation does no direct reclaim at
   all (start of `__alloc_pages_slowpath()`), so these fail immediately and
   silently when no free 64k block is available.
3. `filemap_get_pages()` then calls `filemap_create_folio()` (mm/filemap.c:2648),
   which does `filemap_alloc_folio(mapping_gfp_mask(mapping), min_order, NULL)`
   (line 2659) and returns `-ENOMEM` to `read(2)` if that fails.  The write path
   and the buffer cache do the same in `__filemap_get_folio_mpol()`: orders
   above the minimum are tried with `__GFP_NORETRY | __GFP_NOWARN` (line 2046),
   the last attempt at `min_order` uses the caller's gfp, and a failure is
   returned as `-ENOMEM`.
4. For that allocation (order 4, no `__GFP_NORETRY`, no `__GFP_RETRY_MAYFAIL`,
   no `__GFP_NOFAIL`) `__alloc_pages_slowpath()` (mm/page_alloc.c:4793ff) does:
   `costly_order` -> `compact_first` (line 4858): one async direct compaction,
   `goto retry`, one direct reclaim (line 4980), one sync-light direct
   compaction, and then "Do not retry costly high order allocations unless
   they are __GFP_RETRY_MAYFAIL" -> `goto nopage` (lines 5024-5029).  An
   order <= 3 allocation would instead keep looping in
   `should_reclaim_retry()` (throttling on writeback, finally the OOM
   killer); include/linux/gfp_types.h:202 documents this split ("!costly
   allocations are too essential to fail so they are implicitly non-failing
   by default ... costly requests try to be not disruptive and back off even
   without invoking the OOM killer").  For a mapping whose *smallest* folio is
   order 4, every page cache allocation is in the "back off" class.

### 3.2 What happens in the GCE state (proven for the GCE-like reproduction)

ftrace of the first failing read in a GCE-like run on the base kernel
(`$W/out-d-base-gcelike-seq-1/trace-seq.txt`, last lines; the buffer was
frozen by a `traceoff` trigger on the failing allocation):

```
md5sum 2091.124246 mm_page_alloc: page=NULL order=4 gfp_flags=GFP_NOFS|__GFP_HIGHMEM|__GFP_MOVABLE|__GFP_NOWARN|__GFP_NORETRY|__GFP_COMP|__GFP_HARDWALL   (readahead, x2)
md5sum 2091.124247 mm_compaction_try_to_compact_pages: order=4 gfp_mask=GFP_HIGHUSER_MOVABLE|__GFP_COMP priority=2
md5sum 2091.124247 mm_compaction_deferred: node=0 zone=Normal order=4 order_failed=4 consider=34 limit=64
md5sum 2091.124248 mm_vmscan_direct_reclaim_begin: order=4 gfp_flags=GFP_HIGHUSER_MOVABLE|__GFP_COMP
md5sum 2091.124266 mm_page_free: pfn=0x4b460 order=4
md5sum 2091.124266 mm_page_free: pfn=0x4b470 order=4
md5sum 2091.124267 mm_vmscan_lru_shrink_inactive: nr_scanned=32 nr_reclaimed=32 ...
md5sum 2091.124268 mm_vmscan_direct_reclaim_end: nr_reclaimed=32
md5sum 2091.124269 mm_compaction_try_to_compact_pages: order=4 ... priority=1
md5sum 2091.124269 mm_compaction_deferred: node=0 zone=Normal order=4 order_failed=4 consider=35 limit=64
md5sum 2091.124270 mm_compaction_suitable: zone=DMA32 order=4 ret=skipped   (also DMA)
md5sum 2091.124437 mm_page_alloc: page=NULL order=4 gfp_flags=GFP_HIGHUSER_MOVABLE|__GFP_COMP
```

So, 190 microseconds after it started trying and with 6 GB of page cache,
the allocator gave up, because:

- The Normal zone has no free block >= 64 kB although it is above its high
  watermark: its free memory is 59-72 MB of order 0-3 fragments.
- Direct compaction of Normal is *deferred* (`compaction_deferred()`: earlier
  attempts failed, so it is not even tried for up to 64 attempts).  That
  compaction keeps failing is expected: it skips folios of order >= the
  target order (`skip_isolation_on_order()`, mm/compaction.c:819), a
  min-order-4 folio cannot be split, so it cannot make 64k blocks out of
  memory that consists of 64k+ page cache folios, only out of the small
  pages.
- The one direct reclaim pass reclaims `SWAP_CLUSTER_MAX` = 32 pages = two
  64k folios.  Here both were in DMA32 (pfn < 0x100000), which the caller may
  not use because DMA32 sits at min + lowmem_reserve (see Mem-Info above).
  In that trace file 90 of 102 direct reclaim passes reclaimed exactly 32
  pages.
- kswapd does not fix this either: woken for order 4 it reclaims
  `compact_gap(4)` = 32 pages, then re-checks the watermarks at order 0
  (mm/vmscan.c:7267, "Assume that a process requested a high-order can
  direct reclaim/compact"), finds Normal above its high watermark thanks to
  the fragments, and stops.  (Code reading; consistent with DMA32 staying
  pinned at min + lowmem_reserve in every dump, not traced separately.)

The GCE Mem-Info dumps show the identical state (section 1), so I consider
this the GCE mechanism; strictly, the trace is from my reproduction, not from
GCE.

Why the state needs an aged VM and the GCE watermarks (measured): sampling
/proc/buddyinfo every 2 s while generic/251 is under memory pressure (free
< 300 MB), the Normal zone's free order 0-3 fragments are: fresh VM: median
21 MB, max 27 MB; after the 212 preceding tests: median 55-70 MB, max
93-133 MB (7 VMs); GCE dumps: 72-126 MB.  With `-r 7680` the Normal high
watermark is 75 MB, above the typical fragment level, so reclaim keeps
producing whole free folios; with the GCE layout it is 55 MB, below it, and
the "free" memory that satisfies the watermarks is unusable for a 64k
mapping.

Why only `md5sum` failed in GCE (hypothesis, not verified): fsstress creates
sparse files, `cp -a` skips the holes, `md5sum` reads them, so md5sum is the
process that instantiates the most new page cache folios without any I/O
throttling.  In my reproductions `cp` writes failed as well, and GCE would
not have reported them within 10 s of an md5sum report.

### 3.3 The same failure without the GCE state

On a fresh `-r 7680` VM the same allocation fails under the stress script
and (with min_free_kbytes=8192) in generic/251, with a different detail: the
zones sit at their min watermark (or below a boosted one), compaction is
`skipped` for lack of free memory, and the 32 reclaimed pages are not enough
or are taken by a concurrent allocator; e.g.
`$W/stress-results/base-default-3-traced/trace-tail.txt`: reclaim of 2
folios, NULL after 46 us, while another dd allocated 32 order-4 folios in the
same 0.5 ms.  Common to all variants: one pass, then NULL.

### 3.4 Things ruled out

- Regression from 0e05a469c294 (v7.4-rc2): no.  With its
  `gfp_mask &= ~__GFP_DIRECT_RECLAIM` stanza disabled
  (`$W/v2-experiment-undo-0e05a469c294.patch`, experiment only) generic/251
  with min_free_kbytes=8192 failed 4/12 (base: 8/48) and the stress script
  still produced 23 write ENOMEMs per 120 s.
- Changed file contents: none seen; the "checksum changed" message is caused
  by missing md5sum output lines only.

### 3.5 Call sites that failed (all order 4)

GCE reports: only `filemap_create_folio()` (buffered read).  My runs on base:

| site | gfp | seen |
|---|---|---|
| `filemap_create_folio()` <- `filemap_read` | `GFP_HIGHUSER_MOVABLE\|__GFP_COMP` (0x140cca) | every failing run |
| `__filemap_get_folio_mpol()` <- `ext4_da_write_begin` <- write / copy_file_range | `...\|__GFP_WRITE` (0x141cca) | stress; GCE-like generic/251 (`cp`, 2 reports) |
| `__filemap_get_folio_mpol()` <- `__getblk_slow` <- `ext4_ext_grow_indepth` <- `ext4_ext_insert_extent` <- `ext4_ext_map_blocks` <- ... <- `ext4_do_writepages` (kworker) | `GFP_NOFS\|__GFP_MOVABLE\|__GFP_COMP` (0x40c48) | GCE-like generic/251 (2 reports) |

All three go through the two functions changed by fix.patch.  `sb_bread()` /
`sb_getblk()` use `__GFP_NOFAIL` and cannot fail; `sb_getblk_gfp()` callers
(fs/ext4/extents.c:558 `ext4_ext_getblk()`, fs/ext4/super.c:260) can.

### 3.6 `ext4_mb_release_inode_pa: free N, pa_free M` (separate ext4 issue)

Observed: the message from section 1 (GCE, once) and 7 more on the base
kernel (3 in `out-c-base-minfree8m-x30`, 3 in `out-f-base-gcelike-seq-2`, 1
in `out-h-base-gcelike-seq-3`) plus 1 on the V2 experiment kernel; always
free > pa_free by 1-3 blocks; only in generic/251 runs that also had
allocation failures; never in the more than 130 generic/251 runs without
allocation failures, never in the stress runs (which have thousands of read/write
ENOMEMs but no fstrim and little extent tree growth), and not in any run
with fix.patch, V6 or V7.  Where a kworker report was not suppressed by the
rate limit it precedes the error by ~1 s (2334.19 -> 2335.01 in
`out-f-base-gcelike-seq-2/dmesg.txt`).

Likely mechanism (code reading + that timing; **not proven**, I did not trace
it):

1. Delalloc writeback allocates data blocks from the inode's preallocation
   (`ext4_mb_use_inode_pa()`: `pa_free -= len`, block bitmap bits set).
2. `ext4_ext_insert_extent()` then needs a new tree level,
   `ext4_ext_grow_indepth()` (fs/ext4/extents.c:1332) calls
   `ext4_ext_getblk(..., __GFP_MOVABLE | GFP_NOFS)`, which on a 64k file
   system is an order-4 buffer cache folio allocation and fails -> `-ENOMEM`
   (this stack is in the kworker reports).
3. `ext4_ext_map_blocks()` (fs/ext4/extents.c:4522-4544) frees the blocks it
   just allocated only for `-EDQUOT`/`-ENOSPC` since 5422fe71d26d ("ext4:
   avoid infinite loops caused by residual data", v7.0-rc6, Cc: stable); any
   other error is treated as "metadata is corrupted" and the blocks are
   deliberately left allocated ("we'll just leak allocated blocks"), which
   includes the transient `-ENOMEM`.
4. Writeback retries the same logical range.  An inode PA maps logical to
   physical blocks 1:1 (`start = pa->pa_pstart + (fe_logical - pa->pa_lstart)`),
   so the retry gets the *same* physical blocks from the same PA and
   decrements `pa_free` a second time, while the bitmap bits were already
   set.
5. When the PA is discarded, `ext4_mb_release_inode_pa()`
   (fs/ext4/mballoc.c:5457-5464) counts more free bits in the bitmap than
   `pa_free` and calls `ext4_grp_locked_error()`.

Consequence if this is right: no on-disk damage (the bitmap is used as the
truth), but the file system gets its error flag set, and with
`errors=remount-ro`/`panic` an ENOMEM would take the file system down.  It
would not be specific to bs > ps, only practically unreachable with 4k
blocks, where the order-0 `GFP_NOFS` getblk does not fail.

## 4. Fixes and mitigations

### 4.1 `$W/fix.patch`: retry minimum-order allocations (tested; partial)

```diff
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
```

(`$W/fix-commit-message.txt` has a commit message draft, Fixes:
ab95d23bab22; no Signed-off-by.  mm/filemap.c, so it goes via
linux-mm/linux-fsdevel (willy, Jan Kara, akpm), not the ext4 tree.
checkpatch clean, no new build warnings.)

Why this shape:

- A minimum-order folio is to a bs > ps mapping what an order-0 page is to
  everybody else; `__GFP_RETRY_MAYFAIL` is the existing way to say "costly
  order, but retry reclaim and compaction before failing" (up to
  `MAX_RECLAIM_RETRIES` = 16 rounds, no OOM killer).
- Only allocations at exactly `min_order` and only when `min_order > 3` are
  changed (16k/32k/64k blocks on 4k pages).  Larger-folio attempts keep
  `__GFP_NORETRY`, readahead keeps failing fast (it has the
  `filemap_create_folio()` fallback), `__GFP_NORETRY` callers are left alone.
- The flag is applied to the folio allocation only, not to the gfp passed to
  `filemap_add_folio()`.  The alternative of setting the flag in the ext4
  mapping gfp mask (`$W/v3-ext4-only-alternative.patch`, in
  `ext4_set_inode_mapping_order()`) works equally well for file data in the
  stress test and could be carried in the ext4 tree, but the mapping mask is
  also used for order-0 allocations (xarray nodes, memcg charge), which are
  implicitly non-failing today and would *become* failable; it does not cover
  the block device mapping (the `__getblk_slow` site); and it leaves XFS and
  block devices with the same bug.
- It covers all sites of 3.5, page faults (`filemap_fault()` ->
  `__filemap_get_folio()`) and `do_read_cache_folio()`.

Why it is not complete (proven, `$W/out-c-fix-gcelike-seq-2/trace.txt`): in
the one failing run with the fix the allocation went through all 16 retries
in under 1 ms.  Every round: compaction of Normal deferred; direct reclaim
scanned ~21 folios at the tail of the inactive list and reclaimed none
because all were dirty (`nr_scanned=32 nr_reclaimed=0 nr_dirty=32
nr_activate_file=32`), yet reported progress (`nr_reclaimed=1`, the
`sc->compaction_ready` return in `do_try_to_free_pages()`), so nothing
throttled or waited.  An order <= 3 allocation in the same situation would be
throttled and keep trying until writeback and kswapd had made progress.

### 4.2 Test results

"fix" = base + fix.patch (`$W/bzImage.v1b`); "fix-v1" = the same without the
`do_read_cache_folio()` hunk (`$W/bzImage.v1`).  Experiments, not proposals:
"V2" = base with the 0e05a469c294 stanza disabled; "V3" = ext4-only gfp-mask
alternative; "V6" = fix.patch with `__GFP_NOFAIL` instead of
`__GFP_RETRY_MAYFAIL` (`$W/v6-experiment-nofail.patch`); "V7" = fix.patch
plus "do not skip `compaction_ready()` zones in direct reclaim for
`__GFP_RETRY_MAYFAIL`" (`$W/v7-experiment-fix-plus-reclaim.patch`).

generic/251 on ext4/64k, failed runs / runs:

| setup | base | V2 | fix-v1 | fix | V6 | V7 |
|---|---|---|---|---|---|---|
| GCE-like (aged VM, `-r 6656`, min_free_kbytes=53000) | **25/26** (3 VMs) | - | - | **1/23** (3 VMs) | 0/22 (2 VMs) | 0/22 (2 VMs) |
| fresh, `-r 7680`, min_free_kbytes=8192 | 8/48 | 4/12 | 0/12 | 0/30 | - | - |
| aged VM, `-r 7680`, default sysctls | 0/18 | - | 0/6 | - | - | - |

GCE-like details: base 25/26 on VMs d, f, h; fix 0/6, 1/6 and 0/11 on three
VMs (the one failure: a single `md5sum ... Cannot allocate memory`,
`mode:0x144cca(GFP_HIGHUSER_MOVABLE|__GFP_RETRY_MAYFAIL|__GFP_COMP)`, versus
~10 ENOMEM lines per failing run on base); V6 0/11 + 0/11; V7 0/11 + 0/11.
With the fix, V6 and V7 there were no allocation failure reports other than
that one, no `ext4_mb_release_inode_pa` errors, and no hung-task/stall
messages; the generic/251 run time was unchanged (42-50 s).  In the fresh
`min_free_kbytes=8192` variant all 8 base failures have the GCE signature;
0/42 with the fix (fix-v1 + fix) versus 8/48 is unlikely to be chance, but
the base rate varies between boots there (one base boot went 0/12).

Stress script (`-r 7680`, ENOMEM errors seen by dd):

| kernel | min_free_kbytes | duration | read ENOMEM | write ENOMEM |
|---|---|---|---|---|
| base | default (67584) | 120 s | 22 | 55 |
| base | default | 120 s | 67 | 105 |
| base | default (with ftrace) | 60 s | 10 | 22 |
| base | 8192 | 120 s | 330 | 675 |
| base | 262144 (same boot as the 67/105 run) | 120 s | 1 | 4 |
| V2 | default | 120 s | 0 | 23 |
| V3 | default | 120 s | 0 | 0 |
| V3 | 8192 | 120 s | 0 | 2 |
| fix-v1 | default | 120 s | 0 | 0 |
| fix-v1 | 8192 | 120 s | 0 | 0 |
| **fix** | default | 120 s | **0** | **0** |
| **fix** | default | 300 s | **0** | **0** |
| **fix** | 8192 | 120 s | 1 | 2 |

No regressions seen: the 213-test GCE sequence passed completely on fix-v1
and on the fix (1 + 3 VMs).  I did not run the full auto group
with the fix and did not measure performance beyond the stress script's pass
counts (writers: 181-217 passes per 120 s on base, including aborted ones,
versus 191-197 with the fix).

### 4.3 What a complete fix needs (mm design; two experiments run; neither is a reviewed proposal)

The page cache of a bs > ps mapping needs its minimum-order allocations to
have the semantics order <= 3 allocations have: wait for reclaim/writeback
and retry instead of failing.  Options, for the mm list to decide:

- `__GFP_NOFAIL` for these allocations (what `sb_getblk()` already does for
  the order-4 buffer cache): V6, 0/22 in the GCE-like
  setup.  Cost: such an allocation then loops for as long as no 64k block
  can be produced, unkillably, and the OOM killer is not invoked for this
  order (`__alloc_pages_may_oom()`, mm/page_alloc.c:4104-4106), so a real
  out-of-memory situation turns into a spin instead of an OOM kill or
  ENOMEM.
- Teach reclaim about them: V7 makes direct reclaim not back off for
  `compaction_ready()` zones when the caller passed `__GFP_RETRY_MAYFAIL`
  (so each of the 16 retries reclaims), 0/22 on top of fix.patch.  It changes
  behaviour for every `__GFP_RETRY_MAYFAIL` high-order user (hugetlb pool
  allocation, for one), and it does not obviously cover the traced failure
  of fix.patch, where reclaim did run and found only dirty folios; with
  0/22 versus the fix's 1/23 I cannot claim it is better than fix.patch
  alone.  More generally, direct reclaim backs
  off for `compaction_ready()` zones even when compaction is deferred for
  that zone and order, and reports that as progress; and kswapd stops
  balancing for the order after `compact_gap()` pages.  For orders that are
  the minimum of a mapping neither assumption ("somebody can compact") holds.

### 4.4 ext4: -ENOMEM from `ext4_ext_insert_extent()` (candidate; tested for the symptom only, needs review)

`$W/v4-experiment-ext4-enomem-free-blocks.patch`: treat `-ENOMEM` like
`-ENOSPC`/`-EDQUOT` in the error path of `ext4_ext_map_blocks()` (discard the
inode's preallocations and free the just-allocated blocks):

```diff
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
```

Tested on the base mm (so the ENOMEMs still happen), GCE-like setup, 2 VMs:
generic/251 failed 20/26 as expected, with 18 md5sum, 1 cp and 1 kworker
allocation failure reports, and **0** `ext4_mb_release_inode_pa` errors;
base had 4 such errors in 26 runs (0, 3 and 1 on its three VMs).  That is
consistent with the mechanism in 3.6 but not conclusive (the 4 base errors
came from 2 of its 3 VMs; 4 versus 0 in 26 runs each would happen by chance
roughly 5-10 % of the time), and only one kworker failure was
*reported* in the V4 runs (reports are rate-limited, so I cannot count how
often that path actually failed).

5422fe71d26d's commit message distinguishes "ENOSPC or EDQUOT: the
filesystem is fully consistent ... these errors can happen only early before
we've inserted the extent" from "some other error - this means metadata is
corrupted", which overlooks -ENOMEM: a transient error with a consistent
file system.  Whether freeing is right for *every* -ENOMEM that
`ext4_ext_insert_extent()` can return (i.e. that none of them can come after
the extent is already in the tree, the case that commit fixed) needs review;
I only checked the `ext4_ext_grow_indepth()` case, which fails before the
tree is modified.  The commit went in for v7.0-rc6 with Cc: stable.

### 4.5 Interim mitigation for the test appliance

**(a) Exclude the test (recommended until a kernel fix is in).**  Add to
`test-appliance/files/root/fs/ext4/cfg/64k.exclude`:

```
// generic/251 fails intermittently (3 of 5 runs) on a 4k page size
// kernel: md5sum's read() returns ENOMEM ("md5sum: page allocation
// failure: order:4" in the kernel log) and the test then reports
// "Checksums has changed" because of the missing md5sum lines.  With a
// 64k block size every page cache folio is at least order 4, and the
// page allocator gives up on an order > 3 allocation after a single
// reclaim pass even though almost all memory is reclaimable page cache.
// The file contents are not corrupted.  Remove this once the page cache
// retries minimum-order folio allocations (mm/filemap.c).
generic/251
```

The other configs that use `-b 65536` (`bigalloc_64k`, `encrypt_64k`,
`fast_commit_64k`, `orphan_file_64k`) are exposed in the same way; they were
not part of this run, so I have no failure data for them.  If they are run,
the same entry belongs in their exclude files (e.g. `#include "64k.exclude"`
the way `encrypt_64k.exclude` includes `encrypt.exclude`; `fast_commit_64k`
has no exclude file yet).

How good is it: it only hides this one test.  Any test that fills the page
cache while reading or writing on a 64k file system can get a spurious
ENOMEM (my stress script needs no fstrim and no aged VM), and excluding the
test also hides the `ext4_mb_release_inode_pa` error of 3.6, for which
generic/251 on 64k is currently the only reproducer I know.  In this GCE run
generic/251 was the only test that hit an allocation failure (3 reports in
all of am/syslog).

**(b) Raise `vm.min_free_kbytes` in the test VM (partial, untested for the
real failure).**  `echo 262144 > /proc/sys/vm/min_free_kbytes` cut the
stress script's errors from 172 to 5 per 120 s on the base kernel (one boot,
one run).  By the analysis in 3.2 a Normal high watermark well above the
fragment level (> ~130 MB here) should avoid the GCE state, but I did not
run generic/251 in the GCE-like setup with it, it costs a few hundred MB of
the VM's RAM, changes reclaim behaviour for every test, and the appliance
has no per-config sysctl hook today (`runtests.sh` only writes
`drop_caches`).  I would not rely on it.

**(c) Carry `$W/fix.patch` in the tested kernel** if clean 64k results are
needed before an mm fix is upstream: best of the three, but see 4.2 for its
remaining failure rate.

## 5. Confidence and open questions

Proven (observed directly):

- The GCE failure is ENOMEM from `filemap_create_folio()`'s order-4
  allocation; the checksum mismatch is only missing md5sum lines.
- The allocation's fate in `__alloc_pages_slowpath()`: one compaction
  attempt, one 32-page direct reclaim, one more compaction attempt, NULL
  (code, and traces on the base kernel from three different setups).
- The failure reproduces with the GCE signature and Mem-Info picture when
  memory size, Normal watermarks and VM age match GCE (25/26), and not when
  one of the three is missing at otherwise default settings (0/49).
- fix.patch removes most but not all failures (numbers in 4.2), and why the
  remaining one failed (16 no-progress rounds in < 1 ms on dirty folios with
  compaction deferred).
- 0e05a469c294 is not the cause (failures persist with it disabled).
- The `ext4_mb_release_inode_pa` error is in the GCE log and reproduces only
  together with allocation failures in generic/251.

Inferred (not directly observed):

- That the GCE VM failed by exactly the 3.2 sequence (identical Mem-Info, but
  the trace is from my reproduction).
- kswapd's role in 3.2 (code reading).
- The mechanism of the `ext4_mb_release_inode_pa` error (3.6): code reading
  plus timing.  The V4 experiment is consistent with it but
  not statistically conclusive.
- Why only md5sum failed in GCE (sparse-file hypothesis).

Not done / open:

- No run of the full auto group with fix.patch; no performance evaluation
  (the retries could add latency under memory pressure).
- The fix and its variants were only tested on ext4; XFS bs > ps and bs > ps
  block devices should behave the same but were not run.
- The GCE-like setup matches MemTotal and the Normal watermarks, not the
  zone sizes (kvm: DMA32 2.0 GB / Normal 4.5 GB; GCE: 3.0 / 3.5 GB), and uses
  a fast local disk instead of a PD.
- Why GCE reports 6.28 GiB for a "7680 MB" VM I did not look into; it matters
  for anyone reproducing memory-pressure failures with `kvm-xfstests -r 7680`.
- generic/251 passed 2 of 5 times in GCE but only 1 of 26 times in my
  GCE-like setup, so my reproduction is somewhat harsher than GCE.
