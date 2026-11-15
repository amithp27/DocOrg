"""Translation drafts must fail closed on incomplete or malformed catalogs."""
import json
from pathlib import Path
import tempfile
import unittest

from tools.validate_localization_catalogs import validate


class ValidationTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='docsafe-l10n-', dir='/private/tmp')
        self.addCleanup(self.temp.cleanup)
        self.folder = Path(self.temp.name)
        self.write('en', {'save': 'Save', 'count': '{count} documents'})
        self.write('hi', {'save': 'सहेजें', 'count': '{count} दस्तावेज़'})

    def write(self, code, messages):
        (self.folder / f'app_{code}.arb').write_text(json.dumps({'@@locale': code, **messages}, ensure_ascii=False))

    def test_complete_draft_does_not_modify_catalogs_or_admission(self):
        before = {p.name: p.read_bytes() for p in self.folder.iterdir()}
        self.assertEqual(validate(self.folder), {'en': 2, 'hi': 2})
        self.assertEqual({p.name: p.read_bytes() for p in self.folder.iterdir()}, before)

    def test_missing_and_unknown_messages_are_rejected(self):
        for messages in ({'save': 'सहेजें'}, {'save': 'सहेजें', 'count': '{count}', 'unknown': 'नया'}):
            with self.subTest(messages=messages):
                self.write('hi', messages)
                with self.assertRaisesRegex(ValueError, 'missing='):
                    validate(self.folder)

    def test_empty_nonstring_and_duplicate_values_are_rejected(self):
        for value in ('   ', None, 42):
            with self.subTest(value=value):
                self.write('hi', {'save': value, 'count': '{count}'})
                with self.assertRaisesRegex(ValueError, 'empty or invalid'):
                    validate(self.folder)
        (self.folder / 'app_hi.arb').write_text('{"@@locale":"hi","save":"एक","save":"दो","count":"{count}"}')
        with self.assertRaisesRegex(ValueError, 'duplicate key'):
            validate(self.folder)

    def test_renamed_or_dropped_placeholder_is_rejected(self):
        for value in ('दस्तावेज़', '{name} दस्तावेज़'):
            with self.subTest(value=value):
                self.write('hi', {'save': 'सहेजें', 'count': value})
                with self.assertRaisesRegex(ValueError, 'placeholder mismatch'):
                    validate(self.folder)

    def test_wrong_locale_is_rejected(self):
        self.write('hi', {'@@locale': 'ur', 'save': 'सहेजें', 'count': '{count}'})
        with self.assertRaisesRegex(ValueError, 'mismatched locale'):
            validate(self.folder)

    def test_icu_branch_bodies_are_left_to_flutter_generation(self):
        self.write('en', {'save': 'Save', 'count': '{count, plural, one{One} other{Many}} for {name}'})
        self.write('hi', {'save': 'सहेजें', 'count': '{name}: {count, plural, one{एक} other{कई}}'})
        self.assertEqual(validate(self.folder), {'en': 2, 'hi': 2})


if __name__ == '__main__':
    unittest.main()
