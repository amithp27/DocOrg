# Synthetic host storage/crypto cost probe

10 November 2026. M1 Pro / macOS 14.5 development host, Dart 3.13.7, pinned native libsodium adapter. Synthetic zero-byte content only. Current normalized streaming pipeline; no real documents.

Command, from `packages/vault_crypto`:

```sh
../../tools/dartw run tool/measure_storage_crypto.dart
```

One warmup, then three serial measured rounds at each size; median wall time includes buffered read/write and explicit flush/close. Copy uses the same streamed I/O pattern rather than an OS copy-on-write file clone. Copy/encryption order alternates. Verification of restored bytes is outside timed operations. Regression suites finished before this run; this is still an uncontrolled, warm host/filesystem measurement, not a laboratory CPU or phone benchmark.

| Original bytes | Ciphertext bytes | Added bytes | Buffered copy ms | Encrypt + write ms | Decrypt + write ms |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 10,240 | 10,298 | 58 | 0.281 | 0.998 | 0.595 |
| 1,048,576 | 1,048,949 | 373 | 1.474 | 8.992 | 6.963 |
| 10,485,760 | 10,489,157 | 3,397 | 8.252 | 70.091 | 51.286 |
| 104,857,600 | 104,891,237 | 33,637 | 74.222 | 616.796 | 491.307 |

Lengths matched `P + 37 + 21 × max(1, ceil(P/65536))`: 5-byte container domain + 4-byte stream-header length + 24-byte stream header + 4-byte terminal marker, plus a 4-byte length and 17-byte secretstream overhead per normalized data message. The final tag is carried by the last message, including an empty-file message; it does not add another full data frame. This is candidate payload framing only.

Limits: three medians do not characterize tail latency; tiny timings are noise-sensitive. No CPU-percent, battery, thermal, phone, cold-start, memory-delta or durability guarantee. Excludes source picking, KDF/unlock, metadata/indexing, the additional publication-verification pass, OS authentication, image/PDF decode, OCR and backups. Final storage/native-worker integration can change timings/overhead. Intermediate public synthetic files were confined to a newly created temporary directory and removed; key material stayed in memory and was disposed.

Before the source-normalization change an exploratory run produced different timings; it is not the evidence for the current README. Raw current JSON remains ignored at `.local/verification/crypto-costs.json`; this table preserves the measured checkpoint without committing runtime files or keys.
