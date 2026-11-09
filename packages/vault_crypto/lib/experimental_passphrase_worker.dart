/// Conditional synthetic KDF worker; the browser must fail closed until an
/// independently admitted web-worker implementation exists.
library;

export 'src/experimental_passphrase_worker_stub.dart'
    if (dart.library.io) 'src/experimental_passphrase_worker_native.dart';
