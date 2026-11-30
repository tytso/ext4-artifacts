# xfstests-bld: open issue triage (2026-11-26)

All 14 open issues at https://github.com/tytso/xfstests-bld/issues (verified via `gh issue list` after closing #12, #13, and #14 on 2026-11-26), checked against the local tree at `8b053db` (kernel.org `origin/master` `1471b22` plus 62 local commits).

**Update 2026-11-28:** #78 and the adjacent classification bug were re-checked against `0bd18fac`, which adds 29 commits (`0a65c46d..0bd18fac`) on top of `8b053db`. Line links in the other sections were adjusted for the files those commits touch; the other issues were not re-triaged.

**Update 2026-11-29:** the 29 commits are pushed (`origin/master` is `0bd18fac`), and tytso ran `selftests/ltm-kcs` and `selftests/ltm-auto-resume` live against that tree. The LTM config-drop finding is fixed by one more commit, `c51a55d0`.

**Update 2026-11-29, later:** re-checked against `f75fb2d9`, which adds 11 commits (`c51a55d0..f75fb2d9`) and is what GitHub `master` now points to (`git ls-remote`), so `c51a55d0` is pushed too. The new commits fix #11 (`01c576fe`), fix the dormant cap bug noted under #16 (same commit), and add the `ltm-info` pretty printer that #39 asks for (`5805c425..f75fb2d9`). They also add an offline test runner and cache the machine-type list in the bucket (see [Other changes](#other-changes-since-2026-11-28)). Sections for #11, #16, #39, #17, #44, #41, #40, #42 and #10 were updated, and line links were adjusted for the files those commits touch. #62, #45, #9 and #43 were not re-triaged; none of the 11 commits touches the code they describe. The open issue list was re-read with `gh issue list`: the same 14 issues are open.

> [!IMPORTANT]
> Most of this was verified by reading code and git history only. "Fix appears valid" means the code does what the issue asked for on inspection, not that it was exercised.
>
> The exceptions:
>
> - #78 and the LTM config-drop fix were exercised by offline tests (shell, Python and Go) on a development host. The #78 tree was also run live on GCE by tytso with `selftests/ltm-kcs` and `selftests/ltm-auto-resume`; I did not see the output of those runs.
> - At `f75fb2d9` I ran `./selftests/run-all-offline-tests` on a development host: all 8 suites passed (5 Python suites, and `go vet` plus `go test -race` in `util`, `kcs` and `ltm`). That covers the #11 planner and the #39 formatter with unit tests and fake data.
> - tytso confirmed that the fixes for #11, #39, and `c51a55d0` have been run on a live VM; I did not see the output of those runs, and no GCE resources were touched while updating this report.

I read "verify whether the bug fix appears valid" as two questions per issue: is the issue still real at HEAD, and is the fix it proposes (or the commit that addressed it) sound.

## Summary

14 issues remain open on GitHub: 1 High, 7 Medium, and 6 Low. Two are fixed, pushed, and have been run on live VMs, and can be closed: #78 and #11. Of the other 12, 6 are partly fixed and 6 are unfixed. Issues #12, #13, and #14 were closed on 2026-11-26 (see [Recently closed](#recently-closed-2026-11-26)).

| # | Title (short) | Status at HEAD | Fixing commit(s) | Priority | Rough effort |
|---|---|---|---|---|---|
| 78 | Failed shard missing from email report | Fixed, pushed, run live; issue not yet closed | `0a65c46d..0bd18fac` (29 commits) | **High** | done; close the issue |
| 11 | Sharding with varying CPU/MEM/SSD | Fixed, pushed, run live; issue not yet closed | `01c576fe` | Medium | done; close the issue |
| 62 | Out-of-space errors, many failures | Partly fixed | `01da22b`, `4082abc`, `b36af8e`, `f62433b`, `2ffb6bc` (mount failure only) | Medium | M |
| 44 | Validate group name | Open | none (`01c576fe` validates `-n`, `-r`, `--machtype`, not groups) | Medium | S |
| 45 | Tests skipped for lack of disk space | Open | none | Medium | S |
| 41 | Retry LTM commands on failure | Open | none (`220b863` covers login cookie only) | Medium | S |
| 40 | LTM parses serial console | Open | none (console is captured, not parsed) | Medium | M–L |
| 9 | Custom FSTESTSETs | Open | none | Medium | M |
| 39 | Pretty-print LTM commands | Mostly fixed | `5805c425`, `088b50d7`, `f24ca0b0`, `a293a7e8`, `d7686c8b`, `f75fb2d9` (`ltm-info` only) | Low | S |
| 16 | Maximum number of shards | Partly fixed: the cap now works, nothing can set it | `01c576fe` (cap logic) | Low | S |
| 43 | ltm-auto-resume improvements | Half fixed | `438ff0e`, `293f89d` (serial console half) | Low | S |
| 42 | Upload aggregate XML separately | Mostly fixed | `88b0870` (upload half) | Low | S |
| 10 | Per-test monitoring timeouts | Partly fixed | `c1a5abd` (one global timeout) | Low | M |
| 17 | Combine files fetched from GCS at LTM boot | Open | none (`9144bb6e` removes a different, larger boot delay) | Low | S |

Priority weighs three things: whether the problem makes results silently wrong, how often it bites, and how cheap the fix is.

### Suggested order

```mermaid
flowchart LR
    I78["#78 done: close"] --> I44["#44 validate group"]
    I78 --> I62["#62 residual robustness"]
    I45["#45 test device size"] --> I62
    I40["#40 parse serial console"] --> I10["#10 per-test timeouts"]
    I40 --> I43["#43 crashed test time"]
    I11["#11 done: close"] --> I16["#16 add --max-shards option"]
```

1. Close #78 and #11, and post a progress update on #39 (script prepared at [update-github-issues.sh](file:///usr/local/google/home/tytso/.gemini/jetski/brain/717639ac-ae73-4306-9c97-31f41790ee13/scratch/update-github-issues.sh)).
2. #16, which is now only option plumbing, then #44 and #45, which are small and reuse the #78 work.
3. #62 residual items, then #41.
4. #40, which unlocks #10 and #43.
5. #9, then the rest of #39 (the submit commands), #42 and #17.

---

## High

### #78: if runtests.sh fails, nothing is reported for that shard

**Status: fixed and pushed (`origin/master` is `0bd18fac`); the issue is still open on GitHub and can be closed.** The fix is the 29 commits `0a65c46d..0bd18fac`. It was checked with offline tests and with two live selftests (see "What was run" below).

**What the issue reports, and what handles it now**

| In the issue | Now | Commit |
|---|---|---|
| `cat: /results/report: No such file or directory` | [runtests.sh](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/runtests.sh#L635-L639) prints "ERROR: No summary report generated" instead | `b13c74a1` |
| `get_error_count: No such file or directory`, then `[: -gt: unary operator expected`, and the run exits 0 | [The exit-code block](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/runtests.sh#L646-L656) sets exit code 1 when the summary failed, the merged XML is missing or empty, `report.failed` exists, or `get_error_count` fails or prints a non-number | `b13c74a1` |
| Nothing in the email for that shard | The LTM compares each shard's assigned configs with what its tarball contains, reports the shard as Error, keeps its serial log, and sends the report to the failure address | `dbae6c8e`, `0bd18fac` |
| Request for a "shard xy failed" line | The report gets `missing results: shard aa, config xfs/4k (<last status>)` or `incomplete results: ...`, one line per config, followed by the shard table | `0bd18fac` |

**The three silent layers from the 2026-11-26 triage**

- **Appliance: fixed.** Every path in [runtests.sh](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/runtests.sh#L174-L575) that abandons a config now calls [record_config_error](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/runtests_utils#L328-L350), which writes a `setup` pseudo-test with an `<error>` into that config's `results.xml` (`ae2cd883`). That covers six of the seven paths listed in the triage plus six it missed: Filestore outside GCE, no free disk for `SCRATCH_RTDEV` or `TEST_RTDEV`, loop device setup for `SCRATCH_DEV_POOL`, a failed format of the primary test device, an unsupported primary file system (which used to `exit 1` before the loop), and `./check` exiting without a usable `result.xml` (the #62 mount failure). Two paths are deliberately not errors: a missing `REQUIRE_FEATURE`, the seventh path in the triage, records a `setup` `<skipped>` (`20216678`), and a config with no selected tests writes an empty `results.xml` (`63ea3005`).
- **Summary: fixed where it matters.** [print_summary](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/lib/python3/dist-packages/gen_results_summary.py#L246) prints `<cfg>: config did not run: <reason>` or `<cfg>: skipped (<reason>)`, and a setup error creates `report.failed` (`53116625`). `gen_results_summary` itself still writes no report when it finds zero `results.xml` files. Both callers now handle that: `runtests.sh` exits 1 (`b13c74a1`), and the LTM writes a report with the usual header and "No test results were generated by any shard" (`fafa0c1c`).
- **LTM: fixed.** [finish()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L624-L661) calls [evaluateUnpackedResults()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L532-L622) before deciding about the serial log (`dbae6c8e`). Missing configs, setup errors and an unparseable `results.xml` make the shard Error; an aborted or incomplete shard is Crash if tests had started and Error if not. This also works for old appliance images, which simply produce no `results.xml`.

**The design sketch, item by item**

1. `record_config_error` on every `continue` path: done (`ae2cd883`), with `RESULT_BASE` and the `--run-once` check moved up.
2. "config did not run" in the summary, counted as an error: done (`53116625`).
3. LTM compares assigned configs with `TESTCFG`: done (`dbae6c8e`, `0bd18fac`). It runs inside `finish()` and not after `aggResults()`, because the serial log is deleted in `finish()`.
4. Exit-code hardening: done (`b13c74a1`). It also covers a missing merged XML file, for which `get_error_count` prints 0.
5. Tests: done differently. The Go tests in [results_test.go](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/results_test.go) build shard directories by hand, because `mock.go` needs GCP credentials and skips result aggregation. The bogus-group check was added to [selftests/appliance](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/appliance#L91-L111) (`b9c84691`); I have no record of that check being run.

**Also fixed in the same series, beyond the issue text**

- A hung VM that is stopped or deleted by hand no longer uploads a clean-looking partial result: `gce-shutdown` records the interrupted test and an `aborted` pseudo-test (`63ad711c`), and `gce-xfstests abort-instances` now behaves like `abort` (`0a65c46d`).
- A shard that fails to launch is Error instead of being ignored (`b312ae7a`), and a VM that stays hung after a reset is deleted and reported as Hang (`a2bfcae8`).
- `kvm-xfstests.boot` no longer dies under `bash -e` when `runtests.sh` exits non-zero, which on GCE left the VM waiting on `gce-finalize-wait` (`b68169db`).
- The LTM no longer panics when no shard produced a `results.xml` (`5b7c3475`, `fafa0c1c`).

**What was run**

- [selftests/xunit/test_xunit_reporting.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/xunit/test_xunit_reporting.py): 11 tests pass. They run the real `runtests.sh`, `runtests_utils`, `gce-shutdown`, `add_error_xunit` and `gen_results_summary` in a scratch directory with stubs for `mkfs`, `losetup` and `./check`. One of them removes `get_error_count`, which is the exact failure in the issue.
- `go vet` and `go test -race` in `ltm`: 18 tests pass, including a shard with a tarball but no `results.xml`.
- Live, by tytso after the push: `selftests/ltm-kcs` and `selftests/ltm-auto-resume`. From reading the scripts, `ltm-kcs` submits ordinary runs of `-c ext4/4k,btrfs/4k` on amd64 and arm64, with an uploaded kernel and with a kernel built by KCS, and checks the `Totals:` lines; `ltm-auto-resume` crashes a test VM and checks that the run resumes. So the normal path and the crash-and-resume path through the new appliance and LTM code have run on real VMs.
- Not run live, as far as I know: the failure paths themselves (config setup errors, a skipped `REQUIRE_FEATURE`, a manually aborted or stopped VM, a shard with missing results) and the new `selftests/appliance` bogus-group check. These are covered by the offline tests only, and the Go tests use hand-written XML.

**Known limits**

- A `REQUIRE_FEATURE` skip on an appliance image built before this series produces no `results.xml`, so the new LTM flags it as a missing config until the image is rebuilt.
- `runblktests.sh` writes no `results.xml`. From reading the code, an LTM run with `--blktests` would now report every assigned config as missing. Not tested.
- Configs that the LTM parser dropped before creating any shard were a separate silent path. That is fixed by `c51a55d0`, which is pushed; see the second adjacent finding at the end.

---

## Medium

### #62: disk out-of-space errors causing lots of tests to fail

**Status: partly fixed.** The thread describes three separate symptoms.

| Symptom | Status | Evidence |
|---|---|---|
| Shards missing because `TEST_DEV` would not mount on 5.15 | Fixed | mkfs.xfs defaults enabled features 5.15 rejects ("unknown incompatible features (0x20)"). `01da22b`, `4082abc`, `b36af8e` (2024-12-18/19), `f62433b` (2024-12-22) and follow-up `2ffb6bc` add per-LTS mkfs configs. [set_mkfs_config](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/runtests_utils#L438-L477) picks `lts_5.15` automatically, and [lts_5.15.conf](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/fs/xfs/mkfs_cfg/lts_5.15.conf#L13-L16) sets `nrext64=0`. |
| ENOSPC, after which every later test fails | Not fixed | Root cause was never established in the thread. Nothing in `runtests.sh` stops or repairs a run once `TEST_DEV` is unusable. |
| 42 MB of serial log spam from `gce-finalize-wait` | Not fixed | [gce-finalize-wait](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-finalize-wait#L3-L9) is unchanged. When `/usr/bin/sleep` cannot be executed, the loop spins with no delay. (`b68169db` fixes a different way of getting stuck in this loop, where `kvm-xfstests.boot` exited before removing `/run/gce-finalize-wait`.) |

**Fix validity:** the mkfs-config commits appear valid for the mount failure. That the shards went missing silently is #78, which is fixed and pushed: a `./check` that exits without a `result.xml` is now recorded as a setup error for the config (`ae2cd883`), and the LTM reports configs without results (`dbae6c8e`).

**Why Medium:** the main trigger is fixed and the maintainer proposed dropping 5.15 as a focus. What remains is robustness, but when it happens it wastes a whole shard.

**Design sketch**

1. Log spam: replace `sleep 1` with the bash builtin `read -t 1` on an open descriptor, which needs no exec. Break out after a few consecutive failures. In the LTM, cap what [updateSerialData()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L375-L405) keeps, for example by collapsing repeated lines.
2. Cascade breaker: `check` already calls [gce-logger](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-logger#L15-L40) at each test start. Use that hook to watch for a long streak of consecutive failures or a `TEST_DIR` that is full or shut down. When it trips, stop `check`, kill whatever holds `TEST_DIR`, unmount, re-mkfs `TEST_DEV`, record a pseudo-test error, and resume. The [resume logic](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/runtests.sh#L526-L554) for crashes already exists. Limit resets per config, then give up with `record_config_error` from the #78 work. Stopping `check` from its own logger hook needs a prototype.
3. The thread shows `umount: /xt-vdd: target is busy` before the failed repair, which suggests a leaked process kept the filesystem mounted. This is a hypothesis from the log, not verified.
4. Diagnostics: per-test `df` of `TEST_DIR`, shared with #45.

### #44: validate group name

**Status: valid, not fixed.** [validate_test_name](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/parse_cli#L138-L160) exists, but [`-g` and `-x`](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/parse_cli#L746-L751) append their argument unchecked. Commit `3359b83` adds validators for email, git refs, timeouts and build options, and `01c576fe` adds them for `-n`, `-r` and `--machtype` on both the client and the LTM. Neither checks groups.

**Proposed fix in the issue** (validate like `validate_test_name`): sound, with one caveat. The client has no authoritative group list, because groups depend on the xfstests version in the image.

**Why Medium:** a typo costs a VM launch and produces an email that does not say what went wrong. The fix is small.

**Design sketch**

1. Server side, authoritative: the LTM VM boots the test appliance image, so it should have the installed xfstests tree under `/root/xfstests`. Check `-g`/`-x` arguments against the per-directory group lists there in `NewShardScheduler` and return an error to the client. `6ac7332` already propagates structured server errors, and since `c51a55d0` and `01c576fe` `NewShardScheduler` already rejects a request this way for an unknown config or a scheduling failure. I did not confirm that the installed tree includes the generated `group.list` files; if it does not, running `./check -n -g <group>` on the LTM is the fallback.
2. Client side, best effort: ship a generated group-name list in `run-fstests/util/` built from xfstests `doc/group-names.txt`. Warn rather than fail if the list might be stale.
3. Appliance side: done as part of #78 (`ae2cd883`). A failing `./check -n` is now reported as `<cfg>: config did not run: ./check -n <args> failed (exit status N)`, and the run fails. The stderr of `./check` is saved as `tests-to-run.debug` in the config's results directory; it is not in the email. A bad group therefore still costs a VM launch, which is what items 1 and 2 would avoid.

### #45: occasionally, tests are skipped due to lack of disk space

**Status: valid, not fixed.** Test devices are still 5 GiB: [gce-setup](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-setup#L75-L85) passes `5 5 5 20 20 1 1`.

The issue has no proposed fix. The two examples need 4 GB and 3 GB free on a 5 GiB device, so well under 1 GB of leftovers from earlier tests is enough to skip them. That explains "occasionally", but it is an inference; the issue has no `df` data.

**Why Medium:** it is silent coverage loss, though visible as a skip count. The mitigation is cheap.

**Design sketch**

1. Grow `vdb` and `vdd` to 10 GiB on GCE. The default scratch disk is [100 GB](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-setup-scratch#L22-L27) and the logical volumes use 57 GB of it, so this costs nothing extra. KVM image sizes are set elsewhere and were not checked.
2. Risk: tests that fill `TEST_DIR` will run longer, and some results may shift. Compare a before and after run.
3. Record `df` for `TEST_DIR` per test from `gce-logger`, so the tests that leave debris can be identified.

### #41: retry LTM commands on failure

**Status: valid, not fixed.** [ltm_post_json](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/gce-ltm-funcs#L6-L52) still makes one attempt (`a293a7e8` added a `--quiet` mode to it, nothing else). [launch-ltm](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/gce-launch-ltm#L204-L221) returns once the VM exists, not once the server is listening. `220b863` only fixed re-login after a bad cookie. The selftests carry [their own wait loop](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/util/ltm#L6-L50), which shows the need.

**Proposed fix in the issue** (retry and wait inside gce-xfstests): sound, provided a retried submission cannot start a run twice.

**Why Medium:** it breaks any script that launches the LTM and submits straight away. `ltm-batch-cmd` is a workaround. The fix is small.

**Design sketch**

1. Retry in `ltm_post_json`, above `run_gce_curl`, so all three transports are covered. Retry only on transport errors (connection refused, timeout, 502/503), with backoff up to a configurable limit of a few minutes. Never retry on a structured server rejection or a certificate error. The function already returns 1 for a transport failure and 2 for a server rejection, so the split is in place.
2. Make submission idempotent: generate the test run ID on the client before the first attempt. `901e366` already makes the LTM reject a duplicate active ID.
3. Add `launch-ltm --wait`, which blocks until `/status` answers. The selftests can then drop their loop.

### #40: have LTM parse the serial console of test VMs

**Status: valid, not fixed.** The foundation exists: the LTM already pulls the serial console every 60 seconds in [updateSerialData()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L375-L405), but only writes it to a file. `5805c425` adds per-shard `percent` and `state` fields to the LTM status, which is the progress display this issue wants, but [shardPercent()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/results.go#L88-L134) derives them from the same `status` metadata string, not from the console.

**Proposed approach in the issue:** sound in both parts (detect panics and hangs early; replace metadata as the status channel). One caution: xfstests triggers kernel warnings on purpose, so matching must be narrow and tied to lack of progress.

**Why Medium:** a hang currently costs up to an hour of VM time (`defaultMonitorTimeout`), and this unlocks #10 and #43. It is a larger change.

**Design sketch**

1. Add a line scanner over each new serial chunk, with a small table of patterns: kernel panic, hung task, soft lockup, RCU stall.
2. Policy: a panic already reboots the VM (`c9846b7`), so just record it. For hung-task or lockup messages with no status change for a few minutes, reset early instead of waiting the full timeout.
3. Status channel: have the appliance write one marker line per test start to the console. The LTM parses these for per-test progress, with no metadata rate limit. Keep the metadata update as a fallback, since `gce-xfstests ls` reads it.
4. Go unit tests can feed canned console logs to the scanner.

### #11: LTM sharding with varying CPU/MEM/SSD requirements

**Status: fixed, pushed (`01c576fe`), and run live; the issue is still open on GitHub and can be closed.**

**What the 2026-11-26 triage listed, and what handles it now**

| Then | Now |
|---|---|
| `GetRegionQuota()` hard-coded two CPUs per shard | [GetAllRegionsQuota()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/util/gcp/gcp.go#L150-L187) returns raw remaining quota per region with all UP zones. [CPUMetricFor()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/util/gcp/quota.go#L108-L137) picks the per-family or Spot CPU metric (`T2A_CPUS`, `PREEMPTIBLE_CPUS` and so on), and `CPUS_ALL_REGIONS` comes from `GetProjectQuotas()`. |
| The parser stripped `--machtype`, `-n` and `-r` without telling the user | They are forwarded to each shard and validated by [validateResourceArgs()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/util/parser/parser.go#L212-L263). The client validates them too. |
| DAX shards (4 CPUs) under-counted | Each config's requirement comes from [running `gce-xfstests --no-action`](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/resources.go#L71-L126) for that config, so the machine-type logic stays in the shell script. vCPUs and memory are then read from the GCE machine-type list. |
| arm64 disabled region sharding as a hack | Removed. [initSharding()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/sharder.go#L287-L396) filters zones by machine-type availability for every architecture. |

**The design sketch, item by item**

1. Per-shard requirement from `gce-xfstests --no-action`: done. The requirement also covers standard and local SSD sizes, Spot, pmem and Filestore.
2. Raw quota per region, including per-family CPU quotas: done.
3. First-fit-decreasing across regions, merging only configs with the same requirement: done in [planShards()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/resources.go#L633-L811). It first tries one shard per config. If quota does not allow that, it places one shard per requirement class, adds shards while quota lasts, and spreads each class's configs over its own shards.
4. Stop stripping the sizing options and filter zones by machine type: done.

**Also changed in the same commit**

- The client sends LTM and KCS requests before it fits a machine type to the local `GCE_ZONE`, so a request no longer depends on the zone configured on the user's machine.
- A request that cannot be scheduled is rejected with the reason (no zone has the machine type, or which quota is short) where the old code panicked.
- The shard's machine type is reported in the LTM status as `machine_type`.
- The LTM does not add `--machtype` to a shard's command line unless the user gave one, so the client's own defaults (for example for DAX) still decide.

**What was run:** the Go tests in [sharding_test.go](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/sharding_test.go) and [quota_test.go](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/util/gcp/quota_test.go), as part of the offline run noted at the top. They cover DAX accounting, tight quota with same-requirement merging, T2A and arm64 zone filtering, the project-wide CPU cap, zone avoid lists, disk quotas, and a probe test that runs the real `gce-xfstests --no-action` offline. Also run on a live VM by tytso (output not seen here).

**Known limits**

- The probe runs `gce-xfstests --no-action` once per config, one after another, before the request is accepted. For a large config list that adds time to every submission. Not measured.
- If the project-level quota query fails, the LTM logs a warning and schedules against regional quota only. From reading the code.
- Quota is read once when the run is scheduled. Two runs submitted close together can both plan against the same free quota. This was also true before the change.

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

### #16: allow passing LTM a maximum number of shards

**Status: partly fixed. The cap now works, but nothing can set it.** `maxShards` is still [always 0](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/sharder.go#L213); no request field or CLI option sets it.

The dormant bug from the earlier triage is gone. The old code used `MaxInt`, which would have raised the shard count above quota, and it only applied to local sharding. `01c576fe` replaced both paths with [planShards()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/resources.go#L633-L811), which treats `maxShards` as a ceiling for local and region sharding alike. If the cap is smaller than the number of distinct VM requirement classes, the request is rejected with an error, because configs with different requirements are never merged. A Go test covers a cap of 3 and the rejection.

**Why Low:** nothing can trigger it today, and what is left is small.

**Design sketch:** add `--max-shards N` to `parse_cli`, a `max_shards` JSON option, and a positive-integer validator on both sides, then copy the value into `sharder.maxShards`. Add the option to the parser's strip list so it is not forwarded to the shards.

### #43: ltm-auto-resume improvements

**Status: half fixed.**

- "Always save serial console": addressed by `438ff0e` (2023-01-30), then narrowed by `293f89d` (2023-07-21) to keep the log only when the VM rebooted or timed out. The intent is met; the fix appears valid.
- Crashed tests get 0 seconds: not fixed. [add_error_xunit](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/bin/add_error_xunit#L70-L73) still sets `tc.time = 0`. The #78 series reworked this script but did not add a time option.

**Why Low:** it only skews timing statistics.

**Design sketch:** have `gce-logger` store an epoch timestamp when it appends to `completed`. On resume, compute elapsed time as current boot time minus that timestamp and pass it via a new `--time` option. This includes reboot time, and for a hang it correctly equals the monitor timeout. Skip it for the `preempted` pseudo-test, where the VM may have been stopped for a long time.

### #42: upload XML file with aggregate results separately

**Status: mostly fixed.** `88b0870` (2024-07-21) uploads the merged junit file as [`results.<run>.<kernel>.xml`](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/sharder.go#L1018-L1028). Since `5b7c3475` the upload is skipped when no merged file exists. Single-VM runs do the same in `gce-shutdown`. The fix appears valid. `a293a7e8` also lets `gce-xfstests get-results` take the bare test ID that `ltm-info` prints.

The remaining half is converting the processing scripts: [get_stats.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/lib/python3/dist-packages/get_stats.py#L17-L21) still takes a results directory.

**Why Low:** the expensive part is done; what is left is a convenience.

**Design sketch:** let `get_stats.py` accept either a directory or the merged XML file. Optionally add a `get-results` mode that downloads only the XML. Then close.

### #10: LTM shard monitoring timeouts on a per-test basis

**Status: partly fixed.** `c1a5abd` added `--monitor-timeout`, one value for the whole run, defaulting to one hour. Per-test timeouts do not exist. The completion percentage added by `5805c425` is display only and does not feed the timeout.

**Proposed approach in the issue:** sound in principle, but the 20–30 second example is not reachable today. Status reaches the LTM through metadata limited to one update a minute, polled once a minute.

**Why Low:** the global flag covers most of the need, and #40 is a prerequisite for fine granularity.

**Design sketch:** per-test durations already exist in `check-time.tar.gz` in the bucket. The LTM loads them once per run and uses a clamped multiple of the expected time for the current test, with `--monitor-timeout` as the ceiling. The floor stays at several minutes until #40 lands.

### #39: pretty prints for LTM commands

**Status: mostly fixed.** `gce-xfstests ltm-info` now prints a summary by default (`5805c425`, `088b50d7`, `f24ca0b0`, `a293a7e8`, `d7686c8b`, `f75fb2d9`). The commands that submit a request still print the server's JSON reply.

**What the issue asks for, and what exists now**

| In the issue | Now |
|---|---|
| A summarized version of the test statuses | [gce-ltm-info](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/gce-ltm-info) prints one line per test, branch watch and bisection, with the kernel version and percent complete, in at most 80 columns. `-l` adds the test specifier and one line per shard. One or more IDs filter the output; with `-l` they show a watcher's recent tests or a bisection's step log. |
| A `--json` flag for callers that parse the output | The flag is `--raw`. [selftests/util/ltm](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/util/ltm#L25-L50) was switched to it, and the login reply is no longer printed, so `--raw` yields exactly one JSON document. |
| "Clean up the other commands which also print the json" | Not done. `gce-xfstests ltm ...` still [prints the submit reply](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/gce-ltm-funcs#L174) and the login reply as JSON, and `gce-xfstests kcs` does the same in `gce-kcs-funcs`. |

The earlier sketch here suggested choosing the format by whether stdout is a terminal. The implementation makes the summary the default everywhere, as the issue proposed. That is a behavior change for any script outside this repo that parses `ltm-info` output: it must add `--raw`. The in-tree caller and the documentation were updated.

To supply the percentages the server grew new status fields: `percent` and `state` per shard, `percent` per test run, and step counts and a step history for bisections. They are additive, and the formatter copes with an older LTM or KCS that omits them.

**What was run:** [selftests/ltm-info/test_ltm_info.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/ltm-info/test_ltm_info.py), as part of the offline run noted at the top. It feeds canned status JSON to the formatter and to the real `gce-xfstests ltm-info` option parsing. Also run on a live VM by tytso (output not seen here).

**Why Low:** cosmetic, and the part that hurt (long `ltm-info` output) is done.

**What is left:** print one line for a successful submit (the test ID and what was started) in `send_to_ltm` and its KCS counterpart, keep the JSON behind the same `--raw` idea, and keep printing the server's message on a rejection. Then close.

### #17: speed up LTM launch by combining the files read from GCS

**Status: valid, not fixed as written. A larger LTM boot delay was fixed separately.**

[gce-fetch-gs-files](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-fetch-gs-files#L6-L50) is unchanged by the recent commits. It uses `gcloud storage` instead of `gsutil`, but still invokes it 4–5 times on an LTM or KCS VM (1–2 calls in `gce_resolve_and_fetch_config` for shared-bucket per-project slot resolution, plus separate fetches for `server.pem`, `cert.pem`, and `ltm-pass`). The 20-second figure is from 2018 and was not re-measured.

`9144bb6e` addresses the same goal from a different side. The LTM boot script runs `gce-xfstests cache-machtype-file`, which ran `gcloud compute machine-types list` on every boot; the commit message puts that at 40–45 seconds. The list is now also kept in `gs://$GS_BUCKET/machtype-file` and copied from there when it is less than 28 days old. I did not measure either figure. An offline test in `selftests/shared-bucket` covers the cold, cached, stale and forced-refresh paths.

**Proposed fix in the issue** (one tar file): works, but adds a second copy of secrets that must be kept in sync whenever the certificate or config changes.

**Why Low:** it saves seconds on an infrequent operation, and the bigger delay is already gone.

**Design sketch:** measure first, on an image with `9144bb6e`. Then, once `gce_resolve_and_fetch_config` resolves `$GS_BUCKET_PREFIX`, fetch the remaining three objects (`server.pem`, `cert.pem`, `ltm-pass`) with a single `gcloud storage cp` into a private directory under `/run` and install each file with its current mode. That removes two subprocess startups with no change to the bucket layout. If the measured saving is a second or two, close the issue instead.

---

## Recently closed (2026-11-26)

Closed via [close-resolved-issues.sh](file:///usr/local/google/home/tytso/.gemini/jetski/brain/1dea5898-6e8b-4c77-8833-da2e0768016f/scratch/close-resolved-issues.sh) and verified absent from `gh issue list --state open`:

- **#12** (*LTM should allow launching child VMs with DAX config*) — closed as `completed`. Resolved by `b1ca189bf436` (2022-01-25, "ltm: stop ltm ignoring dax configs"); general resource-aware sharding remains tracked in #11.
- **#13** (*LTM to use/handle preemptible instances*) — closed as `completed`. Resolved by `5a2b84764371`, `7811e74f5315`, `9c911e52edb4`, `9de08c65dec9`, and `df961e542084` (July 2023) for Spot/preemptible VM restarts, test resume, and `preempted` reporting.
- **#14** (*LTM support running on f1-micro instance*) — closed as `not planned` (obsolete). The Python per-process LTM was replaced by the Go `gce-server` LTM (`4b824d9e1d37`, `cbc1246150d0`, `b5c01e52220e`, `ab956b5236ae`), and the default LTM machine type was moved to [e2-small](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/gce-launch-ltm#L107-L116) in `b55b2872b416` (configurable via `GCE_LTM_MACHTYPE` since `8c24b71dc3be`).

---

## Adjacent findings, not open issues

### LTM result classification: fixed and pushed

While reading the #78 code path I found a result classification bug in the LTM. At `8b053db`, `genResultsSummary()` decided whether a run failed with `strings.Contains(report, "0 failures")`.

- A report line with "10 failures", "20 failures" or "100 failures" contains that substring, so such a run was classified as Pass.
- If the report file was missing, which is the #78 case, the run was also classified as Pass unless a shard reported an error.

This result is what gets sent to KCS for bisect steps and recorded for watchers, so a bisect step with exactly 10 failures would have been marked good.

**Fixed by `0bd18fac`, which is pushed.** [genResultsSummary()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/sharder.go#L751-L888) now classifies from the parsed `results.xml` files and the shard results:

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

- [singleConfig()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/util/parser/parser.go#L508-L567) returns an error for a file system or config that does not exist, and `Cmd()` fails when no config is selected at all.
- [NewShardScheduler()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/sharder.go#L253-L257) returns that error where it used to panic, so the request is rejected with the reason.
- The bare file system form works: the directory test used `check.FileExists`, which is false for a directory.
- [configAlias()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/util/parser/parser.go#L475-L506) resolves names the way the appliance and the client do, by sourcing the file system's `config` file and calling its `test_name_alias` function. The assigned name is therefore the `TESTCFG` the appliance records, and the #78 check does not report `xfs/default` as missing.

What was run: `go vet` and `go test -race` pass in `util`, `ltm` and `kcs`, at `c51a55d0` and again at `f75fb2d9`. The parser tests, which expected the silent drop, were updated. Also run on a live VM by tytso (output not seen here).

Not covered:

- Requests that need a kernel build first (`--commit`, `--watch`, bisection) are forwarded to KCS before the config is parsed, so for those a bad config is only rejected when the test run is created after the build. From reading the code; not tested.
- The unit tests use a fake config tree; the table above was run against the real config tree on a development host.

### Other changes since 2026-11-28

These commits are not tied to an open issue. They matter here because they change how the fixes above get tested.

- **One command for all offline tests** (`c4ef1c22`). [selftests/run-all-offline-tests](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/run-all-offline-tests) runs the five Python suites (two under `curl-relay`, plus `ltm-info`, `shared-bucket` and `xunit`) and `go vet` plus `go test -race` in `util`, `kcs` and `ltm`, with no GCE access or network. The result at `f75fb2d9` is at the top of this report.
- **Two offline suites had been broken by earlier commits and are repaired.** `358fd83f` pins the "old client" used by the `shared-bucket` version-skew tests to `1471b22`; the tests took it from `origin/master`, which stopped being old once the shared-bucket series was pushed. `dc7e7257` updates a `curl-relay` test that still expected a cookie file after a failed login, which `6ac7332` had started removing.
- **Machine-type list cached in the bucket** (`9144bb6e`). See #17.

