import json
from pathlib import Path
import tempfile
import unittest
import xml.etree.ElementTree as ET
from tools.generate_native_localizations import generate, MESSAGES

class NativeLocalizationTests(unittest.TestCase):
 def setUp(self):
  self.temp=tempfile.TemporaryDirectory(prefix='docsafe-native-language-',dir='/private/tmp')
  self.addCleanup(self.temp.cleanup)
  self.root=Path(self.temp.name)
  self.folder=self.root/'apps/docorg/lib/l10n/catalogs';self.folder.mkdir(parents=True)
  self.template={'@@locale':'en',**{f'key{i}':message for i,message in enumerate(MESSAGES.values())}}
  (self.folder/'app_en.arb').write_text(json.dumps(self.template))
 def test_missing_native_message_cannot_fall_back_to_english(self):
  (self.folder/'app_hi.arb').write_text(json.dumps({'@@locale':'hi'}))
  with self.assertRaises(ValueError):generate(self.root)
 def test_bad_locale_cannot_choose_another_resource_directory(self):
  catalog={**self.template,'@@locale':'../private'}
  (self.folder/'app_hi.arb').write_text(json.dumps(catalog))
  with self.assertRaises(ValueError):generate(self.root)
 def test_translations_preserve_android_literal_quoting_and_locale(self):
  catalog={'@@locale':'hi',**{k:'पाठ "नमूना" के साथ\' '+v for k,v in self.template.items() if not k.startswith('@')}}
  (self.folder/'app_hi.arb').write_text(json.dumps(catalog))
  generate(self.root)
  xml=ET.parse(self.root/'apps/docorg/android/app/src/debug/res/values-hi/docsafe_interface.xml').getroot()
  self.assertEqual(len(xml),len(MESSAGES))
  for i,node in enumerate(xml):
   self.assertIn('पाठ',node.text)
   self.assertIn('\\"',node.text)
   self.assertIn("\\'",node.text)
   self.assertEqual(node.get('formatted'),'false')
 def test_real_nine_catalogs_supply_every_native_label(self):
  root=Path(__file__).resolve().parents[2]
  catalogs=root/'apps/docorg/lib/l10n/catalogs'
  english=json.loads((catalogs/'app_en.arb').read_text())
  keys={v:k for k,v in english.items() if not k.startswith('@') and isinstance(v,str)}
  self.assertEqual(len(list(catalogs.glob('app_*.arb'))),9)
  for path in catalogs.glob('app_*.arb'):
   catalog=json.loads(path.read_text())
   for message in MESSAGES.values():self.assertTrue(catalog[keys[message]].strip())
