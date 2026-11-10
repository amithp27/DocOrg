// Public synthetic ciphertext and envelope only, in the parent-owned test root.
import 'dart:io';

Future<void> main(List<String> args) async {
  if (args.length != 2 || !['partial', 'complete'].contains(args[1])) exit(2);
  final root = Directory(args[0]);
  final envelope = await File('${root.path}/fixture-envelope').readAsBytes();
  final payload = await File('${root.path}/fixture-payload').readAsBytes();
  await File('${root.path}/staged-envelope')
      .writeAsBytes(envelope, flush: true);
  final output = await File('${root.path}/staged-payload')
      .open(mode: FileMode.writeOnly);
  await output.writeFrom(payload, 0, payload.length ~/ 2);
  await output.flush();
  if (args[1] == 'partial') exit(73);
  await output.writeFrom(payload, payload.length ~/ 2);
  await output.flush();
  await output.close();
  exit(73);
}
