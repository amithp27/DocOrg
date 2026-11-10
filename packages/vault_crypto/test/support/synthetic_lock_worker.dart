// Attempts a nonblocking lock on the parent test's synthetic lock file.
import 'dart:io';

Future<void> main(List<String> args) async {
  if (args.length != 1) exit(2);
  final file = await File(args.single).open(mode: FileMode.append);
  try {
    await file.lock(FileLock.exclusive);
    await file.unlock();
    exitCode = 0;
  } on FileSystemException {
    exitCode = 73;
  } finally {
    await file.close();
  }
}
