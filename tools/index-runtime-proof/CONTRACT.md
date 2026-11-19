# RuntimeFixture bounded implementation contract

Phase: implementation of generated native-runtime evidence tooling. Owner: delegated
RuntimeFixture author `/root/s24_workflow_qa`; acceptance owners: root and independent
reviewer. Base `c3b891d1abf4ad694cbd295d79533c2a0378f1e0`, branch
`fixture/index-runtime-c3b891d`, isolated worktree `.local/worktrees/index-runtime-c3b891d`.

Own only `tools/index-runtime-proof/*`, `tools/build_index_runtime_probe.py`, and
`tools/probe_index_runtime_owned_emulator.py`. Main and application source remain
read-only. Other writers are active; never revert their changes. No managed toolkit
activation, quota checks, phone/emulator/build/install/test execution in this assignment.

Deliverable: reviewable builder and owned-AVD runner plus separate generated application
that exercises production IndexWorkerOwner, DocSafeIndexService, IndexWire and NativeIndex
with actual JNI/SQLCipher, without app/root/vault authority. The coordinator explicitly
approved QUERY's existing automatic cookie admission: direct primitive prereadmit
INCOMPLETE is N/A for this Binder seam; wrong-cookie refusal then correct-cookie
success after actual owner close/join and reopen is the oracle.

Entry inputs: repository source at base plus current read-only candidate at future build;
existing SDK/compiler/owned-AVD patterns; fresh explicit native source-build report
matching all current C/header/JNI/map/entropy/builder hashes and actual ELF/artifacts.
Old source reports must be refused. Build and runtime execution remain separate gates.

Exit: only owned files committed, static syntax inspection recorded, exact next commands
and limits handed to root. No runtime admission or author self-certification. Root runs
under PRIMARY shared resource guard, reviews results independently, owns remediation and
integration. Failure/unknown cleanup is retained and cannot become PASS.

Acceptance matrix for future execution:

| Criterion | Observable oracle | Current author status |
| --- | --- | --- |
| Separate generated package, no permissions/files/root key | Manifest, bounded nonce-only input, fresh random index-only key | Implemented; runtime NOT_RUN |
| Actual Binder/native build and lifecycle | Production service in :index, SDK36 + pinned stdlib, exact JNI exports, native artifact pins | Implemented; compile/runtime NOT_RUN |
| 10000 docs + member/trip, 128/batch, 512KiB max | Counts, successful FINISH/admit, bounded packets | Implemented; runtime NOT_RUN |
| Page50 full chronological keyset | Independent ID/time/payload oracle, 200 pages twice, ties and ten-year dates | Implemented; runtime NOT_RUN |
| Literal/Unicode/member/trip query | Exact unique LF/emoji/%/_/backslash row and linked first50 | Implemented; runtime NOT_RUN |
| Reopen and wrong cookie/key | Real close callback (death + local join), fresh owner, refusal/no rows, correct-key reopen | Implemented; runtime NOT_RUN |
| Borrowed reply/key lifetime | Decode within callback, no borrowed arrays retained; key transfer checks/wipe | Implemented; runtime NOT_RUN |
| Bounded owned AVD and safe cleanup | Serial absence, exact AVD/API/ABI, package absence/UID/hash, uninstall absence, owned Popen joined | Implemented; runtime NOT_RUN |
| Component timing | Single cold/build/reopen; 200 page samples, raw nonce logs and verified p50/p95/max | Instrumented; measurement NOT_RUN |
| Root auth, production UI, real client death, mobile app performance | Separate later gates | NOT_RUN |

No reusable learning proposal in this implementation pass; independent execution remains
necessary. Local commit is a checkpoint, not off-device backup.
