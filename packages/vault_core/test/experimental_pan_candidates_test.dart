import 'package:test/test.dart';
import 'package:vault_core/experimental_pan_candidates.dart';

void main() {
  test(
    'PAN text candidates retain review offsets without guessing identity',
    () {
      const text = 'Example abcde1234f and XYZPP5678K; repeat ABCDE1234F.';
      final candidates = experimentalFindPanCandidates(text);
      expect(candidates.map((candidate) => candidate.value), [
        'ABCDE1234F',
        'XYZPP5678K',
      ]);
      for (final candidate in candidates) {
        expect(
          text.substring(candidate.start, candidate.end).toUpperCase(),
          candidate.value,
        );
      }
      expect(() => candidates.clear(), throwsUnsupportedError);
    },
  );

  test('PAN text candidate extraction rejects excessive input without OCR correction', () {
    expect(experimentalFindPanCandidates('XABCDE1234FZ ABCDE12O4F'), isEmpty);
    expect(
      () => experimentalFindPanCandidates('x' * 65537),
      throwsFormatException,
    );
    final many = List.generate(
      17,
      (i) => 'AAAAA${i.toString().padLeft(4, '0')}A',
    ).join(' ');
    expect(() => experimentalFindPanCandidates(many), throwsFormatException);
  });
}
