/// Refusal-only version guidance. Never authentication or permission to migrate.
library;

import 'dart:typed_data';

enum ExperimentalStorageComponent { enrollment, localRoot, head, catalog }

final class ExperimentalUnsupportedStorageFormat extends FormatException {
  const ExperimentalUnsupportedStorageFormat(this.component)
    : super('Unsupported storage format; preserve original wallet');
  final ExperimentalStorageComponent component;
}

/// Recognize a known public magic and a higher version only to REFUSE access.
/// Full existing bounds/context/authentication checks must still run otherwise.
/// Public head/enrollment headers are untrusted: this is not proof that their
/// contents are valid, genuine or recoverable by any particular future app.
void rejectExperimentalFutureStorageHeader({
  required Uint8List bytes,
  required List<int> magic,
  required int maximumVersion,
  required ExperimentalStorageComponent component,
}) {
  if (bytes.length <= magic.length) return;
  for (var i = 0; i < magic.length; i++) {
    if (bytes[i] != magic[i]) return;
  }
  if (bytes[magic.length] > maximumVersion)
    throw ExperimentalUnsupportedStorageFormat(component);
}
