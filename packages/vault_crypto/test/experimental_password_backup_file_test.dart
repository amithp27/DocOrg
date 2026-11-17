@TestOn('vm')
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/experimental_password_backup_header.dart';
import 'package:vault_crypto/experimental_password_backup_input.dart';
import 'package:vault_crypto/experimental_password_backup_target.dart';
import 'package:vault_crypto/experimental_recovery_kit.dart';
import 'package:vault_crypto/experimental_restore_archive_input.dart';
import 'package:vault_crypto/experimental_user_backup.dart';

class Source implements ExperimentalRestoreArchiveSource {
  Source(this.chunks);
  final Iterable<Uint8List> chunks;
  int opens = 0, closes = 0, interrupts = 0;
  @override
  Stream<Uint8List> read() async* {
    opens++;
    yield* Stream.fromIterable(chunks);
  }

  @override
  Future<void> interrupt() async {
    interrupts++;
  }

  @override
  Future<void> close() async {
    closes++;
  }
}

class Target implements ExperimentalUserBackupTarget {
  final bytes = BytesBuilder();
  bool failAppend = false, corrupt = false;
  int appends = 0, finishes = 0, closes = 0;
  @override
  Future<void> authorize() async {}
  @override
  Future<void> append(Uint8List value) async {
    appends++;
    bytes.add(value);
    if (failAppend) throw StateError('uncertain append');
  }

  @override
  Future<void> finishWrites() async {
    finishes++;
  }

  @override
  Stream<Uint8List> readback() async* {
    final copy = bytes.toBytes();
    if (corrupt) copy[10] ^= 1;
    for (var i = 0; i < copy.length; i += 17) {
      yield Uint8List.sublistView(copy, i, (i + 17).clamp(0, copy.length));
    }
  }

  @override
  Future<void> interrupt() async {}
  @override
  Future<void> close() async {
    closes++;
  }
}

Iterable<Uint8List> split(Uint8List bytes, int frame) sync* {
  for (var i = 0; i < bytes.length; i += frame) {
    yield Uint8List.sublistView(bytes, i, (i + frame).clamp(0, bytes.length));
  }
}

void main() {
  late SodiumSumo sodium;
  late Uint8List kit, password, header;
  setUpAll(() async {
    sodium = await SodiumSumoInit.init();
    final secret = sodium.secureRandom(32);
    try {
      kit = ExperimentalRecoveryKitCodec.encode(
        sodium: sodium,
        vaultId: Uint8List(16)..[15] = 1,
        envelopeId: Uint8List(16)..[15] = 2,
        recoveryKey: secret,
      );
    } finally {
      secret.dispose();
    }
    password = ExperimentalPasswordBackupHeader.passwordBytes(
      'synthetic test password',
    );
    header = await ExperimentalPasswordBackupHeader(sodium).seal(
      kit: kit,
      password: password,
      hint: 'A fictional place',
      checkActive: () {},
    );
  });
  tearDownAll(() {
    kit.fillRange(0, kit.length, 0);
    password.fillRange(0, password.length, 0);
  });

  for (final frame in [1, 7, 64, 65536]) {
    test(
      'one-file restore preserves archive across $frame-byte fragmentation',
      () async {
        final archive = Uint8List.fromList(
          List.generate(131079, (n) => n % 251),
        );
        final wire = Uint8List.fromList([...header, ...archive]);
        final source = Source(split(wire, frame));
        final input = ExperimentalPasswordBackupInput(
          source: source,
          sodium: sodium,
          checkActive: () {},
        );
        expect(() => input.read(), throwsStateError);
        expect((await input.inspect()).text, 'A fictional place');
        expect((await input.inspect()).text, 'A fictional place');
        final opened = await input.unlock(password);
        try {
          expect(opened, kit);
        } finally {
          opened.fillRange(0, opened.length, 0);
        }
        final out = BytesBuilder();
        await for (final chunk in input.read()) {
          expect(chunk.length, lessThanOrEqualTo(65536));
          out.add(chunk);
        }
        expect(out.takeBytes(), archive);
        expect(() => input.read(), throwsStateError);
        await input.close();
        await input.close();
        expect(source.opens, 1);
        expect(source.closes, 1);
      },
    );
  }

  test(
    'wrong password may retry but never exposes archive before authentication',
    () async {
      final source = Source([
        header,
        Uint8List.fromList([1, 2, 3]),
      ]);
      final input = ExperimentalPasswordBackupInput(
        source: source,
        sodium: sodium,
        checkActive: () {},
      );
      final wrong = Uint8List.fromList(List.filled(20, 3));
      await expectLater(input.unlock(wrong), throwsA(anything));
      expect(() => input.read(), throwsStateError);
      final opened = await input.unlock(password);
      expect(opened, kit);
      opened.fillRange(0, opened.length, 0);
      await input.close();
    },
  );

  test(
    'truncated, empty and oversized frames refuse without consuming an archive',
    () async {
      for (final chunks in <List<Uint8List>>[
        [],
        [Uint8List(0)],
        [Uint8List(65537)],
        [Uint8List.sublistView(header, 0, 9)],
        [Uint8List.sublistView(header, 0, header.length - 1)],
      ]) {
        final source = Source(chunks);
        final input = ExperimentalPasswordBackupInput(
          source: source,
          sodium: sodium,
          checkActive: () {},
        );
        await expectLater(input.inspect(), throwsFormatException);
        await input.close();
        expect(source.closes, 1);
      }
    },
  );

  test(
    'revoked input refuses future operations and exact close remains available',
    () async {
      final source = Source([header]);
      final input = ExperimentalPasswordBackupInput(
        source: source,
        sodium: sodium,
        checkActive: () {},
      );
      await input.inspect();
      await input.interrupt();
      expect(() => input.unlock(password), throwsStateError);
      expect(() => input.read(), throwsStateError);
      await input.close();
      expect(source.closes, 1);
    },
  );

  test(
    'writer prepends exact encrypted header; readback exposes only archive',
    () async {
      final target = Target();
      final wrapped = ExperimentalPasswordBackupTarget(
        target: target,
        header: header,
      );
      await wrapped.authorize();
      await wrapped.append(Uint8List.fromList([4, 5]));
      await wrapped.append(Uint8List.fromList([6]));
      await wrapped.finishWrites();
      expect(target.bytes.toBytes(), [...header, 4, 5, 6]);
      final result = BytesBuilder();
      await for (final chunk in wrapped.readback()) {
        result.add(chunk);
      }
      expect(result.takeBytes(), [4, 5, 6]);
      expect(() => wrapped.readback(), throwsStateError);
      await wrapped.close();
      expect(target.closes, 1);
    },
  );

  test(
    'corrupt public header refuses readback even if archive is intact',
    () async {
      final target = Target()..corrupt = true;
      final wrapped = ExperimentalPasswordBackupTarget(
        target: target,
        header: header,
      );
      await wrapped.append(Uint8List.fromList([9]));
      await wrapped.finishWrites();
      await expectLater(wrapped.readback().toList(), throwsFormatException);
      await wrapped.close();
    },
  );

  test(
    'uncertain prefix write cannot be retried or relabelled complete',
    () async {
      final target = Target()..failAppend = true;
      final wrapped = ExperimentalPasswordBackupTarget(
        target: target,
        header: header,
      );
      await expectLater(
        wrapped.append(Uint8List.fromList([9])),
        throwsStateError,
      );
      await expectLater(
        wrapped.append(Uint8List.fromList([10])),
        throwsStateError,
      );
      await expectLater(wrapped.finishWrites(), throwsStateError);
      expect(target.appends, 1);
      expect(target.finishes, 0);
      await wrapped.interrupt();
      await wrapped.close();
    },
  );
}
