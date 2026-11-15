/// Planned language choices. This is not a translation or persistence layer.
library;

enum ExperimentalLanguage {
  english('en', 'English', false),
  hindi('hi', 'हिन्दी', false),
  malayalam('ml', 'മലയാളം', false),
  tamil('ta', 'தமிழ்', false),
  kannada('kn', 'ಕನ್ನಡ', false),
  assamese('as', 'অসমীয়া', false),
  bengali('bn', 'বাংলা', false),
  gujarati('gu', 'ગુજરાતી', false),
  urdu('ur', 'اردو', true);

  const ExperimentalLanguage(this.code, this.nativeName, this.isRightToLeft);
  final String code;
  final String nativeName;
  final bool isRightToLeft;

  /// Stable discovery names; selecting a language never changes saved content.
  String get englishName => switch (this) {
    english => 'English',
    hindi => 'Hindi',
    malayalam => 'Malayalam',
    tamil => 'Tamil',
    kannada => 'Kannada',
    assamese => 'Assamese',
    bengali => 'Bengali',
    gujarati => 'Gujarati',
    urdu => 'Urdu',
  };

  bool matchesSearch(String query) {
    final value = query.trim().toLowerCase();
    final names = [
      code,
      nativeName,
      englishName,
      if (this == hindi) 'हिंदी',
      if (this == gujarati) 'Gujrati',
    ];
    return value.isEmpty ||
        names.any((name) => name.toLowerCase().contains(value));
  }

  /// Other choices remain disabled until complete, reviewed translations exist.
  bool get availableInPreview => this == ExperimentalLanguage.english;
}
