/// Synthetic TD3 passport MRZ text parsing. No OCR, authenticity verification,
/// identity inference, date-century guessing, persistence or file access.
library;

final class ExperimentalPassportMrzCandidate {
  const ExperimentalPassportMrzCandidate._({
    required this.documentNumber,
    required this.issuingState,
    required this.nationality,
    required this.surname,
    required this.givenNames,
    required this.birthDateMrz,
    required this.expiryDateMrz,
  });

  final String documentNumber, issuingState, nationality, surname, givenNames;

  /// Raw YYMMDD values may contain fillers; do not guess the century.
  final String birthDateMrz, expiryDateMrz;
}

/// Parses only standard two-line, 44-character TD3 MRZ text. Unsupported or
/// damaged input fails closed; caller must offer manual review and correction.
ExperimentalPassportMrzCandidate experimentalParsePassportMrz(String input) {
  if (input.length > 90)
    throw const FormatException('Unsupported passport MRZ');
  final lines = input.replaceAll('\r\n', '\n').split('\n');
  if (lines.length != 2 ||
      lines.any((line) => line.length != 44) ||
      !lines.every((line) => RegExp(r'^[A-Z0-9<]{44}$').hasMatch(line)) ||
      lines[0][0] != 'P') {
    throw const FormatException('Unsupported passport MRZ');
  }
  final upper = lines[0], lower = lines[1];
  if (!RegExp(r'^[A-Z<]$').hasMatch(upper[1]) ||
      !RegExp(r'^[A-Z<]{3}$').hasMatch(upper.substring(2, 5)) ||
      !RegExp(r'^[A-Z<]+$').hasMatch(upper.substring(5)) ||
      !RegExp(r'^[A-Z<]{3}$').hasMatch(lower.substring(10, 13)) ||
      !RegExp(r'^[0-9<]{6}$').hasMatch(lower.substring(13, 19)) ||
      !RegExp(r'^[0-9<]{6}$').hasMatch(lower.substring(21, 27))) {
    throw const FormatException('Unsupported passport MRZ fields');
  }
  // Extended document-number encoding requires a separate implementation.
  if (lower[9] == '<')
    throw const FormatException('Unsupported document number');
  bool checked(String value, String digit) {
    if (!RegExp(r'^[0-9]$').hasMatch(digit)) return false;
    const weights = [7, 3, 1];
    var sum = 0;
    for (var i = 0; i < value.length; i++) {
      final code = value.codeUnitAt(i);
      final number = code == 60
          ? 0
          : code <= 57
          ? code - 48
          : code - 55;
      sum += number * weights[i % weights.length];
    }
    return sum % 10 == int.parse(digit);
  }

  final optional = lower.substring(28, 42);
  final optionalValid =
      optional == '<' * 14 && lower[42] == '<' || checked(optional, lower[42]);
  if (!checked(lower.substring(0, 9), lower[9]) ||
      !checked(lower.substring(13, 19), lower[19]) ||
      !checked(lower.substring(21, 27), lower[27]) ||
      !optionalValid ||
      !checked(
        lower.substring(0, 10) +
            lower.substring(13, 20) +
            lower.substring(21, 43),
        lower[43],
      )) {
    throw const FormatException('Passport MRZ checksum mismatch');
  }
  final names = upper.substring(5).split('<<');
  String display(String value) =>
      value.replaceAll('<', ' ').trim().replaceAll(RegExp(r' +'), ' ');
  final number = lower.substring(0, 9).replaceFirst(RegExp(r'<+$'), '');
  if (number.isEmpty || names.first.replaceAll('<', '').isEmpty) {
    throw const FormatException('Passport MRZ has missing fields');
  }
  return ExperimentalPassportMrzCandidate._(
    documentNumber: number,
    issuingState: upper.substring(2, 5),
    nationality: lower.substring(10, 13),
    surname: display(names.first),
    givenNames: names.length > 1 ? display(names.skip(1).join('<<')) : '',
    birthDateMrz: lower.substring(13, 19),
    expiryDateMrz: lower.substring(21, 27),
  );
}
