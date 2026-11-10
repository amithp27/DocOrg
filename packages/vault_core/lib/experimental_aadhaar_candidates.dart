/// Synthetic Aadhaar-shaped text candidates. Not OCR, checksum validation,
/// UIDAI authentication, identity verification, persistence or file intake.
library;

final class ExperimentalAadhaarCandidate {
  const ExperimentalAadhaarCandidate._(this.digits, this.start, this.end);
  final String digits;

  /// UTF-16 offsets into the input for explicit human review.
  final int start, end;
  String get masked => '•••• •••• ${digits.substring(8)}';
}

/// Shape only: a matching 12-digit string is not evidence of a valid Aadhaar.
/// No OCR substitutions are corrected. Caller must protect transient text and
/// require explicit user review. A Dart String cannot be guaranteed erased.
List<ExperimentalAadhaarCandidate> experimentalFindAadhaarCandidates(
  String text,
) {
  if (text.length > 65536)
    throw const FormatException('Text exceeds candidate limit');
  final expression = RegExp(
    r'(^|[^A-Za-z0-9])([0-9]{4}[ -]?[0-9]{4}[ -]?[0-9]{4})(?=$|[^A-Za-z0-9])',
  );
  final seen = <String>{};
  final result = <ExperimentalAadhaarCandidate>[];
  for (final match in expression.allMatches(text)) {
    final value = match.group(2)!;
    final digits = value.replaceAll(RegExp(r'[ -]'), '');
    if (!seen.add(digits)) continue;
    if (result.length == 16) throw const FormatException('Too many candidates');
    final start = match.start + match.group(1)!.length;
    result.add(
      ExperimentalAadhaarCandidate._(digits, start, start + value.length),
    );
  }
  return List.unmodifiable(result);
}
