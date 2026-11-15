# S24 validation —15 November2026

Source checkpoint8b19f34; normal-auth APK `20104212e974de243755f31518c32339d9faf91970d14ee4125ea2454a98bf32` (69,980,663bytes) installed with `adb install -r`, no data clear. Installed APK and Downloads copy hashes verified. User confirmed genuine Android entry authentication. Author-run checks, not independent QA. Existing personal profile fields/documents were not edited or opened; mutations used uniquely named generated records.

| Cases | Intent | Outcome |
| --- | --- | --- |
| P01–P03 | Genuine entry, main-scope alignment, labelled plus menu | PASS |
| P04–P05 | Local-profile fields and same-row name/photo geometry | PASS; existing name/photo unchanged |
| P06–P08 | Automatic first camera permission, physical CameraX readiness, cancel to draft | PASS; no shutter capture or personal photo saved |
| P09–P13 | Generated family photo before Save, private enlargement/close, Remove cancel/confirm | PASS; temporary member/portrait removed through app |
| P14–P15 | Trip Document action shares filter row; Wallet/Select/Capture choices | PASS |
| P16 | Document type chooser does not raise keyboard automatically | PASS |
| P17–P18 | Selected-file draft survives Home/app return; encrypted trip Save and parent refresh | PASS; no repeated lock |
| P19–P20 | Six centered action cards in3×2 grid; generated-file native View | PASS |
| P21–P22 | Decrypted Download equals source SHA256; real installed-app Share chooser/cancel | PASS; no recipient selected or data sent |
| P23–P24 | Trip-name search and brand refresh clears query without reauthentication | PASS |
| P25–P26 | Trip Delete cancel/confirm; deleting trip preserves its file | PASS |
| P27 | Generated document Delete cancel/confirm and final home add action | PARTIAL: generated file disappears and home search/scope/list controls are present. Final Add to wallet expectation failed; FAB absent from captured hierarchy. Phone disconnected before further diagnosis. Do not call this case PASS or infer a lock/data-loss cause. |

**26 distinct case IDs passed.** Early driver failures (duplicate non-actionable text child, inaccessible Full name label expectation, missing Python import and native AutoCompleteTextView selector) were diagnosed/corrected; they are not product passes. Final P27 remains open. Hierarchy/geometry and private dialog/error-state checks do not establish visual pixel quality under screenshot protection. Complete restored-wallet final identity/View and full capacity/platform matrix remain separate open gates.

At user's disconnect request: test driver had exited; original USB wake setting0 restored/read back, generated source/download files hash-verified and removed, temporary hierarchy file removed. APK remains in Downloads. Test trip and member were removed via the UI; generated document absence observed. Catalog/history retention is preserved, not manually wiped. Camera permission was granted through the normal system dialog for the requested Capture check.

Raw ignored evidence: `.local/verification/physical-workflows-20261115/{session.json,cases.jsonl,frames/,current.xml}` and stage scripts. New language/preferences/reminder/notification changes requested during this run were not in this APK and were not tested on the phone.
