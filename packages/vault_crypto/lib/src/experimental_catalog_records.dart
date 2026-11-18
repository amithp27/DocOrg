part of '../experimental_wallet_catalog.dart';

/// Explicit legacy wire layout. Paged records will freeze their own version;
/// changing legacy feature selection must never silently change page bytes.
final class _CatalogRecordLayout {
  const _CatalogRecordLayout.pagedV1()
    : dated = true,
      extended = true,
      allowsTravel = true;
  _CatalogRecordLayout.legacy(int version, int baseVersion)
    : dated = version >= 7,
      extended = version >= 6,
      allowsTravel = baseVersion >= 3 {
    if (version < 1 || version > 10 || baseVersion < 1 || baseVersion > 5) {
      throw ArgumentError('Record layout bounds');
    }
  }
  final bool dated, extended, allowsTravel;
}

void _writeCatalogDocument(
  _Writer output,
  ExperimentalCatalogDocument doc,
  _CatalogRecordLayout layout,
) {
  output.bytes(doc._id);
  output.u64(doc.createdAtUtc.millisecondsSinceEpoch);
  if (layout.dated) {
    output.u8(doc.updatedAtUtc == null ? 0 : 1);
    if (doc.updatedAtUtc != null) {
      output.u64(doc.updatedAtUtc!.millisecondsSinceEpoch);
    }
  }
  output.u8(_kinds.indexOf(doc.kind) + 1);
  output.text(doc.name);
  if (layout.extended) output.text(doc.customTypeName ?? '');
  final people = doc.personIds.toList()..sort();
  output.u8(people.length);
  for (final person in people) output.text(person);
  output.u8(doc.assets.length);
  for (final asset in doc.assets) {
    output.bytes(asset._id);
    output.u32(asset.ciphertextBytes);
    output.bytes(asset._digest);
    asset._key.runUnlockedSync(output.bytes);
    if (layout.extended) {
      final metadata = asset.fileMetadata?.encode() ?? Uint8List(0);
      try {
        output.u32(metadata.length);
        output.bytes(metadata);
      } finally {
        metadata.fillRange(0, metadata.length, 0);
      }
    }
  }
}

/// The caller's allocator MUST immediately register every allocated key with
/// its cleanup owner before returning. This helper never owns/disposes a key.
ExperimentalCatalogDocument _readCatalogDocument(
  _Reader reader,
  _CatalogRecordLayout layout, {
  required void Function() checkAssetBudget,
  required SecureKey Function(Uint8List secret) allocateKey,
}) {
  final docId = reader.bytes(16), time = reader.u64();
  DateTime? updated;
  if (layout.dated) {
    final marker = reader.u8();
    if (marker != 0 && marker != 1) {
      throw const FormatException('Document update marker');
    }
    if (marker == 1) {
      final value = reader.u64();
      if (value < time || value > 253402300799999) {
        throw const FormatException('Document update bounds');
      }
      updated = DateTime.fromMillisecondsSinceEpoch(value, isUtc: true);
    }
  }
  final kind = reader.u8();
  if (kind < 1 || kind > _kinds.length) {
    throw const FormatException('Unknown document kind');
  }
  if (!layout.allowsTravel && kind > 12) {
    throw const FormatException('Travel type requires new schema');
  }
  final name = reader.text(480);
  final customTypeName = layout.extended ? reader.optionalText(320) : '';
  if (customTypeName.isNotEmpty &&
      customTypeName != experimentalDocumentTypeName(customTypeName)) {
    throw const FormatException('Noncanonical custom type');
  }
  final peopleCount = reader.u8();
  if (peopleCount < 1 || peopleCount > 32) {
    throw const FormatException('Person limit');
  }
  final people = <String>{};
  for (var p = 0; p < peopleCount; p++) {
    if (!people.add(reader.text(128))) {
      throw const FormatException('Duplicate person');
    }
  }
  final assetCount = reader.u8();
  if (assetCount < 1 || assetCount > 8) {
    throw const FormatException('Asset limit');
  }
  final assets = <ExperimentalCatalogAsset>[];
  for (var a = 0; a < assetCount; a++) {
    checkAssetBudget();
    final id = reader.bytes(16),
        size = reader.u32(),
        digest = reader.bytes(32),
        secret = reader.bytes(32);
    late SecureKey key;
    try {
      key = allocateKey(secret);
    } finally {
      secret.fillRange(0, secret.length, 0);
    }
    ExperimentalDocumentFileMetadata? fileMetadata;
    if (layout.extended) {
      final length = reader.u32();
      if (length > ExperimentalDocumentFileMetadata.maxEncodedBytes) {
        throw const FormatException('File metadata bounds');
      }
      if (length > 0) {
        final bytes = reader.bytes(length);
        try {
          fileMetadata = ExperimentalDocumentFileMetadata.decode(bytes);
        } finally {
          bytes.fillRange(0, bytes.length, 0);
        }
      }
    }
    assets.add(
      ExperimentalCatalogAsset(
        payloadId: id,
        ciphertextBytes: size,
        digest: digest,
        contentKey: key,
        fileMetadata: fileMetadata,
      ),
    );
  }
  return ExperimentalCatalogDocument(
    documentId: docId,
    name: name,
    customTypeName: customTypeName.isEmpty ? null : customTypeName,
    kind: _kinds[kind - 1],
    createdAtUtc: DateTime.fromMillisecondsSinceEpoch(time, isUtc: true),
    updatedAtUtc: updated,
    personIds: people,
    assets: assets,
  );
}
