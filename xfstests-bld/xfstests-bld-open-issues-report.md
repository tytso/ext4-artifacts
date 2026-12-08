# xfstests-bld: open issue triage (2026-12-07)

2 open issues at https://github.com/tytso/xfstests-bld/issues (verified via `gh issue list --state open` on 2026-12-07 / 2026-12-08 UTC), checked against `71eb32cf` (matching GitHub `master`). See [Changelog](#changelog) for the full history of updates since the initial 2026-11-26 triage.

> [!IMPORTANT]
> Most of this was verified by reading code and git history only. "Fix appears valid" means the code does what the issue asked for on inspection, not that it was exercised.
>
> The exceptions:
>
> - #78 and the LTM config-drop fix were exercised by offline tests (shell, Python and Go) on a development host. The #78 tree was also run live on GCE by tytso with `selftests/ltm-kcs` and `selftests/ltm-auto-resume`; I did not see the output of those runs.
> - tytso confirmed that the fixes for #11, #39, and `c51a55d0` have been run on a live VM; I did not see the output of those runs.
> - At `15d9b7ad` `./selftests/run-all-offline-tests` passed all 13 suites (10 Python suites, and `go vet` plus `go test -race` in `util`, `kcs` and `ltm`). That covers the fixes for #16, #44, #40 and #10 with unit tests, a fake GCE client and canned console logs.
> - tytso ran `15d9b7ad` live on a fresh appliance image, with `selftests/ltm-kcs`, `selftests/ltm-auto-resume` and the group name validation tests from the #44 plan, and verified the results. I did not see the output. What follows about their coverage is from reading the two scripts:
>   - They cover ordinary LTM runs and `--commit` builds through KCS on the new image, and [ltm-auto-resume](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/ltm-auto-resume#L112-L137) covers a test which panics the kernel (`selftest/005`) and one which times out (`selftest/006`), each with `--monitor-timeout 10m`.
>   - Neither script passes `--max-shards`, `--stall-gate` or `--no-per-test-timeout`.
>   - `selftest/006` should have no recorded run time, because timings come from passing tests. If so, its hang is ended by `--monitor-timeout`, or by the stall gate if the hang makes the kernel print a hung-task warning. I could not tell which; the test is not in this tree.
>   - So I know of no live run in which a limit computed from recorded timings (#10) expired, or in which a VM printed a hung-task or lockup warning and then recovered (the risk noted under #40).
> - At `e88f3b36` I ran `./selftests/run-all-offline-tests` on a development host: all 17 suites passed (14 Python suites, and `go vet` plus `go test -race` in `util`, `kcs`, and `ltm`; `shared-bucket/test_shared_bucket.py` was run separately with writable `.git/objects` for `git archive`, all 15 tests passed). That covers #39, #43, #45, #62, and `b40186e1` with unit tests, fake GCE/QEMU/LTM stubs, and canned logs.
> - According to tytso's closing comments on GitHub (#39, #43, #45, #62), he live-verified the `cf1438de..e88f3b36` series on a fresh test-appliance image (`kvm-xfstests`, `selftests/ltm-kcs`, `selftests/ltm-auto-resume` with the new `--min-time 1` check on `selftest/005` and `selftest/006`, and a full `gce-xfstests -c ext4/all -g auto` run where `generic/701` passed on all 11 non-DAX configs, `generic/694` passed on `ext4/data_journal`, peak `TEST_DIR` usage was 530–560 MiB with 6.9–7.0 GiB min available, and zero `TEST_DIR` probe warnings fired). I did not inspect the raw live-run logs directly in this session.
> - Both the 2026-11-30 script ([test-update-github-issues.sh](file:///usr/local/google/home/tytso/.gemini/jetski/brain/864fd92d-54d3-459d-a9b9-3f03ab3eb387/scratch/test-update-github-issues.sh), 8 cases) and the 2026-12-02 script ([test-update-github-issues.sh](file:///usr/local/google/home/tytso/.gemini/jetski/brain/86b2228e-e04e-4c9f-badc-9d40704ea1f0/scratch/test-update-github-issues.sh), 10 cases) passed against stand-ins for `gh`, and both were then run against GitHub by tytso (verified via `gh`: closing comments posted on #16 and #44, and progress update posted on #42, at 2026-12-02 16:10 UTC).
> - At `6755ba16` I ran `./selftests/run-all-offline-tests` on a development host: all 18 sandbox-compatible suites passed (15 Python suites plus `go vet` and `go test -race` in `util`, `kcs`, and `ltm`); after `53883b43..dbb30165` landed on `master`, I ran `shared-bucket/test_shared_bucket.py` separately with writable `.git/objects` for `git archive` (all 15 tests passed) plus the affected suites `bash-completion`, `compare-runs`, `ltm-info/test_ltm_info.py` (18 passed, including the new `rm-results` XML test), `ltm-info/test_ltm_submit.py`, and `ltm-retry/test_ltm_retry.py` (30 passed) — all 19 offline suites pass. That covers #41 (`ltm-retry/test_ltm_retry.py`, 30 tests), `compare-runs` (8 tests), `rm-results` XML deletion, the `runtests.sh` resume-padding fix, LTM persistent stuck-test / resume-loop circuit breakers, LTM in-flight quota ledger and weighted region spreading, scratch-disk fail-fast, and `check_results.py` diagnostics with unit tests and fakes. I did not inspect live-run logs for `7955ec4d..dbb30165` in this session (though `70ec1b31..b59d7ab1` clearly address failures observed during live GCE runs, including `selftests/ltm-auto-resume` on `us-west8`, and the series was pushed to `master`).
> - At `71eb32cf` I ran `./selftests/run-all-offline-tests` on a development host: all 23 sandbox-compatible suites passed (20 Python suites plus `go vet` and `go test -race` in `util`, `kcs`, and `ltm`), and `shared-bucket/test_shared_bucket.py` passed separately with writable `.git/objects` for `git archive` (all 15 tests passed) — all 24 offline suites pass. That covers #9 (`test-list/test_test_list.py`, 30 tests, plus Go `util/check`, `util/parser`, `util/server`, `kcs`, and `ltm` tests), XFS LTS mkfs configs (`xfs-mkfs-config/test_xfs_mkfs_config.py`, 32 tests), `cpp`-preprocessed `.list` files and `ext4/64k` (`cfg-list/test_cfg_list.py`, 15 tests, plus `util/parser/list_test.go` and `ltm/main_test.go`), 11 GiB DAX `/dev/pmem*` CLI sizing (`appliance-scripts/test_dax_pmem_cli.py`, 4 tests), graceful LTM/KCS shutdown and abort (`ltm-shutdown/test_stop_cmds.py`, 9 tests, `ltm-info/test_ltm_info.py` 20 tests, `util/server/lifecycle_test.go`, `kcs/shutdown_test.go`, and `ltm/shutdown_test.go`), and replay-safe internal LTM/KCS requests, duplicate-build coalescing, and test-ID collision handling (`util/server/replay_test.go`, `util/server/server_test.go`, `kcs/main_test.go`, `ltm/main_test.go`, and `ltm-info/test_ltm_submit.py` 14 tests). I did not inspect live GCE or KVM run logs for `94a05a06..71eb32cf` in this session (the series was pushed to GitHub `master` and tytso posted the closing summary on #9).

I read "verify whether the bug fix appears valid" as two questions per issue: is the issue still real at HEAD, and is the fix it proposes (or the commit that addressed it) sound.

## Summary

2 issues are open on GitHub: 0 High, 0 Medium and 2 Low. Of the 2, 1 is mostly fixed (#42, status update posted 2026-12-02) and 1 is unfixed as written (#17, though #17's larger boot delay was addressed separately). #9 was closed on 2026-12-08 UTC (2026-12-07 local) on push of `6c0d9e7b..a63ea65f`; #41 was closed on 2026-12-06 UTC (2026-12-05 local) on push of `39fcca04..6755ba16`; #62, #45, #43 and #39 were closed on 2026-12-01 and 2026-12-02; #44, #40, #10 and #16 earlier on 2026-12-01; #78 and #11 on 2026-11-29; and #12, #13 and #14 on 2026-11-26 (see [Recently closed](#recently-closed)).

| # | Title (short) | Status at HEAD | Fixing commit(s) | Priority | Rough effort |
|---|---|---|---|---|---|
| 42 | Upload aggregate XML separately | Mostly fixed (update posted 2026-12-02) | `88b0870`, `503fb082` (upload half); `7955ec4d` (`compare-runs` XML); `dbb30165` (`rm-results` XML cleanup) | Low | S |
| 17 | Combine files fetched from GCS at LTM boot | Open | none (`9144bb6e` removes a different, larger boot delay) | Low | S |

Priority weighs three things: whether the problem makes results silently wrong, how often it bites, and how cheap the fix is.

### Suggested order

1. #42 (let `get_stats.py` read merged XML directly, optionally add an XML-only `get-results` mode or bare-ID XML lookup for `compare-runs`, then close).
2. #17 (measure `gce-fetch-gs-files` on an image with `9144bb6e` first, then either batch the remaining three GCS fetches or close if the saving is negligible).

Four things to keep an eye on in production runs on the new image:

- A shard whose `ltm-info` file lists `ResetVM: stalled for ... after hung_task` for a test which used to pass — that would be the false reset described under [#40](#40-have-ltm-parse-the-serial-console-of-test-vms), and `--stall-gate` is the knob for it.
- Any `** TEST_DIR alerts: ... **` banner in emailed summaries — that is the signal to revisit bumping `PRI_TST`/`SM_TST` from 8 GiB to 10 GiB (#45) or adding automatic mid-run `TEST_DEV` recovery (#62).
- Any unexpected `resume loop on <cfg>` aborts (`5e7e929c`) or `Failed to create scratch disk` `ConfigError` reports (`4594b2cf`, `62949b86`) under heavy concurrent multi-run submissions on default-quota regions.
- Version-skew rollout across appliance, LTM, and KCS images: rebuild tarballs/images with `xfsprogs >= v7.2.0` (`222b6b33`, default `v7.3.0`) and relaunch LTM/KCS so the `mkfs.xfs -c defaults=` wrapper, `cpp` `.list` expansion, `/shutdown`, `request_id` replay cache, `options.test_list`, and `test-args` (`fstestapi=1.6`) are all active (older LTM/KCS servers fall back to legacy immediate delete on `stop-ltm`/`stop-kcs`, and older KVM root images given a > 1792-byte list fail loudly on `needs-newer-appliance`).

---

## Low

### #42: upload XML file with aggregate results separately

**Status: mostly fixed (status update posted on GitHub 2026-12-02 via [update-github-issues.sh](file:///usr/local/google/home/tytso/.gemini/jetski/brain/86b2228e-e04e-4c9f-badc-9d40704ea1f0/scratch/update-github-issues.sh)).** `88b0870` (2024-07-21) uploads the merged junit file as [`results.<run>.<kernel>.xml`](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/sharder.go#L1357-L1363). Since `5b7c3475` the upload is skipped when no merged file exists. Single-VM runs do the same in [`gce-shutdown`](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/sbin/gce-shutdown#L213-L216) (`503fb082`). The fix appears valid. `a293a7e8` also lets `gce-xfstests get-results` take the bare test ID that `ltm-info` prints.

Since 2026-12-02, two improvements landed around separate XML files: the new `compare-runs` tool (`7955ec4d..e97bb96a`) directly accepts standalone merged `results.xml` files ([load_run()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/compare-runs#L1108-L1129)) as well as streaming tarballs without unpacking (and `gce-xfstests compare-runs` can take an explicit `gs://.../results.*.xml` URI directly, partially covering the cross-run comparison workflow mentioned in the issue's comment), and `dbb30165` updated [`rm-results`](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/gce-xfstests#L665-L689) to delete the companion `results.*.xml` file alongside `results.*.tar.xz` instead of leaving orphaned XML files in GCS. However, for bare test IDs both `gce-xfstests get-results` and [resolve_results_spec()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/gce-xfstests#L175-L305) still resolve only `results.*.tar.xz`, and [get_stats.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/lib/python3/dist-packages/get_stats.py#L17-L35) (used by `merge_stats.py`/`diff_stats.py` and `selftests/util/check_results.py`) still takes a results directory.

**Why Low:** the expensive part is done; what is left is a convenience.

**Design sketch:** let `get_stats.py` accept either a directory or the merged XML file. Optionally add an XML-only mode to `get-results` (and/or bare-ID XML lookup for `compare-runs`). Then close.

### #17: speed up LTM launch by combining the files read from GCS

**Status: valid, not fixed as written. A larger LTM boot delay was fixed separately.**

[gce-fetch-gs-files](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-fetch-gs-files#L6-L50) is unchanged by the recent commits. It uses `gcloud storage` instead of `gsutil`, but still invokes it 4–5 times on an LTM or KCS VM (1–2 calls in `gce_resolve_and_fetch_config` for shared-bucket per-project slot resolution, plus separate fetches for `server.pem`, `cert.pem`, and `ltm-pass`). The 20-second figure is from 2018 and was not re-measured.

`9144bb6e` addresses the same goal from a different side. The LTM boot script runs `gce-xfstests cache-machtype-file`, which ran `gcloud compute machine-types list` on every boot; the commit message puts that at 40–45 seconds. The list is now also kept in `gs://$GS_BUCKET/machtype-file` and copied from there when it is less than 28 days old. I did not measure either figure. An offline test in `selftests/shared-bucket` covers the cold, cached, stale and forced-refresh paths.

**Proposed fix in the issue** (one tar file): works, but adds a second copy of secrets that must be kept in sync whenever the certificate or config changes.

**Why Low:** it saves seconds on an infrequent operation, and the bigger delay is already gone.

**Design sketch:** measure first, on an image with `9144bb6e`. Then, once `gce_resolve_and_fetch_config` resolves `$GS_BUCKET_PREFIX`, fetch the remaining three objects (`server.pem`, `cert.pem`, `ltm-pass`) with a single `gcloud storage cp` into a private directory under `/run` and install each file with its current mode. That removes two subprocess startups with no change to the bucket layout. If the measured saving is a second or two, close the issue instead.

---

## Recently closed

### 2026-12-07 (2026-12-08 UTC)

Verified absent from `gh issue list --state open`. Addressed by the 8 commits `6c0d9e7b..a63ea65f`, pushed to GitHub `master` (alongside `71eb32cf`).

| # | Title (short) | Fixing commit(s) | Was | Closed by |
|---|---|---|---|---|
| 9 | Custom FSTESTSETs | `6c0d9e7b..a63ea65f` (8 commits) | Medium | GitHub at push (`Fixes:` trailer in `4cd171b9`, 2026-12-08 04:30 UTC); summary comment posted by tytso (04:31 UTC) |

#### #9: gce-xfstests to use custom FSTESTSETs

**Closed as `completed` by GitHub at the push (2026-12-08 04:30 UTC / 2026-12-07 23:30 EST) through the `Fixes:` trailer in `4cd171b9`, with a summary comment posted by tytso (`#issuecomment-7505991434`, 04:31 UTC).** Fixed by `6c0d9e7b..a63ea65f`:

- **Appliance continuation file & `FSTESTEXC` splitting (`6c0d9e7b`, `5b5f0128`, `c9a4c20b`):** [runtests.sh](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/runtests.sh#L155-L159) (plus `runblktests.sh` and `runltptests.sh`) now splits `FSTESTEXC` on both commas and whitespace, fixing multi-`-X` exclusion on GCE `--kernel none` and Android, and [kvm-xfstests.boot](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/kvm-xfstests.boot#L25) converts commas to spaces consistently. New [boot_utils](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/boot_utils#L5-L124) defines `BOOT_CMDLINE_MAX_LEN=1792` (2048-byte `COMMAND_LINE_SIZE` minus a 256-byte reserve), `parse_from_file()`, atomic `write_test_args_file()`, and `load_test_args_file()`. When `root=/dev/sda1 ro` plus `kopt` exceeds 1792 bytes, [gce-load-kernel](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-load-kernel#L148-L169) saves `fstestset`, `fstestexc`, and `orig_cmdline` to `/var/lib/gce-xfstests/test-args` before generating the GRUB config or `/root/do_kexec`, keeps `fstestcfg` on `/proc/cmdline`, and adds `fstestargs=file` plus `fstestset=-g,needs-newer-appliance` (leaving `<= 1792`-byte runs unchanged, removing stale `test-args`, and exiting after the `.deb` reboot wait at [L206](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-load-kernel#L204-L207)). [kvm-xfstests.boot](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/kvm-xfstests.boot#L48-L57) (GCE) and [L95-L100](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/kvm-xfstests.boot#L95-L100) (KVM `/tmp/upload/test-args`) read `test-args` only when `fstestargs=file` is on `/proc/cmdline`; `API_MINOR` is bumped to `6` in `runtests.sh`, `runblktests.sh`, and `runltptests.sh`.
- **Client `--test-list`, `--metadata-from-file`, and KVM `/dev/vdh` offload (`ba8a5a83`, `2dfdfa4d`, `a63ea65f`):** [load_test_list_files()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/parse_cli#L232-L307) adds repeatable `--test-list FILE` across `gce-xfstests`, `kvm-xfstests`, and `android-xfstests` (accepting newline/space/comma-separated `<dir>/<name>` test names and `#` comments, deduplicating, rejecting groups/wildcards with file:line, rejecting whitespace/control chars in LTM paths, and updating bash completion and docs), while [parse_cli](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/parse_cli#L2126-L2149) caps `FSTESTSET` and `FSTESTEXC` at 64 KiB each and base64 `ORIG_CMDLINE` at 120 KiB. [gce-xfstests](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/gce-xfstests#L1913-L1985) drops the duplicate `orig_cmdline` and passes `fstestset`, `fstestexc`, and `orig_cmdline` via `--metadata-from-file` whenever metadata exceeds 8 KiB. [kvm-xfstests](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/kvm-xfstests#L316-L369) / [L409-L411](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/kvm-xfstests#L409-L411) moves the same three keys into a `test-args` member on `/dev/vdh` with `fstestargs=file`, `fstestset=-g,needs-newer-appliance`, and `fstestapi=1.6` when `--append` exceeds 1792 bytes (failing before QEMU if still > 1792 bytes; leaving `<= 1792`-byte runs on `fstestapi=1.5` so older root images keep working).
- **LTM/KCS `options.test_list` transport (`4cd171b9`):** [send_to_ltm()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/gce-ltm-funcs#L245-L315) serializes `TEST_LIST_ITEMS` into `options.test_list` and passes payloads over 64 KiB via `-d @tmpfile`. Server validates entries and the 64 KiB limit in [ValidateTestList()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/util/check/check.go#L768-L783) and [ParseTaskRequest()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/util/server/server.go#L693-L715) (rejecting `--test-list` in `orig_cmdline` with an empty `test_list`), strips `--test-list` in `util/parser`, writes a per-run `test-list` file in [writeTestListFile()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/sharder.go#L618-L629) passed to resource probes and shards and copied into `ltm_logs/test-list` ([L1035-L1038](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/sharder.go#L1035-L1038)), and preserves `TestList` across [GitWatcher](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/watcher.go#L324-L326) clones and KCS build/bisect round trips.
- **Readable report trailers (`82a79feb`):** [shorten_property_list() / print_trailer()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/lib/python3/dist-packages/gen_results_summary.py#L384-L434) truncates `FSTESTSET` and `FSTESTEXC` lines over 400 characters in text trailers (showing the first five entries plus remaining and total counts) while leaving `results.xml` and `run-stats` intact.

**Decisions made along the way** (by tytso): `--test-list` accepts `<dir>/<name>` test names only (no groups/wildcards); 64 KiB cap each for `FSTESTSET` and `FSTESTEXC`; GCE persists `test-args` to `/var/lib/gce-xfstests/test-args` on the root disk before kexec / `.deb` reboot rather than re-reading metadata; `test-args` offloading triggers only above 1792 bytes so short runs stay unchanged and compatible with older appliances; KVM sends `fstestapi=1.6` only on offloaded runs; no `--exclude-list` option for now.

**Fix validity:** appears valid.

**Known limits:** long lists (> 1792-byte boot command line) require an appliance image built from `5b5f0128`/`c9a4c20b` (older KVM images fail loudly on `needs-newer-appliance`; older GCE images before `c9a4c20b` still truncate); LTM `--test-list` requires an LTM/KCS image built from `4cd171b9`; no `--exclude-list FILE` option yet.

**What was run:** offline suite [selftests/test-list/test_test_list.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/test-list/test_test_list.py) (30 tests), `bash-completion/test_bash_completion.py`, and Go tests in `util/check`, `util/parser`, `util/server`, `kcs`, and `ltm` under `-race`. Live GCE/KVM logs were not inspected in this session (series pushed to `master`).

### 2026-12-05 (2026-12-06 UTC)

Verified absent from `gh issue list --state open`. Addressed by the 7 commits `39fcca04..6c899d3d`, pushed to GitHub `master` as part of `7955ec4d..6755ba16`.

| # | Title (short) | Fixing commit(s) | Was | Closed by |
|---|---|---|---|---|
| 41 | Retry LTM commands on failure | `39fcca04..6c899d3d` (7 commits) | Medium | GitHub at push (`Fixes:` trailer in `6c899d3d`, 2026-12-06 04:31 UTC); summary comment posted by tytso (04:36 UTC) |

#### #41: retry LTM commands on failure

**Closed as `completed` by GitHub at the push (2026-12-06 04:31 UTC / 2026-12-05 23:31 EST) through the `Fixes:` trailer in `6c899d3d`, with a summary comment posted by tytso (`#issuecomment-7451638473`, 04:36 UTC).** Fixed by `39fcca04..6c899d3d`:

- **Shared client-side retry helper (`39fcca04`):** [run_gce_curl_retry()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/get-config#L385-L500) wraps [run_gce_curl()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/get-config#L352-L369), covering direct `curl`, `gce-gcs-curl`, and `gce-ssh-curl`. Side-effect-free requests (`/login`, `/status`) run in `safe` mode and retry curl exit codes `7`, `28`, `35`, `52`, `55`, and `56`; work-starting submissions (`/gce-xfstests`) run in `once` mode and retry only `7` and `35` (failures that cannot have delivered the HTTP request). Controlled by `GCE_CURL_RETRY_TIMEOUT` (default `300` s; `0` disables retries) and `GCE_CURL_CONNECT_TIMEOUT` (default `10` s) with exponential backoff (`2s`–`15s`) and a shared `_gce_curl_deadline`. On the first retryable failure, checks GCE instance state via `gcloud compute instances describe` and stops immediately if the VM is missing or `STOPPING`/`STOPPED`/`SUSPENDING`/`SUSPENDED`/`TERMINATED`. Progress and final stderr go to stderr so stdout remains parseable (`--raw`).
- **LTM & KCS retry wiring (`6b74d986`, `77023c3b`):** [ltm_post_json()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/gce-ltm-funcs#L6-L80) and [kcs_post_json()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/gce-kcs-funcs#L6-L80) accept `--retry-mode <safe|once>` (defaulting to `once` for direct callers); [send_to_ltm()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/gce-ltm-funcs#L186-L337) and [send_to_kcs()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/gce-kcs-funcs#L186-L251) scope `_gce_curl_deadline` across login and the follow-up call.
- **One-shot stale-session re-login (`2b1e25e9`):** Factored [ltm_login()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/gce-ltm-funcs#L162-L184) and [kcs_login()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/gce-kcs-funcs#L162-L184). When an authenticated request using a cached cookie is rejected by `LoginHandler` with `"Login failed"` or `"Failed to retrieve user session"`, the client deletes the stale cookie, logs in once, and resends once (safe because `LoginHandler` rejects before the task handler runs).
- **Opt-in `--wait` for `launch-ltm` / `launch-kcs` (`c7883ba0`, `58832cfe`, `6c899d3d`):** [wait_for_ltm()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/gce-launch-ltm#L66-L81) and [wait_for_kcs()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/gce-launch-kcs#L63-L78) block until `/login` answers (overriding `GCE_CURL_RETRY_TIMEOUT=0` to `300`, and also succeeding on an already-running matching instance), leaving default launch behavior unchanged for internal server-to-server invocations. [selftests/util/ltm](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/util/ltm#L6-L139) now calls `launch-ltm --skip-rc --wait` (and since `780464a0`, `stop-ltm --wait`), dropping its hand-written wait and `ltm-info` retry loops.

**Decisions made along the way** (by tytso): client-side retries are enabled by default (`GCE_CURL_RETRY_TIMEOUT=300`, no new CLI flag); `launch-ltm --wait` / `launch-kcs --wait` is opt-in; one-shot stale-session re-login is included; server-side idempotency keys / client-generated test IDs were intentionally skipped on external `/gce-xfstests` submissions in favor of `--retry-mode once`.

**Fix validity:** appears valid. Client-only change (no appliance image rebuild required).

**Known limits:** because external `/gce-xfstests` client submissions intentionally omit server-side idempotency keys (while internal LTM↔KCS requests were subsequently made replay-safe via `request_id` in `0b59cd1a..4d62defd`; see [Adjacent findings](#internal-ltmkcs-request-replay-safety-duplicate-build-coalescing-and-test-id-collisions-fixed-and-pushed)), a transport failure *after* `/gce-xfstests` may have reached the server (`curl` exit codes `28`, `52`, `55`, `56`) is deliberately not retried in `once` mode so a submission cannot be started twice. Right after `launch-ltm`/`launch-kcs`, the cached cookie file is removed, so `/login` runs first in `safe` mode and absorbs startup waits across all three transports.

**What was run:** offline suite [selftests/ltm-retry/test_ltm_retry.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/ltm-retry/test_ltm_retry.py) (30 tests) plus updated `curl-relay/test_gcs_relay.py`, `curl-relay/test_ssh_curl.py`, `ltm-info/test_ltm_submit.py`, and `bash-completion/test_bash_completion.py`.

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
| Shards missing because `TEST_DEV` would not mount on 5.15 | Fixed | `01da22b..2ffb6bc` added private per-LTS mkfs configs, later replaced by `f270fd04..69f9a3f2` with xfsprogs >= v7.2.0 shipped `share/xfsprogs/mkfs/lts_*.conf`, the [mkfs.xfs defaults wrapper](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/xfs-mkfs-defaults/mkfs.xfs#L1-L54), and dynamic next-older-LTS selection in [xfs_select_auto_mkfs_config()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/runtests_utils#L90-L178) (see [Adjacent findings](#xfs-lts-mkfs-config-failures-with-xfsprogs-v730-fixed-and-pushed)). Silent shard loss is fixed by #78 (`0a65c46d..0bd18fac`). |
| 42 MB of serial log spam from `gce-finalize-wait` | Fixed (`7b51c845`) | [gce-finalize-wait](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-finalize-wait#L13-L29) replaces `touch` and `/usr/bin/sleep` with bash builtins (`: >` and `read -r -t 1` on a pipe fd) with stderr suppressed in the loop, falling back to `sleep 1` only if fd setup fails and exiting only when `/run/gce-finalize-wait` is removed. |
| `TEST_DIR` ENOSPC / corruption cascading undetected | Diagnostics & alerting fixed (`6ee9745a`, `4246ca26`, `375d5157`, `e88f3b36`) | [probe_test_dir](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-logger#L18-L66) runs at every `run xfstest` start on mounted non-network `TEST_DIR`s: records `df -kP` usage and performs a 4 KiB builtin `printf` write probe, appends to `$RESULT_BASE/test-dir-usage` before `syncfs` ([L130-L138](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-logger#L130-L138)), classifies `enospc`/`erofs`/`eio`/`efsclean`/`error` (including `avail == 0`), and emits one `GCE-XFSTESTS-EVENT: v1 kind=warn` console line per config on hard failure ([L161-L178](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-logger#L161-L178)). [runtests.sh](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/runtests.sh#L648-L651) writes `$RESULT_BASE/test-dir-usage.summary` via [test-dir-debris](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/bin/test-dir-debris), and [gen_results_summary.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/lib/python3/dist-packages/gen_results_summary.py#L495-L524) (using [test_dir_usage.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/lib/python3/dist-packages/test_dir_usage.py)) prints per-config warning banners, top >= 64 MiB debris-growth spans, and a `Totals` roll-up line without changing `report.failed` or the merged JUnit XML. LTM parses `kind=warn` ([serial.go](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/serial.go#L296-L301), [shard.go](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L1096-L1109)) purely observationally (leaving timeouts and stall-gate untouched), preserves `.serial` via [keepSerial](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L1523-L1534), and includes shard warnings in `problemLines` if the shard fails to upload `results.xml` ([sharder.go](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/sharder.go#L1160-L1163)). `e88f3b36` also enlarges `PRI_TST`/`SM_TST` to 8 GiB. |

**Fix validity:** appears valid. The builtin sleep loop closes the exact `gce-finalize-wait` spin-and-flood failure without risking premature `gce-finalize` execution, and the `TEST_DIR` probe + summary/LTM wiring ensures any future exhaustion or corruption is surfaced with debris-growth attribution and a preserved serial log.

**Known limits**

- Automatic mid-run `TEST_DEV` reset on probe failure is intentionally deferred unless production probe alerts show `TEST_DIR` exhaustion or corruption recurring on supported kernels.
- LTM's [appendSerialChunk()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L938-L961) still appends raw serial chunks without repeated-line collapsing; only the `gce-finalize-wait` producer of the flood was fixed.
- `gce-logger` probes run on GCE only (KVM uses plain `logger`), and only when `TEST_DIR` is mounted at test start (roughly a third of starts, since `_check_filesystems` unmounts `TEST_DIR` after failures or scratch-only tests); unmounted starts are logged as `unmounted` so debris growth is attributed across spans.

**What was run:** offline suites [test_gce_finalize_wait.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/appliance-scripts/test_gce_finalize_wait.py), [test_gce_logger.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/ltm-serial/test_gce_logger.py), [test_xunit_reporting.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/xunit/test_xunit_reporting.py), and Go `ltm` tests (`serial_test.go`, `monitor_test.go`, `results_test.go`) under `-race`. Live-verified by tytso on a fresh GCE appliance image (`ltm-kcs`, `ltm-auto-resume`, and `-c ext4/all -g auto`; raw logs not inspected here).

#### #45: occasionally, tests are skipped due to lack of disk space

**Closed as `completed` by GitHub at the push (2026-12-02 15:22 UTC) through the `Fixes:` trailer in `e88f3b36`, with a comment posted by tytso (15:23 UTC).**

- **8 GiB test devices (`e88f3b36`):** [gce-setup](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-setup#L78-L99) now passes `8 5 8 20 20 1 1` (growing `PRI_TST`/`vdb` and `SM_TST`/`vdd` from 5 GiB to 8 GiB, raising the full-suite LV total from 57 GiB to 63 GiB, 64 GiB with 1 GiB overhead — still inside the default 100 GB GCE scratch disk at zero extra PD cost). [kvm-do-setup](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/kvm-do-setup#L38-L106) creates 8 GiB `vdb`/`vdd` on fresh setups, honors exported `VDB..VDJ` without touching block devices or symlinks, and grows existing `< 8 GiB` regular `vdb`/`vdd` files in place (running `e2fsck -fp` and `resize2fs` on ext4 `vdb`). [kvm-xfstests](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/kvm-xfstests#L157-L171) prints a stderr hint (pausing 1s before QEMU and [repeating after exit](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/kvm-xfstests#L464-L466)) when existing regular test disks are `< 8 GiB`.
- **Scratch sizing safeguard (`b40186e1`):** see [Adjacent findings](#gce-setup-scratch-ignored-scratch_size-and-did-not-enforce-lv-minimums-fixed-and-pushed).
- **Space-skip alerting (`6ee9745a`, `4246ca26`, updated `5d74c51b`):** [find_test_dir_space_skips()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/lib/python3/dist-packages/test_dir_usage.py#L186-L220) scans `results.xml` `<skipped>` messages for `_require_fs_space` targeting `TEST_DIR` (including overlay paths), ignores `SCRATCH_MNT` skips, suppresses skips only when measured `total_kb` shows the device is inherently too small (since `5d74c51b` removed the hardcoded 4 GiB `/dev/pmem0` fallback), and surfaces real `TEST_DIR` space skips in emailed summaries alongside debris-growth spans.

**Fix validity:** appears valid. In tytso's live `-c ext4/all -g auto` verification, `generic/701` (needs 5 GiB free) moved from skip to pass across all 11 non-DAX configs, `generic/694` (needs 4 GiB free) passed on `ext4/data_journal`, peak `TEST_DIR` usage was 530–560 MiB (dominated by `generic/247` leaving a 500 MiB file), and minimum available space stayed 6.9–7.0 GiB (~2 GiB headroom above `generic/701`).

**Known limits**

- `SM_SCR` (`/dev/vdc`) intentionally stays at 5 GiB so scratch ENOSPC fill tests do not slow down; scratch-device size skips (such as `generic/038`, `generic/048`, `generic/590`) are separate.
- Android device sizing is unchanged. ~~DAX configs still use 4 GiB `/dev/pmem0` and skip `generic/694`/`generic/701` (suppressed in summary warnings).~~ **Fixed by `5d74c51b` and `6c7f8ca2`:** DAX configs now reserve 11 GiB each for `/dev/pmem0` and `/dev/pmem1` (`memmap=11G!4G:memmap=11G!16G`, 30 GiB default RAM / 28 GiB floor), allowing `generic/694`, `generic/701`, `generic/038`, `generic/048`, and `xfs/167` to run on `ext4/dax` and `xfs/dax` (see [Other changes since 2026-12-06](#other-changes-since-2026-12-06)).
- Existing KVM users must run `kvm-xfstests setup` once to grow 5 GiB disk files (prompted on stderr on every run until grown).

**What was run:** offline suites [test_kvm_do_setup.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/appliance-scripts/test_kvm_do_setup.py), [test_gce_setup_scratch.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/appliance-scripts/test_gce_setup_scratch.py), `test_gce_logger.py`, and `test_xunit_reporting.py`. Live-verified by tytso (`kvm-xfstests`, `ltm-kcs`, `ltm-auto-resume`, `-c ext4/all -g auto`; raw logs not inspected here).

#### #43: ltm-auto-resume improvements

**Closed as `completed` by GitHub at the push (2026-12-02 00:02 UTC) through the `Fixes:` trailer in `8c6d1a06`, with a comment posted by tytso (00:04 UTC).** Both halves of the issue are now done:

- **Serial console preservation:** `438ff0e`, `293f89d`, the #78 series, `0f0b209b`, and `375d5157` keep the shard `.serial` log on reboots, timeouts, kernel anomalies, `TEST_DIR` warnings, missing/incomplete configs, setup/XML/runtime errors, or abnormal shutdowns ([keepSerial](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L1523-L1534)); clean shard logs are still deleted.
- **Elapsed time for crashed and interrupted tests (`8c6d1a06`, `c7438697`):**
  - On every `run xfstest <name>`, [gce-logger](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-logger#L100-L107) atomically writes `<name> <epoch>` to `$RESULT_BASE/last-test-start` before `syncfs`, leaving `$RESULT_BASE/completed` untouched.
  - On `--run-once` resume, [runtests.sh](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/runtests.sh#L565-L599) computes `max(0, btime - start_ts)` via [get_boot_time() and get_test_elapsed_time()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/runtests_utils#L508-L546), passes it through `record_test_error --time` to [add_error_xunit --time](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/bin/add_error_xunit#L83-L100), and removes `last-test-start`. Spot preemptions (`$RESULTS/preempted`) intentionally keep `time=0`.
  - On abnormal shutdown without reboot, [gce-shutdown](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/sbin/gce-shutdown#L82) captures `shutdown_ts` before stopping `kvm-xfstests` and [records elapsed time](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/sbin/gce-shutdown#L129-L138) for an interrupted test while keeping `timeout` and `aborted` pseudo-tests at `time=0`.
  - Durations are written only to `results.xml` and never to `check.time`, keeping `gs://$GS_BUCKET/test-times/` EWMA baselines isolated.
- **Follow-up auto-resume fix (`70ec1b31`, `36641916`):** fixed a pre-existing whitespace-padding bug in `runtests.sh --run-once` resume that caused all tests shorter than 12 characters to re-run from the beginning after a reboot, and added `generic/001` to `selftests/ltm-auto-resume`; see [Adjacent findings](#appliance-auto-resume-whitespace-padding-bug-and-ltm-resume-loop-circuit-breakers-fixed-and-pushed).

**Fix validity:** appears valid.

**Known limits:** crash elapsed time is approximated from `/proc/stat` `btime` (so it includes reboot time, and for hangs matches the monitor timeout plus reboot); requires an appliance image built from `8c6d1a06` (or `--update-files`); GCE-only (`gce-logger` is not used on KVM).

**What was run:** offline suites `test_xunit_reporting.py` and `test_gce_logger.py`. Live-verified by tytso on a fresh GCE image with `selftests/ltm-auto-resume`, where [selftests/util/results](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/util/results#L47-L48) now asserts `--min-time 1` on `selftest/005` and `selftest/006` (raw logs not inspected here).

#### #39: pretty prints for LTM commands

**Closed as `completed` by GitHub at the push (2026-12-01 16:10 UTC) through the `Fixes:` trailer in `d9a4457e`, with a comment posted by tytso (16:14 UTC).** Both `ltm-info` (`5805c425..f75fb2d9`) and the submission commands (`cf1438de..d9a4457e`) are now done:

| In the issue | Now |
|---|---|
| Summarized `ltm-info` | [gce-ltm-info](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/gce-ltm-info) prints one line per test, branch watch, and bisection within 80 columns. With `24a06611`, `-l` also shows [`<since_update>/<monitor_timeout>` on running shards and an indented `last anomaly:` line](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/gce-ltm-info#L266-L301), and with `f1fb4408` a top-of-output 80-column banner shows pending LTM/KCS drain or abort shutdowns ([L67-L115](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/gce-ltm-info#L67-L108), compatible with older LTM servers that omit those fields). |
| Raw JSON flag for scripts | `ltm-info --raw`, and leading `--raw` immediately after `ltm` or `kcs` in [gce-xfstests](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/gce-xfstests#L1147-L1175) (parsed before `parse_cli` so it never enters `ORIG_CMDLINE` or reaches shard VMs). Login JSON is suppressed in all modes so `--raw` yields a single JSON document. |
| Clean up submit commands (`ltm`, `kcs`) | [ltm_print_reply / ltm_report_failure](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/gce-ltm-funcs#L103-L160) and [kcs_print_reply / kcs_report_failure](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/gce-kcs-funcs#L103-L160) print a single summary line using the server's `msg` and `testID` (e.g. `Launching tests (test ID 20261201011510)`), and move rejections and failure hints to stderr. `selftests/ltm-auto-resume`, help text, bash completion, and `Documentation/gce-xfstests.md` were updated. |

**Fix validity:** appears valid. No appliance image rebuild is required (client-only change).

**Known limits:** external scripts that parsed JSON from `gce-xfstests ltm` or `kcs` stdout must add leading `--raw` immediately after `ltm`/`kcs`, and failure messages now go to stderr instead of stdout.

**What was run:** offline suites [selftests/ltm-info/test_ltm_submit.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/ltm-info/test_ltm_submit.py) (now 14 tests), [selftests/ltm-info/test_ltm_info.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/ltm-info/test_ltm_info.py) (now 20 tests), `test_bash_completion.py`, `test_gcs_relay.py`, and `test_shared_bucket.py`. Live-tested by tytso (raw output not inspected here).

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
| Client | [append_group_arg](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/parse_cli#L309-L345) splits comma lists, and [validate_group_names](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/parse_cli#L368-L445) checks the syntax of every `-g` and `-x` name. For runs started directly by `kvm-xfstests` or `gce-xfstests`, a name not in the shipped list [run-fstests/util/xfstests-groups](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/xfstests-groups), nor in a local xfstests tree, is a hard error with a suggestion. `--no-group-check` skips the name check. |
| LTM | [validateGroupArgs](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/util/parser/groups.go#L329-L435) checks names against the `group.list` files installed under `/root/xfstests/tests` on the LTM VM, which is the authoritative list. It also rejects `-g G` if one of the selected file systems has no test in `G`. [validateTaskCmdLine](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/main.go#L58-L77) runs this [before](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/main.go#L198-L207) a watcher is started or a build is sent to KCS. |
| Appliance | If `./check -n` still fails, [runtests.sh](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/runtests.sh#L512-L535) puts the reason from `./check` into the config error, so the email says `Group "bogus" is empty or not defined?`. |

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
| Monitor the console for panic and Oops messages, to catch hung tasks before the 1 hour timeout | [SerialScanner](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/serial.go#L70-L110) matches panics, hung tasks, soft and hard lockups, RCU stalls, workqueue lockups and Oops/BUG/GPF lines. It ignores `WARNING:`, lockdep table overflows and OOM kills, which tests trigger on purpose. The LTM polls every 30 seconds in [monitorStep()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L519-L763). |
| "We probably want to reboot if we see these regardless" | After a panic the VM reboots itself, and the LTM waits 5 minutes before stepping in. After any other match the VM is reset unless a new test or phase starts within `--stall-gate` (default 3m). `--stall-gate 0` resets at once. See [steps 1 to 3](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L699-L741). |
| Replace GCE metadata as the status channel | [gce-logger](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-logger#L153-L184) writes a `GCE-XFSTESTS-EVENT: v1` line to the console at every test start and phase change, with no rate limit. The LTM treats these as [the primary source](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L1018-L1094). The metadata update is kept, by decision: `gce-xfstests ls -l` and runs without the LTM use it. |
| Comment: use this to decide when to keep the console log | The log is [kept](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L1523-L1534) whenever a match was seen. The events are also listed in the `ltm-info` file of the results. |

Three circuit breakers stop a shard instead of resetting it forever: three panics or resets in a row with no test started, five incidents on the same `(cfg, test, progress)` tuple (persisted across intervening tests since `298e2b9c`; see [recordTestIncident()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L778-L791) and [triggerReset()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L892-L936)), or — for v1 serial events since `5e7e929c` — re-running 3 distinct already-seen tests in the same config after a non-preemption reset/panic without advancing progress ([recordSeenTestAndCheckResumeLoop()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L840-L877); see [Adjacent findings](#appliance-auto-resume-whitespace-padding-bug-and-ltm-resume-loop-circuit-breakers-fixed-and-pushed)).

**Fix validity:** appears valid on reading. The matching is narrow and tied to lack of progress, which was the caution in the earlier triage. An older appliance image, which writes no console events, falls back to metadata plus the `run fstests` lines in the kernel log.

**Known limits**

- **A recoverable warning can cost a test.** A hung-task or lockup message arms the stall gate, and only a new test start or status change disarms it. The match does not move the deadline when it repeats. So a long test which prints `INFO: task ... blocked for more than N seconds` once, recovers, and needs more than 3 more minutes to finish is reset and recorded as crashed. Whether slow disks produce this in practice is not known. `--stall-gate` can be raised per run. This is from reading [the code](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L1249-L1266); it was not tested offline, and I know of no live run which hit it.
- Detection takes up to one 30 second poll, and the console events only exist on an image built from these commits.
- ~~`ltm-info` does not show the last anomaly without `--raw` (see #39).~~ Fixed by `24a06611`: `ltm-info -l` now prints `<since_update>/<monitor_timeout>` and an indented `last anomaly:` line.
- The live runs covered the panic path and a test which times out. Whether they covered a reset through the stall gate is not known (see the top of this report).

**What was run:** `ltm/serial_test.go` and `ltm/monitor_test.go` (the monitor state machine, under `-race`), and [selftests/ltm-serial/test_gce_logger.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/ltm-serial/test_gce_logger.py), all in the offline run. The offline tests drive the monitor with a fake GCE client. On 2026-12-01 tytso ran `selftests/ltm-kcs` and `selftests/ltm-auto-resume` on GCE against a fresh appliance image and verified the results (output not seen here).

#### #10: LTM shard monitoring timeouts on a per-test basis

**Closed as `completed` by the script, with a comment.** Fixed by `2015b51c..4645c7c4` (shared with #40), on top of `c1a5abd`, which added the single `--monitor-timeout`.

How it works:

- Test VMs keep per-test run times in `gs://$GS_BUCKET/test-times/<fs>.<cfg>[.<flavor>]`, one object per config and kernel flavor (`kasan`, `lockdep`, `kasan+lockdep`). Each run folds its passing tests into a moving average. See [fetch_config_test_times and upload_config_test_times](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/runtests_utils#L1098-L1226) and [update_test_times](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/bin/update_test_times). This replaces the shared `check-time.tar.gz`, which is now only read as a fallback.
- The LTM computes a timeout per test in [ComputeTestTimeout()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/testtimes.go#L559-L614): 4 times the expected time plus 2 minutes, at least 5 minutes, at most `--monitor-timeout`. With no timing for the config it uses the longest time for that test on the same file system and flavor, times 6. With no timing at all, and between tests, the limit is the full `--monitor-timeout`.
- The limit is applied in [step 4](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L743-L754) of the monitor. `--no-per-test-timeout` turns it off.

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

- Client: [parse_cli](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/parse_cli#L1624-L1634) accepts the option only for an LTM run and checks that it is between 1 and 1024. [send_to_ltm](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/gce-ltm-funcs#L239-L280) sends it as `max_shards`.
- Server: [ParseTaskRequest](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/util/server/server.go#L658-L662) rejects a bad value with HTTP 400, and [NewShardScheduler](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/sharder.go#L321-L324) copies it into `sharder.maxShards`, which [planShardsWithSpread()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/resources.go#L819-L1000) already honors.
- The option is a field of the shared request structure, so it survives the trip through KCS for `--commit` and bisections, and [the watcher](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/watcher.go#L320-L323) copies it for `--watch`.

**Fix validity:** appears valid. The issue described a cap for the `--no-region-shard` case only; the cap now applies to region sharding too.

**Known limits:** the cap cannot be set from the config file or the environment, by decision. A cap smaller than the number of distinct VM requirement classes is rejected, because configs with different requirements are never merged.

**What was run:** [selftests/ltm-sharding/test_max_shards.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/ltm-sharding/test_max_shards.py), and the Go tests in `util/server` and `ltm`, all in the offline run. The live runs by tytso covered the default path with no cap: neither `selftests/ltm-kcs` nor `selftests/ltm-auto-resume` passes `--max-shards`. I have no record of the option itself being used on a live LTM.

### 2026-11-29

Verified absent from `gh issue list --state open`:

- **#78** (*if runtests.sh fails, nothing gets reported that that shard in the email report*) — closed as `completed` via [update-github-issues.sh](file:///usr/local/google/home/tytso/.gemini/jetski/brain/717639ac-ae73-4306-9c97-31f41790ee13/scratch/update-github-issues.sh). Resolved by the 29 commits `0a65c46d..0bd18fac` (plus follow-up `c51a55d0`):
  - **Appliance**: every `continue`/error path in [runtests.sh](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/runtests.sh#L191-L620) calls [record_config_error](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/runtests_utils#L614-L636) (`ae2cd883`), missing `REQUIRE_FEATURE` records a `setup` `<skipped>` (`20216678`), empty selections write an empty `results.xml` (`63ea3005`), [the exit-code block](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/runtests.sh#L678-L688) fails cleanly when the report or `get_error_count` is missing (`b13c74a1`), `kvm-xfstests.boot` continues to `gce-finalize-wait` cleanup on runner errors (`b68169db`) and since `62949b86` also fails fast via `gce-record-setup-error` on fatal `gce-setup-scratch` failures (see [Adjacent findings](#scratch-disk-setup-failures-cascaded-into-cryptic-missing-device-errors-fixed-and-pushed)), and `gce-shutdown` / `abort-instances` record interrupted runs (`63ad711c`, `0a65c46d`).
  - **Summary & LTM**: [print_summary](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/lib/python3/dist-packages/gen_results_summary.py#L253) formats `setup` and `aborted` pseudo-tests (`53116625`, `6b0b4df5`), [finish()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L1547-L1583) / [evaluateUnpackedResults()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L1453-L1535) check unpacked `results.xml` against assigned configs and keep serial and launch logs for problem shards (`dbae6c8e`, `214fb342`, `884a8a66`, `b312ae7a`, `a2bfcae8`, `5b7c3475`, `fafa0c1c`), and `genResultsSummary()` classifies runs from structured results (`0bd18fac`, `3440cd04`). Exercised by [selftests/xunit/test_xunit_reporting.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/xunit/test_xunit_reporting.py), [results_test.go](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/results_test.go), and live runs of `selftests/ltm-kcs` and `selftests/ltm-auto-resume`.
  - **Known limits**: a `REQUIRE_FEATURE` skip on a pre-series appliance image is flagged as a missing config until the image is rebuilt; `runblktests.sh` writes no `results.xml` (untested under LTM); the [selftests/appliance](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/appliance#L91-L114) bogus-group check (`b9c84691`, reworked by `dc1a4c78`) has no recorded live run.
- **#11** (*LTM test sharding to handle varying CPU/MEM/SSD requirements for a child test VM*) — auto-closed as `completed` on push via the `Fixes: #11` trailer in `01c576fe` (skipped by `update-github-issues.sh` as already closed). Resolved by `01c576fe`:
  - Probes each resolved config via [gce-xfstests --no-action](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/resources.go#L71-L129) for machine type, disk/SSD/local-SSD, Spot, pmem, and Filestore requirements; fetches raw per-region quotas and all UP zones in [GetAllRegionsQuota()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/util/gcp/gcp.go#L190-L227), per-family/Spot CPU metrics in [CPUMetricFor()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/util/gcp/quota.go#L108-L137), and `CPUS_ALL_REGIONS` in `GetProjectQuotas()`; packs shards with FFD and same-requirement-only merging in [planShardsWithSpread()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/resources.go#L819-L1000); filters zones by machine-type availability in [initSharding()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/sharder.go#L377-L511) (removing the arm64 workaround); and retains/validates `-n`, `-r`, and `--machtype` in [validateResourceArgs()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/util/parser/parser.go#L269-L319) and the client. Exercised by [sharding_test.go](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/sharding_test.go), [quota_test.go](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/util/gcp/quota_test.go), and a live VM run by tytso.
  - **Known limits**: sequential `--no-action` probing adds per-config submission latency (unmeasured); if `GetProjectQuotas()` fails, LTM warns and schedules against regional quotas only; ~~two concurrent submissions still plan against the same quota snapshot~~ **fixed by `4594b2cf` (pushed 2026-12-05)** via LTM-wide two-phase `quotaLedger` reservations and quota/load-aware region spreading (see [Adjacent findings](#concurrent-ltm-submissions-raced-on-gce-regional-quotas-fixed-and-pushed)).

### 2026-11-26

Closed via [close-resolved-issues.sh](file:///usr/local/google/home/tytso/.gemini/jetski/brain/1dea5898-6e8b-4c77-8833-da2e0768016f/scratch/close-resolved-issues.sh) and verified absent from `gh issue list --state open`:

- **#12** (*LTM should allow launching child VMs with DAX config*) — closed as `completed`. Resolved by `b1ca189bf436` (2022-01-25, "ltm: stop ltm ignoring dax configs"); general resource-aware sharding remains tracked in #11.
- **#13** (*LTM to use/handle preemptible instances*) — closed as `completed`. Resolved by `5a2b84764371`, `7811e74f5315`, `9c911e52edb4`, `9de08c65dec9`, and `df961e542084` (July 2023) for Spot/preemptible VM restarts, test resume, and `preempted` reporting.
- **#14** (*LTM support running on f1-micro instance*) — closed as `not planned` (obsolete). The Python per-process LTM was replaced by the Go `gce-server` LTM (`4b824d9e1d37`, `cbc1246150d0`, `b5c01e52220e`, `ab956b5236ae`), and the default LTM machine type was moved to [e2-small](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/gce-launch-ltm#L132-L141) in `b55b2872b416` (configurable via `GCE_LTM_MACHTYPE` since `8c24b71dc3be`).

---

## Adjacent findings, not open issues

### Internal LTM/KCS request replay safety, duplicate build coalescing, and test ID collisions: fixed and pushed

Several reliability gaps remained in internal LTM↔KCS RPCs and concurrent test-ID assignment: client-generated local-time `TESTRUNID`s collided when two `gce-xfstests ltm` commands started in the same second (also colliding on local `-onerun` GCS kernel/module uploads); internal `sendRequest` had no dial/TLS timeouts, retried permanent TLS certificate errors for 10 minutes, and either started duplicate KCS builds or aborted active bisections with `"testID ... is already running"` after a dropped reply; LTM requests racing with KCS idle shutdown hit unhandled HTTP 503s or retried the dead IP; and probing KCS with `launch=false` during `/status` or LTM shutdown logged a misleading `"Launching KCS server"` and could still call `runLaunchKCS` when `.kcs_instance` was absent.

**Fixed by `94a05a06..4d62defd` (7 commits) and `71eb32cf`, pushed 2026-12-06 – 2026-12-07:**

- **Unique LTM test IDs & isolated `-onerun` uploads (`94a05a06`, `a5dca0b5`):** [gce-xfstests](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/gce-xfstests#L1468-L1476) omits `TESTRUNID` when `RUN_ON_LTM` is set so LTM assigns a serialized 14-digit UTC timestamp and redraws up to 5 times on `errTestIDInUse` ([ltm/main.go](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/main.go#L211-L220)), while [get_onerun_id()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/gce-xfstests#L418-L434) isolates local `--kernel`/`--modules` uploads with `<utc-timestamp>-<pid>-<8hex>`.
- **Bounded internal HTTP & `request_id` replay cache (`adf70788`, `0b59cd1a`, `bdcfe86c`):** [sendRequest()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/util/server/server.go#L975-L1060) bounds dial/TLS timeouts to 10 s, disables keep-alives and redirects, and fails fast on certificate verification errors. [ReplayCache](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/util/server/replay.go#L42-L232) (2-hour TTL, singleflight coalescing, payload digest conflict detection) is wired into the `/internal` endpoints of both LTM (`runTests`) and KCS (`runCompile`), with [SendInternalRequestContext()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/util/server/server.go#L780-L899) attaching one fresh `request_id` per logical send. External `/gce-xfstests` endpoints remain untracked.
- **KCS in-flight build coalescing & shutdown-race retries (`e903e08a`, `4d62defd`, `71eb32cf`):** KCS tracks [activeBuilds](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/kcs/build.go#L29-L64) across the full build and `KCSTest` handoff, answering identical in-flight `LTMBuild` duplicates with HTTP 200 and rejecting conflicting payloads with 400 (and redrawing auto-generated user build IDs). `sendRequest()` retries HTTP 503 and KCS-bound `SendInternalRequestContext()` re-runs `accessKCS` / `UpdateConfig` per attempt to survive KCS idle shutdown and relaunch. `71eb32cf` fixes [tryAccessKCS()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/util/server/server.go#L1123-L1192) and [defaultLookupRunningKCSAddr()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/util/server/info.go#L182-L208) so `launch=false` probes never log a launch or invoke `runLaunchKCS`, returning the live internal IP directly from GCE instance metadata. Covered by `util/server/replay_test.go`, `server_test.go`, `lifecycle_test.go`, `kcs/main_test.go`, `ltm/main_test.go`, and `ltm-info/test_ltm_submit.py`.

### XFS LTS mkfs config failures with xfsprogs v7.3.0: fixed and pushed

Flattening private copies of `lts_*.conf` into `XFS_MKFS_OPTIONS` via `combine-xfs-mkfs-opts` broke all XFS configs on 6.6 and 6.12 once xfsprogs v7.3.0 enabled `metadir` by default (conflicting with `exchange=0`), missed direct `$MKFS_XFS_PROG` invocations, `_scratch_do_mkfs` fallback retries, and `xfs:overlay`/`xfs:nfs` runs, and left non-LTS kernels (e.g. 6.9, 6.15, 7.1) and newer LTS kernels (6.18) unmatched.

**Fixed by `f270fd04..69f9a3f2` (7 commits), pushed 2026-12-06:**

- Bumped default `XFSPROGS_COMMIT` to `v7.3.0` (`f270fd04`); [gen-tarball](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/fstests-bld/gen-tarball#L45-L112) now ships `xfstests/share/xfsprogs/mkfs/lts_*.conf` and fails fast if `xfsprogs < v7.2.0` or `mkfs.xfs` lacks `-c defaults=` (`222b6b33`).
- Added [/usr/local/lib/xfs-mkfs-defaults/mkfs.xfs](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/xfs-mkfs-defaults/mkfs.xfs#L1-L54) (`42f41052`), injecting `-c defaults=$XFS_MKFS_DEFAULTS_FILE` while stripping the unconditional parsed-defaults stdout banner and preserving `metadir=`/`SOURCE_DATE_EPOCH` grep probes; activated via `PATH` across `xfs`, `xfs:overlay`, and `xfs:nfs` (`664b8374`), removing the stale private `lts_*.conf` copies and `combine-xfs-mkfs-opts`.
- Replaced static LTS matching with dynamic next-older-LTS selection in [xfs_select_auto_mkfs_config()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/runtests_utils#L90-L178), added `--mkfs-config none` and `MKFS_CONFIG_FILE`-based `PRI_TST_DEV` reuse (`78e4e3f5`), added opt-in [xfs/metadir](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/fs/xfs/cfg/metadir#L1-L3) (`4b6cbf24`), and documented the requirement (`69f9a3f2`). Covered by [selftests/xfs-mkfs-config/test_xfs_mkfs_config.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/xfs-mkfs-config/test_xfs_mkfs_config.py) (32 tests).

### Graceful LTM and KCS shutdown and abort (`stop-ltm` / `stop-kcs`): added and pushed

Previously, `gce-xfstests stop-ltm` and `stop-kcs` immediately deleted the server VMs via `gcloud`, leaving shard VMs orphaned and risking interrupted KCS builds or cache-disk corruption.

**Added by `5121957d..67b94de5` (10 commits) and `71eb32cf`, pushed 2026-12-07:**

- Added a shared monotonic [Lifecycle](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/util/server/lifecycle.go#L63-L258) (`running -> drain -> abort`), `/shutdown` and `/internal-shutdown` handlers, and `active_tasks`/`shutdown`/`kcs_shutdown` status fields (`5121957d`), plus process-group command tracking with [TerminateAll()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/util/check/check.go#L119-L172) and `LimitedRunContext()` (`98f815e0`).
- Wired drain and abort modes into KCS ([kcs/tracker.go](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/kcs/tracker.go#L199-L473): `a9ff5ac0`, `a1929f8c`, preserving `kcs-cache-disk` by unmounting `/cache` and verifying [SetDiskAutoDelete(..., false)](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/util/gcp/gcp.go#L117-L133) before VM deletion) and LTM ([ltm/shutdown.go](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shutdown.go#L254-L633): `65cf3660`, `c88d1218`, stopping watchers, rejecting new work with HTTP 503, draining LTM + KCS before cascading drain to KCS, or on abort cascading abort to KCS and terminating/deleting all shard VMs and their disks in parallel while emailing short abort notices).
- Updated [stop-kcs / stop-ltm](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/gce-xfstests#L1278-L1430) (`[--abort] [--wait]`, with HTTP 404/405 fallback for older servers, `6fc102db`), added pending-shutdown banners to `ltm-info` (`f1fb4408`), switched `selftests/util/ltm` and `selftests/ltm-kcs` to `stop-ltm --wait` + `verify_ltm_kcs_stopped`, added live [selftests/ltm-stop](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/ltm-stop) (`780464a0`), and updated docs (`67b94de5`). Covered by [selftests/ltm-shutdown/test_stop_cmds.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/ltm-shutdown/test_stop_cmds.py) (9 tests), `ltm-info/test_ltm_info.py` (20 tests), `util/server/lifecycle_test.go`, `kcs/shutdown_test.go`, and `ltm/shutdown_test.go`.

### Appliance auto-resume whitespace padding bug and LTM resume-loop circuit breakers: fixed and pushed

Upstream `xfstests/check -n` right-pads every line to `$max_test_namelen` (12 characters, determined by `tests/selftest/001..008`) via `printf "%-*s"`. Every non-selftest test name written to `$RESULT_BASE/tests-to-run` therefore had 1 to 5 trailing spaces (`"generic/001 "`, `"xfs/137     "`), whereas `gce-logger` wrote bare test names to `$RESULT_BASE/completed`. On `--run-once` resume after a crash or LTM reset, `comm -23` matched zero lines for any test shorter than 12 characters, causing the VM to re-run the entire test suite from the beginning in an infinite loop — and `selftests/ltm-auto-resume` missed the bug because `selftest/001..006` are all exactly 12 characters long. Meanwhile, LTM's stuck-test breaker cleared `sameTestStuckCount` whenever any other test started, so restarting from `generic/001` reset the counter every pass.

**Fixed by `70ec1b31..f5b19286` (5 commits), pushed 2026-12-05:**

- **Appliance resume & selftest (`70ec1b31`, `36641916`):** [runtests.sh](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/runtests.sh#L537-L539) strips leading/trailing whitespace and sorts with `LC_ALL=C sort -u` when generating `tests-to-run` (and defensively normalizes both `tests-to-run` and `completed` before `LC_ALL=C comm -23` at [L594-L599](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/runtests.sh#L594-L599)); [gce-logger](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-logger#L96-L99) writes the trimmed `$test_name` to `completed`. The offline `./check -n` stub in `selftests/xunit/test_xunit_reporting.py` now pads names to 12 columns like upstream `check`, and [selftests/ltm-auto-resume](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/ltm-auto-resume#L112-L122) / [selftests/util/results](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/util/results#L42) include `generic/001` (11 chars) and verify it runs exactly once per repeat.
- **Persistent stuck-test counter (`298e2b9c`):** [recordTestIncident()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L778-L791) replaces single `sameTestStuckKey`/`sameTestStuckCount` with a persistent `testIncidentCounts` map keyed by `(cfg, test, progress)` that accumulates across intervening tests and aborts with `server.Hang` at 5 incidents (`-C` repeats advance progress to distinct keys; `-L` fail-loops and Spot `TERMINATED` transitions do not increment it).
- **Fast post-reboot resume-loop breaker (`5e7e929c`, `f5b19286`):** [recordSeenTestAndCheckResumeLoop()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L840-L877) tracks `seenTestsInConfig` for structured v1 serial events, arms a post-incident watch on `ResetVM` or a new kernel panic (disarmed by Spot preemptions, any unseen test, strictly advancing progress, or repeat boundaries like `post-test cleanup`), and aborts the shard as `server.Hang` (`resume loop on <cfg>`) after 3 distinct already-seen tests replay in the same config. Covered by `ltm/monitor_test.go`, `test_xunit_reporting.py`, and `test_gce_logger.py`.

### Concurrent LTM submissions raced on GCE regional quotas: fixed and pushed

Closes the concurrent-submission known limit previously noted under [#11](#recently-closed). `ShardScheduler.initSharding()` queried GCE regional quotas without synchronization or in-flight accounting and shuffled same-continent regions uniformly. When runs were submitted back-to-back (such as `selftests/ltm-auto-resume`), concurrent sharders raced across both the VM-creation window (~15–90 s) and the deferred guest-side scratch-disk window (~2–4 min until `gce-setup-scratch` runs inside the test kernel). On newer GCE regions with the default 500 GB `SSD_TOTAL_GB` quota (e.g. `us-west8`), three concurrent 2-shard runs landing in one region committed 600 GB of `pd-ssd` while GCE still reported 0 GB used, causing the 6th shard's scratch disk creation to fail with `Quota 'SSD_TOTAL_GB' exceeded`.

**Fixed by `4594b2cf`, pushed 2026-12-05:**

- Adds an LTM-wide [quotaLedger](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/quota_ledger.go#L44-L266) serialized by `scheduleMu` in [initSharding()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/sharder.go#L453-L495) (keeping `--no-action` probes and `GetMachineTypes()` outside the lock).
- Tracks each shard's in-flight quota in two independent phases with a 30 s GCE quota-API propagation grace: the VM phase (CPUs, `CPUS_ALL_REGIONS`, family memory, `IN_USE_ADDRESSES`, `INSTANCES`, local SSD, boot disk), materialized when `gce-xfstests` finishes VM creation or `GetInstanceInfo` succeeds; and the deferred disk phase (`SSD_TOTAL_GB` and non-SSD scratch `DISKS_TOTAL_GB`), materialized once [hasAttachedScratchDisk()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/quota_ledger.go#L271-L284) sees a non-boot persistent disk or `testsStarted` becomes true. Reservations are released immediately on launch failure, shard exit, or `NewShardScheduler` failure cleanup.
- Replaces uniform tier shuffling with weighted sampling without replacement (`weight = avgShardCapacity / (1 + activeShards)`) in [poolWeight() / buildRegionPoolsWeighted()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/resources.go#L440-L605), favoring regions with higher remaining quota headroom and spreading concurrent runs away from already-loaded regions. Covered by `ltm/sharding_test.go`, `ltm/monitor_test.go`, and `ltm/locking_test.go`.

### Scratch disk setup failures cascaded into cryptic missing-device errors: fixed and pushed

Previously, when `gcloud compute disks create` failed inside `gce-setup-scratch` (for example, `Quota 'SSD_TOTAL_GB' exceeded`), `gce-setup-scratch` still ran `attach-disk` and `set-disk-auto-delete`, `gce-setup` ignored the background failure, and `kvm-xfstests.boot` launched `runtests.sh` anyway — failing every config with a cryptic `Test device /dev/mapper/xt-vdd does not exist` error, and causing `selftests/util/check_results.py` to crash with an uncaught `KeyError` that hid the setup failure.

**Fixed by `62949b86` and `b59d7ab1`, pushed 2026-12-05:**

- [gce-setup-scratch](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-setup-scratch#L24-L43) / [L140-L175](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-setup-scratch#L140-L175) captures `gcloud` stderr, extracts a concise single-line reason, logs via `logger -s`, writes `/run/gce-setup-error`, skips `attach-disk` on create failure, and deletes the orphaned disk if `attach-disk` fails.
- [gce-setup](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-setup#L66) / [L166-L168](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-setup#L166-L168) clears stale `/run/gce-setup-error` at start and exits 1 after saving `/results/setup-syslog` and `/results/dmesg` (skipping post-setup hooks).
- [gce-record-setup-error](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-record-setup-error#L1-L71) records the exact error as a `ConfigError` `setup` testcase in `results.xml` for every assigned config in `FSTESTCFG`, marks `fstest-completed` (so `gce-shutdown` does not append a bogus `aborted` testcase), and generates `/results/report` and `/tmp/results.xml`.
- [kvm-xfstests.boot](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/kvm-xfstests.boot#L162-L246) logs `setup error: ...` via `gce-logger`, invokes `gce-record-setup-error` (skipping `runtests.sh`/`runblktests.sh`), and immediately triggers shutdown in GCE test modes while keeping interactive `shell`/`maint` VMs alive.
- [selftests/util/check_results.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/util/check_results.py#L24-L76) guards against missing results/configs/tests and prints available configs/tests plus HTML-unescaped `setup`/`aborted`/`timeout` XML error messages before exiting 1. Covered by `appliance-scripts/test_gce_setup_scratch.py` and `xunit/test_xunit_reporting.py`.

### gce-setup-scratch ignored SCRATCH_SIZE and did not enforce LV minimums: fixed and pushed

Found while planning #45. Since `3bc7fd03` (2021), `gce-setup-scratch` hardcoded `SIZE=100` and stopped reading `SCRATCH_SIZE` exported by `gce-setup`. That had two consequences:

- `GCE_MIN_SCR_SIZE > 100` in `gce_xfstests.config` was silently ignored on the appliance even though it was documented and used by LTM quota planning.
- An explicit `--gce-disk-spec` with a size smaller than the logical volumes needed in the `xt` volume group let `lvcreate` fail silently until `runtests.sh` reported missing test devices.

**Fixed by `b40186e1`, which is pushed.** [gce-setup](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-setup#L86-L107) now exports `LV_MIN_SCRATCH_SIZE` (LV total plus 1 GB overhead) separately from `SCRATCH_SIZE` (with `GCE_MIN_SCR_SIZE` validated as `^[0-9]+$` and `<= 250`) and exports `VDI_SIZE`/`VDJ_SIZE`. [gce-setup-scratch](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-setup-scratch#L62-L110) defaults `SIZE` to `max(100, SCRATCH_SIZE)`, clamps undersized `--gce-disk-spec` values (bare integer, `GB`, or `TB`) up to `LV_MIN_SCRATCH_SIZE` with a `logger -s` warning, and [logs any requested LV that fails to appear](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-setup-scratch#L217-L226). Covered by [selftests/appliance-scripts/test_gce_setup_scratch.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/appliance-scripts/test_gce_setup_scratch.py) (8 tests, expanded in `62949b86`). Note: users who had set `GCE_MIN_SCR_SIZE > 100` will now actually allocate that larger disk (and incur its PD cost/quota); default setups (`100`) are unaffected.

### LTM result classification: fixed and pushed

While reading the #78 code path I found a result classification bug in the LTM. At `8b053db`, `genResultsSummary()` decided whether a run failed with `strings.Contains(report, "0 failures")`.

- A report line with "10 failures", "20 failures" or "100 failures" contains that substring, so such a run was classified as Pass.
- If the report file was missing, which is the #78 case, the run was also classified as Pass unless a shard reported an error.

This result is what gets sent to KCS for bisect steps and recorded for watchers, so a bisect step with exactly 10 failures would have been marked good.

**Fixed by `0bd18fac`, which is pushed.** [genResultsSummary()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/sharder.go#L1074-L1216) now classifies from the parsed `results.xml` files and the shard results:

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

- [singleConfig()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/util/parser/parser.go#L553-L611) returns an error for a file system or config that does not exist, and `Cmd()` / `CmdWithOptions()` fails when no config is selected at all (since `29872976`/`744fc1e0`, `.list` files are also preprocessed with `cpp` after resolving kernel version and architecture).
- [NewShardScheduler()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/sharder.go#L331-L333) returns that error where it used to panic, so the request is rejected with the reason.
- The bare file system form works: the directory test used `check.FileExists`, which is false for a directory.
- [configAlias()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/util/parser/parser.go#L520-L534) resolves names the way the appliance and the client do, by sourcing the file system's `config` file and calling its `test_name_alias` function. The assigned name is therefore the `TESTCFG` the appliance records, and the #78 check does not report `xfs/default` as missing.

What was run: `go vet` and `go test -race` pass in `util`, `ltm` and `kcs`, at `c51a55d0`, `f75fb2d9`, `15d9b7ad`, `e88f3b36`, `6755ba16`, and again at `71eb32cf`. The parser tests, which expected the silent drop, were updated. Also run on a live VM by tytso (output not seen here).

Not covered:

- ~~Requests that need a kernel build first (`--commit`, `--watch`, bisection) are forwarded to KCS before the config is parsed, so for those a bad config is only rejected when the test run is created after the build.~~ **Fixed by `762e48f9`, pushed 2026-12-01.** [runTests()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/main.go#L198-L207) now parses the command line before it starts a watcher or calls KCS (passing `AllowConditionalEmpty: true` since `744fc1e0` for conditional-only `.list` files), and rejects a bad config or group with HTTP 400. Covered by `ltm/main_test.go` in the offline run. The live `selftests/ltm-kcs` run sends `--commit` requests through this check with valid configs.
- The unit tests use a fake config tree; the table above was run against the real config tree on a development host (and `29872976`/`b7d454b8` added repo-level tests verifying all shipped `.list` files in both `parser/list_test.go` and `selftests/cfg-list/test_cfg_list.py`).

### Other changes since 2026-12-06

All 40 commits in `94a05a06..71eb32cf` were pushed to GitHub `master` by 2026-12-07 (2026-12-08 UTC). Beyond closing #9 (`6c0d9e7b..a63ea65f`) and the three adjacent findings above (`94a05a06..69f9a3f2`, `5121957d..67b94de5`, `71eb32cf`):

- **`cpp`-preprocessed configuration `.list` files and `ext4/64k` (`ca2902a4..b7d454b8`, 5 commits).** Added `ARCH_<UPPER>` and `BITS_PER_LONG` macros and `cpp -undef -P` `.list` expansion to both [runtests_utils](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/runtests_utils#L711-L854) (`ca2902a4`) and LTM's Go parser ([util/parser/list.go](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/util/parser/list.go#L124-L307), `29872976`), moved kernel-info lookup ahead of config expansion in [resolveKernelAndConfigs()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/sharder.go#L634-L653) (`744fc1e0`), tagged `krel=` GCS metadata when `.git_version` is non-numeric ([arch-funcs](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/arch-funcs#L87-L152), [build_kernel_gs_meta()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/gce-xfstests#L45-L71), `5759a9c6`), and conditionally included `ext4/64k` in [ext4/cfg/all.list](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/fs/ext4/cfg/all.list#L13-L17) on 64-bit Linux >= 6.19 (with `REQUIRE_FEATURE=blocksize_gt_pagesize` in [ext4/cfg/64k](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/fs/ext4/cfg/64k#L1-L7) when `PAGE_SIZE < 65536`, `b7d454b8`). Covered by [selftests/cfg-list/test_cfg_list.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/cfg-list/test_cfg_list.py) (15 tests), `util/parser/list_test.go`, `ltm/main_test.go`, and `shared-bucket/test_shared_bucket.py`.
- **DAX `/dev/pmem0` and `/dev/pmem1` expanded to 11 GiB (`5d74c51b`, `6c7f8ca2`).** Changed `PMEM_DEVICE` reservations in [parse_cli](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/parse_cli#L2217-L2232) from `memmap=4G!9G:memmap=9G!14G` to `memmap=11G!4G:memmap=11G!16G` (raising default RAM to 30 GiB and the floor to 28 GiB while honoring explicit `-n` via `EXPLICIT_CPU`), removed the hardcoded 4 GiB `/dev/pmem0` skip-suppression fallback in `test_dir_usage.py`, and closed the DAX known limit under #45 so `generic/694`, `generic/701`, `generic/038`, `generic/048`, and `xfs/167` can run on `ext4/dax` and `xfs/dax`. Covered by [selftests/appliance-scripts/test_dax_pmem_cli.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/appliance-scripts/test_dax_pmem_cli.py) (4 tests), `xunit/test_xunit_reporting.py`, and `ltm/sharding_test.go`.
- **The offline run grew from 19 suites to 24.** New: `appliance-scripts/test_dax_pmem_cli.py` (4 tests), `cfg-list/test_cfg_list.py` (15 tests), `ltm-shutdown/test_stop_cmds.py` (9 tests), `test-list/test_test_list.py` (30 tests), and `xfs-mkfs-config/test_xfs_mkfs_config.py` (32 tests), plus new live test `selftests/ltm-stop` and expanded coverage in `ltm-info/test_ltm_info.py` (20 tests), `ltm-info/test_ltm_submit.py` (14 tests), `shared-bucket/test_shared_bucket.py` (15 tests), `bash-completion/test_bash_completion.py` (20 tests), `xunit/test_xunit_reporting.py` (22 tests), and Go `util`/`kcs`/`ltm` tests (`replay_test.go`, `lifecycle_test.go`, `list_test.go`, `kcs/shutdown_test.go`, `ltm/shutdown_test.go`, `server_test.go`, `kcs/main_test.go`, `ltm/main_test.go`).

### Other changes since 2026-12-02

All 23 commits in `7955ec4d..dbb30165` were pushed to GitHub `master` by 2026-12-06. Beyond closing #41 (`39fcca04..6c899d3d`) and the three adjacent findings above (`70ec1b31..b59d7ab1`):

- **Generalized `compare-runs` tool and subcommands (`7955ec4d`, `5a1f1c54`, `e97bb96a`).** Added standalone Python 3 stdlib-only [run-fstests/util/compare-runs](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/compare-runs) wired into `gce-xfstests compare-runs` ([gce-xfstests](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/gce-xfstests#L758-L868)) and `kvm-xfstests compare-runs`. Compares unpacked directories, streaming tarballs without unpacking, standalone `results.xml` files, and GCS test-run-ids/`gs://` URIs; diffs normalized `CMDLINE`, `KERNEL`, `config.gz` `KCONFIG`, `FSTESTIMG`/`FSTESTVER`, LV/PD sizes, hardware/zone, and mkfs/mount options; aggregates flaky rates (`flaky(F/N)`) and space skips (`TEST_DIR` vs `SCRATCH_MNT`); reports cross-config consistent timing movers; and updates bash completion, docs, and `selftests/compare-runs/test_compare_runs.py`.
- **`build-appliance` persistent schroot session (`333518e5`).** [build-appliance](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/build-appliance#L61-L93) / [L167-L192](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/build-appliance#L167-L192) now creates a single persistent `schroot -b` session reused across all chroot commands (with fallback to `schroot -c` for `type=plain`) and tears it down in an EXIT/INT/TERM trap with 5-attempt exponential-backoff retries (1–8 s) to recover from transient `10mount` `umount` `EBUSY` races.
- **Companion JUnit XML deletion in `rm-results` (`dbb30165`).** [gce-xfstests rm-results](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/gce-xfstests#L665-L689) now deletes the sibling `results.*.xml` alongside `results.*.tar.xz` (ignoring missing XMLs for older runs) and derives summary URIs from the basename so earlier `results.` path components are preserved; covered by a new test in `selftests/ltm-info/test_ltm_info.py` (18 tests at `dbb30165`, now 20).
- **Small fixes and config cleanup (`53883b43`, `d4ba6f59`, `6755ba16`).** Fixed a missing `$` typo in `enable-oslogin-2fa=$GCE_OSLOGIN_2FA` in `gce-launch-ltm` and `gce-launch-kcs` (`53883b43`); dropped the unsupported `v4` configuration from `xfs/all` (`d4ba6f59`); and added agent commit conventions to [AGENTS.md](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/AGENTS.md) (`6755ba16`).
- **The offline run grew from 17 suites to 19.** New: `compare-runs/test_compare_runs.py` (8 tests) and `ltm-retry/test_ltm_retry.py` (30 tests), plus expanded coverage in `appliance-scripts/test_gce_setup_scratch.py` (8 tests), `bash-completion/test_bash_completion.py` (20 tests), `curl-relay/test_gcs_relay.py`, `curl-relay/test_ssh_curl.py`, `ltm-info/test_ltm_info.py` (18 tests), `ltm-info/test_ltm_submit.py` (11 tests), `ltm-serial/test_gce_logger.py` (12 tests), `xunit/test_xunit_reporting.py` (22 tests), and Go `ltm` tests `locking_test.go`, `monitor_test.go`, and `sharding_test.go`.

### Other changes since 2026-12-01

All 12 commits in `cf1438de..e88f3b36` were pushed by 2026-12-02. Beyond the four closed issues (#39, #43, #45, #62) and `b40186e1` above:

- **The offline run grew from 13 suites to 17.** New: `appliance-scripts/test_gce_finalize_wait.py`, `appliance-scripts/test_gce_setup_scratch.py`, `appliance-scripts/test_kvm_do_setup.py`, and `ltm-info/test_ltm_submit.py` (plus expanded coverage in `test_ltm_info.py`, `test_gce_logger.py`, `test_xunit_reporting.py`, `test_bash_completion.py`, `ltm/serial_test.go`, `ltm/monitor_test.go`, and `ltm/results_test.go`). All 17 suites pass at `e88f3b36`.
- **Live `ltm-auto-resume` qualification tightened** (`c7438697`, `cf1438de`). `selftests/ltm-auto-resume` now submits with `ltm --raw` and [selftests/util/check_results.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/util/check_results.py) / [selftests/util/results](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/util/results#L47-L48) verify `--min-time 1` on `selftest/005` and `selftest/006`.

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

### 2026-12-07

Re-checked against `71eb32cf`, which adds 40 commits (`94a05a06..71eb32cf`) on top of `dbb30165`. `HEAD`, `origin/master`, `github/master`, and live GitHub `master` (`gh api repos/tytso/xfstests-bld/branches/master`) all match `71eb32cf`. The new commits:

- fix #9 (`6c0d9e7b..a63ea65f`, 8 commits): comma/whitespace `FSTESTEXC` splitting, `boot_utils` and `test-args` continuation file above 1792 bytes (GCE `/var/lib/gce-xfstests/test-args` and KVM `/dev/vdh` with `fstestapi=1.6`), `gce-xfstests --metadata-from-file` above 8 KiB and duplicate `orig_cmdline` removal, 64 KiB/120 KiB `parse_cli` caps, repeatable `--test-list FILE`, LTM/KCS `options.test_list` transport and `-d @tmpfile` submission, `gen_results_summary.py` 400-char trailer shortening, and offline suite `selftests/test-list/test_test_list.py` (30 tests);
- make internal LTM↔KCS RPCs replay-safe and collision-free (`94a05a06..4d62defd`, 7 commits, plus `71eb32cf`): LTM-generated UTC test IDs with collision redraws and isolated `-onerun` uploads, bounded dial/TLS timeouts and cert-failure fail-fast, 2-hour singleflight `ReplayCache` + `request_id` on `/internal` endpoints, KCS `activeBuilds` coalescing, HTTP 503 / KCS-shutdown-race retries, and fixing `tryAccessKCS(..., launch=false)` probes so `/status` and LTM shutdown never log or invoke `runLaunchKCS`;
- fix XFS LTS mkfs config failures under xfsprogs v7.3.0 (`f270fd04..69f9a3f2`, 7 commits): bump default `XFSPROGS_COMMIT` to `v7.3.0`, ship `share/xfsprogs/mkfs/lts_*.conf` and enforce `xfsprogs >= v7.2.0` in `gen-tarball`, add the `/usr/local/lib/xfs-mkfs-defaults/mkfs.xfs` `-c defaults=` wrapper across `xfs`/`xfs:overlay`/`xfs:nfs`, remove stale private `lts_*.conf` copies and `combine-xfs-mkfs-opts` (updating the superseded link under #62), replace static LTS matching with dynamic next-older-LTS selection and `--mkfs-config none`, add opt-in `xfs/metadir`, and add `selftests/xfs-mkfs-config/test_xfs_mkfs_config.py` (32 tests);
- add `cpp`-preprocessed `.list` files and conditional `ext4/64k` (`ca2902a4..b7d454b8`, 5 commits): `ARCH_<UPPER>` / `BITS_PER_LONG` macros in `runtests_utils` and LTM `util/parser/list.go`, resolving kernel info ahead of config expansion, `krel=` GCS metadata for non-numeric `.git_version`, conditional `ext4/64k` on 64-bit Linux >= 6.19, and `selftests/cfg-list/test_cfg_list.py` (15 tests);
- expand DAX `/dev/pmem0` and `/dev/pmem1` to 11 GiB (`5d74c51b`, `6c7f8ca2`, 2 commits): `memmap=11G!4G:memmap=11G!16G`, 30 GiB default RAM / 28 GiB floor, removing the hardcoded 4 GiB `/dev/pmem0` fallback in `test_dir_usage.py`, closing the DAX known limit noted under #45, and adding `selftests/appliance-scripts/test_dax_pmem_cli.py` (4 tests);
- add graceful drain and abort shutdown for LTM and KCS (`5121957d..67b94de5`, 10 commits): shared `Lifecycle`, `/shutdown` and `/internal-shutdown` endpoints, `check.TerminateAll`, KCS `kcs-cache-disk` `SetDiskAutoDelete(..., false)` preservation, LTM cascading drain/abort and parallel shard cleanup, `stop-ltm`/`stop-kcs [--abort] [--wait]` with HTTP 404/405 fallback, `ltm-info` pending-shutdown banners (noted under #39), live `selftests/ltm-stop`, and `selftests/ltm-shutdown/test_stop_cmds.py` (9 tests);
- grow the offline test suite from 19 suites to 24 (all 24 verified passing at `71eb32cf`; see [Other changes](#other-changes-since-2026-12-06)).

**GitHub issue state (verified via `gh`):**

- #9 was auto-closed as `completed` at push (2026-12-08 04:30 UTC / 2026-12-07 23:30 EST) via the `Fixes:` trailer in `4cd171b9`, with a summary comment posted by tytso (`#issuecomment-7505991434`, 04:31 UTC).
- `gh issue list --state open` shows **2 issues** (0 High, 0 Medium, 2 Low): #42 and #17. Both were re-checked against `71eb32cf` (status unchanged apart from shifted line links in #42), superseded notes under #45, #62, #41, and #39 were updated, and shifted line links were updated across the report.

### 2026-12-06

Re-checked against `dbb30165`, which adds 23 commits (`7955ec4d..dbb30165`) on top of `e88f3b36`. `HEAD`, `origin/master`, `github/master`, and live GitHub `master` (`gh api repos/tytso/xfstests-bld/branches/master`) all match `dbb30165`. The new commits:

- add generalized `compare-runs` tool and `gce-xfstests`/`kvm-xfstests compare-runs` subcommands (`7955ec4d..e97bb96a`, 3 commits; reads standalone `results.xml` files as well as streaming tarballs and directories, noted under #42);
- fix `build-appliance` schroot `umount EBUSY` races with a single persistent `schroot -b` session and teardown retries (`333518e5`);
- fix #41 (`39fcca04..6c899d3d`, 7 commits): `run_gce_curl_retry()` across all three client transports (`safe` vs `once` modes, `GCE_CURL_RETRY_TIMEOUT`, early GCE VM-state check), LTM/KCS retry wiring, one-shot stale-session re-login, opt-in `launch-ltm --wait` / `launch-kcs --wait`, simplified `selftests/util/ltm`, offline suite `selftests/ltm-retry/test_ltm_retry.py`, and docs;
- fix the `runtests.sh --run-once` trailing-whitespace resume loop, add `generic/001` to `selftests/ltm-auto-resume`, persist per-`(cfg, test, progress)` stuck-test counts across intervening tests, and add a fast post-reboot resume-loop breaker in LTM (`70ec1b31..f5b19286`, 5 commits);
- close the concurrent-submission quota race noted under #11 via LTM-wide two-phase `quotaLedger` reservations and quota/load-aware region spreading (`4594b2cf`);
- fail fast and record `ConfigError` setup testcases on fatal `gce-setup-scratch` failures (`62949b86`) and print clear XML setup/abort/timeout diagnostics in `selftests/util/check_results.py` instead of crashing with `KeyError` (`b59d7ab1`);
- document agent commit conventions in `AGENTS.md` (`6755ba16`), fix the `enable-oslogin-2fa` typo in `gce-launch-ltm`/`gce-launch-kcs` (`53883b43`), drop `v4` from `xfs/all` (`d4ba6f59`), delete companion `results.*.xml` objects in `gce-xfstests rm-results` (`dbb30165`, noted under #42), and expand the offline test suite from 17 suites to 19 (see [Other changes](#other-changes-since-2026-12-02)).

**GitHub issue state (verified via `gh`):**

- #41 was auto-closed as `completed` at push (2026-12-06 04:31 UTC) via the `Fixes:` trailer in `6c899d3d`, with a summary comment posted by tytso (`#issuecomment-7451638473`, 04:36 UTC).
- `gh issue list --state open` shows **3 issues** (0 High, 1 Medium, 2 Low): #9, #42, and #17. All 3 were re-checked against `dbb30165` (#42 updated to note `compare-runs` standalone XML support and `rm-results` companion XML cleanup; #9 and #17 unchanged), and shifted line links were updated across the report.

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
