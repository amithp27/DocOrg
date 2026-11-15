"""Generator boundaries: only marked UI text, stable keys, no locale promotion."""
import json
from pathlib import Path
import tempfile
import unittest

from tools.sync_localization_catalog import sync


class CatalogTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix='docsafe-catalog-', dir='/private/tmp')
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.folder = self.root / 'apps/docorg/lib/l10n/catalogs'
        self.folder.mkdir(parents=True)
        self.english = self.folder / 'app_en.arb'
        self.english.write_text(json.dumps({'@@locale': 'en', 'stableSave': 'Save', '@stableSave': {'description': 'Keep this existing key'}}))
        self.translation = self.folder / 'app_hi.arb'
        self.translation.write_text('{"@@locale":"hi","stableSave":"सहेजें"}')

    def test_dry_run_never_writes(self):
        before = self.english.read_bytes()
        sync(self.root, [{'role': 'explicit', 'strings': ['Renewal reminder']}])
        self.assertEqual(self.english.read_bytes(), before)
        self.assertFalse((self.folder.parent / 'message_lookup.dart').exists())

    def test_apply_preserves_existing_keys_and_other_language_files(self):
        translated = self.translation.read_bytes()
        sync(self.root, [{'role': 'explicit', 'strings': ['Save', 'Reminder enabled']}, {'role': 'text-review', 'strings': ['Fictional user name']}], apply=True)
        catalog = json.loads(self.english.read_text())
        self.assertEqual(catalog['stableSave'], 'Save')
        self.assertNotIn('Fictional user name', catalog.values())
        self.assertEqual(self.translation.read_bytes(), translated)
        self.assertEqual(catalog['@@locale'], 'en')
        self.assertIn('strings.stableSave', (self.folder.parent / 'message_lookup.dart').read_text())

    def test_punctuation_collisions_do_not_drop_messages(self):
        rows = [{'role': 'explicit', 'strings': ['Ready?', 'Ready!', 'Ready.']}]
        sync(self.root, rows, apply=True)
        first = self.english.read_bytes()
        catalog = json.loads(first)
        for message in rows[0]['strings']:
            self.assertEqual(list(catalog.values()).count(message), 1)
        sync(self.root, rows, apply=True)
        self.assertEqual(self.english.read_bytes(), first)

    def test_dart_literals_escape_interpolation_quotes_and_newlines(self):
        text = 'A "quoted" label costs $5\nSecond line'
        sync(self.root, [{'role': 'explicit', 'strings': [text]}], apply=True)
        lookup = (self.folder.parent / 'message_lookup.dart').read_text()
        self.assertIn(r'\$5', lookup)
        self.assertIn(r'\"quoted\"', lookup)
        self.assertIn(r'\nSecond line', lookup)
        self.assertIn(text, json.loads(self.english.read_text()).values())

    def test_typed_messages_remain_in_catalog_without_flat_lookup(self):
        catalog = json.loads(self.english.read_text())
        catalog.update({'fileCount': '{count} files', '@fileCount': {'placeholders': {'count': {'type': 'int'}}}})
        self.english.write_text(json.dumps(catalog))
        sync(self.root, [], apply=True)
        self.assertEqual(json.loads(self.english.read_text())['fileCount'], '{count} files')
        self.assertNotIn('strings.fileCount', (self.folder.parent / 'message_lookup.dart').read_text())


if __name__ == '__main__':
    unittest.main()
