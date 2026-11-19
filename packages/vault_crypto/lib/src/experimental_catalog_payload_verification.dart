part of '../experimental_wallet_catalog.dart';

// Shared implementation only. Each public session must establish its own
// authenticated record/proof ownership before calling this verifier.
Future<ExperimentalVerifiedStreamReplay?> _verifyCatalogAssetBytes({
  required SodiumSumo sodium,
  required Uint8List vault,
  required void Function() checkActive,
  required ExperimentalCatalogDocument doc,
  required ExperimentalCatalogAsset asset,
  required Stream<Uint8List> Function(Uint8List) readCiphertext,
  required _VerificationSink quarantine,
  required bool keepOnSuccess,
  void Function()? extraCheck,
  void Function(void Function()? revoke)? registerReplay,
  void Function(Future<void> Function() close, bool retain)? registerVerificationCleanup,
}) async {
  final hasher = sodium.crypto.genericHash.createConsumer(outLen: 32);
  var size = 0, closed = false, verified = false;
  Future<void> closeHash() async {
    if (closed) return;
    await hasher.close();
    closed = true;
    registerVerificationCleanup?.call(closeHash, false);
  }
  // Register the exact consumer close capability before any source IO. A failed
  // SDK close may be irrecoverable; retain it and refuse release, never fake ACK.
  registerVerificationCleanup?.call(closeHash, true);
  void check() {
    checkActive();
    extraCheck?.call();
    checkActive();
  }

  Stream<Uint8List> checked() async* {
    await for (final chunk in readCiphertext(asset.payloadId)) {
      check();
      if (chunk.isEmpty ||
          chunk.length > ExperimentalBackupInventory.maxChunkBytes)
        throw const FormatException('Payload chunk bounds');
      size += chunk.length;
      if (size > asset.ciphertextBytes)
        throw const FormatException('Payload too long');
      final copy = Uint8List.fromList(chunk);
      hasher.add(copy);
      yield copy;
    }
    check();
  }

  try {
    ExperimentalVerifiedStreamReplay? replay;
    final context = ExperimentalPayloadContext(
      vaultId: vault,
      documentId: doc._id,
      payloadId: asset._id,
    );
    if (registerReplay != null) {
      replay = await ExperimentalStreamPipeline.prepareReplay(
        sodium: sodium,
        key: asset._key,
        context: context,
        ciphertext: checked(),
        checkActive: check,
        registerKeyRevocation: registerReplay,
      );
    } else {
      await ExperimentalStreamPipeline.decryptToQuarantine(
        sodium: sodium,
        key: asset._key,
        context: context,
        ciphertext: checked(),
        quarantine: quarantine,
        checkActive: check,
      );
    }
    final digest = await hasher.close();
    closed = true;
    registerVerificationCleanup?.call(closeHash, false);
    check();
    if (size != asset.ciphertextBytes || !sodium.memcmp(digest, asset._digest))
      throw const FormatException('Payload differs from catalog');
    verified = true;
    return replay;
  } finally {
    try {
      if (!closed) await closeHash();
    } finally {
      if (!verified || !keepOnSuccess) await quarantine.discard();
    }
  }
}
