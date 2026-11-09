# Pinned sodium source for local proof

Upstream: sodium 4.1.2+1, BSD-3-Clause; bundled libsodium 1.0.22 source, ISC. Original package archive SHA256: ecfcfc444ba1651c9b58cb3a84c6d925ab86c6206e40ab1ce0f5d674207d15d2.

Only lib/, hook/, 3rdparty/, available bin/, licence/readme/changelog/pubspec are retained. Upstream development tests/tooling are omitted. `resolution: workspace` is removed because this is a root path override, not a workspace member. One source patch in DarwinBuilder._getXcodeDir reads NIX_DOCORG_DEVELOPER_DIR when explicitly provided. It must name an existing absolute directory; otherwise the upstream xcode-select fallback remains. Dart build hooks preserve NIX_* variables but strip DEVELOPER_DIR. This fixes per-build SDK selection without changing global Xcode settings. The cryptographic C archive and native/JS binding source are unchanged.

Original package and bundled source/browser hashes are recorded in packages/vault_crypto/provenance.json. No source-signature validation, reproducible browser rebuild, full dependency advisory/legal review or production admission is implied. Remove this override if an inspected upstream release supports the required per-build developer directory. Do not edit crypto algorithms here.
