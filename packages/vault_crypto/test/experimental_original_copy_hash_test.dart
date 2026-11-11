import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/experimental_original_document_copy.dart';

import 'experimental_original_document_copy_test.dart' show Source, Target;

final class SpySodium implements SodiumSumo {
  SpySodium(this.delegate) {
    algorithm = SpyHash(delegate.crypto.genericHash);
  }
  final SodiumSumo delegate;
  late final SpyHash algorithm;
  @override
  CryptoSumo get crypto => SpyCrypto(algorithm);
  @override
  bool memcmp(Uint8List a, Uint8List b) => delegate.memcmp(a, b);
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected copy test API');
}

final class SpyCrypto implements CryptoSumo {
  SpyCrypto(this.genericHash);
  @override
  final GenericHash genericHash;
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected crypto test API');
}

final class SpyHash implements GenericHash {
  SpyHash(this.delegate);
  final GenericHash delegate;
  final owners = <SpyConsumer>[];
  int? failAt;
  @override
  GenericHashConsumer createConsumer({int? outLen, SecureKey? key}) {
    final owner = SpyConsumer(
      delegate.createConsumer(outLen: outLen, key: key),
      owners.length == failAt,
    );
    owners.add(owner);
    return owner;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected hash test API');
}

final class SpyConsumer implements GenericHashConsumer {
  SpyConsumer(this.delegate, this.fail);
  final GenericHashConsumer delegate;
  bool fail;
  int closes = 0;
  Uint8List? output;
  @override
  void add(Uint8List bytes) => delegate.add(bytes);
  @override
  Future<void> addStream(Stream<Uint8List> input) => delegate.addStream(input);
  @override
  Future<Uint8List> get hash => delegate.hash;
  @override
  Future<Uint8List> close() async {
    closes++;
    final value = await delegate.close();
    output = value;
    if (fail) throw StateError('Generated failed finalization acknowledgement');
    return value;
  }
}

void main() {
  late SodiumSumo sodium;
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  test('successful copy clears both retained plaintext digests', () async {
    final spy = SpySodium(sodium);
    final copy = ExperimentalOriginalDocumentCopy(
      sodium: spy,
      source: Source(),
      target: Target(),
      isCurrent: () => true,
    );
    await copy.start();
    expect(spy.algorithm.owners.length, 2);
    for (final owner in spy.algorithm.owners) {
      expect(owner.closes, 1);
      expect(owner.output!.every((b) => b == 0), isTrue);
    }
  });
  for (final index in [0, 1]) {
    test(
      'failed digest $index finalization is retained without double finalizing native state',
      () async {
        final spy = SpySodium(sodium)..algorithm.failAt = index;
        final source = Source(), target = Target();
        final copy = ExperimentalOriginalDocumentCopy(
          sodium: spy,
          source: source,
          target: target,
          isCurrent: () => true,
        );
        final failure = isA<ExperimentalOriginalCopyFailure>().having(
          (e) => e.cleanupRequired,
          'retain uncertainty',
          true,
        );
        await expectLater(copy.start(), throwsA(failure));
        expect(source.closes, 1);
        expect(target.closes, 1);
        spy.algorithm.owners[index].fail = false;
        await expectLater(copy.retryCleanup(), throwsA(failure));
        for (final owner in spy.algorithm.owners) {
          expect(owner.closes, 1);
          // Test-only proxy hid this returned digest behind its injected error.
          owner.output?.fillRange(0, owner.output!.length, 0);
        }
        expect(source.closes, 1);
        expect(target.closes, 1);
        expect(copy.isBusy, isTrue);
      },
    );
  }
  test('reentrant cancellation in current-action check refuses before target begin', () async {
    final source = Source(), target = Target();
    Future<void>? cancelled;
    late ExperimentalOriginalDocumentCopy copy;
    copy = ExperimentalOriginalDocumentCopy(
      sodium: sodium,
      source: source,
      target: target,
      isCurrent: () {
        cancelled ??= copy.cancel();
        return true;
      },
    );
    await expectLater(
      copy.start(),
      throwsA(
        isA<ExperimentalOriginalCopyFailure>().having(
          (e) => e.writeAttempted,
          'no external open',
          false,
        ),
      ),
    );
    await cancelled;
    expect(target.opens, 0);
    expect(source.closes, 1);
    expect(target.closes, 1);
  });
}
