import 'package:test/test.dart';
import 'package:vault_core/experimental_aadhaar_candidates.dart';

void main() {
  test('Aadhaar-shaped candidates mask the first eight digits and retain review offsets', () {
    const text = 'Synthetic 0000 0000 0000; duplicate 000000000000.';
    final candidates = experimentalFindAadhaarCandidates(text);
    expect(candidates, hasLength(1));
    expect(candidates.single.masked, '•••• •••• 0000');
    expect(
      text.substring(candidates.single.start, candidates.single.end),
      '0000 0000 0000',
    );
    expect(() => candidates.clear(), throwsUnsupportedError);
  });

  test('Aadhaar-shaped extraction avoids longer numbers and never repairs OCR text', () {
    expect(
      experimentalFindAadhaarCandidates('1000000000000 0000 000O 0000'),
      isEmpty,
    );
    expect(
      () => experimentalFindAadhaarCandidates('x' * 65537),
      throwsFormatException,
    );
    final many = List.generate(
      17,
      (i) => '00000000${i.toString().padLeft(4, '0')}',
    ).join(' ');
    expect(
      () => experimentalFindAadhaarCandidates(many),
      throwsFormatException,
    );
  });
}
