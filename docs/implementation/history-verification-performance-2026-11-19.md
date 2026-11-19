# Traversal-local repeated-original experiment

Decision: reduce redundant authentication during one complete immutable-source
traversal without relaxing source/head/context, full closure, metadata or cleanup
checks. No memo crosses invocations, sessions, source leases or restarts.

Product/engineering/UX/UI assessment: invisible internal optimization; retain full
integrity failures, existing progress/cancellation and existing journeys. It cannot
solve persistent paging, history compaction or long-term app acceptance alone.
Architecture review permits local reuse under the same immutable-source contract
already required between verification and publication. It adds no detection of media
changes after the last authenticated read.

Before measurement: candidate is optional, default OFF. Fixed generated dataset:
10,000 two-byte originals, six authenticated snapshots reusing those originals;
input keys disposed before runs, 128 decoded-key budget. Same source bytes, one
worker, no emulator/build overlap. One untimed warmup per configuration, then five
interleaved baseline/candidate runs with fresh key sessions and maps. Time only full
traversal, exclude fixture creation/runtime startup. Record all microsecond samples,
payload object reads/bytes, proof equivalence and errors. VM peak process memory/CPU
is an aggregate runner metric, not per-request latency. Memory provider only: no
cold disk/Android/UI or realistic photo throughput claims.

Acceptance: every distinct payload/context fully authenticates with final tag,
EOF/size/digest and quarantine cleanup; descriptor or key/document-context mismatch,
revocation and failed disposal still refuse. Baseline reads60,000 payload objects,
candidate10,000 on this dataset; outputs agree. Median latency target at least20%
lower. Five samples are exploratory and cannot establish reliable p95/p99. Preserve
failed runs and report inconclusive performance if target/noise prevent a conclusion.

Fingerprint: BLAKE2b-256 over fixed domain `DSPVFY01`, vault16, document16, payload16,
content key32. Only owned88-byte temporary input is wiped; never wipe a borrowed key
view. Only successful verified contexts enter the local map, after primitive cleanup.
Global descriptor checks precede memo hits; page lease and liveness/head checks stay.
Fingerprints are wiped in finally and never enter returned proof or persistent index.

## Observed result

Root `paged-history-benchmark-20261119T031641Z`: arm64/macOS14.8.9, one worker.
Five recorded pairs: median12,806,058µs baseline and7,795,390µs candidate; ratio0.6087267
(39.1273% lower observed median). Exact payload counts60,000→10,000 and3,600,000→600,000
bytes.20% target met on this generated memory-provider workload. Raw samples/whole
runner time/RSS remain in report/log; no per-mode CPU/RSS, phone, cold IO or p95 claim.
Independent QA reran five differential/context/cancel cases on VM andChrome and checked
report arithmetic/source/method, without rerunning timings. Default enabled afterward;
full985crypto/152core/530app regression passed with existing intentional skips.
History/metadata work still scales with ancestry; this does not establish full-app
performance acceptance or replace compaction/native migration and cache integration.
