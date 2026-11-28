# nodalloc: generic/791 (ext3, ext3conv) and generic/563 (ext3)

**Status: final.**  Every result below was observed in the runs named next to
it; inferences and things not checked are listed in 1.5 and 2.5.

Work area: `W=/tmp/ext4-triage/nodalloc`.  Base kernel =
`/tmp/ext4-triage/bzImage` (HEAD 3ccf65b9a77a,
`7.4.0-rc4-xfstests-00263-g3ccf65b9a77a`).  v7.3 baseline =
`$W/build73/arch/x86/boot/bzImage` (c03c1a14507d, same config).

The two problems are unrelated to each other, and neither is a regression in
this tree: both fail identically on v7.3.

Files:

| file | what |
|---|---|
| `$W/xfstests-generic-791.patch` | xfstests fix for generic/791 |
| `$W/xfstests-generic-563.patch` | xfstests fix for generic/563 |
| `$W/kernel-mballoc-lg-orig-goal-len.patch` | kernel patch (mballoc), see 1.4a |
| `$W/t791.sh`, `$W/t791b.sh`, `$W/t563.sh` | hand-run guest scripts with tracing |
| `$W/out/t791.base-kernel.out`, `$W/out/t791b.base-kernel.out` | their output on the base kernel |
| `$W/out/t791b.v7.3.out`, `$W/out/t563.v7.3.out` | their output on v7.3 |
| `$W/out/t563.base-kernel.out`, `$W/out/t563.trace.*` | generic/563 read trace, base kernel |
| `$W/repro-base.log`, `$W/repro-v73.log` | plain kvm-xfstests runs of both tests |
| `$W/out/tfix.base-kernel.out`, `$W/out/res-B/`, `$W/out/res-C/` | GCE-like repro of 791 on ext3conv, and first run of the patched tests |
| `$W/out/tfix2.patched-tests.base-kernel.out` | patched tests, all ext4 configs + 4 extra runs on ext3/ext3conv, base kernel |
| `$W/out/tother.base-kernel.out` | unpatched vs. patched tests on xfs, btrfs, ext2, f2fs, base kernel |
| `$W/pk/` | everything run on the kernel with the mballoc patch (`$W/build/arch/x86/boot/bzImage`) |

---

# 1. generic/791 on ext4/ext3 and ext4/ext3conv

## 1.1 Symptom (GCE, 5 of 5 on each config)

`791.out.bad`: `could not format a long enough extent on an empty fs??`

`791.full`, ext3 (shard `ac`): `0: [0..7]: 137936..137943 8 0x1000`
`791.full`, ext3conv (shard `af`): `0: [0..7]: 11848..11855 8 0x0`

i.e. the first extent of the freshly written 16k file is a single block:
fs block 17242 on ext3, fs block 1481 on ext3conv.

## 1.2 Reproduction (base kernel)

- `VMROOT=$W /tmp/ext4-triage/runvm.sh nodalloc-r /tmp/ext4-triage/bzImage -r 7680 -c ext4/ext3,ext4/ext3conv -C 3 generic/563 generic/791`
  (`$W/repro-base.log`): generic/791 **failed 3 of 3 on ext3**, **passed 3 of
  3 on ext3conv**.
- ext3conv fails only when the scratch disk is non-rotational.  In a shell VM
  with `echo 0 > /sys/block/vd[c-f]/queue/rotational` before
  `FSTESTCFG=ext4/ext3conv FSTESTSET=generic/791 /root/runtests.sh`
  (`$W/tfix.sh` phase B, `$W/out/tfix.base-kernel.out`): **failed 5 of 5**,
  and `791.full` is `0: [0..7]: 11848..11855 8 0x0`, the same block as on GCE.
  (kvm-xfstests' virtio disks report `rotational=1`.  That the GCE scratch
  device is non-rotational is an inference from the identical block number; I
  cannot read the GCE VM's sysfs.)
- By hand (`$W/t791.sh`, `$W/t791b.sh`: mkfs with the config's options, mount
  `-o block_validity,nodelalloc`, one mount/unmount cycle like the test, then
  `xfs_io -f -c "pwrite -S 0x58 0 16384" -c fsync /mnt/x791/a` with the ext4
  mballoc tracepoints and `sched_migrate_task` enabled; 2 CPUs).  Block maps
  from `debugfs -R "stat /a"`, identical in every repetition:

| case (base kernel) | block map of `/a` | 791 would |
|---|---|---|
| ext3 opts, nodelalloc (3 runs) | `(0):17242, (1-3):17408-17410` | fail |
| ext3 opts, nodelalloc, `taskset -c 0` | `(0):17242, (1-3):17408-17410` | fail |
| ext3 opts, nodelalloc, one 16k buffered write (`-b 16384`) | `(0):17242, (1-3):17408-17410` | fail |
| ext3 opts, nodelalloc, one 16k O_DIRECT write | `(0):17242, (1-3):17408-17410` | fail |
| ext3 opts, nodelalloc, another file written first on each CPU | `(0-3):17920-17923` | pass |
| ext3 opts, nodelalloc, `cat /proc/fs/ext4/vdc/mb_groups` first (initialises every buddy) | `(0-3):17408-17411` | pass |
| ext3 opts, **delalloc** | `(0-3):17242-17245` | pass |
| ext3conv opts, nodelalloc, rotational disk (3 runs; also pinned to cpu0 / cpu1) | `(0-3):66560-66563` | pass |
| ext3conv opts, nodelalloc, `mb_max_linear_groups=0` (what a non-rotational disk gets) | `(0):1481, (1-3):1536-1538` | fail |
| ext3conv opts, nodelalloc, `mb_max_linear_groups=0`, `mb_groups` read first | `(0-3):1536-1539` | pass |
| ext3conv opts, delalloc, `mb_max_linear_groups=0` | `(0-3):1481-1484` | pass |
| default mkfs (flex_bg), nodelalloc, rotational disk | `(0-3):131072-131075` | pass |
| default mkfs (flex_bg), nodelalloc, `mb_max_linear_groups=0` | `(0):33409, (1-3):33792-33794` | fail |

  So the full block map on the failing configs is: block 0 alone at the first
  free block of the inode's block group (ext3: 17242, group 0 has
  `Free blocks: 17242-32767`; ext3conv: 1481, `Free blocks: 1481-32767`), and
  blocks 1-3 contiguous at the next 512-block-aligned free chunk
  (17408 = 34 x 512, 1536 = 3 x 512).

## 1.3 Root cause

**Kernel bug in mballoc, present since v6.5 (7e170922f06b "ext4: Add
allocation criteria 1.5 (CR1_5)"), not a regression in this tree.**  The first
data-block allocation after mount does not create the locality-group
preallocation it was normalized for; it allocates only the single requested
block, at the first free block of the goal group.  The next allocation creates
the preallocation somewhere else, so the first block of the first small file
written after mount is separated from the rest when the blocks are allocated
one write() at a time (nodelalloc).  generic/791 (new in xfstests in
2026-03, 29d120e41) is the first test that depends on those blocks being
contiguous.

What it is *not* (all checked): the xfs_io process does not migrate between
the write() calls (all four allocations are on the same CPU in every trace,
and pinning with `taskset` changes nothing), so the per-CPU
`s_locality_groups` are not involved; `ext4_find_goal()`/`ext4_find_near()`
for the indirect-mapped file returns the previous block (not previous + 1) as
goal, but the goal does not decide anything here; no mballoc change merged
after v7.3 is involved.

Mechanism, step by step (line numbers are fs/ext4/mballoc.c at 3ccf65b9a77a):

1. Each write() allocates one block (`ext4_request_blocks: ... len 1`).  The
   file is small, so `ext4_mb_group_or_file()` (5836) marks the request
   `EXT4_MB_HINT_GROUP_ALLOC` and `ext4_mb_normalize_group_request()` (4318)
   raises the goal length to `s_mb_group_prealloc` = 512 blocks.
2. `ext4_mb_initialize_context()` (5924) had set
   `ac->ac_orig_goal_len = ac->ac_g_ex.fe_len` *before* normalization, i.e.
   to 1.  `ext4_mb_normalize_request()` updates `ac_orig_goal_len` after
   normalizing an inode-PA request (4666), but the locality-group branch
   returns before that, and `ext4_mb_normalize_group_request()` does not set
   it.  So for lg requests `ac_orig_goal_len` stays at the caller's length.
3. Right after mount no group's buddy is initialised.  For the cheap criteria
   `ext4_mb_good_group_nolock()` (2810-2834) refuses to initialise a group
   unless it is the first group of a flex_bg or has `BLOCK_UNINIT` set; and
   the "optimized scan" xarrays only contain initialised groups.
   - ext3 config (no flex_bg, no uninit_bg/metadata_csum): every group is
     skipped, with or without the linear pre-scan.
   - ext3conv config (no flex_bg, but `BLOCK_UNINIT` groups): on a rotational
     device the linear pre-scan (`s_mb_max_linear_groups` = 4, set at
     3842-3845, used at 1213-1215) walks groups 0,1,2 and group 2 is
     `BLOCK_UNINIT` (groups 0 and 1 hold superblock copies and are not: the
     trace shows the prefetch reading their bitmaps but not group 2's), so it
     is initialised and a 512-block chunk is found at
     CR_POWER2_ALIGNED (trace: `result 2/1024/512@0 ... cr CR_POWER2_ALIGNED`),
     which is why the test passes under kvm-xfstests.  On a non-rotational
     device `s_mb_max_linear_groups` is 0, only the (empty) xarrays are
     consulted, and nothing is found.
   - default mkfs: the file's goal group is group 1 (regular files start in
     the second group of the flex_bg), which is not the first of its flex_bg,
     so the same happens on a non-rotational device.
4. CR_POWER2_ALIGNED, CR_GOAL_LEN_FAST and CR_BEST_AVAIL_LEN all fail, and at
   the end of `ext4_mb_scan_groups_best_avail()` (1134-1135):
   `/* Reset goal length to original goal length before falling into CR_GOAL_LEN_SLOW */`
   `ac->ac_g_ex.fe_len = ac->ac_orig_goal_len;` cuts the goal from 512 back
   to 1.
5. CR_GOAL_LEN_SLOW initialises the goal group and takes exactly one block
   from its first free extent.  Since the found length is not larger than the
   request, `ext4_mb_new_blocks()` (6331-6333) drops the PA: no locality-group
   preallocation exists after the first allocation.
6. The second write() finds group 0 initialised, CR_POWER2_ALIGNED succeeds,
   a 512-block lg PA is created at the next 512-aligned free chunk and blocks
   1-3 come out of it.

Evidence (trace, base kernel, ext3, `$W/out/t791b.base-kernel.out`; the
`goal` field of `ext4_mballoc_alloc` is `ac_g_ex` at the end of the
allocation):

```
ext4_request_blocks: ino 12 flags HINT_DATA len 1 lblk 0 goal 28672
ext4_mballoc_alloc: inode 12 orig 0/28672/1@0 goal 0/28672/1@0 result 0/17242/1@0 blks 8 grps 1 cr CR_GOAL_LEN_SLOW flags HINT_DATA|HINT_GRP_ALLOC tail 1 broken 2
ext4_allocate_blocks: ino 12 flags HINT_DATA len 1 block 17242 lblk 0 goal 28672
ext4_request_blocks: ino 12 flags HINT_DATA len 1 lblk 1 goal 17242
ext4_mb_new_group_pa: ino 12 pstart 17408 len 512 lstart 17408
ext4_mballoc_alloc: inode 12 orig 0/17242/1@1 goal 0/17242/512@1 result 0/17408/512@1 blks 1 grps 1 cr CR_POWER2_ALIGNED flags HINT_DATA|HINT_GRP_ALLOC tail 512 broken 1024
ext4_allocate_blocks: ino 12 flags HINT_DATA len 1 block 17408 lblk 1 goal 17242
ext4_request_blocks: ino 12 flags HINT_DATA len 1 lblk 2 goal 17408
ext4_mballoc_prealloc: inode 12 orig 0/17408/1@2 result 0/17409/1@2
ext4_allocate_blocks: ino 12 flags HINT_DATA len 1 block 17409 lblk 2 goal 17408
ext4_request_blocks: ino 12 flags HINT_DATA len 1 lblk 3 goal 17409
ext4_mballoc_prealloc: inode 12 orig 0/17409/1@3 result 0/17410/1@3
ext4_allocate_blocks: ino 12 flags HINT_DATA len 1 block 17410 lblk 3 goal 17409
```

The first allocation is a group-alloc request (`HINT_GRP_ALLOC`) that ends in
CR_GOAL_LEN_SLOW with goal length 1 and no `ext4_mb_new_group_pa` event; the
second has goal length 512 and creates the PA.  ext3conv with
`mb_max_linear_groups=0` shows the same pair
(`goal 0/16384/1@0 result 0/1481/1@0 ... cr CR_GOAL_LEN_SLOW`, then
`ext4_mb_new_group_pa: pstart 1536 len 512`).

Experiments that pin the mechanism down:

- Initialising all buddies before the first write (`cat
  /proc/fs/ext4/vdc/mb_groups`) makes the first allocation succeed at
  CR_POWER2_ALIGNED with goal length 512 and the file contiguous, on ext3 and
  on ext3conv with `mb_max_linear_groups=0`.
- With the one-line kernel patch below, the first allocation still goes to
  CR_GOAL_LEN_SLOW but keeps goal length 512 and creates the PA
  (`ext4_mb_new_group_pa: pstart 17242 len 512`,
  `goal 0/22528/512@0 result 0/17242/512@0 ... cr CR_GOAL_LEN_SLOW`), and the
  file is `(0-3):17242-17245`.
- delalloc passes for a different reason than a preallocation: the single
  4-block request also falls to CR_GOAL_LEN_SLOW, with the goal reset to 4
  (`goal 0/0/4@0 result 0/17242/4@0 ... cr CR_GOAL_LEN_SLOW`), so the four
  blocks are contiguous but, again, no lg PA is created.

Regression check: v7.3 (c03c1a14507d, same config) gives exactly the same
block maps and traces for the ext3, ext3conv and ext3conv-with-linear=0 cases
(`$W/out/t791b.v7.3.out`), and generic/791 fails 5 of 5 on ext3 and
passes on ext3conv there too (`$W/repro-v73.log`; the log only shows that the
output stops after the header line, same shape as the `_fail`).  So no bisect
was needed.  That the behaviour dates from 7e170922f06b (v6.5-rc1) is from
reading the code and `git log -S ac_orig_goal_len`; I did not run a v6.4
kernel to confirm that it allocates contiguously.

Classification: genuine but minor allocator bug (lost small-file
preallocation on the first allocation(s) after mount, slightly worse
small-file packing; no data-integrity impact), plus a test that assumes more
than any file system promises (four separate one-block allocations being
physically contiguous).

## 1.4 Fix

Two independent fixes; I recommend both.  Either one alone makes generic/791
pass on ext3 and ext3conv.

### 1.4a Kernel: `$W/kernel-mballoc-lg-orig-goal-len.patch`

(Full description with `Fixes:` tag is in the file; no Signed-off-by.  It was
written with AI assistance: the submitter has to review it and add the
Signed-off-by and the Assisted-by tag used in this tree.  checkpatch: 0
errors, 0 warnings.  Maintainers per get_maintainer.pl: tytso, adilger, and
reviewers Baokun Li, Jan Kara, Ojaswin Mujoo (author of 7e170922f06b), Ritesh
Harjani, Zhang Yi; linux-ext4.  Not a security issue.)

```diff
--- a/fs/ext4/mballoc.c
+++ b/fs/ext4/mballoc.c
@@ -4322,6 +4322,7 @@ static void ext4_mb_normalize_group_request(struct ext4_allocation_context *ac)
 
 	BUG_ON(lg == NULL);
 	ac->ac_g_ex.fe_len = EXT4_SB(sb)->s_mb_group_prealloc;
+	ac->ac_orig_goal_len = ac->ac_g_ex.fe_len;
 	mb_debug(sb, "goal %u blocks for locality group\n", ac->ac_g_ex.fe_len);
 }
```

Other users of `ac_orig_goal_len`: the `s_bal_len_goals` statistic (4711,
"did we allocate as much as normalizer originally wanted?", which becomes
correct for lg requests) and `ext4_mb_new_inode_pa()` (5273, inode PAs only).

Tested (kernel `$W/build/arch/x86/boot/bzImage`,
`7.4.0-rc4-xfstests-00263-g3ccf65b9a77a-dirty`):

- Hand-run allocation cases (`$W/t791b.sh`, output
  `$W/pk/t791b.patched-kernel.out`): the file is one extent in all eight
  cases, e.g. ext3 `(0-3):17242-17245` (before: `(0):17242, (1-3):17408-17410`),
  ext3conv with `mb_max_linear_groups=0` `(0-3):1481-1484` (before:
  `(0):1481, (1-3):1536-1538`), default mkfs + nodelalloc with
  `mb_max_linear_groups=0` `(0-3):33409-33412` (before: `(0):33409,
  (1-3):33792-33794`).  The first allocation now creates the PA:
  `ext4_mb_new_group_pa: ino 12 pstart 17242 len 512` /
  `goal 0/22528/512@0 result 0/17242/512@0 ... cr CR_GOAL_LEN_SLOW`.
- The reproducer quoted in the patch description, run as written (only
  `-q -F` added to mkfs; `$W/tother.sh`, `$W/out/tother.base-kernel.out`,
  `$W/pk/commitmsg-repro.patched-kernel.out`): base kernel `(0):1481, (1-3):1536-1538`, patched kernel
  `(0-3):1481-1484`.
- **Unmodified** generic/791 with the disks marked non-rotational
  (`$W/tfix2.sh unpatched`, output
  `$W/pk/tfix2.unpatched-tests.patched-kernel.out`): ext3 **5 of 5 pass**,
  ext3conv **5 of 5 pass** (base kernel: 0 of 3 on ext3 with a rotational
  disk, 0 of 5 on ext3conv with a non-rotational disk, 0 of 5 on both on GCE);
  4k, 1k, nojournal, adv, dioread_nolock, bigalloc_4k, bigalloc_1k pass (1 run
  each); encrypt and data_journal are not run (no O_DIRECT, same as on GCE).
  generic/563 still fails on ext3 with this kernel (25 of 25 attempts), as
  expected: it is a separate test bug (section 2).
- `-g quick` on ext4/ext3, ext4/ext3conv and ext4/4k with the patched kernel:
  (`$W/pk/quick-{ext3,ext3conv,4k}.log`, rotational disks, 1 run each):
  4k: 499 tests (55 skipped), no failures; ext3: 493 tests (129 skipped),
  only generic/563 failed (the test bug of section 2; generic/791 passed);
  ext3conv: 497 tests (56 skipped), only generic/371 failed (5 of 5
  attempts, `pwrite: No space left on device`).  generic/371 passed on GCE,
  so I compared directly, `-c ext4/ext3conv -C N generic/371`
  on both kernels at the same time (`$W/g371-base*.log`,
  `$W/pk/g371-patched*.log`): **base kernel 12 failures in 70 runs, patched
  kernel 11 in 70**.  So generic/371 is already flaky on ext3conv under
  kvm-xfstests without the patch, at the same rate; the patch is not the
  cause.  (I have no `-g quick` baseline of the unpatched kernel from this
  machine; the comparison for the other tests is with the GCE `-g auto`
  results, where ext3 failed only 563/791, ext3conv only 791, 4k nothing.)
- Not tested: other configs with `-g quick`/`-g auto`, performance or
  fragmentation effects of creating the preallocation in these cases, KUnit
  (`fs/ext4/mballoc-test.c` is not built in this config).

### 1.4b xfstests: `$W/xfstests-generic-791.patch`

Stop requiring that the whole file is one extent.  The test only needs the
device sector of the third block; get it from a ranged fiemap of that block.
(Writing the four blocks with one `pwrite -b`, as suggested in the task, does
not help: with nodelalloc the buffered write path still allocates block by
block, and even a single 16k O_DIRECT write gives `(0):17242,
(1-3):17408-17410` on ext3, see the table in 1.2.)

```diff
--- a/tests/generic/791
+++ b/tests/generic/791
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
```

The bad sector is the same one as before whenever the file is one extent
(`phys_start + 2 * fs_blksz / 512`).  On ext4 the ranged fiemap returns the
extent clamped to the queried block (`0: [16..23]: 139272..139279 8 0x1001`);
the patch also handles an unclamped extent (`ext_off`).

Tested on the base (unpatched) kernel with the disks marked non-rotational
(`$W/tfix.sh`, `$W/tfix2.sh`; outputs `$W/out/tfix.base-kernel.out`,
`$W/out/tfix2.patched-tests.base-kernel.out`):

- generic/791: ext3 **6 of 6 pass**, ext3conv **6 of 6 pass** (unpatched test,
  same kernel, same non-rotational setup: ext3conv 0 of 5; ext3 0 of 3 with a
  rotational disk).  The `.full` files confirm that the failing layout was
  really exercised, e.g. ext3conv: first extent `0: [0..7]: 11848..11855`.
  4k and 1k pass 2 of 2; nojournal, adv, dioread_nolock, bigalloc_4k and
  bigalloc_1k pass 1 of 1; encrypt and data_journal are not run, for the same
  reason as on GCE with the unpatched test (`ext4 encryption doesn't support
  O_DIRECT` / `ext4 data journaling doesn't support O_DIRECT`).
- Other file systems, unpatched vs. patched test on the base kernel
  (`$W/tother.sh`, `$W/out/tother.base-kernel.out`): xfs/4k, xfs/1k, xfs/realtime
  and f2fs/default pass before and after; btrfs/4k and ext2/default are not
  run before and after (`... does not support fanotify ioerrors`).
- Not tested: ext4/64k, ext4/dax, any kernel other than the base kernel.

Stop-gap for the appliance until one of the fixes is in (add to both
`cfg/ext3.exclude` and `cfg/ext3conv.exclude`):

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

## 1.5 Confidence and open questions

Proven by trace and experiment: the block maps; that the first allocation is
a locality-group request that ends in CR_GOAL_LEN_SLOW with goal length 1 and
creates no PA while the second creates a 512-block PA elsewhere; that CPU
migration and the goal value play no role; that initialising the buddies
first, or the one-line kernel change, makes the file contiguous; that
ext3conv fails if and only if `mb_max_linear_groups` is 0 in my runs; that
v7.3 behaves identically.

Inferred, not directly observed: that the GCE scratch device is
non-rotational (supported by the identical block number 1481); that kernels
before v6.5 allocate contiguously here (from the commit history only).

Not checked: generic/791 on ext4/64k (you are handling it; the xfstests patch
here was not run on 64k and may or may not affect that failure).

---

# 2. generic/563 on ext4/ext3

## 2.1 Symptom (GCE, shard `ac`, 5 of 5)

`results-ext3/generic/563.out.bad`:

```
write -> read/write
read has value of 66560
read is NOT in range -33792 .. 33792
write is in range
```

`563.full` shows that the `pwrite -b $blksize` overwrite of the 16 MiB file is
done in **16384** ops (`16 MiB, 16384 ops`), i.e. `blksize` is **1024**, not
4096: the file system that the test makes on its loop device has 1k blocks.

## 2.2 Reproduction

`VMROOT=$W /tmp/ext4-triage/runvm.sh nodalloc-r /tmp/ext4-triage/bzImage -r 7680 -c ext4/ext3,ext4/ext3conv -C 3 generic/563 generic/791`
(`$W/repro-base.log`): generic/563 failed 3 of 3 on ext3 with the same
`read has value of 66560`, passed 3 of 3 on ext3conv.  On v7.3
(`$W/repro-v73.log`): failed 5 of 5 on ext3 with `read has value of 66560`,
passed on ext3conv.

## 2.3 Root cause: test bug (tolerance not scaled when the I/O size was doubled, exposed when the loop device was shrunk)

The 66560 bytes are exactly the 65 indirect blocks of a 16 MiB file on a
1k-block, non-extent file system; nothing else is read.

Observed (`$W/t563.sh`, output `$W/out/t563.base-kernel.out`; the script
does what the test's "write -> read/write" phase does, with
`block:block_bio_queue` filtered on reads plus a stack trace, and compares the
blocks read from the loop device with the `(IND)`/`(DIND)` blocks listed by
`debugfs -R "stat /file"`):

| case | fs block size | cgroup A `rbytes` | read bios on loop dev | indirect blocks of the file (debugfs) | reads that are not indirect blocks |
|---|---|---|---|---|---|
| ext3 opts, 64 MiB loop dev, 16 MiB file (= the test today) | 1024 | 66560 | 65 x 1k | 65 | none |
| ext3 opts, 64 MiB loop dev, 8 MiB file (= iosize before f5822b2bc) | 1024 | 33792 | 33 x 1k | 33 | none |
| ext3 opts, loop dev = whole 5G scratch dev (= before 83760720b) | 4096 | 20480 | 5 x 4k | 5 | none |
| ext3 opts + `-b 4096`, 64 MiB loop dev | 4096 | 20480 | 5 x 4k | 5 | none |
| ext3conv opts, 64 MiB loop dev | 1024 | 1024 | 1 x 1k | 0 | 1 (extent tree block 819) |

All reads are issued by the `xfs_io` that does the overwrite (so they are
correctly charged to cgroup A), from:

```
ext4_read_bh <- ext4_get_branch <- ext4_ind_map_blocks <- ext4_map_query_blocks
<- ext4_map_blocks <- _ext4_get_block <- ext4_block_write_begin <- ext4_write_begin
<- generic_perform_write <- ext4_buffered_write_iter
```

i.e. the write has to map every block and therefore reads the whole indirect
tree back in (the file system was remounted by the test's `reset()`).  That is
the same call chain that xfstests commit 69db2233f ("generic/563: tolerate
small reads in "write -> read/write" sub-test", 2021) quotes as expected
behaviour.  16 MiB at 1k = 16384 blocks = 12 direct + 1 IND (256 blocks) +
1 DIND + 63 IND = 65 indirect blocks = 66560 bytes.  For 8 MiB it is
1 + 1 + 31 = 33 blocks = 33792 bytes, which is exactly the tolerance in the
test ("On ext2/3 with 1k block size, the read bytes is as large as 33792").

The task description assumed a 4k-block file system (5 indirect blocks plus
11 unexplained 4k reads plus a 1k read).  That is not what happens: there are
no unexplained reads; 66560 = 65 x 1024.

Why it started failing (from the xfstests history, `git log tests/generic/563`):

1. f5822b2bc (2025-08-25) "generic/563: Increase the iosize to cover for btrfs
   higher node sizes" doubled `iosize` from 8 MiB to 16 MiB but left the fixed
   33792-byte tolerance, which is exact for 8 MiB at 1k.  From then on an
   ext2/ext3-style 1k file system could not pass.
2. That did not show on ext4/ext3 because the loop device was as large as the
   scratch device (5G), so mke2fs chose 4k blocks (the `ext3` config has no
   `-b`; 4k is only mke2fs's default for that size): 5 indirect blocks, 20480
   bytes, within tolerance.
3. 83760720b (2026-07-25) "generic/563: limit loop device size" made the loop
   device 64 MiB (`_small_fs_size_mb $((iosize * 4 / 1024 / 1024))`).  mke2fs
   picks 1k blocks for a file system that small, and the test now fails on
   every indirect-mapped config.  ext3conv gets a 1k file system too, but it
   uses extents, so it only reads one extent-tree block.

History of passing: neither `ext3.exclude` nor any other exclude file under
`test-appliance/files/root/fs/ext4/` mentions generic/563, so it was passing
on ext4/ext3 before the appliance picked up 83760720b (the xfstests in the
GCE image is v2026.09.22-13-g2703f25c0).  I did not find older result sets to
confirm the exact date.

Kernel: not involved.  v7.3 gives byte-identical numbers for all five rows
above (`$W/out/t563.v7.3.out`).

## 2.4 Fix: xfstests patch (`$W/xfstests-generic-563.patch`)

Compute the tolerance from the file size and block size instead of hard-coding
the 8 MiB/1k value:

```diff
--- a/tests/generic/563
+++ b/tests/generic/563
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
```

For 16 MiB this gives 67584 at 1k (66 blocks; 65 are needed), 33792 at 4k
(unchanged; 20480 needed) and 131072 at 64k (two blocks; the old value was
smaller than a single 64k block).  It is not restricted to ext2/3/4 on
purpose, the bound is a small number of blocks for every file system; if
upstream prefers, the formula can be put under `case $FSTYP in ext[234])`.

Tested on the base kernel with the disks marked non-rotational, patched test
copied into the appliance in a shell VM (`$W/tfix.sh`, `$W/tfix2.sh`,
`$W/tother.sh`; outputs `$W/out/tfix.base-kernel.out`,
`$W/out/tfix2.patched-tests.base-kernel.out`, `$W/out/tother.base-kernel.out`):

- ext4/ext3: **6 of 6 pass** (before: 0 of 3 locally, 0 of 5 on GCE, and 0 of
  25 attempts in the run with the patched kernel).
- ext4/ext3conv 6 of 6, 4k and 1k 2 of 2, encrypt, nojournal, adv,
  dioread_nolock, data_journal, bigalloc_4k, bigalloc_1k 1 of 1: all pass, as
  before.
- ext2/default: **fails 5 of 5 with the unpatched test** (same
  `read has value of 66560`), **passes with the patch** (1 run).  So the bug
  is not specific to the ext4 driver's ext3 emulation config.
- xfs/4k, xfs/1k, xfs/realtime, btrfs/4k, f2fs/default: pass before and after
  (1 run each).
- Not tested: ext4/64k, ext4/dax.

Stop-gap if the xfstests patch is not wanted in the appliance right away,
for `test-appliance/files/root/fs/ext4/cfg/ext3.exclude`:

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

(An alternative appliance-side mitigation would be to add `-b 4096` to
`EXT_MKFS_OPTIONS` in `cfg/ext3`; with 4k blocks the read is 20480 bytes, see
the table.  I did not test that through the appliance config, only by hand.)

## 2.5 Confidence

Proven: the block size (1k), that the reads are exactly the file's 65 indirect
blocks and nothing else, who issues them and from which code path, the
8 MiB / 4k / whole-device comparison points, identical behaviour on v7.3, and
that the patched test passes on ext3/ext3conv/4k/1k.  Inferred from the
xfstests git history, not from old result sets: that the test passed on
ext4/ext3 until the appliance picked up 83760720b.

---

# 3. Side observation (not part of the task, not investigated)

generic/371 on ext4/ext3conv fails intermittently under kvm-xfstests on the
**unpatched** base kernel: 12 of 70 runs (`$W/g371-base.log`,
`$W/g371-base-30.log`, `$W/g371-base-30b.log`), with
`pwrite: No space left on device` in the output.  It passed on GCE.  I did
not look into why (the local virtio disks are rotational and much slower
than the GCE disks, which may matter for an ENOSPC race between `rm` and
allocation; that is a guess).
