// Public test bytes only. The parent test creates and owns the temporary root.
import 'dart:io';
import 'dart:typed_data';

import 'package:vault_crypto/src/native/experimental_ciphertext_spool.dart';

Future<void> main(List<String> args) async {
  if (args.length != 1) exit(2);
  Stream<Uint8List> source() async* {
    yield Uint8List.fromList(List.filled(4096, 7));
    // The spool has returned from writing the first chunk at this point.
    exit(73);
  }

  await ExperimentalCiphertextSpool.write(
    parent: Directory(args.single),
    ciphertext: source(),
    checkActive: () {},
  );
  exit(3);
}
