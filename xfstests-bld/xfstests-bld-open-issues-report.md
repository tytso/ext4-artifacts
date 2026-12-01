# xfstests-bld: open issue triage (2026-11-26)

All 14 open issues at https://github.com/tytso/xfstests-bld/issues (verified via `gh issue list` after closing #12, #13, and #14 on 2026-11-26), checked against the local tree at `8b053db` (kernel.org `origin/master` `1471b22` plus 62 local commits).

**Update 2026-11-28:** #78 and the adjacent classification bug were re-checked against `0bd18fac`, which adds 29 commits (`0a65c46d..0bd18fac`) on top of `8b053db`. Line links in the other sections were adjusted for the files those commits touch; the other issues were not re-triaged.

**Update 2026-11-29:** the 29 commits are pushed (`origin/master` is `0bd18fac`), and tytso ran `selftests/ltm-kcs` and `selftests/ltm-auto-resume` live against that tree. The LTM config-drop finding is fixed by one more commit, `c51a55d0`.

**Update 2026-11-29, later:** re-checked against `f75fb2d9`, which adds 11 commits (`c51a55d0..f75fb2d9`) and is what GitHub `master` now points to (`git ls-remote`), so `c51a55d0` is pushed too. The new commits fix #11 (`01c576fe`), fix the dormant cap bug noted under #16 (same commit), and add the `ltm-info` pretty printer that #39 asks for (`5805c425..f75fb2d9`). They also add an offline test runner and cache the machine-type list in the bucket (see [Other changes](#other-changes-since-2026-11-28)). Sections for #11, #16, #39, #17, #44, #41, #40, #42 and #10 were updated, and line links were adjusted for the files those commits touch. #62, #45, #9 and #43 were not re-triaged; none of the 11 commits touches the code they describe.

**GitHub issue cleanup (2026-11-29):** #11 was auto-closed as `completed` on push via the `Fixes: #11` trailer in `01c576fe`, and [update-github-issues.sh](file:///usr/local/google/home/tytso/.gemini/jetski/brain/717639ac-ae73-4306-9c97-31f41790ee13/scratch/update-github-issues.sh) was run to close #78 (`completed`) and post a progress update on #39 (skipping #11 since it was already closed). Re-verified via `gh issue list --state open`: **12 issues** remain open (0 High, 6 Medium, 6 Low).

**Update 2026-11-30:** re-checked against `15d9b7ad`, which adds 27 commits (`2015b51c..15d9b7ad`) on top of `f75fb2d9`. The new commits:

- fix #16 (`ffa61d36`, `d0f102cf`), #44 (`2221c58f..ba5090af` and two follow-ups), and #40 and #10 together (`2015b51c..4645c7c4`);
- extend the serial console half of #43 (`0f0b209b`);
- close the gap listed as "not covered" under the LTM config-drop finding (`762e48f9`);
- rework bash completion and add five offline test suites (see [Other changes](#other-changes-since-2026-11-29)).

All 12 issues then open were re-read against the code. #45, #41, #9, #42 and #17 are unchanged apart from line links. The commits were not on GitHub at that point, so [update-github-issues.sh](file:///usr/local/google/home/tytso/.gemini/jetski/brain/864fd92d-54d3-459d-a9b9-3f03ab3eb387/scratch/update-github-issues.sh) was prepared but not run.

**Update 2026-12-01:** tytso tested `master` (`15d9b7ad`) live, pushed it, and ran the script.

- **Live testing.** He built a fresh test appliance image and ran `selftests/ltm-kcs` and `selftests/ltm-auto-resume` against it on GCE. He also ran the group name validation tests listed in the implementation plan for #44, and verified the results. I did not see the output of these runs or that plan's test list.
- **Push.** GitHub `master` is `15d9b7ad` (`git ls-remote`).
- **GitHub issue cleanup.** Checked with `gh` after the script ran:
  - #16 and #44 were closed as `completed` by GitHub at the push (05:47 UTC), through the `Fixes:` trailers in `d0f102cf` and `ba5090af`. The script skips an issue which is already closed, so these two have no explanatory comment. `update-github-issues.sh --comment-closed 16 44` adds one.
  - #40 and #10 were closed as `completed` by the script (05:49 UTC), each with its comment.
  - #43 is still open and has the status update.
  - `gh issue list --state open` shows **8 issues** (0 High, 4 Medium, 4 Low).

The file links in this report were also repaired in this update. All 85 links written on 2026-11-30 had ended up pointing into a temporary copy of the workspace and of the scratch directory, neither of which exists any more. They now point at this checkout and at the scratch directory which holds the script.

> [!IMPORTANT]
> Most of this was verified by reading code and git history only. "Fix appears valid" means the code does what the issue asked for on inspection, not that it was exercised.
>
> The exceptions:
>
> - #78 and the LTM config-drop fix were exercised by offline tests (shell, Python and Go) on a development host. The #78 tree was also run live on GCE by tytso with `selftests/ltm-kcs` and `selftests/ltm-auto-resume`; I did not see the output of those runs.
> - tytso confirmed that the fixes for #11, #39, and `c51a55d0` have been run on a live VM; I did not see the output of those runs.
> - At `15d9b7ad` I ran `./selftests/run-all-offline-tests` on a development host: all 13 suites passed (10 Python suites, and `go vet` plus `go test -race` in `util`, `kcs` and `ltm`). That covers the fixes for #16, #44, #40 and #10 with unit tests, a fake GCE client and canned console logs.
> - tytso ran `15d9b7ad` live on a fresh appliance image, with `selftests/ltm-kcs`, `selftests/ltm-auto-resume` and the group name validation tests from the #44 plan, and verified the results. I did not see the output. What follows about their coverage is from reading the two scripts:
>   - They cover ordinary LTM runs and `--commit` builds through KCS on the new image, and [ltm-auto-resume](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/ltm-auto-resume#L112-L136) covers a test which panics the kernel (`selftest/005`) and one which times out (`selftest/006`), each with `--monitor-timeout 10m`.
>   - Neither script passes `--max-shards`, `--stall-gate` or `--no-per-test-timeout`.
>   - `selftest/006` should have no recorded run time, because timings come from passing tests. If so, its hang is ended by `--monitor-timeout`, or by the stall gate if the hang makes the kernel print a hung-task warning. I could not tell which; the test is not in this tree.
>   - So I know of no live run in which a limit computed from recorded timings (#10) expired, or in which a VM printed a hung-task or lockup warning and then recovered (the risk noted under #40).
> - The script was tested against a stand-in for `gh` ([test-update-github-issues.sh](file:///usr/local/google/home/tytso/.gemini/jetski/brain/864fd92d-54d3-459d-a9b9-3f03ab3eb387/scratch/test-update-github-issues.sh)): 8 cases pass, covering unpushed commits, open and closed issues, and re-runs. tytso then ran it for real; the result on GitHub is as listed above.

I read "verify whether the bug fix appears valid" as two questions per issue: is the issue still real at HEAD, and is the fix it proposes (or the commit that addressed it) sound.

## Summary

8 issues are open on GitHub: 0 High, 4 Medium and 4 Low. Of the 8, 4 are partly fixed and 4 are unfixed. #44, #40, #10 and #16 were closed on 2026-12-01, #78 and #11 on 2026-11-29, and #12, #13 and #14 on 2026-11-26 (see [Recently closed](#recently-closed)).

| # | Title (short) | Status at HEAD | Fixing commit(s) | Priority | Rough effort |
|---|---|---|---|---|---|
| 62 | Out-of-space errors, many failures | Partly fixed | `01da22b`, `4082abc`, `b36af8e`, `f62433b`, `2ffb6bc` (mount failure only) | Medium | M |
| 45 | Tests skipped for lack of disk space | Open | none | Medium | S |
| 41 | Retry LTM commands on failure | Open | none (`220b863` covers login cookie only) | Medium | S |
| 9 | Custom FSTESTSETs | Open | none | Medium | M |
| 43 | ltm-auto-resume improvements | Half fixed (update posted 2026-12-01) | `438ff0e`, `293f89d`, `0f0b209b` (serial console half) | Low | S |
| 42 | Upload aggregate XML separately | Mostly fixed | `88b0870` (upload half) | Low | S |
| 39 | Pretty-print LTM commands | Mostly fixed (update posted 2026-11-29) | `5805c425`, `088b50d7`, `f24ca0b0`, `a293a7e8`, `d7686c8b`, `f75fb2d9` (`ltm-info` only) | Low | S |
| 17 | Combine files fetched from GCS at LTM boot | Open | none (`9144bb6e` removes a different, larger boot delay) | Low | S |

Priority weighs three things: whether the problem makes results silently wrong, how often it bites, and how cheap the fix is.

### Suggested order

1. #45 and the rest of #43. Both are small. #43 no longer waits for #40.
2. #62 residual items, which share the per-test `df` diagnostics with #45, then #41.
3. #9, then the rest of #39 (the submit commands), #42 and #17.

One thing to watch in the first full runs on the new image, such as `-g auto` on slow disks: a shard whose `ltm-info` file lists `ResetVM: stalled for ... after hung_task` for a test which used to pass. That would be the false reset described under [#40](#40-have-ltm-parse-the-serial-console-of-test-vms), and `--stall-gate` is the knob for it.

---

## Medium

### #62: disk out-of-space errors causing lots of tests to fail

**Status: partly fixed.** The thread describes three separate symptoms. None of the 27 new commits changes their status.

| Symptom | Status | Evidence |
|---|---|---|
| Shards missing because `TEST_DEV` would not mount on 5.15 | Fixed | mkfs.xfs defaults enabled features 5.15 rejects ("unknown incompatible features (0x20)"). `01da22b`, `4082abc`, `b36af8e` (2024-12-18/19), `f62433b` (2024-12-22) and follow-up `2ffb6bc` add per-LTS mkfs configs. [set_mkfs_config](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/runtests_utils#L438-L477) picks `lts_5.15` automatically, and [lts_5.15.conf](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/fs/xfs/mkfs_cfg/lts_5.15.conf#L13-L16) sets `nrext64=0`. |
| ENOSPC, after which every later test fails | Not fixed | Root cause was never established in the thread. Nothing in `runtests.sh` stops or repairs a run once `TEST_DEV` is unusable. The loop breakers added for #40 do not help: they count VM resets, and this cascade has none. |
| 42 MB of serial log spam from `gce-finalize-wait` | Not fixed | [gce-finalize-wait](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-finalize-wait#L3-L9) is unchanged. When `/usr/bin/sleep` cannot be executed, the loop spins with no delay. (`b68169db` fixes a different way of getting stuck in this loop, where `kvm-xfstests.boot` exited before removing `/run/gce-finalize-wait`.) |

**Fix validity:** the mkfs-config commits appear valid for the mount failure. That the shards went missing silently is #78, which is fixed and pushed: a `./check` that exits without a `result.xml` is now recorded as a setup error for the config (`ae2cd883`), and the LTM reports configs without results (`dbae6c8e`).

**Why Medium:** the main trigger is fixed and the maintainer proposed dropping 5.15 as a focus. What remains is robustness, but when it happens it wastes a whole shard.

**Design sketch**

1. Log spam: replace `sleep 1` with the bash builtin `read -t 1` on an open descriptor, which needs no exec. Break out after a few consecutive failures. In the LTM, [pollSerialConsole()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L766-L809) now reads at most four chunks per poll, but [appendSerialChunk()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L739-L762) still writes every byte to the log. Cap what it keeps, for example by collapsing repeated lines.
2. Cascade breaker: `check` already calls [gce-logger](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-logger#L26-L60) at each test start. Use that hook to watch for a long streak of consecutive failures or a `TEST_DIR` that is full or shut down. When it trips, stop `check`, kill whatever holds `TEST_DIR`, unmount, re-mkfs `TEST_DEV`, record a pseudo-test error, and resume. The [resume logic](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/runtests.sh#L543-L571) for crashes already exists. Limit resets per config, then give up with `record_config_error` from the #78 work. Stopping `check` from its own logger hook needs a prototype.
3. The thread shows `umount: /xt-vdd: target is busy` before the failed repair, which suggests a leaked process kept the filesystem mounted. This is a hypothesis from the log, not verified.
4. Diagnostics: per-test `df` of `TEST_DIR`, shared with #45.

### #45: occasionally, tests are skipped due to lack of disk space

**Status: valid, not fixed.** Test devices are still 5 GiB: [gce-setup](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-setup#L75-L85) passes `5 5 5 20 20 1 1`.

The issue has no proposed fix. The two examples need 4 GB and 3 GB free on a 5 GiB device, so well under 1 GB of leftovers from earlier tests is enough to skip them. That explains "occasionally", but it is an inference; the issue has no `df` data.

**Why Medium:** it is silent coverage loss, though visible as a skip count. The mitigation is cheap.

**Design sketch**

1. Grow `vdb` and `vdd` to 10 GiB on GCE. The default scratch disk is [100 GB](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-setup-scratch#L22-L27) and the logical volumes use 57 GB of it, so this costs nothing extra. KVM image sizes are set elsewhere and were not checked.
2. Risk: tests that fill `TEST_DIR` will run longer, and some results may shift. Compare a before and after run. The per-test timings which #10 now keeps in the bucket will absorb the longer run times over a few runs; the first runs are covered by the 4x margin.
3. Record `df` for `TEST_DIR` per test from `gce-logger`, so the tests that leave debris can be identified.

### #41: retry LTM commands on failure

**Status: valid, not fixed.** [ltm_post_json](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/gce-ltm-funcs#L6-L52) still makes one attempt. The new commits only add fields to the request it sends. [launch-ltm](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/gce-launch-ltm#L204-L221) returns once the VM exists, not once the server is listening. `220b863` only fixed re-login after a bad cookie. The selftests carry [their own wait loop](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/util/ltm#L6-L50), which shows the need.

**Proposed fix in the issue** (retry and wait inside gce-xfstests): sound, provided a retried submission cannot start a run twice.

**Why Medium:** it breaks any script that launches the LTM and submits straight away. `ltm-batch-cmd` is a workaround. The fix is small.

**Design sketch**

1. Retry in `ltm_post_json`, above `run_gce_curl`, so all three transports are covered. Retry only on transport errors (connection refused, timeout, 502/503), with backoff up to a configurable limit of a few minutes. Never retry on a structured server rejection or a certificate error. The function already returns 1 for a transport failure and 2 for a server rejection, so the split is in place.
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

### #43: ltm-auto-resume improvements

**Status: half fixed (status update posted on GitHub 2026-12-01 via [update-github-issues.sh](file:///usr/local/google/home/tytso/.gemini/jetski/brain/864fd92d-54d3-459d-a9b9-3f03ab3eb387/scratch/update-github-issues.sh)).**

- "Always save serial console": addressed by `438ff0e` (2023-01-30), then narrowed by `293f89d` (2023-07-21) to keep the log only when the VM rebooted or timed out. The #78 series added shards with missing or incomplete results, and `0f0b209b` adds shards on which the LTM saw a kernel panic, hang, lockup or Oops: see [keepSerial](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L1294-L1304). The log of a clean shard is still deleted. The intent is met; the fix appears valid.
- Crashed tests get 0 seconds: not fixed. [add_error_xunit](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/bin/add_error_xunit#L70-L73) still sets `tc.time = 0`.

**Why Low:** it only skews timing statistics. The new per-test timings (#10) are not affected, because they are taken from passing tests only.

**Design sketch:** have `gce-logger` store an epoch timestamp when it [appends to `completed`](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-logger#L31-L35). Since `70c898fe` it already [computes one](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-logger#L74-L84) for the console event. On resume, compute elapsed time as current boot time minus that timestamp and pass it via a new `--time` option. This includes reboot time, and for a hang it correctly equals the monitor timeout. Skip it for the `preempted` pseudo-test, where the VM may have been stopped for a long time.

### #42: upload XML file with aggregate results separately

**Status: mostly fixed.** `88b0870` (2024-07-21) uploads the merged junit file as [`results.<run>.<kernel>.xml`](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/sharder.go#L1136-L1138). Since `5b7c3475` the upload is skipped when no merged file exists. Single-VM runs do the same in `gce-shutdown`. The fix appears valid. `a293a7e8` also lets `gce-xfstests get-results` take the bare test ID that `ltm-info` prints.

The remaining half is converting the processing scripts: [get_stats.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/lib/python3/dist-packages/get_stats.py#L17-L21) still takes a results directory.

**Why Low:** the expensive part is done; what is left is a convenience.

**Design sketch:** let `get_stats.py` accept either a directory or the merged XML file. Optionally add a `get-results` mode that downloads only the XML. Then close.

### #39: pretty prints for LTM commands

**Status: mostly fixed (progress update posted on GitHub 2026-11-29 via [update-github-issues.sh](file:///usr/local/google/home/tytso/.gemini/jetski/brain/717639ac-ae73-4306-9c97-31f41790ee13/scratch/update-github-issues.sh)).** `gce-xfstests ltm-info` now prints a summary by default (`5805c425`, `088b50d7`, `f24ca0b0`, `a293a7e8`, `d7686c8b`, `f75fb2d9`). The commands that submit a request still print the server's JSON reply. The 27 new commits do not change this, so no new update is posted.

**What the issue asks for, and what exists now**

| In the issue | Now |
|---|---|
| A summarized version of the test statuses | [gce-ltm-info](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/gce-ltm-info) prints one line per test, branch watch and bisection, with the kernel version and percent complete, in at most 80 columns. `-l` adds the test specifier and one line per shard. One or more IDs filter the output; with `-l` they show a watcher's recent tests or a bisection's step log. |
| A `--json` flag for callers that parse the output | The flag is `--raw`. [selftests/util/ltm](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/util/ltm#L25-L50) was switched to it, and the login reply is no longer printed, so `--raw` yields exactly one JSON document. |
| "Clean up the other commands which also print the json" | Not done. `gce-xfstests ltm ...` still [prints the submit reply](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/gce-ltm-funcs#L186-L187) and the login reply as JSON, and `gce-xfstests kcs` does the same in `gce-kcs-funcs`. |

The earlier sketch here suggested choosing the format by whether stdout is a terminal. The implementation makes the summary the default everywhere, as the issue proposed. That is a behavior change for any script outside this repo that parses `ltm-info` output: it must add `--raw`. The in-tree caller and the documentation were updated.

To supply the percentages the server grew new status fields: `percent` and `state` per shard, `percent` per test run, and step counts and a step history for bisections. They are additive, and the formatter copes with an older LTM or KCS that omits them.

`0f0b209b` adds two more per-shard fields, [`monitor_timeout` and `last_anomaly`](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/util/server/info.go#L54-L55). The formatter was not changed, so they are only visible with `--raw`.

**What was run:** [selftests/ltm-info/test_ltm_info.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/ltm-info/test_ltm_info.py), as part of the offline run noted at the top. It feeds canned status JSON to the formatter and to the real `gce-xfstests ltm-info` option parsing. Also run on a live VM by tytso (output not seen here).

**Why Low:** cosmetic, and the part that hurt (long `ltm-info` output) is done.

**What is left:** print one line for a successful submit (the test ID and what was started) in `send_to_ltm` and its KCS counterpart, keep the JSON behind the same `--raw` idea, and keep printing the server's message on a rejection. Optionally show the current timeout and the last anomaly in `ltm-info -l`. Then close.

### #17: speed up LTM launch by combining the files read from GCS

**Status: valid, not fixed as written. A larger LTM boot delay was fixed separately.**

[gce-fetch-gs-files](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-fetch-gs-files#L6-L50) is unchanged by the recent commits. It uses `gcloud storage` instead of `gsutil`, but still invokes it 4–5 times on an LTM or KCS VM (1–2 calls in `gce_resolve_and_fetch_config` for shared-bucket per-project slot resolution, plus separate fetches for `server.pem`, `cert.pem`, and `ltm-pass`). The 20-second figure is from 2018 and was not re-measured.

`9144bb6e` addresses the same goal from a different side. The LTM boot script runs `gce-xfstests cache-machtype-file`, which ran `gcloud compute machine-types list` on every boot; the commit message puts that at 40–45 seconds. The list is now also kept in `gs://$GS_BUCKET/machtype-file` and copied from there when it is less than 28 days old. I did not measure either figure. An offline test in `selftests/shared-bucket` covers the cold, cached, stale and forced-refresh paths.

**Proposed fix in the issue** (one tar file): works, but adds a second copy of secrets that must be kept in sync whenever the certificate or config changes.

**Why Low:** it saves seconds on an infrequent operation, and the bigger delay is already gone.

**Design sketch:** measure first, on an image with `9144bb6e`. Then, once `gce_resolve_and_fetch_config` resolves `$GS_BUCKET_PREFIX`, fetch the remaining three objects (`server.pem`, `cert.pem`, `ltm-pass`) with a single `gcloud storage cp` into a private directory under `/run` and install each file with its current mode. That removes two subprocess startups with no change to the bucket layout. If the measured saving is a second or two, close the issue instead.

---

## Recently closed

### 2026-12-01

Verified absent from `gh issue list --state open`. All four were fixed by the 27 commits `2015b51c..15d9b7ad`, which tytso tested live and pushed before the issues were closed.

| # | Title (short) | Fixing commit(s) | Was | Closed by |
|---|---|---|---|---|
| 44 | Validate group name | `2221c58f..ba5090af`, `dc1a4c78`, `4a06f5be` | Medium | GitHub at the push (`Fixes:` trailer); no comment |
| 40 | LTM parses serial console | `2015b51c..4645c7c4` | Medium | [update-github-issues.sh](file:///usr/local/google/home/tytso/.gemini/jetski/brain/864fd92d-54d3-459d-a9b9-3f03ab3eb387/scratch/update-github-issues.sh), with comment |
| 10 | Per-test monitoring timeouts | `2015b51c..4645c7c4` (on top of `c1a5abd`) | Low | [update-github-issues.sh](file:///usr/local/google/home/tytso/.gemini/jetski/brain/864fd92d-54d3-459d-a9b9-3f03ab3eb387/scratch/update-github-issues.sh), with comment |
| 16 | Maximum number of shards | `ffa61d36`, `d0f102cf` (on top of `01c576fe`) | Low | GitHub at the push (`Fixes:` trailer); no comment |

#### #44: validate group name

**Closed as `completed` by GitHub at the push, through the `Fixes:` trailer in `ba5090af`.** Fixed by `2221c58f..ba5090af` (7 commits), with follow-ups `dc1a4c78` and `4a06f5be`.

The issue asked for `-g` arguments to be validated like test names, because a wrong group launched a VM which then failed with "Unable to generate test summary report". The earlier triage noted one difficulty: the client has no authoritative group list, since groups depend on the xfstests version in the image. The fix checks in three places.

| Where | What it does |
|---|---|
| Client | [append_group_arg](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/parse_cli#L178-L214) splits comma lists, and [validate_group_names](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/parse_cli#L237-L263) checks the syntax of every `-g` and `-x` name. For runs started directly by `kvm-xfstests` or `gce-xfstests`, a name not in the shipped list [run-fstests/util/xfstests-groups](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/xfstests-groups), nor in a local xfstests tree, is a hard error with a suggestion. `--no-group-check` skips the name check. |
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
| Monitor the console for panic and Oops messages, to catch hung tasks before the 1 hour timeout | [SerialScanner](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/serial.go#L68-L108) matches panics, hung tasks, soft and hard lockups, RCU stalls, workqueue lockups and Oops/BUG/GPF lines. It ignores `WARNING:`, lockdep table overflows and OOM kills, which tests trigger on purpose. The LTM polls every 30 seconds in [monitorStep()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L415-L647). |
| "We probably want to reboot if we see these regardless" | After a panic the VM reboots itself, and the LTM waits 5 minutes before stepping in. After any other match the VM is reset unless a new test or phase starts within `--stall-gate` (default 3m). `--stall-gate 0` resets at once. See [steps 1 to 3](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L583-L625). |
| Replace GCE metadata as the status channel | [gce-logger](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-logger#L77-L90) writes a `GCE-XFSTESTS-EVENT: v1` line to the console at every test start and phase change, with no rate limit. The LTM treats these as [the primary source](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L819-L883). The metadata update is kept, by decision: `gce-xfstests ls -l` and runs without the LTM use it. |
| Comment: use this to decide when to keep the console log | The log is [kept](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L1294-L1304) whenever a match was seen. The events are also listed in the `ltm-info` file of the results. |

Two breakers stop a shard instead of resetting it forever: three panics or resets in a row with no test started, or five incidents in a row on the same test. See [triggerReset()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L694-L737).

**Fix validity:** appears valid on reading. The matching is narrow and tied to lack of progress, which was the caution in the earlier triage. An older appliance image, which writes no console events, falls back to metadata plus the `run fstests` lines in the kernel log.

**Known limits**

- **A recoverable warning can cost a test.** A hung-task or lockup message arms the stall gate, and only a new test start or status change disarms it. The match does not move the deadline when it repeats. So a long test which prints `INFO: task ... blocked for more than N seconds` once, recovers, and needs more than 3 more minutes to finish is reset and recorded as crashed. Whether slow disks produce this in practice is not known. `--stall-gate` can be raised per run. This is from reading [the code](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L1020-L1037); it was not tested offline, and I know of no live run which hit it.
- Detection takes up to one 30 second poll, and the console events only exist on an image built from these commits.
- `ltm-info` does not show the last anomaly without `--raw` (see #39).
- The live runs covered the panic path and a test which times out. Whether they covered a reset through the stall gate is not known (see the top of this report).

**What was run:** `ltm/serial_test.go` and `ltm/monitor_test.go` (the monitor state machine, under `-race`), and [selftests/ltm-serial/test_gce_logger.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/ltm-serial/test_gce_logger.py), all in the offline run. The offline tests drive the monitor with a fake GCE client. On 2026-12-01 tytso ran `selftests/ltm-kcs` and `selftests/ltm-auto-resume` on GCE against a fresh appliance image and verified the results (output not seen here).

#### #10: LTM shard monitoring timeouts on a per-test basis

**Closed as `completed` by the script, with a comment.** Fixed by `2015b51c..4645c7c4` (shared with #40), on top of `c1a5abd`, which added the single `--monitor-timeout`.

How it works:

- Test VMs keep per-test run times in `gs://$GS_BUCKET/test-times/<fs>.<cfg>[.<flavor>]`, one object per config and kernel flavor (`kasan`, `lockdep`, `kasan+lockdep`). Each run folds its passing tests into a moving average. See [fetch_config_test_times and upload_config_test_times](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/runtests_utils#L687-L815) and [update_test_times](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/bin/update_test_times). This replaces the shared `check-time.tar.gz`, which is now only read as a fallback.
- The LTM computes a timeout per test in [ComputeTestTimeout()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/testtimes.go#L559-L614): 4 times the expected time plus 2 minutes, at least 5 minutes, at most `--monitor-timeout`. With no timing for the config it uses the longest time for that test on the same file system and flavor, times 6. With no timing at all, and between tests, the limit is the full `--monitor-timeout`.
- The limit is applied in [step 4](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L627-L638) of the monitor. `--no-per-test-timeout` turns it off.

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

**Closed as `completed` by GitHub at the push, through the `Fixes:` trailer in `d0f102cf`.** Fixed by `ffa61d36` and `d0f102cf`, on top of `01c576fe`, which made the cap itself work.

`gce-xfstests ltm ... --max-shards N` now reaches the planner:

- Client: [parse_cli](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/parse_cli#L1492-L1502) accepts the option only for an LTM run and checks that it is between 1 and 1024. [send_to_ltm](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/run-fstests/util/gce-ltm-funcs#L123-L158) sends it as `max_shards`.
- Server: [ParseTaskRequest](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/util/server/server.go#L589-L591) rejects a bad value with HTTP 400, and [NewShardScheduler](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/sharder.go#L294-L296) copies it into `sharder.maxShards`, which [planShards()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/resources.go#L633-L811) already honored.
- The option is a field of the shared request structure, so it survives the trip through KCS for `--commit` and bisections, and [the watcher](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/watcher.go#L308-L310) copies it for `--watch`.

**Fix validity:** appears valid. The issue described a cap for the `--no-region-shard` case only; the cap now applies to region sharding too.

**Known limits:** the cap cannot be set from the config file or the environment, by decision. A cap smaller than the number of distinct VM requirement classes is rejected, because configs with different requirements are never merged.

**What was run:** [selftests/ltm-sharding/test_max_shards.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/ltm-sharding/test_max_shards.py), and the Go tests in `util/server` and `ltm`, all in the offline run. The live runs by tytso covered the default path with no cap: neither `selftests/ltm-kcs` nor `selftests/ltm-auto-resume` passes `--max-shards`. I have no record of the option itself being used on a live LTM.

### 2026-11-29

Verified absent from `gh issue list --state open`:

- **#78** (*if runtests.sh fails, nothing gets reported that that shard in the email report*) — closed as `completed` via [update-github-issues.sh](file:///usr/local/google/home/tytso/.gemini/jetski/brain/717639ac-ae73-4306-9c97-31f41790ee13/scratch/update-github-issues.sh). Resolved by the 29 commits `0a65c46d..0bd18fac` (plus follow-up `c51a55d0`):
  - **Appliance**: every `continue`/error path in [runtests.sh](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/runtests.sh#L174-L587) calls [record_config_error](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/runtests_utils#L328-L350) (`ae2cd883`), missing `REQUIRE_FEATURE` records a `setup` `<skipped>` (`20216678`), empty selections write an empty `results.xml` (`63ea3005`), [the exit-code block](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/root/runtests.sh#L643-L653) fails cleanly when the report or `get_error_count` is missing (`b13c74a1`), `kvm-xfstests.boot` continues to `gce-finalize-wait` cleanup on runner errors (`b68169db`), and `gce-shutdown` / `abort-instances` record interrupted runs (`63ad711c`, `0a65c46d`).
  - **Summary & LTM**: [print_summary](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/lib/python3/dist-packages/gen_results_summary.py#L246) formats `setup` and `aborted` pseudo-tests (`53116625`, `6b0b4df5`), [finish()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L1317-L1353) / [evaluateUnpackedResults()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/shard.go#L1224-L1305) check unpacked `results.xml` against assigned configs and keep serial and launch logs for problem shards (`dbae6c8e`, `214fb342`, `884a8a66`, `b312ae7a`, `a2bfcae8`, `5b7c3475`, `fafa0c1c`), and `genResultsSummary()` classifies runs from structured results (`0bd18fac`, `3440cd04`). Exercised by [selftests/xunit/test_xunit_reporting.py](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/selftests/xunit/test_xunit_reporting.py), [results_test.go](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/results_test.go), and live runs of `selftests/ltm-kcs` and `selftests/ltm-auto-resume`.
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

### LTM result classification: fixed and pushed

While reading the #78 code path I found a result classification bug in the LTM. At `8b053db`, `genResultsSummary()` decided whether a run failed with `strings.Contains(report, "0 failures")`.

- A report line with "10 failures", "20 failures" or "100 failures" contains that substring, so such a run was classified as Pass.
- If the report file was missing, which is the #78 case, the run was also classified as Pass unless a shard reported an error.

This result is what gets sent to KCS for bisect steps and recorded for watchers, so a bisect step with exactly 10 failures would have been marked good.

**Fixed by `0bd18fac`, which is pushed.** [genResultsSummary()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/sharder.go#L865-L1001) now classifies from the parsed `results.xml` files and the shard results:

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

What was run: `go vet` and `go test -race` pass in `util`, `ltm` and `kcs`, at `c51a55d0`, at `f75fb2d9` and again at `15d9b7ad`. The parser tests, which expected the silent drop, were updated. Also run on a live VM by tytso (output not seen here).

Not covered:

- ~~Requests that need a kernel build first (`--commit`, `--watch`, bisection) are forwarded to KCS before the config is parsed, so for those a bad config is only rejected when the test run is created after the build.~~ **Fixed by `762e48f9`, pushed 2026-12-01.** [runTests()](file:///usr/local/google/home/tytso/xfstests-bld/xfstests-agy/test-appliance/files/usr/local/lib/gce-server/ltm/main.go#L128-L137) now parses the command line before it starts a watcher or calls KCS, and rejects a bad config or group with HTTP 400. Covered by `ltm/main_test.go` in the offline run. The live `selftests/ltm-kcs` run sends `--commit` requests through this check with valid configs.
- The unit tests use a fake config tree; the table above was run against the real config tree on a development host.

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
