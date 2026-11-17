#!/usr/bin/env python3
"""Generate Android app-owned auth/notification/camera labels from the same ARB catalog.
No saved values, filesystem names, exception codes or OS-owned text are translated.
"""
from pathlib import Path
import json
import xml.etree.ElementTree as ET

MESSAGES = {
 'docsafe_camera_preparing': 'Preparing camera…',
 'docsafe_camera_permission': 'Allow camera access to take a photo, or return and select a file.',
 'docsafe_camera_instruction': 'Capture a clear, well-lit document',
 'docsafe_camera_unavailable': 'Camera unavailable. Return and select a file.',
 'docsafe_camera_cleanup': 'Capture cleanup is pending. Return before retrying.',
 'docsafe_camera_prepare_failed': 'Capture could not be prepared. Please try again.',
 'docsafe_camera_failed': 'Photo was not captured. Please try again.',
 'docsafe_camera_cancel': 'Cancel',
 'docsafe_camera_switch': 'Switch',
 'docsafe_camera_capture': 'Capture',
 'docsafe_vault_protect': 'Protect test vault',
 'docsafe_vault_unlock': 'Unlock test vault',
 'docsafe_vault_subtitle': 'DocSafe · generated data only',
 'docsafe_reminder_channel': 'Private reminders',
 'docsafe_reminder_message': 'You have a private reminder. Open DocSafe to review it.',
}

def generate(root):
 folder = root/'apps/docorg/lib/l10n/catalogs'
 template = json.loads((folder/'app_en.arb').read_text())
 keys = {value:key for key,value in template.items() if not key.startswith('@') and isinstance(value,str)}
 outputs = []
 for catalog_path in sorted(folder.glob('app_*.arb')):
  catalog = json.loads(catalog_path.read_text())
  code = catalog['@@locale']
  if code not in {'en','hi','ml','ta','kn','as','bn','gu','ur'} or catalog_path.stem != 'app_'+code:
   raise ValueError('Unexpected native locale')
  for message in MESSAGES.values():
   if not isinstance(catalog.get(keys[message]), str) or not catalog[keys[message]].strip():
    raise ValueError('Missing native translation: '+code)
  parent = root/'apps/docorg/android/app/src/debug/res'/('values' if code=='en' else 'values-'+code)
  parent.mkdir(parents=True,exist_ok=True)
  resource = ET.Element('resources')
  for name,message in MESSAGES.items():
   value = catalog[keys[message]]
   ET.SubElement(resource,'string',name=name,formatted='false').text = value.replace('\\','\\\\').replace("'", "\\'").replace('"','\\"')
  ET.indent(resource,space='    ')
  path = parent/'docsafe_interface.xml'
  ET.ElementTree(resource).write(path,encoding='utf-8',xml_declaration=True)
  outputs.append(str(path.relative_to(root)))
 return outputs

if __name__=='__main__':
 for path in generate(Path(__file__).resolve().parents[1]):print(path)
