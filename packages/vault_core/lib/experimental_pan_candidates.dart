/// Synthetic PAN text candidates only. No OCR, issuer verification, identity
/// checks, automatic correction, persistence, network access or file handling.
library;

final class ExperimentalPanCandidate {
  const ExperimentalPanCandidate._(this.value, this.start, this.end);
  final String value;

  /// UTF-16 offsets in the supplied text, for explicit user review.
  final int start, end;
}

/// Finds distinct format-shaped candidates, not verified or necessarily correct
/// numbers. OCR substitutions are never silently corrected. Caller must obtain
/// consent, protect transient text, and let the user review or enter manually.
List<ExperimentalPanCandidate> experimentalFindPanCandidates(String text) {
  if (text.length > 65536)
    throw const FormatException('Text exceeds candidate limit');
  final expression = RegExp(
    r'(^|[^A-Za-z0-9])([A-Za-z]{5}[0-9]{4}[A-Za-z])(?=$|[^A-Za-z0-9])',
  );
  final seen = <String>{};
  final result = <ExperimentalPanCandidate>[];
  for (final match in expression.allMatches(text)) {
    final value = match.group(2)!.toUpperCase();
    if (!seen.add(value)) continue;
    if (result.length == 16) throw const FormatException('Too many candidates');
    final start = match.start + match.group(1)!.length;
    result.add(ExperimentalPanCandidate._(value, start, start + 10));
  }
  return List.unmodifiable(result);
}
