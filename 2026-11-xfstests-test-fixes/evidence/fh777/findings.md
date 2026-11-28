# generic/777 on ext4/adv (inline_data + fast_commit)

All paths below are under `W=/tmp/ext4-triage/fh777/` unless absolute.
Kernel line numbers refer to HEAD `3ccf65b9a77a`.

**Verdict:** ext4 kernel bug, long-standing (not a regression; v7.3 fails
identically; code path unchanged since inline directories were added in v3.8).
`inline_data` is responsible, `fast_commit` is not involved.
`ext4_get_parent()` cannot find the parent of a directory with inline data.
Same root cause as the existing `generic/477 // EXPFAIL` entry in
`adv.exclude`.  A tested kernel fix is in `fix.patch`.

## 1. Symptom (GCE artifacts, shard ag, 5 of 5 runs)

`results-ltm-20261125221427/ag/ext4/results-adv/generic/777.out.bad`:

    test_file_handles after cycle mount
    open_by_handle(/xt-vdd/file000000) returned 116 incorrectly on a linked file!
    ... (file000001 .. file000009)
    open_by_handle(/xt-vdd) returned 116 incorrectly on a linked dir!

and the same block after "rename parent" and "rename grandparent".

Correction to the triage note "non-connectable handles (generic/477 and
friends) evidently work": generic/477 was **not run** on adv.  `ag/runtests.log`
line 454 says `generic/477        [expunged]`, because
`test-appliance/files/root/fs/ext4/cfg/adv.exclude` has

    // This test simulates open by file handle; the problem is that file handles
    // for inline directories doesn't work.  This is definitely an ext4 bug with
    // the inline_data feature.  We need to fix this...
    generic/477	// EXPFAIL

The other exportfs tests (generic/426, 467, 756) passed on adv in the GCE run.
generic/777 has been in xfstests since v2025.05.25 (commit b7680adf9); I have
no older run results, so I cannot say when it first showed up as a failure in
this test setup.

## 2. Reproduction

Kernels: `/tmp/ext4-triage/bzImage` (base, HEAD), `bzImage-v73` (v7.3
c03c1a14507d, same config), `bzImage-instr` (HEAD + `debug-instrument.patch`,
trace_printk only), `bzImage-fix` (HEAD + `fix.patch`).

    VMROOT=$W /tmp/ext4-triage/runvm.sh base /tmp/ext4-triage/bzImage -a \
        -c ext4/adv,ext4/inline,ext4/fast_commit,ext4/4k generic/477 generic/777

(`-a` disables the exclude files so that 477 runs on adv; default VM memory,
not `-r 7680`.)  Failing tests are re-run automatically, 5 runs in total.

| kernel | config | generic/477 | generic/777 | log |
|---|---|---|---|---|
| HEAD 3ccf65b9a77a | adv (inline_data,fast_commit) | fail 5/5 | fail 5/5 | `run-base.log` |
| HEAD | inline (inline_data) | fail 5/5 | fail 5/5 | `run-base.log` |
| HEAD | fast_commit | pass 1/1 | pass 1/1 | `run-base.log` |
| HEAD | 4k | pass 1/1 | pass 1/1 | `run-base.log` |
| v7.3 | adv | fail 5/5 | fail 5/5 | `run-v73.log` |
| v7.3 | inline | fail 5/5 | fail 5/5 | `run-v73.log` |
| v7.3 | 4k | pass 1/1 | pass 1/1 | `run-v73.log` |

The 777 output on adv is identical to the GCE out.bad (modulo the mount point
name).  477 fails only on the directory handle
(`open_by_handle(/vdd) returned 116 incorrectly on a linked dir!`, three
times); its regular-file handles decode fine.

So: deterministic, needs `inline_data`, does not need `fast_commit`, not a
v7.3..HEAD regression.  No bisection was done because v7.3 fails too.

## 3. Root cause

### Mechanism

1. `open_by_handle_at()` -> `do_handle_to_path()` (fs/fhandle.c:265) ->
   `exportfs_decode_fh_raw()` (fs/exportfs/expfs.c:442).  After the mount
   cycle the dcache is empty, so the dentry obtained from the handle is
   disconnected and has to be connected to the root with `reconnect_path()`
   (expfs.c:209; called at :488 for a directory handle and at :539 for the
   parent directory of a connectable non-directory handle).
2. `reconnect_path()` walks up with `reconnect_one()` (expfs.c:120), which
   calls `->get_parent()` = `ext4_get_parent()` (fs/ext4/namei.c:1666) for
   every ancestor that is not yet in the dcache.
3. `ext4_get_parent()` looks up ".." with `ext4_find_entry()` (namei.c:1672).
   For a directory with inline data `__ext4_find_entry()` goes to
   `ext4_find_inline_entry()` (fs/ext4/inline.c:1634), which searches only the
   real entries *behind* the 4-byte parent-inode header (inline.c:1665-1667,
   `i_block + EXT4_INLINE_DOTDOT_SIZE`).  An inline directory has no "." and
   ".." dirents (the parent's inode number is the first 4 bytes of i_block),
   so the search finds nothing, `has_inline_data` stays 1, NULL is returned,
   and `ext4_get_parent()` returns `-ENOENT` (namei.c:1675-1676).
4. `reconnect_one()` returns that error, `reconnect_path()` and
   `exportfs_decode_fh_raw()` pass it up, and `do_handle_to_path()` turns every
   error except ENOMEM into `-ESTALE` (fhandle.c:278-281).

In generic/777 the inline directory is `$TEST_DIR/777-dir` (it only contains
`testdir`).  `testdir` itself holds 10 files, which does not fit inline, so it
is a normal block directory and its ".." lookup works; the walk fails one
level higher.  Every handle in the test (10 connectable file handles whose
parent `testdir` must be reconnected, plus the `testdir` handle from `-p`)
needs that walk, hence all 11 fail.  In generic/477 the file handles are not
connectable, are accepted without reconnecting, and only the directory handle
fails.

### Evidence

(a) Minimal reproducer, `guest/repro.sh`, run in a shell VM on the
instrumented kernel (`repro-instr.out`, `trace-instr.txt`).  It makes
`A/testdir` and `B/testdir` with 10 files each, pads `B` with 20 extra files
so that `B` is converted to a block directory, stores handles, cycles the
mount and decodes:

| mkfs -O | A (2 entries) | B (padded) | connectable handles under A | under B | non-connectable under A |
|---|---|---|---|---|---|
| ^inline_data,^fast_commit | block | block | ok | ok | ok |
| ^inline_data,fast_commit | block | block | ok | ok | ok |
| inline_data,^fast_commit | **inline** (lsattr `N`) | block | **all 11 ESTALE** | ok | **dir handle ESTALE** |

On the same inline_data file system the only difference between the failing
and the passing case is whether the grandparent directory is inline.

(b) trace_printk output of the failing case (inode 131073 = `A`, 131074 =
`A/testdir`, 147457 = first file):

    ext4_get_parent: dir ino 131074 inline_data 0: ext4_find_entry("..") = 1
    reconnect_one: get_name(ino 131074 in parent 131073) = 0
    ext4_get_parent: dir ino 131073 inline_data 1: ext4_find_entry("..") = 0
    reconnect_one: get_parent(ino 131073) failed, err -2
    exportfs_decode_fh_raw: ino 147457 dir 0 -> err -2

(`= 0` means ext4_find_entry returned NULL.)  The passing cases show
`ext4_find_entry("..") = 1` for every level.  Note that `get_name()` on the
inline directory (readdir) works; only the ".." lookup does not.

(c) With `fix.patch` (which changes nothing but `ext4_get_parent()` for inline
directories) every failing case passes; see section 4.

(d) `ext4_get_parent()` and the relevant part of `ext4_find_inline_entry()`
are textually the same in v7.3, and v7.3 fails the same way (section 2).  The
inline lookup path dates from e8e948e7802a "ext4: let ext4_find_entry handle
inline data" (v3.8-rc1).

I did not use ftrace function_graph (the config has no
`FUNCTION_GRAPH_RETVAL`, so it would not show return values); the
trace_printk build replaced it.

### Classification

Kernel bug in ext4 (`inline_data`), long-standing, not a regression.  Not a
test bug and not a config problem: the test's expectation (a linked file must
be openable by handle after a mount cycle) is reasonable.

## 4. Fix

### Kernel fix (tested)

`fix.patch` (raw diff against 3ccf65b9a77a), and the same diff with a proposed
commit message in `0001-ext4-make-ext4_get_parent-work-for-inline-dirs.patch`
(no Signed-off-by; checkpatch: 0 errors, 0 warnings; no new build warnings;
`Fixes:` tag is my suggestion, please check).  3 files, +61/-8:

- fs/ext4/inline.c: new `ext4_get_inline_dir_parent(dir, &ino,
  &has_inline_data)`: takes `xattr_sem` for reading, re-checks
  `ext4_has_inline_data()` under it, and reads the parent inode number from
  the first 4 bytes of `i_block`; clears `*has_inline_data` if the directory
  was converted to a block directory meanwhile.
- fs/ext4/ext4.h: declaration.
- fs/ext4/namei.c `ext4_get_parent()`: use the helper for inline directories,
  otherwise (or if the helper reports that the directory is no longer inline)
  look up ".." as before.  The existing `ext4_valid_inum()` check and
  `ext4_iget()` are applied to both cases.

```diff
--- a/fs/ext4/namei.c
+++ b/fs/ext4/namei.c
@@ -1665,17 +1665,31 @@ struct dentry *ext4_get_parent(struct dentry *child)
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
```

(the inline.c/ext4.h hunks are in `fix.patch`).

Design alternative I did not implement: make `ext4_find_inline_entry()`
return the pseudo ".." dirent (as `ext4_get_first_inline_block()` does for
rename).  I chose the dedicated helper because that pseudo dirent has only a
valid `inode` field, and because reading the number under `xattr_sem` avoids
looking at `i_block` after a concurrent inline-to-block conversion.

Before/after:

| test | HEAD | HEAD + fix.patch | log |
|---|---|---|---|
| generic/777, adv | fail 5/5 | pass 6/6 | `run-fix.log`, `run-fix-c5.log` |
| generic/477, adv (`-a`) | fail 5/5 | pass 6/6 | same |
| generic/777, inline | fail 5/5 | pass 6/6 | same |
| generic/477, inline | fail 5/5 | pass 6/6 | same |
| `-g exportfs` (426 467 477 756 777) on adv, inline, fast_commit, 4k | 426/467/756 not run by me on HEAD | all 20 pass, 1 run each | `run-fix.log` |
| `guest/repro.sh` (table in 3a) | 2 of 9 cases fail (run on HEAD + trace_printk, not on the pristine base image) | all 9 cases ok | `repro-instr.out`, `repro-fix.out` |
| `guest/deep.sh` (below) | all 8 decodes ESTALE | all 8 ok, correct paths | `deep-base.out`, `deep-fix.out` |

`guest/deep.sh` + `guest/fh.py`: on `-O inline_data,fast_commit`, four nested
inline directories `d1/d2/d3/d4`; directory handles are decoded after a mount
cycle and the resulting path is read back from `/proc/self/fd`; then `d3` is
renamed into another inline directory (`x/y/d3`), the mount is cycled again
and the handles decoded again.  With the fix the paths are
`/mnt/t/d1/d2/d3/d4 ...` before and `/mnt/t/x/y/d3/d4`, `/mnt/t/x/y/d3`,
`/mnt/t/d1/d2`, `/mnt/t/d1` after the rename, i.e. the parent read from the
inline header is the right one and follows a rename.  `e2fsck -fn` afterwards
is clean.

KUnit: the `dev` branch has KUnit tests that call `ext4_get_parent()` directly
(fs/ext4/namei-test.c).  With the fix applied,
`./tools/testing/kunit/kunit.py run --kunitconfig=fs/ext4/.kunitconfig`
reports "Ran 562 tests: passed: 562" (`kunit-fix.log`).  I did not run KUnit
on the unpatched tree, and did not add a KUnit case for the inline branch.

### Test appliance (xfstests-bld)

- If the kernel fix is applied: generic/477 passes on adv too, so the
  `generic/477 // EXPFAIL` entry in `adv.exclude` can be removed (or put under
  a `#if LINUX_VERSION_CODE < KERNEL_VERSION(...)` guard as `global_exclude`
  does, once the fixed version is known).  Nothing needs to be added for 777.
- If the kernel fix is not applied right away: `adv-exclude.patch` adds
  `generic/777 // EXPFAIL` next to 477 and replaces the comment with one that
  names the cause:

```diff
-// This test simulates open by file handle; the problem is that file handles
-// for inline directories doesn't work.  This is definitely an ext4 bug with
-// the inline_data feature.  We need to fix this...
+// These tests decode file handles after a mount cycle, which requires
+// reconnecting the dentry to the root of the file system.  This fails with
+// ESTALE if one of the ancestor directories has inline data, because
+// ext4_get_parent() looks up ".." and an inline directory has no ".."
+// entry.  This is an ext4 bug with the inline_data feature; drop these
+// entries once ext4_get_parent() handles inline directories.
 generic/477	// EXPFAIL
+generic/777	// EXPFAIL
```

  The patch is against the installed copy
  (`~/xfstests-bld/build-64/test-appliance/files/root/fs/ext4/cfg/adv.exclude`);
  I did not locate or touch the git checkout it comes from.  `inline.exclude`
  has neither test; `inline` is not in `all.list`, which is presumably why
  nobody noticed (both fail there, section 2).

## 5. Confidence and open questions

Proven (observed in my runs):
- 777 and 477 fail deterministically with `inline_data` (adv, inline) and pass
  without it (fast_commit, 4k), on HEAD and on v7.3.
- The error originates in `ext4_get_parent()` returning -ENOENT for an inline
  directory (trace in 3b), and only when an ancestor that must be reconnected
  is inline (3a).
- `fix.patch` makes 477/777 and the reproducers pass and connects handles to
  the correct path, including after renaming an inline directory.

Inferred, not tested:
- That the GCE failure is this exact path.  The GCE artifacts contain only
  the out.bad (no trace); the conclusion rests on identical output with the
  same mkfs options locally.
- NFS impact: nfsd reconnects directory handles the same way, so an NFS
  export of an inline_data file system should see ESTALE on directory handles
  whose ancestors fell out of the dcache.  Not tried.
- The `Fixes:` commit (e8e948e7802a) is picked from history reading; I did
  not build a v3.8-era kernel.
- Other inline configs (inline_1k, bigalloc_4k_inline, adv2) were not run;
  I expect the same failure and the same fix.

Not checked / limits of the fix testing:
- The fallback branch for a directory that is converted from inline to block
  between the unlocked `ext4_has_inline_data()` check and the helper taking
  `xattr_sem` was not exercised (no concurrent stress test).
- Regression testing of the fix is limited to the exportfs group on four
  configs, the two reproducers and KUnit (see above).  No `-g auto`/`quick` run.
  `ext4_get_parent()` is only reachable through the export operations.
- Runs used the default VM memory, not `-r 7680`, and kvm rather than GCE.
- generic/757 and generic/764 (the other adv failures) were not looked at.

Environment note: my sandbox could not see the scratch path given in the
first CONTEXT.md; all work was done in `/tmp/ext4-triage/fh777` per the
corrected instructions.  A partial clone I had started in my own conversation
scratch directory was removed.  `src/` currently has `fix.patch` applied as a
working-tree diff (nothing committed).  `src-v73/`, `build-v73/`, `build/`,
`kunit/` and the `vm-*/` disk directories can be deleted.
