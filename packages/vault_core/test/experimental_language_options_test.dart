import 'package:test/test.dart';
import 'package:vault_core/experimental_language_options.dart';

void main() {
  test('planned language choices are unique and only English is enabled', () {
    final choices = ExperimentalLanguage.values;
    expect(choices.map((language) => language.code).toSet(), {
      'en',
      'hi',
      'ml',
      'ta',
      'kn',
      'as',
      'bn',
      'gu',
      'ur',
    });
    expect(choices.where((language) => language.availableInPreview), [
      ExperimentalLanguage.english,
    ]);
    expect(choices.where((language) => language.isRightToLeft), [
      ExperimentalLanguage.urdu,
    ]);
  });
}
