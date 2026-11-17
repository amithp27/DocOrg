import 'dart:async';
import 'dart:typed_data';

import 'package:docorg/dev/password_backup_setup.dart';
import 'package:docorg/widgets/backup_password_dialog.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_crypto/experimental_password_backup_header.dart';
import 'package:vault_crypto/experimental_password_backup_input.dart';
import 'package:vault_crypto/experimental_password_backup_target.dart';
import 'package:vault_crypto/experimental_user_backup.dart';
import 'package:vault_crypto/experimental_user_restore.dart';

import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';

import '../../../packages/vault_crypto/test/support/enrollment_memory_port.dart';
import '../../../packages/vault_crypto/test/experimental_archive_export_test.dart'
    show Destination;
import '../../../packages/vault_crypto/test/experimental_archive_handoff_test.dart'
    show ArchiveSource;
import '../../../packages/vault_crypto/test/experimental_user_backup_test.dart'
    show UserTarget, Published;
import '../../../packages/vault_crypto/test/experimental_user_restore_test.dart'
    show FreshPort;
import '../../../packages/vault_crypto/test/experimental_restore_archive_input_test.dart'
    show Source;
import '../../../packages/vault_crypto/test/experimental_recovery_check_test.dart'
    show KitSource;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late MemoryPort port;
  late ExperimentalWalletController wallet;
  DocSafePasswordBackupSetup? setup;
  var unwraps = 0;
  setUp(() async {
    port = MemoryPort();
    unwraps = 0;
    await prepareSyntheticDeviceEnrollment(
      port: port,
      registerKeyRevocation: (_) {},
    );
    port.onUnwrap = () => unwraps++;
    wallet = ExperimentalWalletController(
      locator: port.enrollmentId!,
      createPort: () => port,
    );
    await wallet.unlock();
    await wallet.importDocument(
      plaintext: Stream.value(Uint8List.fromList([7, 8, 9])),
      sourceDisplayName: 'Raw user name {count}.bin',
      kind: ExperimentalDocumentKind.custom,
      personIds: {'self'},
      knownPeople: {'self'},
    );
    setup = null;
  });
  tearDown(() async {
    await setup?.cancel();
    await wallet.dispose();
    port.dispose();
  });
  DocSafePasswordBackupSetup make(
    Future<DocSafeBackupPasswordInput?> Function() request, {
    Future<void> Function()? cancel,
  }) => setup = DocSafePasswordBackupSetup(
    wallet: wallet,
    context: () => throw StateError('Injected prompt owns UI'),
    isCurrent: () => true,
    changed: () {},
    requestPassword: request,
    cancelPasswordRequest: cancel,
  );

  test('password setup publishes checked configuration without an extra unlock or key file', () async {
    final before = {
      for (final e in port.data!.files.entries)
        e.key: Uint8List.fromList(e.value),
    };
    final input = DocSafeBackupPasswordInput(
      ExperimentalPasswordBackupHeader.passwordBytes(
        'a synthetic backup password',
      ),
      'A fictional place',
    );
    final actor = make(() async => input);
    expect(await actor.start(), isTrue);
    expect(actor.isBusy, isFalse);
    expect(actor.cleanupRequired, isFalse);
    expect(actor.needsReview, isFalse);
    expect(input.password, everyElement(0));
    expect(unwraps, 1);
    final header = wallet
        .reviewedListing!
        .recovery!
        .activePasswordRegistration!
        .passwordBackupHeader!;
    expect(
      ExperimentalPasswordBackupHeader.inspect(header).text,
      'A fictional place',
    );
    expect(wallet.documents.single.name, 'Raw user name {count}.bin');
    for (final e in before.entries) {
      expect(port.data!.files[e.key], e.value);
    }
  });

  test('password setup, verified backup and fresh-device restore preserve every original', () async {
    final password = ExperimentalPasswordBackupHeader.passwordBytes(
      'a synthetic backup password',
    );
    final actor = make(
      () async => DocSafeBackupPasswordInput(
        Uint8List.fromList(password),
        'A fictional place',
      ),
    );
    expect(await actor.start(), isTrue);
    final listing = wallet.reviewedListing!;
    final header =
        listing.recovery!.activePasswordRegistration!.passwordBackupHeader!;
    final before = {
      for (final e in port.data!.files.entries)
        e.key: Uint8List.fromList(e.value),
    };
    final codec = await ExperimentalPasswordBackupHeader.create();
    final target = UserTarget(), privateFile = Destination();
    final backup = ExperimentalUserBackup(
      wallet: wallet,
      chooseTarget: () async =>
          ExperimentalPasswordBackupTarget(target: target, header: header),
      chooseKey: () async => KitSource(
        await codec.open(
          encoded: header,
          password: password,
          checkActive: () {},
        ),
      ),
      cancelTargetSelection: () async {},
      cancelKeySelection: () async {},
      waitForForeground: () async {},
      createPrivateDestination:
          ({required isCurrent, required registerOwner}) async {
            registerOwner(privateFile);
            return privateFile;
          },
      createPublishedSource:
          ({
            required receipt,
            required isCurrent,
            required registerOwner,
          }) async {
            final source = Published(ArchiveSource(privateFile.bytes));
            registerOwner(source);
            return source;
          },
    );
    final fresh = FreshPort();
    ExperimentalUserRestore? restore;
    try {
      expect(await backup.start(), isTrue);
      expect(backup.verifiedBackupReceipt, isNotNull);
      final selected = Source(
        () => Stream.value(Uint8List.fromList(target.file.bytes)),
      );
      final input = await ExperimentalPasswordBackupInput.create(
        source: selected,
        checkActive: () {},
      );
      restore = ExperimentalUserRestore(
        archiveFirst: true,
        lockExistingWallet: () async {
          await wallet.lock();
        },
        chooseArchive: () async => input,
        chooseKey: () async {
          expect((await input.inspect()).text, 'A fictional place');
          return KitSource(await input.unlock(password));
        },
        cancelKeySelection: () async {},
        cancelArchiveSelection: () async {},
        waitForForeground: () async {},
        isCurrent: () => true,
        createFreshPort: () => fresh,
      );
      expect(await restore.start(), isNotNull);
      expect(fresh.memory.data!.head, listing.head);
      for (final e in before.entries) {
        expect(port.data!.files[e.key], e.value);
        expect(fresh.memory.data!.files[e.key], e.value);
      }
      expect(selected.opens, 1);
    } finally {
      await restore?.dispose();
      await backup.dispose();
      fresh.memory.dispose();
      password.fillRange(0, password.length, 0);
    }
  });

  test('cancelled password choice changes neither head nor objects', () async {
    final head = wallet.reviewedListing!.head.toList(),
        count = port.data!.files.length;
    expect(await make(() async => null).start(), isFalse);
    expect(wallet.reviewedListing!.head, head);
    expect(port.data!.files.length, count);
    expect(unwraps, 1);
  });

  test(
    'cancel joins a held password chooser without creating configuration',
    () async {
      final choice = Completer<DocSafeBackupPasswordInput?>();
      final actor = make(
        () => choice.future,
        cancel: () async {
          if (!choice.isCompleted) choice.complete(null);
        },
      );
      final head = wallet.reviewedListing!.head.toList();
      final pending = actor.start();
      await actor.cancel();
      expect(await pending, isFalse);
      expect(actor.isBusy, isFalse);
      expect(wallet.reviewedListing!.head, head);
    },
  );

  test(
    'cancel during KDF joins work, clears input and keeps the wallet usable',
    () async {
      final entered = Completer<void>();
      var starts = 0;
      wallet.onChanged = () {
        if (wallet.phase == ExperimentalWalletPhase.working &&
            ++starts == 2 &&
            !entered.isCompleted) {
          entered.complete();
        }
      };
      final input = DocSafeBackupPasswordInput(
        ExperimentalPasswordBackupHeader.passwordBytes(
          'a synthetic backup password',
        ),
        '',
      );
      final actor = make(() async => input);
      final head = wallet.reviewedListing!.head.toList(),
          count = port.data!.files.length;
      final pending = actor.start();
      await entered.future;
      await actor.cancel();
      expect(await pending, isFalse);
      expect(input.password, everyElement(0));
      expect(actor.isBusy, isFalse);
      expect(wallet.phase, ExperimentalWalletPhase.ready);
      expect(wallet.reviewedListing!.head, head);
      expect(port.data!.files.length, count);
      wallet.onChanged = null;
    },
  );
}
