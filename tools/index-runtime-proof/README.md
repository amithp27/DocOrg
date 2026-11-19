# Generated real-index runtime probe (not app admission)

This fixture calls the actual Kotlin `IndexWorkerOwner` and actual Java
`DocSafeIndexService` over Android Binder, loading the actual source-built arm64
SQLCipher JNI library. Its application ID is `dev.docsafe.indexruntimeprobe`; its
Activity's Kotlin package stays `dev.docorg.docorg` to access the internal owner.
The production Java/JNI FQN is unchanged. There is no direct JNI proof entrypoint,
network permission, document provider, external file input, vault/R0 input or real
user data. Only a generated random index key and generated metadata enter the service.

## Independent execution handoff

**No compilation, build, emulator, installation or runtime test was performed by the
fixture author.** Root/reviewer must inspect and execute after integration. Run from
the PRIMARY checkout, never a worktree copy of the resource guard. Inspect other
projects' jobs and memory first. Do not run the commands concurrently.

1. Root builds the fresh native candidate with `tools/build_index_android.py` under
   the PRIMARY `tools/resource_job.py`. Keep its exact report path. An old C-source
   report fails validation; this probe does not rebuild native code itself.
2. Build the isolated signed APK with the explicit matching native report:

   ```sh
   python3 tools/resource_job.py -- python3 tools/build_index_runtime_probe.py --native-report .local/verification/index-android-<fresh>/report.json
   ```

3. Review the new build report, sources, tool pins and manifest. With the guard free,
   execute the separate build's report (no `-r`, data clear, credential unlock or wipe):

   ```sh
   python3 tools/resource_job.py -- python3 tools/probe_index_runtime_owned_emulator.py .local/verification/index-runtime-build-<fresh>/report.json
   ```

Both children require an inherited guard lease and pass it to all subprocesses.
The runner holds the lease for the entire owned `docsafe-api35` /
`emulator-5580` lifetime. It uses the existing owned AVD/toolchain directories,
1536MiB, 2 cores, no window and no snapshot load/save. It refuses a preexisting
reserved serial, unfinished previous AVD cleanup, or existing probe package.
It never chooses a phone, unlocks CE credentials, changes system time/auth/awake
settings, clears data, resets an AVD, kills an ADB server or touches the normal app.
A missing prerequisite is a blocker; do not delete unknown state to make it pass.

Evidence goes to unique ignored `.local/verification/index-runtime-{build,emulator}-*`
directories. Builder saves commands/exits, source and tool hashes, explicit native
report/artifact hashes and parsed actual ELF constraints. Runner checks the build
report/APK/source/native identities before and after, verifies installed APK and UID,
records API/ABI/fingerprint and UID-filtered, nonce-scoped public JSON diagnostics.
The emulator startup handle is owned; shutdown uses `adb emu kill`, then bounded
terminate/kill of that exact owned Popen if necessary. No arbitrary PID/group kill.
Failed records remain. Unproved package cleanup cannot produce PASS; a preserved
package needs explicit reconciliation before another run.

## Fixture and oracles

The client builds 1 member + 1 trip + 10000 documents, 128 records per document
batch, flushes each batch, then FINISHes/admit with exact counts. ID/time/payload
expectations are generated independently of returned rows. Ten-year timestamps have
three-way ties. Descending `(created,id)` pagination is exactly 50 rows/page, 200
pages, no omissions/duplicates, and repeated in full after real close/join/reopen.
Unique emoji, decomposed Unicode text, literal LF, `%`, `_`, backslash and linked
member/trip fields are generated. Six exact literal/Unicode queries and a combined
member/trip query are asserted. No user input is opened.

`QUERY` in the real Service calls `admit(cookie)` itself. Therefore a direct JNI
query-before-admit INCOMPLETE is **N/A at this Binder API**. After close/join/reopen,
wrong-cookie QUERY and explicit ADMIT must refuse with MISMATCH and no rows, then
correct admission and pagination succeed. A wrong index key must fail open and
complete production cleanup; a fresh correct-key owner must work afterward. A close
success is the production owner's exact Binder-death + local-executor join callback,
not a fabricated sleep or STOP acknowledgement. App callbacks decode borrowed bytes
before the owner wipes them; no response ByteArray is retained.

## Timing limits

The app records one cold-open, one complete build and one reopen duration, and 200
initial full-pagination end-to-end callback/decode latencies. Raw nonce-scoped page
samples are emitted separately (to stay below Android's log-entry limit), captured
in `page-samples.json`, and arithmetic is checked against p50/p95/max in the result.
Percentiles use order statistic `floor((n-1)*p)`. Build throughput includes batching,
flush, FINISH and admission. There is no warmup, independent baseline, repeated-run
significance, CPU/I/O measurement or peak-memory claim. These are generated component
observations, **not P24/P25 or application performance/capacity acceptance**.

Boot deadline 180s, install/identity phase 120s, runtime 270s with a 45s progress
watchdog; app deadline 240s. Cleanup transport deadline 60s plus bounded owned-process
termination/join. Each command has its own shorter timeout. Root auth, production UI,
real client death and physical-device behavior are explicitly NOT_RUN.
