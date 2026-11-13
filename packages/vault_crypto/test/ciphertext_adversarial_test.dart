@TestOn('vm')
library;

// Bounded ciphertext-only assessment. This does not prove cryptographic
// unbreakability or simulate a compromised process with access to the real key.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_crypto/experimental_stream_encryption.dart';
import 'package:vault_crypto/experimental_stream_decryption.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';

import 'support/enrollment_memory_port.dart';

bool containsBytes(List<int> haystack, List<int> needle) {
  for (var i = 0; i <= haystack.length - needle.length; i++) {
    var found = true;
    for (var j = 0; j < needle.length; j++) {
      if (haystack[i + j] != needle[j]) {
        found = false;
        break;
      }
    }
    if (found) return true;
  }
  return false;
}

void main() {
  late SodiumSumo sodium;
  late SecureKey key;
  late List<Uint8List> frames;
  final context = Uint8List.fromList(
    utf8.encode('public-docsafe-adversarial-context-v1'),
  );
  final marker = utf8.encode('DOCSAFE-FICTIONAL-PRIVATE-PAYLOAD-20261113');
  final plaintext = Uint8List.fromList(
    List<int>.generate(150000, (i) => marker[i % marker.length]),
  );
  final results = <String, Object?>{};
  setUpAll(() async {
    sodium = await SodiumSumoInit.init();
  });
  setUp(() async {
    key = sodium.secureRandom(32);
    frames = await ExperimentalStreamEncryption.encrypt(
      sodium: sodium,
      key: key,
      context: context,
      plaintext: Stream.fromIterable([
        Uint8List.sublistView(plaintext, 0, 65536),
        Uint8List.sublistView(plaintext, 65536, 131072),
        Uint8List.sublistView(plaintext, 131072),
      ]),
    ).map(Uint8List.fromList).toList();
  });
  tearDown(() => key.dispose());
  tearDownAll(() async {
    final path = Platform.environment['DOCSAFE_ADVERSARIAL_REPORT'];
    if (path != null) {
      if (File(path).existsSync())
        throw StateError('Preserve existing evidence');
      await File(path).writeAsString(
        const JsonEncoder.withIndent('  ').convert({
              'scope': 'Host cryptographic/component checks; no device/root/recipient acceptance',
              'wrong_key_bound': '129 candidates, not exhaustive key search',
              'results': results,
            }) +
            '\n',
      );
    }
  });
  Future<ExperimentalVerifiedStreamReplay> prepare(
    List<Uint8List> input,
    SecureKey selected, {
    Uint8List? aad,
  }) => ExperimentalVerifiedStreamReplay.prepare(
    sodium: sodium,
    key: selected,
    context: aad ?? context,
    frames: Stream.fromIterable(input),
    checkActive: () {},
    registerKeyRevocation: (_) {},
  );
  List<Uint8List> copies() => frames.map(Uint8List.fromList).toList();

  test('A01 ciphertext has no known plaintext marker and 129 attacker keys cannot prepare a plaintext replay', () async {
    expect(containsBytes(frames.expand((b) => b).toList(), marker), isFalse);
    final raw = <int>[];
    var refused = 0;
    final clock = Stopwatch()..start();
    for (var i = 0; i < 129; i++) {
      final guessed = i == 0
          ? sodium.secureCopy(Uint8List(32))
          : sodium.secureRandom(32);
      try {
        final sample = Stopwatch()..start();
        await expectLater(prepare(copies(), guessed), throwsA(anything));
        raw.add(sample.elapsedMicroseconds);
        refused++;
      } finally {
        guessed.dispose();
      }
    }
    expect(refused, 129);
    results['ciphertext_only'] = {
      'bytes': frames.fold<int>(0, (n, b) => n + b.length),
      'known_marker_present': false,
      'wrong_keys_refused': refused,
      'duration_us': clock.elapsedMicroseconds,
      'attempt_raw_us': raw,
    };
  });
  test('A01 correct-key positive control recovers exactly; wrong document context cannot', () async {
    final proof = await prepare(copies(), key), out = BytesBuilder();
    try {
      await proof.replayTo(
        frames: Stream.fromIterable(copies()),
        append: (b) async => out.add(b),
        checkActive: () {},
      );
      expect(out.takeBytes(), plaintext);
    } finally {
      proof.close();
    }
    await expectLater(
      prepare(copies(), key, aad: Uint8List.fromList([...context, 1])),
      throwsA(anything),
    );
    results['positive_control'] = {
      'exact_plaintext_recovered_with_key': true,
      'context_substitution_refused': true,
    };
  });
  test('A01/A03 bit flips, missing/final/reordered/duplicated/substituted frames never authorize replay', () async {
    var rejected = 0;
    Future<void> refuse(List<Uint8List> candidate) async {
      await expectLater(prepare(candidate, key), throwsA(anything));
      rejected++;
    }

    for (var f = 0; f < frames.length; f++) {
      final offsets = {0, frames[f].length ~/ 2, frames[f].length - 1};
      for (final offset in offsets) {
        for (var bit = 0; bit < 8; bit++) {
          final changed = copies();
          changed[f][offset] ^= 1 << bit;
          await refuse(changed);
        }
      }
      await refuse(copies().take(f).toList());
      final shortened = copies();
      shortened[f] = Uint8List.sublistView(
        shortened[f],
        0,
        shortened[f].length - 1,
      );
      await refuse(shortened);
    }
    await refuse(copies().reversed.toList());
    await refuse([...copies(), Uint8List.fromList(frames.last)]);
    final swapped = copies();
    final temp = swapped[1];
    swapped[1] = swapped[2];
    swapped[2] = temp;
    await refuse(swapped);
    final other = await ExperimentalStreamEncryption.encrypt(
      sodium: sodium,
      key: key,
      context: context,
      plaintext: Stream.value(Uint8List.fromList([1])),
    ).map(Uint8List.fromList).toList();
    final substituted = copies();
    substituted[1] = other.last;
    await refuse(substituted);
    results['mutations'] = {
      'rejected': rejected,
      'plaintext_replay_authorized': 0,
    };
  });
  test('A03 encrypted catalog/payload conceal names and wrong-root unlock returns no listing', () async {
    final port = MemoryPort();
    ExperimentalWalletController? wallet;
    try {
      await prepareSyntheticDeviceEnrollment(
        port: port,
        registerKeyRevocation: (_) {},
      );
      wallet = ExperimentalWalletController(
        locator: port.enrollmentId!,
        createPort: () => port,
      );
      await wallet.unlock();
      await wallet.importDocument(
        plaintext: Stream.value(Uint8List.fromList(marker)),
        sourceDisplayName: 'private-generated.bin',
        friendlyName: 'PRIVATE-FICTIONAL-PASSPORT-NAME',
        kind: ExperimentalDocumentKind.passport,
        personIds: {'self'},
        knownPeople: {'self'},
      );
      final objects = port.data!.files.values.map(Uint8List.fromList).toList();
      expect(objects, isNotEmpty);
      for (final object in objects) {
        expect(containsBytes(object, marker), isFalse);
        expect(
          containsBytes(object, utf8.encode('PRIVATE-FICTIONAL-PASSPORT-NAME')),
          isFalse,
        );
      }
      await wallet.lock();
      port.wrongRoot = true;
      await expectLater(wallet.unlock(), throwsA(anything));
      expect(wallet.reviewedListing, isNull);
      expect(wallet.documents, isEmpty);
      results['catalog'] = {
        'ciphertext_objects_scanned': objects.length,
        'name_or_payload_canary_found': false,
        'wrong_root_listing_returned': false,
        'custody': 'RAM fixture; hardware custody tested separately',
      };
    } finally {
      await wallet?.dispose();
      port.dispose();
    }
  });
}
