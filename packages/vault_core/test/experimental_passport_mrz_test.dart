import 'package:test/test.dart';
import 'package:vault_core/experimental_passport_mrz.dart';

// Public ICAO specimen, not an actual person's document.
const upper = 'P<UTOERIKSSON<<ANNA<MARIA<<<<<<<<<<<<<<<<<<<';
const lower = 'L898902C36UTO7408122F1204159ZE184226B<<<<<10';

void main() {
  test('passport MRZ specimen yields reviewable fields with raw dates', () {
    final result = experimentalParsePassportMrz('$upper\n$lower');
    expect(result.documentNumber, 'L898902C3');
    expect(result.surname, 'ERIKSSON');
    expect(result.givenNames, 'ANNA MARIA');
    expect(result.issuingState, 'UTO');
    expect(result.birthDateMrz, '740812');
    expect(result.expiryDateMrz, '120415');
    expect(
      experimentalParsePassportMrz('$upper\r\n$lower').documentNumber,
      'L898902C3',
    );
    const withoutPersonalNumber =
        'L898902C36UTO7408122F1204159<<<<<<<<<<<<<<<8';
    expect(
      experimentalParsePassportMrz('$upper\n$withoutPersonalNumber')
          .documentNumber,
      'L898902C3',
    );
  });

  test(
    'passport MRZ rejects damaged checksums, formats and unsupported numbers',
    () {
      for (final position in [9, 19, 27, 42, 43]) {
        final changed = lower.split('')
          ..[position] = lower[position] == '0' ? '1' : '0';
        expect(
          () => experimentalParsePassportMrz('$upper\n${changed.join()}'),
          throwsFormatException,
        );
      }
      expect(
        () => experimentalParsePassportMrz('$upper\n${lower.substring(1)}'),
        throwsFormatException,
      );
      expect(
        () => experimentalParsePassportMrz('$upper\n$lower\n'),
        throwsFormatException,
      );
      expect(
        () => experimentalParsePassportMrz('${upper.toLowerCase()}\n$lower'),
        throwsFormatException,
      );
      final extended = lower.split('')..[9] = '<';
      expect(
        () => experimentalParsePassportMrz('$upper\n${extended.join()}'),
        throwsFormatException,
      );
    },
  );
}
