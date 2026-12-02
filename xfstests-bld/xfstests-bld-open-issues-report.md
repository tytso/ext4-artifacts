# xfstests-bld: open issue triage (2026-12-02)

4 open issues at https://github.com/tytso/xfstests-bld/issues (verified via `gh issue list --state open` on 2026-12-02), checked against `e88f3b36` (matching GitHub `master`). See [Changelog](#changelog) for the full history of updates since the initial 2026-11-26 triage.

> [!IMPORTANT]
> Most of this was verified by reading code and git history only. "Fix appears valid" means the code does what the issue asked for on inspection, not that it was exercised.
>
> The exceptions:
>
> - #78 and the LTM config-drop fix were exercised by offline tests (shell, Python and Go) on a development host. The #78 tree was also run live on GCE by tytso with `selftests/ltm-kcs` and `selftests/ltm-auto-resume`; I did not see the output of those runs.
> - tytso confirmed that the fixes for #11, #39, and `c51a55d0` have been run on a live VM; I did not see the output of those runs.
> - At `15d9b7ad` `./selftests/run-all-offline-tests` passed all 13 suites (10 Python suites, and `go vet` plus `go test -race` in `util`, `kcs` and `ltm`). That covers the fixes for #16, #44, #40 and #10 with unit tests, a fake GCE client and canned console logs.
> - tytso ran `15d9b7ad` live on a fresh appliance image, with `selftests/ltm-kcs`, `selftests/ltm-auto-resume` and the group name validation tests from the #44 plan, and verified the results. I did not see the output. What follows about their coverage is from reading the two scripts:
>   - They cover ordinary LTM runs and `--commit` builds through KCS on the new image, and [ltm-auto-resume](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/ltm-auto-resume#L112-L136) covers a test which panics the kernel (`selftest/005`) and one which times out (`selftest/006`), each with `--monitor-timeout 10m`.
>   - Neither script passes `--max-shards`, `--stall-gate` or `--no-per-test-timeout`.
>   - `selftest/006` should have no recorded run time, because timings come from passing tests. If so, its hang is ended by `--monitor-timeout`, or by the stall gate if the hang makes the kernel print a hung-task warning. I could not tell which; the test is not in this tree.
>   - So I know of no live run in which a limit computed from recorded timings (#10) expired, or in which a VM printed a hung-task or lockup warning and then recovered (the risk noted under #40).
> - At `e88f3b36` I ran `./selftests/run-all-offline-tests` on a development host: all 17 suites passed (14 Python suites, and `go vet` plus `go test -race` in `util`, `kcs`, and `ltm`; `shared-bucket/test_shared_bucket.py` was run separately with writable `.git/objects` for `git archive`, all 15 tests passed). That covers #39, #43, #45, #62, and `b40186e1` with unit tests, fake GCE/QEMU/LTM stubs, and canned logs.
> - According to tytso's closing comments on GitHub (#39, #43, #45, #62), he live-verified the `cf1438de..e88f3b36` series on a fresh test-appliance image (`kvm-xfstests`, `selftests/ltm-kcs`, `selftests/ltm-auto-resume` with the new `--min-time 1` check on `selftest/005` and `selftest/006`, and a full `gce-xfstests -c ext4/all -g auto` run where `generic/701` passed on all 11 non-DAX configs, `generic/694` passed on `ext4/data_journal`, peak `TEST_DIR` usage was 530–560 MiB with 6.9–7.0 GiB min available, and zero `TEST_DIR` probe warnings fired). I did not inspect the raw live-run logs directly in this session.
> - Both the 2026-11-30 script ([test-update-github-issues.sh](file:///usr/local/google/home/tytso/.gemini/jetski/brain/864fd92d-54d3-459d-a9b9-3f03ab3eb387/scratch/test-update-github-issues.sh), 8 cases) and the 2026-12-02 script ([test-update-github-issues.sh](file:///usr/local/google/home/tytso/.gemini/jetski/brain/86b2228e-e04e-4c9f-badc-9d40704ea1f0/scratch/test-update-github-issues.sh), 10 cases) passed against stand-ins for `gh`, and both were then run against GitHub by tytso (verified via `gh`: closing comments posted on #16 and #44, and progress update posted on #42, at 2026-12-02 16:10 UTC).

I read "verify whether the bug fix appears valid" as two questions per issue: is the issue still real at HEAD, and is the fix it proposes (or the commit that addressed it) sound.

## Summary

4 issues are open on GitHub: 0 High, 2 Medium and 2 Low. Of the 4, 1 is mostly fixed (#42, status update posted 2026-12-02) and 3 are unfixed as written (#41, #9, #17, though #17's larger boot delay was addressed separately). #62, #45, #43 and #39 were closed on 2026-12-01 and 2026-12-02; #44, #40, #10 and #16 earlier on 2026-12-01; #78 and #11 on 2026-11-29; and #12, #13 and #14 on 2026-11-26 (see [Recently closed](#recently-closed)).

| # | Title (short) | Status at HEAD | Fixing commit(s) | Priority | Rough effort |
|---|---|---|---|---|---|
| 41 | Retry LTM commands on failure | Open | none (`220b863` covers login cookie only) | Medium | S |
| 9 | Custom FSTESTSETs | Open | none | Medium | M |
| 42 | Upload aggregate XML separately | Mostly fixed (update posted 2026-12-02) | `88b0870`, `503fb082` (upload half) | Low | S |
| 17 | Combine files fetched from GCS at LTM boot | Open | none (`9144bb6e` removes a different, larger boot delay) | Low | S |

Priority weighs three things: whether the problem makes results silently wrong, how often it bites, and how cheap the fix is.

### Suggested order

1. #41. Small, breaks any script that runs `launch-ltm` and immediately submits, and `ltm_post_json` / `kcs_post_json` already separate transport errors (exit 1) from structured server rejections (exit 2).
2. #9. Moderate work across client, appliance, and LTM, and unblocks large custom test lists.
3. #42 (let `get_stats.py` read merged XML directly, optionally add an XML-only `get-results` mode, then close) and #17 (measure `gce-fetch-gs-files` on an image with `9144bb6e` first, then either batch the remaining three GCS fetches or close if the saving is negligible).

Two things to keep an eye on in production runs on the new image:

- A shard whose `ltm-info` file lists `ResetVM: stalled for ... after hung_task` for a test which used to pass — that would be the false reset described under [#40](#40-have-ltm-parse-the-serial-console-of-test-vms), and `--stall-gate` is the knob for it.
- Any `** TEST_DIR alerts: ... **` banner in emailed summaries — that is the signal to revisit bumping `PRI_TST`/`SM_TST` from 8 GiB to 10 GiB (#45) or adding automatic mid-run `TEST_DEV` recovery (#62).

---

## Medium

### #41: retry LTM commands on failure

**Status: valid, not fixed.** [ltm_post_json](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/gce-ltm-funcs#L6-L37) still makes one attempt (as does [kcs_post_json](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/gce-kcs-funcs#L6-L37)). `cf1438de` reworked reply and stderr error formatting while keeping the single-attempt behavior and the return `1`/`2` split intact. [launch-ltm](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/gce-launch-ltm#L204-L221) returns once the VM exists, not once the server is listening. `220b863` only fixed re-login after a bad cookie. The selftests carry [their own wait loop](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/util/ltm#L6-L50), which shows the need.

**Proposed fix in the issue** (retry and wait inside gce-xfstests): sound, provided a retried submission cannot start a run twice.

**Why Medium:** it breaks any script that launches the LTM and submits straight away. `ltm-batch-cmd` is a workaround. The fix is small.

**Design sketch**

1. Retry in `ltm_post_json` (and mirror in `kcs_post_json`), above `run_gce_curl`, so all three transports are covered. Retry only on transport errors (connection refused, timeout, 502/503), with backoff up to a configurable limit of a few minutes. Never retry on a structured server rejection or a certificate error. Both functions already return 1 for a transport/parse failure and 2 for a structured server rejection, so the split is in place.
2. Make submission idempotent: generate the test run ID on the client before the first attempt. `901e366` already makes the LTM reject a duplicate active ID.
3. Add `launch-ltm --wait`, which blocks until `/status` answers. The selftests can then drop their loop.

### #9: gce-xfstests to use custom FSTESTSETs

**Status: valid, not fixed.** The test set goes from GCE metadata into the [kexec command line](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-load-kernel#L141), and the appliance [reads it back from `/proc/cmdline`](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/kvm-xfstests.boot#L8-L34). The kernel command line is limited to 2048 bytes on x86 and arm64, and it also carries the base64 original command line, which contains the test list a second time.

**Proposed approach in the issue** (pass the set through metadata or a file): sound. Metadata survives kexec and reboot and allows 256 KB per value.

**Why Medium:** it blocks real uses, such as re-running a long list of failed tests. Moderate work across client, appliance and LTM.

**Design sketch**

1. Appliance on GCE: after kexec, read `fstestset`, `fstestexc` and `orig_cmdline` from metadata rather than `/proc/cmdline`, and stop putting them on the kexec command line. Keep `fstestcfg` there, because [L69](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/kvm-xfstests.boot#L69-L73) uses it as the "already kexec'd" marker.
2. Client: add `--test-list FILE`. For GCE, send it with `--metadata-from-file`. For KVM, pass the file through the existing upload tarball.
3. LTM: carry the list as a new JSON field, write it to a per-run file on the LTM VM, and add `--test-list` to each shard's command. Add the option to the parser's strip list so it is not forwarded twice.

---

## Low

### #42: upload XML file with aggregate results separately

**Status: mostly fixed (status update posted on GitHub 2026-12-02 via [update-github-issues.sh](file:///usr/local/google/home/tytso/.gemini/jetski/brain/86b2228e-e04e-4c9f-badc-9d40704ea1f0/scratch/update-github-issues.sh)).** `88b0870` (2024-07-21) uploads the merged junit file as [`results.<run>.<kernel>.xml`](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/sharder.go#L1142-L1145). Since `5b7c3475` the upload is skipped when no merged file exists. Single-VM runs do the same in [`gce-shutdown`](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/sbin/gce-shutdown#L213-L216) (`503fb082`). The fix appears valid. `a293a7e8` also lets `gce-xfstests get-results` take the bare test ID that `ltm-info` prints. None of the 12 commits in `cf1438de..e88f3b36` changed this (`4246ca26` deliberately left the merged JUnit XML schema untouched).

The remaining half is converting the processing scripts: [get_stats.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/lib/python3/dist-packages/get_stats.py#L17-L21) still takes a results directory.

**Why Low:** the expensive part is done; what is left is a convenience.

**Design sketch:** let `get_stats.py` accept either a directory or the merged XML file. Optionally add a `get-results` mode that downloads only the XML. Then close.

### #17: speed up LTM launch by combining the files read from GCS

**Status: valid, not fixed as written. A larger LTM boot delay was fixed separately.**

[gce-fetch-gs-files](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-fetch-gs-files#L6-L50) is unchanged by the recent commits. It uses `gcloud storage` instead of `gsutil`, but still invokes it 4–5 times on an LTM or KCS VM (1–2 calls in `gce_resolve_and_fetch_config` for shared-bucket per-project slot resolution, plus separate fetches for `server.pem`, `cert.pem`, and `ltm-pass`). The 20-second figure is from 2018 and was not re-measured.

`9144bb6e` addresses the same goal from a different side. The LTM boot script runs `gce-xfstests cache-machtype-file`, which ran `gcloud compute machine-types list` on every boot; the commit message puts that at 40–45 seconds. The list is now also kept in `gs://$GS_BUCKET/machtype-file` and copied from there when it is less than 28 days old. I did not measure either figure. An offline test in `selftests/shared-bucket` covers the cold, cached, stale and forced-refresh paths.

**Proposed fix in the issue** (one tar file): works, but adds a second copy of secrets that must be kept in sync whenever the certificate or config changes.

**Why Low:** it saves seconds on an infrequent operation, and the bigger delay is already gone.

**Design sketch:** measure first, on an image with `9144bb6e`. Then, once `gce_resolve_and_fetch_config` resolves `$GS_BUCKET_PREFIX`, fetch the remaining three objects (`server.pem`, `cert.pem`, `ltm-pass`) with a single `gcloud storage cp` into a private directory under `/run` and install each file with its current mode. That removes two subprocess startups with no change to the bucket layout. If the measured saving is a second or two, close the issue instead.

---

## Recently closed

### 2026-12-01 (later) – 2026-12-02

Verified absent from `gh issue list --state open`. All four were addressed by the 12 commits `cf1438de..e88f3b36`, which tytso live-verified on a fresh test-appliance image, pushed to GitHub `master`, and commented on.

| # | Title (short) | Fixing commit(s) | Was | Closed by |
|---|---|---|---|---|
| 62 | Out-of-space errors, many failures | `7b51c845`, `6ee9745a`, `4246ca26`, `375d5157`, `e88f3b36` (on top of `01da22b..f62433b`, `2ffb6bc`, `#78`) | Medium | tytso manually (2026-12-02 15:24 UTC), with comment |
| 45 | Tests skipped for lack of disk space | `e88f3b36` (with `b40186e1`, `6ee9745a`, `4246ca26`) | Medium | GitHub at push (`Fixes:` trailer, 2026-12-02 15:22 UTC); comment posted by tytso |
| 43 | ltm-auto-resume improvements | `8c6d1a06`, `c7438697` (on top of `438ff0e`, `293f89d`, `0f0b209b`, `375d5157`) | Low | GitHub at push (`Fixes:` trailer, 2026-12-02 00:02 UTC); comment posted by tytso |
| 39 | Pretty-print LTM commands | `cf1438de..d9a4457e` (on top of `5805c425..f75fb2d9`) | Low | GitHub at push (`Fixes:` trailer, 2026-12-01 16:10 UTC); comment posted by tytso |

#### #62: disk out-of-space errors causing lots of tests to fail

**Closed as `completed` on 2026-12-02 (15:24 UTC), with a comment.** The three symptoms in the thread are now addressed:

| Symptom | Status | Evidence |
|---|---|---|
| Shards missing because `TEST_DEV` would not mount on 5.15 | Fixed | `01da22b`, `4082abc`, `b36af8e`, `f62433b`, `2ffb6bc` add per-LTS mkfs configs ([set_mkfs_config](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/runtests_utils#L487-L526), [lts_5.15.conf](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/fs/xfs/mkfs_cfg/lts_5.15.conf#L13-L16)). Silent shard loss is fixed by #78 (`0a65c46d..0bd18fac`). |
| 42 MB of serial log spam from `gce-finalize-wait` | Fixed (`7b51c845`) | [gce-finalize-wait](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-finalize-wait#L13-L29) replaces `touch` and `/usr/bin/sleep` with bash builtins (`: >` and `read -r -t 1` on a pipe fd) with stderr suppressed in the loop, falling back to `sleep 1` only if fd setup fails and exiting only when `/run/gce-finalize-wait` is removed. |
| `TEST_DIR` ENOSPC / corruption cascading undetected | Diagnostics & alerting fixed (`6ee9745a`, `4246ca26`, `375d5157`, `e88f3b36`) | [probe_test_dir](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-logger#L18-L66) runs at every `run xfstest` start on mounted non-network `TEST_DIR`s: records `df -kP` usage and performs a 4 KiB builtin `printf` write probe, appends to `$RESULT_BASE/test-dir-usage` before `syncfs` ([L128-L136](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-logger#L128-L136)), classifies `enospc`/`erofs`/`eio`/`efsclean`/`error` (including `avail == 0`), and emits one `GCE-XFSTESTS-EVENT: v1 kind=warn` console line per config on hard failure ([L159-L176](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-logger#L159-L176)). [runtests.sh](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/runtests.sh#L623-L626) writes `$RESULT_BASE/test-dir-usage.summary` via [test-dir-debris](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/bin/test-dir-debris), and [gen_results_summary.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/lib/python3/dist-packages/gen_results_summary.py#L471-L506) (using [test_dir_usage.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/lib/python3/dist-packages/test_dir_usage.py)) prints per-config warning banners, top >= 64 MiB debris-growth spans, and a `Totals` roll-up line without changing `report.failed` or the merged JUnit XML. LTM parses `kind=warn` ([serial.go](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/serial.go#L296-L301), [shard.go](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L887-L900)) purely observationally (leaving timeouts and stall-gate untouched), preserves `.serial` via [keepSerial](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L1311-L1322), and includes shard warnings in `problemLines` if the shard fails to upload `results.xml` ([sharder.go](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/sharder.go#L950-L954)). `e88f3b36` also enlarges `PRI_TST`/`SM_TST` to 8 GiB. |

**Fix validity:** appears valid. The builtin sleep loop closes the exact `gce-finalize-wait` spin-and-flood failure without risking premature `gce-finalize` execution, and the `TEST_DIR` probe + summary/LTM wiring ensures any future exhaustion or corruption is surfaced with debris-growth attribution and a preserved serial log.

**Known limits**

- Automatic mid-run `TEST_DEV` reset on probe failure is intentionally deferred unless production probe alerts show `TEST_DIR` exhaustion or corruption recurring on supported kernels.
- LTM's [appendSerialChunk()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L741-L764) still appends raw serial chunks without repeated-line collapsing; only the `gce-finalize-wait` producer of the flood was fixed.
- `gce-logger` probes run on GCE only (KVM uses plain `logger`), and only when `TEST_DIR` is mounted at test start (roughly a third of starts, since `_check_filesystems` unmounts `TEST_DIR` after failures or scratch-only tests); unmounted starts are logged as `unmounted` so debris growth is attributed across spans.

**What was run:** offline suites [test_gce_finalize_wait.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/appliance-scripts/test_gce_finalize_wait.py), [test_gce_logger.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/ltm-serial/test_gce_logger.py), [test_xunit_reporting.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/xunit/test_xunit_reporting.py), and Go `ltm` tests (`serial_test.go`, `monitor_test.go`, `results_test.go`) under `-race`. Live-verified by tytso on a fresh GCE appliance image (`ltm-kcs`, `ltm-auto-resume`, and `-c ext4/all -g auto`; raw logs not inspected here).

#### #45: occasionally, tests are skipped due to lack of disk space

**Closed as `completed` by GitHub at the push (2026-12-02 15:22 UTC) through the `Fixes:` trailer in `e88f3b36`, with a comment posted by tytso (15:23 UTC).**

- **8 GiB test devices (`e88f3b36`):** [gce-setup](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-setup#L77-L98) now passes `8 5 8 20 20 1 1` (growing `PRI_TST`/`vdb` and `SM_TST`/`vdd` from 5 GiB to 8 GiB, raising the full-suite LV total from 57 GiB to 63 GiB, 64 GiB with 1 GiB overhead — still inside the default 100 GB GCE scratch disk at zero extra PD cost). [kvm-do-setup](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/kvm-do-setup#L38-L106) creates 8 GiB `vdb`/`vdd` on fresh setups, honors exported `VDB..VDJ` without touching block devices or symlinks, and grows existing `< 8 GiB` regular `vdb`/`vdd` files in place (running `e2fsck -fp` and `resize2fs` on ext4 `vdb`). [kvm-xfstests](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/kvm-xfstests#L153-L167) prints a stderr hint (pausing 1s before QEMU and [repeating after exit](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/kvm-xfstests#L401-L403)) when existing regular test disks are `< 8 GiB`.
- **Scratch sizing safeguard (`b40186e1`):** see [Adjacent findings](#gce-setup-scratch-ignored-scratch_size-and-did-not-enforce-lv-minimums-fixed-and-pushed).
- **Space-skip alerting (`6ee9745a`, `4246ca26`):** [find_test_dir_space_skips()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/lib/python3/dist-packages/test_dir_usage.py#L186-L223) scans `results.xml` `<skipped>` messages for `_require_fs_space` targeting `TEST_DIR` (including overlay paths), ignores `SCRATCH_MNT` skips, suppresses skips on devices inherently too small (e.g. 4 GiB `/dev/pmem0` DAX), and surfaces real `TEST_DIR` space skips in emailed summaries alongside debris-growth spans.

**Fix validity:** appears valid. In tytso's live `-c ext4/all -g auto` verification, `generic/701` (needs 5 GiB free) moved from skip to pass across all 11 non-DAX configs, `generic/694` (needs 4 GiB free) passed on `ext4/data_journal`, peak `TEST_DIR` usage was 530–560 MiB (dominated by `generic/247` leaving a 500 MiB file), and minimum available space stayed 6.9–7.0 GiB (~2 GiB headroom above `generic/701`).

**Known limits**

- `SM_SCR` (`/dev/vdc`) intentionally stays at 5 GiB so scratch ENOSPC fill tests do not slow down; scratch-device size skips (such as `generic/038`, `generic/048`, `generic/590`) are separate.
- Android device sizing is unchanged; DAX configs still use 4 GiB `/dev/pmem0` and skip `generic/694`/`generic/701` (suppressed in summary warnings).
- Existing KVM users must run `kvm-xfstests setup` once to grow 5 GiB disk files (prompted on stderr on every run until grown).

**What was run:** offline suites [test_kvm_do_setup.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/appliance-scripts/test_kvm_do_setup.py), [test_gce_setup_scratch.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/appliance-scripts/test_gce_setup_scratch.py), `test_gce_logger.py`, and `test_xunit_reporting.py`. Live-verified by tytso (`kvm-xfstests`, `ltm-kcs`, `ltm-auto-resume`, `-c ext4/all -g auto`; raw logs not inspected here).

#### #43: ltm-auto-resume improvements

**Closed as `completed` by GitHub at the push (2026-12-02 00:02 UTC) through the `Fixes:` trailer in `8c6d1a06`, with a comment posted by tytso (00:04 UTC).** Both halves of the issue are now done:

- **Serial console preservation:** `438ff0e`, `293f89d`, the #78 series, `0f0b209b`, and `375d5157` keep the shard `.serial` log on reboots, timeouts, kernel anomalies, `TEST_DIR` warnings, missing/incomplete configs, setup/XML/runtime errors, or abnormal shutdowns ([keepSerial](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L1311-L1322)); clean shard logs are still deleted.
- **Elapsed time for crashed and interrupted tests (`8c6d1a06`, `c7438697`):**
  - On every `run xfstest <name>`, [gce-logger](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-logger#L98-L105) atomically writes `<name> <epoch>` to `$RESULT_BASE/last-test-start` before `syncfs`, leaving `$RESULT_BASE/completed` untouched.
  - On `--run-once` resume, [runtests.sh](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/runtests.sh#L543-L571) computes `max(0, btime - start_ts)` via [get_boot_time() and get_test_elapsed_time()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/runtests_utils#L271-L345), passes it through `record_test_error --time` to [add_error_xunit --time](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/bin/add_error_xunit#L83-L100), and removes `last-test-start`. Spot preemptions (`$RESULTS/preempted`) intentionally keep `time=0`.
  - On abnormal shutdown without reboot, [gce-shutdown](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/sbin/gce-shutdown#L82) captures `shutdown_ts` before stopping `kvm-xfstests` and [records elapsed time](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/sbin/gce-shutdown#L129-L138) for an interrupted test while keeping `timeout` and `aborted` pseudo-tests at `time=0`.
  - Durations are written only to `results.xml` and never to `check.time`, keeping `gs://$GS_BUCKET/test-times/` EWMA baselines isolated.

**Fix validity:** appears valid.

**Known limits:** crash elapsed time is approximated from `/proc/stat` `btime` (so it includes reboot time, and for hangs matches the monitor timeout plus reboot); requires an appliance image built from `8c6d1a06` (or `--update-files`); GCE-only (`gce-logger` is not used on KVM).

**What was run:** offline suites `test_xunit_reporting.py` and `test_gce_logger.py`. Live-verified by tytso on a fresh GCE image with `selftests/ltm-auto-resume`, where [selftests/util/results](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/util/results#L46-L47) now asserts `--min-time 1` on `selftest/005` and `selftest/006` (raw logs not inspected here).

#### #39: pretty prints for LTM commands

**Closed as `completed` by GitHub at the push (2026-12-01 16:10 UTC) through the `Fixes:` trailer in `d9a4457e`, with a comment posted by tytso (16:14 UTC).** Both `ltm-info` (`5805c425..f75fb2d9`) and the submission commands (`cf1438de..d9a4457e`) are now done:

| In the issue | Now |
|---|---|
| Summarized `ltm-info` | [gce-ltm-info](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/gce-ltm-info) prints one line per test, branch watch, and bisection within 80 columns. With `24a06611`, `-l` also shows [`<since_update>/<monitor_timeout>` on running shards and an indented `last anomaly:` line](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/gce-ltm-info#L219-L254) (compatible with older LTM servers that omit those fields). |
| Raw JSON flag for scripts | `ltm-info --raw`, and leading `--raw` immediately after `ltm` or `kcs` in [gce-xfstests](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/gce-xfstests#L815-L843) (parsed before `parse_cli` so it never enters `ORIG_CMDLINE` or reaches shard VMs). Login JSON is suppressed in all modes so `--raw` yields a single JSON document. |
| Clean up submit commands (`ltm`, `kcs`) | [ltm_print_reply / ltm_report_failure](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/gce-ltm-funcs#L55-L112) and [kcs_print_reply / kcs_report_failure](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/gce-kcs-funcs#L55-L112) print a single summary line using the server's `msg` and `testID` (e.g. `Launching tests (test ID 20261201011510)`), and move rejections and failure hints to stderr. `selftests/ltm-auto-resume`, help text, bash completion, and `Documentation/gce-xfstests.md` were updated. |

**Fix validity:** appears valid. No appliance image rebuild is required (client-only change).

**Known limits:** external scripts that parsed JSON from `gce-xfstests ltm` or `kcs` stdout must add leading `--raw` immediately after `ltm`/`kcs`, and failure messages now go to stderr instead of stdout.

**What was run:** offline suites [selftests/ltm-info/test_ltm_submit.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/ltm-info/test_ltm_submit.py) (11 tests), [selftests/ltm-info/test_ltm_info.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/ltm-info/test_ltm_info.py) (17 tests), `test_bash_completion.py`, `test_gcs_relay.py`, and `test_shared_bucket.py`. Live-tested by tytso (raw output not inspected here).

### 2026-12-01

Verified absent from `gh issue list --state open`. All four were fixed by the 27 commits `2015b51c..15d9b7ad`, which tytso tested live and pushed before the issues were closed.

| # | Title (short) | Fixing commit(s) | Was | Closed by |
|---|---|---|---|---|
| 44 | Validate group name | `2221c58f..ba5090af`, `dc1a4c78`, `4a06f5be` | Medium | GitHub at the push (`Fixes:` trailer); closing comment posted 2026-12-02 via [update-github-issues.sh](file:///usr/local/google/home/tytso/.gemini/jetski/brain/86b2228e-e04e-4c9f-badc-9d40704ea1f0/scratch/update-github-issues.sh) |
| 40 | LTM parses serial console | `2015b51c..4645c7c4` | Medium | [update-github-issues.sh](file:///usr/local/google/home/tytso/.gemini/jetski/brain/864fd92d-54d3-459d-a9b9-3f03ab3eb387/scratch/update-github-issues.sh), with comment |
| 10 | Per-test monitoring timeouts | `2015b51c..4645c7c4` (on top of `c1a5abd`) | Low | [update-github-issues.sh](file:///usr/local/google/home/tytso/.gemini/jetski/brain/864fd92d-54d3-459d-a9b9-3f03ab3eb387/scratch/update-github-issues.sh), with comment |
| 16 | Maximum number of shards | `ffa61d36`, `d0f102cf` (on top of `01c576fe`) | Low | GitHub at the push (`Fixes:` trailer); closing comment posted 2026-12-02 via [update-github-issues.sh](file:///usr/local/google/home/tytso/.gemini/jetski/brain/86b2228e-e04e-4c9f-badc-9d40704ea1f0/scratch/update-github-issues.sh) |

#### #44: validate group name

**Closed as `completed` by GitHub at the push, through the `Fixes:` trailer in `ba5090af`; closing explanation comment posted 2026-12-02 via [update-github-issues.sh](file:///usr/local/google/home/tytso/.gemini/jetski/brain/86b2228e-e04e-4c9f-badc-9d40704ea1f0/scratch/update-github-issues.sh).** Fixed by `2221c58f..ba5090af` (7 commits), with follow-ups `dc1a4c78` and `4a06f5be`.

The issue asked for `-g` arguments to be validated like test names, because a wrong group launched a VM which then failed with "Unable to generate test summary report". The earlier triage noted one difficulty: the client has no authoritative group list, since groups depend on the xfstests version in the image. The fix checks in three places.

| Where | What it does |
|---|---|
| Client | [append_group_arg](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/parse_cli#L179-L215) splits comma lists, and [validate_group_names](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/parse_cli#L238-L264) checks the syntax of every `-g` and `-x` name. For runs started directly by `kvm-xfstests` or `gce-xfstests`, a name not in the shipped list [run-fstests/util/xfstests-groups](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/xfstests-groups), nor in a local xfstests tree, is a hard error with a suggestion. `--no-group-check` skips the name check. |
| LTM | [validateGroupArgs](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/util/parser/groups.go#L325-L426) checks names against the `group.list` files installed under `/root/xfstests/tests` on the LTM VM, which is the authoritative list. It also rejects `-g G` if one of the selected file systems has no test in `G`. [validateTaskCmdLine](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/main.go#L33-L48) runs this [before](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/main.go#L128-L137) a watcher is started or a build is sent to KCS. |
| Appliance | If `./check -n` still fails, [runtests.sh](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/runtests.sh#L490-L512) puts the reason from `./check` into the config error, so the email says `Group "bogus" is empty or not defined?`. |

**Decisions made along the way** (by tytso): an unknown group on the client is an error, not a warning; the LTM rejects a group which is empty for a selected file system; an unknown `-x` group is rejected, but a name which is defined and has no tests, such as `deprecated`, is accepted.

**Fix validity:** appears valid. The reported symptom was already gone after #78, which turned it into a reported config error. What this adds is that a typo no longer costs a VM launch, or a kernel build on KCS. A side effect is a real bug fix: `-g a,b` used to reach `./check` as `-g a b`, where `b` was not treated as a group.

**Known limits**

- The shipped list goes stale as xfstests adds groups. A direct run with a new group is then rejected until `make update-groups` is run or `--no-group-check` is given. `fstests-bld/gen-tarball` prints a notice when a freshly built xfstests has groups the list lacks.
- For LTM and KCS runs the client skips the name check and leaves it to the server. If the LTM image has no `group.list` files, the server skips it too and logs a warning. The staged tree in `fstests-bld/xfstests/tests` on this host has them, so a normally built image should.
- blktests runs are not checked.
- [selftests/appliance](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/appliance#L91-L114) now passes `--no-group-check` so that its bogus group still reaches `./check -n`, and checks for the reason in the log. It needs KVM, and I have no record of this script being run.

**What was run:** [selftests/group-check/test_group_check.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/group-check/test_group_check.py) (14 tests), the Go tests in `util/parser/groups_test.go` and `ltm/main_test.go`, and the `./check -n` cases in `selftests/xunit`, all in the offline run. On 2026-12-01 tytso ran the live group name validation tests from the implementation plan for this feature, on a fresh appliance image, and verified the results (output not seen here).

#### #40: have LTM parse the serial console of test VMs

**Closed as `completed` by the script, with a comment.** Fixed by `2015b51c..4645c7c4` (7 commits, shared with #10).

| In the issue | Now |
|---|---|
| Monitor the console for panic and Oops messages, to catch hung tasks before the 1 hour timeout | [SerialScanner](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/serial.go#L70-L110) matches panics, hung tasks, soft and hard lockups, RCU stalls, workqueue lockups and Oops/BUG/GPF lines. It ignores `WARNING:`, lockdep table overflows and OOM kills, which tests trigger on purpose. The LTM polls every 30 seconds in [monitorStep()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L417-L649). |
| "We probably want to reboot if we see these regardless" | After a panic the VM reboots itself, and the LTM waits 5 minutes before stepping in. After any other match the VM is reset unless a new test or phase starts within `--stall-gate` (default 3m). `--stall-gate 0` resets at once. See [steps 1 to 3](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L585-L627). |
| Replace GCE metadata as the status channel | [gce-logger](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-logger#L151-L182) writes a `GCE-XFSTESTS-EVENT: v1` line to the console at every test start and phase change, with no rate limit. The LTM treats these as [the primary source](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L821-L885). The metadata update is kept, by decision: `gce-xfstests ls -l` and runs without the LTM use it. |
| Comment: use this to decide when to keep the console log | The log is [kept](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L1311-L1322) whenever a match was seen. The events are also listed in the `ltm-info` file of the results. |

Two breakers stop a shard instead of resetting it forever: three panics or resets in a row with no test started, or five incidents in a row on the same test. See [triggerReset()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L696-L739).

**Fix validity:** appears valid on reading. The matching is narrow and tied to lack of progress, which was the caution in the earlier triage. An older appliance image, which writes no console events, falls back to metadata plus the `run fstests` lines in the kernel log.

**Known limits**

- **A recoverable warning can cost a test.** A hung-task or lockup message arms the stall gate, and only a new test start or status change disarms it. The match does not move the deadline when it repeats. So a long test which prints `INFO: task ... blocked for more than N seconds` once, recovers, and needs more than 3 more minutes to finish is reset and recorded as crashed. Whether slow disks produce this in practice is not known. `--stall-gate` can be raised per run. This is from reading [the code](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L1037-L1054); it was not tested offline, and I know of no live run which hit it.
- Detection takes up to one 30 second poll, and the console events only exist on an image built from these commits.
- ~~`ltm-info` does not show the last anomaly without `--raw` (see #39).~~ Fixed by `24a06611`: `ltm-info -l` now prints `<since_update>/<monitor_timeout>` and an indented `last anomaly:` line.
- The live runs covered the panic path and a test which times out. Whether they covered a reset through the stall gate is not known (see the top of this report).

**What was run:** `ltm/serial_test.go` and `ltm/monitor_test.go` (the monitor state machine, under `-race`), and [selftests/ltm-serial/test_gce_logger.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/ltm-serial/test_gce_logger.py), all in the offline run. The offline tests drive the monitor with a fake GCE client. On 2026-12-01 tytso ran `selftests/ltm-kcs` and `selftests/ltm-auto-resume` on GCE against a fresh appliance image and verified the results (output not seen here).

#### #10: LTM shard monitoring timeouts on a per-test basis

**Closed as `completed` by the script, with a comment.** Fixed by `2015b51c..4645c7c4` (shared with #40), on top of `c1a5abd`, which added the single `--monitor-timeout`.

How it works:

- Test VMs keep per-test run times in `gs://$GS_BUCKET/test-times/<fs>.<cfg>[.<flavor>]`, one object per config and kernel flavor (`kasan`, `lockdep`, `kasan+lockdep`). Each run folds its passing tests into a moving average. See [fetch_config_test_times and upload_config_test_times](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/runtests_utils#L736-L864) and [update_test_times](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/bin/update_test_times). This replaces the shared `check-time.tar.gz`, which is now only read as a fallback.
- The LTM computes a timeout per test in [ComputeTestTimeout()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/testtimes.go#L559-L614): 4 times the expected time plus 2 minutes, at least 5 minutes, at most `--monitor-timeout`. With no timing for the config it uses the longest time for that test on the same file system and flavor, times 6. With no timing at all, and between tests, the limit is the full `--monitor-timeout`.
- The limit is applied in [step 4](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L629-L640) of the monitor. `--no-per-test-timeout` turns it off.

| In the issue | Now |
|---|---|
| A timeout per test, so a crash is detected sooner | Done. |
| 20–30 seconds for a fast test such as generic/001 | No: the floor is 5 minutes. Crashes and hangs are caught sooner than that through the console (#40). |
| Size categories, "xsmall" to "xlarge" | Replaced by measured times. |
| Scale by number of CPUs, disk size, CPU-bound or IOPS-bound | No. Timings are split by kernel flavor instead, and soak and stress runs get longer limits. |

**Fix validity:** appears valid on reading. The earlier triage said the 20–30 second example was out of reach while status came through metadata; with console events it would now be possible, and the 5 minute floor is a choice, not a limit.

**Known limits**

- A timeout is only as good as the timing behind it. Timings come from passing tests, so a test which always fails keeps the full `--monitor-timeout`. A new config or flavor starts with the fallbacks.
- Timings are not split by machine type. A run on a smaller or slower VM than the runs which produced the timings gets the same limits; the 4x factor and the 5 minute floor are the slack.
- Test VMs update shared objects in the bucket, guarded by generation checks. Offline, that path ran against a fake `gcloud`. From the code, every GCE run uploads its timings, so the live runs went through it; whether two shards ever contended for one object there is not known.
- I know of no live run in which a limit computed from recorded timings expired (see the top of this report).

**What was run:** `ltm/testtimes_test.go`, `ltm/monitor_test.go`, and [selftests/test-times/test_test_times.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/test-times/test_test_times.py) (9 tests), all in the offline run. Live: the same runs by tytso as for #40.

#### #16: allow passing LTM a maximum number of shards

**Closed as `completed` by GitHub at the push, through the `Fixes:` trailer in `d0f102cf`; closing explanation comment posted 2026-12-02 via [update-github-issues.sh](file:///usr/local/google/home/tytso/.gemini/jetski/brain/86b2228e-e04e-4c9f-badc-9d40704ea1f0/scratch/update-github-issues.sh).** Fixed by `ffa61d36` and `d0f102cf`, on top of `01c576fe`, which made the cap itself work.

`gce-xfstests ltm ... --max-shards N` now reaches the planner:

- Client: [parse_cli](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/parse_cli#L1493-L1503) accepts the option only for an LTM run and checks that it is between 1 and 1024. [send_to_ltm](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/gce-ltm-funcs#L155-L190) sends it as `max_shards`.
- Server: [ParseTaskRequest](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/util/server/server.go#L589-L591) rejects a bad value with HTTP 400, and [NewShardScheduler](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/sharder.go#L294-L296) copies it into `sharder.maxShards`, which [planShards()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/resources.go#L633-L811) already honored.
- The option is a field of the shared request structure, so it survives the trip through KCS for `--commit` and bisections, and [the watcher](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/watcher.go#L308-L310) copies it for `--watch`.

**Fix validity:** appears valid. The issue described a cap for the `--no-region-shard` case only; the cap now applies to region sharding too.

**Known limits:** the cap cannot be set from the config file or the environment, by decision. A cap smaller than the number of distinct VM requirement classes is rejected, because configs with different requirements are never merged.

**What was run:** [selftests/ltm-sharding/test_max_shards.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/ltm-sharding/test_max_shards.py), and the Go tests in `util/server` and `ltm`, all in the offline run. The live runs by tytso covered the default path with no cap: neither `selftests/ltm-kcs` nor `selftests/ltm-auto-resume` passes `--max-shards`. I have no record of the option itself being used on a live LTM.

### 2026-11-29

Verified absent from `gh issue list --state open`:

- **#78** (*if runtests.sh fails, nothing gets reported that that shard in the email report*) — closed as `completed` via [update-github-issues.sh](file:///usr/local/google/home/tytso/.gemini/jetski/brain/717639ac-ae73-4306-9c97-31f41790ee13/scratch/update-github-issues.sh). Resolved by the 29 commits `0a65c46d..0bd18fac` (plus follow-up `c51a55d0`):
  - **Appliance**: every `continue`/error path in [runtests.sh](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/runtests.sh#L174-L598) calls [record_config_error](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/runtests_utils#L377-L399) (`ae2cd883`), missing `REQUIRE_FEATURE` records a `setup` `<skipped>` (`20216678`), empty selections write an empty `results.xml` (`63ea3005`), [the exit-code block](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/runtests.sh#L653-L663) fails cleanly when the report or `get_error_count` is missing (`b13c74a1`), `kvm-xfstests.boot` continues to `gce-finalize-wait` cleanup on runner errors (`b68169db`), and `gce-shutdown` / `abort-instances` record interrupted runs (`63ad711c`, `0a65c46d`).
  - **Summary & LTM**: [print_summary](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/lib/python3/dist-packages/gen_results_summary.py#L253) formats `setup` and `aborted` pseudo-tests (`53116625`, `6b0b4df5`), [finish()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L1335-L1371) / [evaluateUnpackedResults()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L1241-L1323) check unpacked `results.xml` against assigned configs and keep serial and launch logs for problem shards (`dbae6c8e`, `214fb342`, `884a8a66`, `b312ae7a`, `a2bfcae8`, `5b7c3475`, `fafa0c1c`), and `genResultsSummary()` classifies runs from structured results (`0bd18fac`, `3440cd04`). Exercised by [selftests/xunit/test_xunit_reporting.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/xunit/test_xunit_reporting.py), [results_test.go](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/results_test.go), and live runs of `selftests/ltm-kcs` and `selftests/ltm-auto-resume`.
  - **Known limits**: a `REQUIRE_FEATURE` skip on a pre-series appliance image is flagged as a missing config until the image is rebuilt; `runblktests.sh` writes no `results.xml` (untested under LTM); the [selftests/appliance](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/appliance#L91-L114) bogus-group check (`b9c84691`, reworked by `dc1a4c78`) has no recorded live run.
- **#11** (*LTM test sharding to handle varying CPU/MEM/SSD requirements for a child test VM*) — auto-closed as `completed` on push via the `Fixes: #11` trailer in `01c576fe` (skipped by `update-github-issues.sh` as already closed). Resolved by `01c576fe`:
  - Probes each resolved config via [gce-xfstests --no-action](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/resources.go#L71-L126) for machine type, disk/SSD/local-SSD, Spot, pmem, and Filestore requirements; fetches raw per-region quotas and all UP zones in [GetAllRegionsQuota()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/util/gcp/gcp.go#L151-L188), per-family/Spot CPU metrics in [CPUMetricFor()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/util/gcp/quota.go#L108-L137), and `CPUS_ALL_REGIONS` in `GetProjectQuotas()`; packs shards with FFD and same-requirement-only merging in [planShards()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/resources.go#L633-L811); filters zones by machine-type availability in [initSharding()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/sharder.go#L347-L462) (removing the arm64 workaround); and retains/validates `-n`, `-r`, and `--machtype` in [validateResourceArgs()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/util/parser/parser.go#L240-L290) and the client. Exercised by [sharding_test.go](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/sharding_test.go), [quota_test.go](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/util/gcp/quota_test.go), and a live VM run by tytso.
  - **Known limits**: sequential `--no-action` probing adds per-config submission latency (unmeasured); if `GetProjectQuotas()` fails, LTM warns and schedules against regional quotas only; two concurrent submissions still plan against the same quota snapshot.

### 2026-11-26

Closed via [close-resolved-issues.sh](file:///usr/local/google/home/tytso/.gemini/jetski/brain/1dea5898-6e8b-4c77-8833-da2e0768016f/scratch/close-resolved-issues.sh) and verified absent from `gh issue list --state open`:

- **#12** (*LTM should allow launching child VMs with DAX config*) — closed as `completed`. Resolved by `b1ca189bf436` (2022-01-25, "ltm: stop ltm ignoring dax configs"); general resource-aware sharding remains tracked in #11.
- **#13** (*LTM to use/handle preemptible instances*) — closed as `completed`. Resolved by `5a2b84764371`, `7811e74f5315`, `9c911e52edb4`, `9de08c65dec9`, and `df961e542084` (July 2023) for Spot/preemptible VM restarts, test resume, and `preempted` reporting.
- **#14** (*LTM support running on f1-micro instance*) — closed as `not planned` (obsolete). The Python per-process LTM was replaced by the Go `gce-server` LTM (`4b824d9e1d37`, `cbc1246150d0`, `b5c01e52220e`, `ab956b5236ae`), and the default LTM machine type was moved to [e2-small](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/gce-launch-ltm#L107-L116) in `b55b2872b416` (configurable via `GCE_LTM_MACHTYPE` since `8c24b71dc3be`).

---

## Adjacent findings, not open issues

### gce-setup-scratch ignored SCRATCH_SIZE and did not enforce LV minimums: fixed and pushed

Found while planning #45. Since `3bc7fd03` (2021), `gce-setup-scratch` hardcoded `SIZE=100` and stopped reading `SCRATCH_SIZE` exported by `gce-setup`. That had two consequences:

- `GCE_MIN_SCR_SIZE > 100` in `gce_xfstests.config` was silently ignored on the appliance even though it was documented and used by LTM quota planning.
- An explicit `--gce-disk-spec` with a size smaller than the logical volumes needed in the `xt` volume group let `lvcreate` fail silently until `runtests.sh` reported missing test devices.

**Fixed by `b40186e1`, which is pushed.** [gce-setup](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-setup#L85-L106) now exports `LV_MIN_SCRATCH_SIZE` (LV total plus 1 GB overhead) separately from `SCRATCH_SIZE` (with `GCE_MIN_SCR_SIZE` validated as `^[0-9]+$` and `<= 250`) and exports `VDI_SIZE`/`VDJ_SIZE`. [gce-setup-scratch](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-setup-scratch#L43-L89) defaults `SIZE` to `max(100, SCRATCH_SIZE)`, clamps undersized `--gce-disk-spec` values (bare integer, `GB`, or `TB`) up to `LV_MIN_SCRATCH_SIZE` with a `logger -s` warning, and [logs any requested LV that fails to appear](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-setup-scratch#L172-L181). Covered by [selftests/appliance-scripts/test_gce_setup_scratch.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/appliance-scripts/test_gce_setup_scratch.py) (5 tests). Note: users who had set `GCE_MIN_SCR_SIZE > 100` will now actually allocate that larger disk (and incur its PD cost/quota); default setups (`100`) are unaffected.

### LTM result classification: fixed and pushed

While reading the #78 code path I found a result classification bug in the LTM. At `8b053db`, `genResultsSummary()` decided whether a run failed with `strings.Contains(report, "0 failures")`.

- A report line with "10 failures", "20 failures" or "100 failures" contains that substring, so such a run was classified as Pass.
- If the report file was missing, which is the #78 case, the run was also classified as Pass unless a shard reported an error.

This result is what gets sent to KCS for bisect steps and recorded for watchers, so a bisect step with exactly 10 failures would have been marked good.

**Fixed by `0bd18fac`, which is pushed.** [genResultsSummary()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/sharder.go#L865-L1007) now classifies from the parsed `results.xml` files and the shard results:

- Fail: any test failure, any runtime error (crashed test, timeout, abort), or a shard that crashed or hung.
- Error: otherwise, any shard with an Error result, missing configs, setup errors or an unparseable `results.xml`, or a failed `gen_results_summary`.
- Pass: otherwise.

Flaky failures count as Fail, by decision: bisections usually target a few tests, often one flaky test. Email routing still follows `report.failed`, which does not treat a flaky test as a failure. `3440cd04` also stops the LTM from sending the unset default result to KCS or a watcher when the sharder panics. Go tests cover a flaky-only run, a run with ten failures, and a timeout with no failures.

### LTM parser drops configs it cannot resolve: fixed and pushed

Found on 2026-11-28 while checking the #78 fix. At `0bd18fac`, `singleConfig()` returned without an error when it could not find a config file or list, so the config was never assigned to a shard. The #78 check could not see it, because it compares results against the assigned configs.

**Fixed by `c51a55d0`** ("gce-server: reject test configs which the LTM cannot resolve"), which is pushed and has been run on a live VM.

Running the parser against the config tree in the repo, before and after:

| Request | Assigned at `0bd18fac` | Assigned at `c51a55d0` |
|---|---|---|
| `-c ext4/4k,ext4/typo` | `ext4/4k` only | rejected: `unknown configuration ext4/typo` |
| `-c ext4`, `-c ext4/default` | none | `ext4/4k` |
| `-c xfs` | none | `xfs/4k` |
| `-c overlay`, `-c nfs` | none | `overlay/small`, `nfs/loopback` |
| `-c ext4/4k,xfs` | `ext4/4k` only | `ext4/4k`, `xfs/4k` |
| `-c zfs/4k` | none | rejected: `unknown file system type "zfs"` |

What changed:

- [singleConfig()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/util/parser/parser.go#L536-L594) returns an error for a file system or config that does not exist, and `Cmd()` fails when no config is selected at all.
- [NewShardScheduler()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/sharder.go#L302-L306) returns that error where it used to panic, so the request is rejected with the reason.
- The bare file system form works: the directory test used `check.FileExists`, which is false for a directory.
- [configAlias()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/util/parser/parser.go#L494-L517) resolves names the way the appliance and the client do, by sourcing the file system's `config` file and calling its `test_name_alias` function. The assigned name is therefore the `TESTCFG` the appliance records, and the #78 check does not report `xfs/default` as missing.

What was run: `go vet` and `go test -race` pass in `util`, `ltm` and `kcs`, at `c51a55d0`, at `f75fb2d9`, at `15d9b7ad`, and again at `e88f3b36`. The parser tests, which expected the silent drop, were updated. Also run on a live VM by tytso (output not seen here).

Not covered:

- ~~Requests that need a kernel build first (`--commit`, `--watch`, bisection) are forwarded to KCS before the config is parsed, so for those a bad config is only rejected when the test run is created after the build.~~ **Fixed by `762e48f9`, pushed 2026-12-01.** [runTests()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/main.go#L128-L137) now parses the command line before it starts a watcher or calls KCS, and rejects a bad config or group with HTTP 400. Covered by `ltm/main_test.go` in the offline run. The live `selftests/ltm-kcs` run sends `--commit` requests through this check with valid configs.
- The unit tests use a fake config tree; the table above was run against the real config tree on a development host.

### Other changes since 2026-12-01

All 12 commits in `cf1438de..e88f3b36` were pushed by 2026-12-02. Beyond the four closed issues (#39, #43, #45, #62) and `b40186e1` above:

- **The offline run grew from 13 suites to 17.** New: `appliance-scripts/test_gce_finalize_wait.py`, `appliance-scripts/test_gce_setup_scratch.py`, `appliance-scripts/test_kvm_do_setup.py`, and `ltm-info/test_ltm_submit.py` (plus expanded coverage in `test_ltm_info.py`, `test_gce_logger.py`, `test_xunit_reporting.py`, `test_bash_completion.py`, `ltm/serial_test.go`, `ltm/monitor_test.go`, and `ltm/results_test.go`). All 17 suites pass at `e88f3b36`.
- **Live `ltm-auto-resume` qualification tightened** (`c7438697`, `cf1438de`). `selftests/ltm-auto-resume` now submits with `ltm --raw` and [selftests/util/check_results.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/util/check_results.py) / [selftests/util/results](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/util/results#L46-L47) verify `--min-time 1` on `selftest/005` and `selftest/006`.

### Other changes since 2026-11-29

These commits are not tied to an open issue. All of them were pushed on 2026-12-01.

- **Bash completion reworked** (`4238626c`, `853b4305`, `3a8a007f`, `c9bba3cd`, `8fb1daa9`). Completion now offers only the options and commands each of `gce-xfstests`, `kvm-xfstests` and `android-xfstests` supports, completes sub-commands and their options, completes `-c <fs>/<cfg>` lists, and no longer leaves variables behind in the user's shell. `15d9b7ad` adds [a test](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/bash-completion/test_bash_completion.py) which derives what should be offered from `parse_cli` and the front-end scripts, so a new option which is missing from the completion script now fails a test.
- **The offline run grew from 8 suites to 13.** New: `bash-completion`, `group-check`, `ltm-serial`, `ltm-sharding` and `test-times`. The result at `15d9b7ad` is at the top of this report.
- **`kvm-xfstests --no-action` no longer creates test disks** (`e61a52d3`). It used to create 62 GiB of sparse disk images as a side effect, including when called from the offline tests. `26477a8a` stops the `shared-bucket` suite from copying those images into `/tmp` as dense files, which had pushed the suite past 30 minutes.
- **`check-time.tar.gz` is being replaced** (`8f424f9d`, see #10). Test VMs no longer fetch and unpack it at boot. They read and write `test-times/` objects instead, seeded once from the old file. The old file stays in the bucket as a read-only fallback and is no longer updated.
- **`gce-xfstests describe-kernel`** is a new alias for `get-kernel-info` (`ee688355`).

### Other changes since 2026-11-28

These commits are not tied to an open issue. They matter here because they change how the fixes above get tested.

- **One command for all offline tests** (`c4ef1c22`). [selftests/run-all-offline-tests](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/run-all-offline-tests) runs the Python suites and `go vet` plus `go test -race` in `util`, `kcs` and `ltm`, with no GCE access or network. At `f75fb2d9` that was 8 suites, all passing.
- **Two offline suites had been broken by earlier commits and are repaired.** `358fd83f` pins the "old client" used by the `shared-bucket` version-skew tests to `1471b22`; the tests took it from `origin/master`, which stopped being old once the shared-bucket series was pushed. `dc7e7257` updates a `curl-relay` test that still expected a cookie file after a failed login, which `6ac7332` had started removing.
- **Machine-type list cached in the bucket** (`9144bb6e`). See #17.

---

## Changelog

### 2026-12-02

Re-checked against `e88f3b36`, which adds 12 commits (`cf1438de..e88f3b36`) on top of `15d9b7ad`. GitHub `master` is `e88f3b36` (`gh api repos/tytso/xfstests-bld/branches/master`; this checkout's local `github/master` tracking ref has not been fetched since `c7438697`, while `HEAD` and `origin/master` are at `e88f3b36`). The new commits:

- finish #39 (`cf1438de..d9a4457e`, 4 commits): one-line summary output and leading `--raw` for `gce-xfstests ltm` / `kcs`, plus `<since_update>/<monitor_timeout>` and `last anomaly:` in `ltm-info -l` (closing the `ltm-info` display limit noted under #40);
- finish #43 (`8c6d1a06..c7438697`, 2 commits): approximate elapsed time for crashed and interrupted tests via `$RESULT_BASE/last-test-start` and `add_error_xunit --time`, plus `--min-time 1` checks in `selftests/util/results`;
- fix #45 and address the remaining items of #62 (`7b51c845..e88f3b36`, 6 commits): bash-builtin sleep loop in `gce-finalize-wait`, per-test-start `TEST_DIR` usage logging and 4 KiB write health probe in `gce-logger` with `kind=warn` console events, `test-dir-debris` and `gen_results_summary.py` warning banners for probe failures and `TEST_DIR` space skips, LTM `kind=warn` tracking and `.serial` preservation, restoring `SCRATCH_SIZE`/`GCE_MIN_SCR_SIZE` and enforcing `LV_MIN_SCRATCH_SIZE` in `gce-setup-scratch` (`b40186e1`), and growing `PRI_TST` (`/dev/vdb`) and `SM_TST` (`/dev/vdd`) from 5 GiB to 8 GiB on GCE and KVM (`e88f3b36`);
- expand the offline test suite from 13 suites to 17 (see [Other changes](#other-changes-since-2026-12-01)).

**GitHub issue cleanup (verified via `gh`):**

- All four issues addressed by `cf1438de..e88f3b36` were already closed as `completed` on GitHub, each with a detailed explanatory comment posted by tytso: #39 (2026-12-01 16:10/16:14 UTC), #43 (2026-12-02 00:02/00:04 UTC), #45 (2026-12-02 15:22/15:23 UTC), and #62 (2026-12-02 15:23/15:24 UTC).
- [update-github-issues.sh](file:///usr/local/google/home/tytso/.gemini/jetski/brain/86b2228e-e04e-4c9f-badc-9d40704ea1f0/scratch/update-github-issues.sh) was run by tytso at 16:10 UTC to post closing explanation comments on #16 (`16:10:02Z`) and #44 (`16:10:04Z`), which had been auto-closed on 2026-12-01 without comments, and a progress/remaining-work status update on #42 (`16:10:06Z`).
- `gh issue list --state open` shows **4 issues** (0 High, 2 Medium, 2 Low): #41, #9, #42, and #17. None of the 4 were touched by `cf1438de..e88f3b36`; all 4 were re-checked against `e88f3b36` and shifted line links were updated across the report.

### 2026-12-01

tytso tested `master` (`15d9b7ad`) live, pushed it, and ran the script.

- **Live testing.** He built a fresh test appliance image and ran `selftests/ltm-kcs` and `selftests/ltm-auto-resume` against it on GCE. He also ran the group name validation tests listed in the implementation plan for #44, and verified the results. I did not see the output of these runs or that plan's test list.
- **Push.** GitHub `master` is `15d9b7ad` (`git ls-remote`).
- **GitHub issue cleanup.** Checked with `gh` after the script ran:
  - #16 and #44 were closed as `completed` by GitHub at the push (05:47 UTC), through the `Fixes:` trailers in `d0f102cf` and `ba5090af`. The script skipped issues that were already closed, so those two initially had no explanatory comment (added on 2026-12-02).
  - #40 and #10 were closed as `completed` by the script (05:49 UTC), each with its comment.
  - #43 remained open with the status update.
  - `gh issue list --state open` showed **8 issues** (0 High, 4 Medium, 4 Low).

The file links in this report were also repaired in this update. All 85 links written on 2026-11-30 had ended up pointing into a temporary copy of the workspace and of the scratch directory, neither of which exists any more. They now point at this checkout and at the scratch directory which holds the script.

### 2026-11-30

Re-checked against `15d9b7ad`, which adds 27 commits (`2015b51c..15d9b7ad`) on top of `f75fb2d9`. The new commits:

- fix #16 (`ffa61d36`, `d0f102cf`), #44 (`2221c58f..ba5090af` and two follow-ups), and #40 and #10 together (`2015b51c..4645c7c4`);
- extend the serial console half of #43 (`0f0b209b`);
- close the gap listed as "not covered" under the LTM config-drop finding (`762e48f9`);
- rework bash completion and add five offline test suites (see [Other changes](#other-changes-since-2026-11-29)).

All 12 issues then open were re-read against the code. #45, #41, #9, #42 and #17 were unchanged apart from line links. The commits were not on GitHub at that point, so [update-github-issues.sh](file:///usr/local/google/home/tytso/.gemini/jetski/brain/864fd92d-54d3-459d-a9b9-3f03ab3eb387/scratch/update-github-issues.sh) was prepared but not run.

### 2026-11-29

- **Earlier:** the 29 commits (`0a65c46d..0bd18fac`) were pushed (`origin/master` was `0bd18fac`), and tytso ran `selftests/ltm-kcs` and `selftests/ltm-auto-resume` live against that tree. The LTM config-drop finding was fixed by one more commit, `c51a55d0`.
- **Later:** re-checked against `f75fb2d9`, which adds 11 commits (`c51a55d0..f75fb2d9`) and was pushed to GitHub `master` (`git ls-remote`). The new commits fixed #11 (`01c576fe`), fixed the dormant cap bug noted under #16 (same commit), and added the `ltm-info` pretty printer that #39 asked for (`5805c425..f75fb2d9`). They also added an offline test runner and cached the machine-type list in the bucket (see [Other changes](#other-changes-since-2026-11-28)). Sections for #11, #16, #39, #17, #44, #41, #40, #42 and #10 were updated, and line links were adjusted for the files those commits touched. #62, #45, #9 and #43 were not re-triaged; none of the 11 commits touched the code they described.
- **GitHub issue cleanup:** #11 was auto-closed as `completed` on push via the `Fixes: #11` trailer in `01c576fe`, and [update-github-issues.sh](file:///usr/local/google/home/tytso/.gemini/jetski/brain/717639ac-ae73-4306-9c97-31f41790ee13/scratch/update-github-issues.sh) was run to close #78 (`completed`) and post a progress update on #39 (skipping #11 since it was already closed). Re-verified via `gh issue list --state open`: **12 issues** remained open (0 High, 6 Medium, 6 Low).

### 2026-11-28

#78 and the adjacent classification bug were re-checked against `0bd18fac`, which adds 29 commits (`0a65c46d..0bd18fac`) on top of `8b053db`. Line links in the other sections were adjusted for the files those commits touched; the other issues were not re-triaged.

### 2026-11-26

Initial triage of all 14 open issues at https://github.com/tytso/xfstests-bld/issues (verified via `gh issue list` after closing #12, #13, and #14 on 2026-11-26), checked against the local tree at `8b053db` (kernel.org `origin/master` `1471b22` plus 62 local commits).
