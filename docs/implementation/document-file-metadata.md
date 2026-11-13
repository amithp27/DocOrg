# Authenticated source facts and custom document types

11 November 2026. Experimental format/application candidate; not production format admission or permission to enable real intake/exports.

Original file facts belong to each immutable payload, separately from the document's friendly name, classification and original entry date. The optional encrypted facts are source display name (255 codepoints/1020 UTF-8 bytes), declared media type (127 ASCII characters, no parameters/wildcards) and UTC import timestamp. Each encoded facts record is at most2048 bytes, with exact version/fields/canonical JSON. Invalid/control/unpaired text, malformed/noncanonical/duplicate JSON and out-of-range timestamps refuse rather than being repaired silently. Source display names are untrusted text, never paths or URI authority. A declared MIME value is not content verification or decoder/export permission.

A document of kind `custom` can also carry a bounded custom type name (80 codepoints/320 UTF-8 bytes). Predefined identity kinds cannot carry a custom label. The picker offers an explicit small Add/Type action for an unmatched search, shows the chosen type as a removable chip and offers matching saved types. Case-insensitive reuse preserves an existing spelling; merely typing a search does not silently select/create it. Labels are encrypted per document, not a global plaintext type registry. Document and family searches also match custom type names.

## Candidate catalog V6

Catalogs without these optional values retain the existing1–5 serialization. A catalog containing a custom label or source facts uses public version6, authenticated by the same header/context/AEAD/head digest. Its plaintext begins with the existing base layout version1–5, then that layout with these additions:

- After each document name: a length-prefixed optional custom type name (empty means absent).
- After each asset's content key: a32-bit facts length and exact encoded facts (zero means unknown).

No nested base6, unbounded optional text, trailing fields or inferred metadata is allowed. Existing64KiB total plaintext/document/asset/key/history limits still apply and win over individual field bounds. Preflight seals the same optional values before reading a large input, so a metadata-capacity refusal consumes no file bytes. The cipher, payload framing, random IDs, key derivation and publication protocol are unchanged.

Readers retain versions1–5 and report absent facts as unknown. The current reader additionally accepts [V7 Updated timestamps](../decisions/document-update-timestamps.md); versions above7 refuse without creating/resetting a wallet. This section describes the original V6 addition. An older reader whose maximum is5 refuses6; this is not downgrade conversion. Authenticated ancestry inspection reads the base prefix before its existing bounded history fields and does not start reading historical payloads or unwrapping their content keys. Whole-body verification still validates all optional records.

## Preservation and user flows

Import, enrolled session/controller, listing and intake carry the exact optional values. Intake records its frozen source name/time and uses `application/octet-stream` where no declared MIME is available; it does not guess a trusted MIME from an extension. A new revision preserves all other documents' facts and custom labels. Re-upload preserves document identity, friendly name, custom classification, entry date and links, but uses facts from the replacement source. If those facts are unavailable, they become unknown; obsolete original filenames/MIME are not copied onto a new payload. Old assets remain in retained history.

Optional source-media hints now freeze alongside source name/size before review. Only PDF/JPEG/PNG enum hints propagate; untyped/unknown sources stay octet-stream. Source preflight rejects a declared/header mismatch before yielding bytes or publishing a catalog, including re-upload, preserving the old committed file. A matching eight-byte header is not complete file validation or decoder permission. The callback runs before copying a body tail, including a full64KiB rejection case.

The Android candidate requests optional MIME from the existing `CancellationSignal` metadata query, with current-source checks before/after it. It does not add an uncancellable `getType` call. Known owned JPEG captures carry a `.jpg` name and JPEG hint; generated web PNG sources carry a PNG hint. Missing/unsupported values remain unknown; malformed transport types/bounds close the exact source. A provider rejecting the MIME projection fails closed without an automatic retry; provider compatibility and cancellation responsiveness remain admission gates.

Metadata edits and backup/isolated restore preserve these values through the normal authenticated catalog/history. Existing wallets are not mass-rewritten, compacted or erased. Physical upgrade/downgrade, low-space, old-app and large-index migration/adoption admission remain open. Safe filename/type projection is checked separately, but source/provider/hardware and native original-bridge validation still gate user Download; this metadata alone does not enable it.

The additional bytes live in encrypted catalogs and retained revisions, independently of the payload's existing37+21-per-frame overhead. A source fact can add up to2048 encoded bytes, a4-byte per-asset length, and a custom label up to320 bytes plus its2-byte length; version6 also adds the base prefix. Actual total limits/preflight can reject earlier. No thumbnail/OCR/database or new dependency is added.

## Evidence

Safe filename/MIME projection and exact reviewed-file binding are implemented and checked separately; see [the target authority](android-original-target.md). This does not admit real intake or Download.

New domain tests cover canonical round trip/Indian scripts, source/type/timestamp bounds and malformed/duplicate JSON. Catalog tests cover all five base layouts, optional-only variants, old-wire retention, reseal preservation, invalid classification and authenticated malformed/downgrade/trailing records. Application tests cover relock/profile mutation/custom search, re-upload known/unknown facts and refusal before source consumption. The native host retained-backup/publication-restart test now verifies restored custom type and filename. The UI custom-type test adds a type, relocks, searches and reuses it with different casing. Exact counts, failed fixture corrections and final checks are recorded in the project log.

Final checks: domain102VM/102Chrome, crypto696VM (9 opt-in workloads skipped), focused78Chrome, app297 and native preservation-copy13 pass. The preservation matrix now includes schema6 and verifies exact original/target ciphertext plus source facts/custom label in a headless destination. Static app/crypto/core analysis, boundary/provenance/branding/plan checks pass. Generated ARM64 build15.4s and normal14.0s pass; generated/normal launcher selection verified. Web review21.3s build and HTTP200/no-store/exact bytes pass. Counts retain their scopes:696 full crypto preceded the additional schema6 preservation case, which passed in the focused13-case matrix; no full697 claim. Logs and artifacts are listed in the project log.

12 November source-type/query integration: domain111VM/111Chrome, focused intake/metadata26VM/26Chrome, focused Flutter24, full crypto702 (9 opt-in skipped) and full Flutter298 PASS. All three analyzers clean. Generated ARM64 build21.6s and restored normal13.1s PASS, with correct copied launcher manifests. Two independent source findings (uncancellable lookup and premature tail copy) were corrected and re-reviewed; query contract review found no confirmed P1/P2. Exact artifact hashes and evidence limitations are in the project log; no real input/provider/hardware acceptance or stress result follows.
