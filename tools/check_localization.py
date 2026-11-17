#!/usr/bin/env python3
"""Generate and verify the language slice with one test worker.

Run from the repository root:
  python3 tools/resource_job.py -- python3 tools/check_localization.py [--search] [--planning] [--full] [--web]

Requires the inherited shared resource lease. Updates generated catalogs and
formats only the owned localization targets; never enables draft languages.
Evidence stays under ignored .local/verification. No phone, emulator or service.
"""
from pathlib import Path
import subprocess, os, sys, json, datetime, time, argparse
r = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(r / 'tools'))
from resource_job import inherited_lease_fd
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--search', action='store_true', help='Include portable index/controller and home-search checks')
parser.add_argument('--planning', action='store_true', help='Include trip planning/persistence/backup checks; with --full run all portable core and crypto tests')
parser.add_argument('--full', action='store_true', help='Run full app suite with bounded stress and responsive captures')
parser.add_argument('--web', action='store_true', help='Build and stage the local RAM-only UI review after passing checks')
args = parser.parse_args()
fd = inherited_lease_fd()
out = r / '.local/verification' / ('localization-' + datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%S%fZ'))
out.mkdir(parents=True)
config = '--packages=' + str(r / '.toolchains/flutter/packages/flutter_tools/.dart_tool/package_config.json')
jobs = [
 ('inventory', r, [str(r/'tools/dartw'), config, 'tools/localization_inventory.dart', str(out/'inventory.json')]),
 ('catalog', r, ['python3', 'tools/sync_localization_catalog.py', str(out/'inventory.json'), '--apply']),
 ('catalog-validation', r, ['python3', '-B', 'tools/validate_localization_catalogs.py']),
 ('native-strings', r, ['python3', 'tools/generate_native_localizations.py']),
 ('generate', r/'apps/docorg', [str(r/'tools/flutterw'), 'gen-l10n']),
 ('format', r, [str(r/'tools/dartw'), 'format', 'apps/docorg/lib/l10n', 'apps/docorg/lib/widgets/document_kind_label.dart', 'apps/docorg/lib/dev/enrolled_wallet_page.dart', 'apps/docorg/lib/widgets/action_card.dart', 'apps/docorg/lib/widgets/compact_timestamp.dart', 'apps/docorg/lib/widgets/document_search_toolbar.dart', 'apps/docorg/lib/widgets/wallet_add_menu.dart', 'apps/docorg/lib/dev/private_document_page.dart', 'apps/docorg/lib/dev/document_metadata_sheet.dart', 'apps/docorg/lib/dev/document_rename_sheet.dart', 'apps/docorg/lib/dev/enrolled_account_page.dart', 'apps/docorg/lib/dev/enrolled_trip_page.dart', 'apps/docorg/lib/dev/trip_document_picker.dart', 'apps/docorg/test/localization_foundation_test.dart', 'apps/docorg/test/localized_messages_test.dart', 'apps/docorg/test/document_kind_localization_test.dart', 'apps/docorg/test/document_metadata_sheet_test.dart']),
 ('generator-tests', r, ['python3', '-B', '-m', 'unittest', 'tools.tests.test_localization_catalog', 'tools.tests.test_localization_validation', 'tools.tests.test_native_localization']),
 ('analyze', r/'apps/docorg', [str(r/'tools/flutterw'), 'analyze', '--no-pub']),
 ('locale-regression', r/'apps/docorg', [str(r/'tools/flutterw'), 'test', '--no-pub', '--concurrency=1', 'test/localization_foundation_test.dart', 'test/localized_messages_test.dart', 'test/document_kind_localization_test.dart', 'test/offline_fonts_test.dart', 'test/enrolled_account_page_test.dart', 'test/preferences_workflow_test.dart', 'test/document_search_toolbar_test.dart', 'test/document_metadata_sheet_test.dart', 'test/enrolled_trip_page_test.dart', 'test/reminder_end_user_journeys_test.dart', 'test/nine_language_ui_test.dart', 'test/language_preferences_workflow_test.dart']),
]
if args.search:
 format_command=next(command for name,cwd,command in jobs if name=='format')
 format_command.extend([
  'packages/vault_core/lib/experimental_metadata_index.dart',
  'packages/vault_core/test/experimental_metadata_index_test.dart',
  'packages/vault_crypto/lib/experimental_wallet_controller.dart',
  'packages/vault_crypto/test/experimental_wallet_controller_test.dart',
  'apps/docorg/test/enrolled_wallet_page_test.dart',
 ])
 position=next(i for i,job in enumerate(jobs) if job[0]=='analyze')
 jobs[position:position]=[
  ('core-index', r/'packages/vault_core', [str(r/'tools/dartw'), 'test', '--concurrency=1', 'test/experimental_metadata_index_test.dart']),
  ('controller', r/'packages/vault_crypto', [str(r/'tools/dartw'), 'test', '--concurrency=1', 'test/experimental_wallet_controller_test.dart']),
 ]
 if not args.full:
  jobs[-1][2].append('test/enrolled_wallet_page_test.dart')
if args.planning:
 changed = subprocess.check_output(['git', 'diff', '--name-only'], cwd=r, text=True).splitlines()
 changed += subprocess.check_output(['git', 'ls-files', '--others', '--exclude-standard'], cwd=r, text=True).splitlines()
 next(command for name,cwd,command in jobs if name=='format').extend(p for p in changed if p.endswith('.dart'))
 position = next(i for i,job in enumerate(jobs) if job[0]=='analyze')
 core_tests = [] if args.full else ['test/experimental_trip_planning_test.dart', 'test/experimental_private_trips_test.dart', 'test/experimental_preferences_test.dart']
 crypto_tests = [] if args.full else ['test/experimental_document_reminder_crud_test.dart', 'test/experimental_private_trips_test.dart', 'test/experimental_preferences_catalog_test.dart', 'test/experimental_retained_backup_test.dart']
 jobs[position:position] = [
  ('core-planning', r/'packages/vault_core', [str(r/'tools/dartw'), 'test', '--concurrency=1', *core_tests]),
  ('crypto-planning', r/'packages/vault_crypto', [str(r/'tools/dartw'), 'test', '--concurrency=1', *crypto_tests]),
 ]
 if not args.full:
  jobs[-1][2].extend(['test/trip_planning_ui_test.dart', 'test/reminder_workflow_test.dart', 'test/restore_entry_test.dart', 'test/recovery_page_test.dart', 'test/ui_review_host_test.dart'])
if args.full:
 jobs[-1] = ('app-full', r/'apps/docorg', [str(r/'tools/flutterw'), 'test', '--no-pub', '--concurrency=1'])
if args.web:
 jobs.extend([
  ('web-build', r/'apps/docorg', [str(r/'tools/flutterw'), 'build', 'web', '--debug', '--no-pub', '--no-web-resources-cdn', '--csp', '-t', 'lib/ui_review_main.dart', '--output', 'build/web-ui-review']),
  ('web-stage', r, ['python3', 'tools/prepare_ui_review_web.py']),
 ])
env = os.environ.copy()
if args.full:
 env.update(DOCSAFE_LANGUAGE_RENDERS=str(out/'language-renders'), DOCSAFE_UI_STRESS='1', DOCSAFE_UI_STRESS_REPORT=str(out/'ui-stress.json'), DOCSAFE_LAYOUT_CAPTURE='1', DOCSAFE_LAYOUT_OUTPUT=str(out/'renders'), DOCSAFE_FONT_CAPTURE=str(out/'offline-fonts.png'))
# Bind observed checks to actual inputs, including draft/generated files.
import hashlib
source_files = []
for folder in ('apps/docorg/lib', 'apps/docorg/test', 'packages/vault_core/lib', 'packages/vault_crypto/lib', 'packages/vault_core/test', 'packages/vault_crypto/test'):
 source_files.extend((r/folder).rglob('*.dart'))
source_files.extend((r/'apps/docorg/lib/l10n/catalogs').glob('*.arb'))
source_files.extend((r/'apps/docorg/android/app/src/debug').rglob('*.kt'))
source_files.extend((r/'apps/docorg/android/app/src/debug/res').rglob('*.xml'))
source_files.extend(r/name for name in ('tools/generate_native_localizations.py', 'tools/localization_inventory.dart', 'tools/sync_localization_catalog.py'))
source_files.append(r/'tools/fixtures/ExperimentalReminderScheduleTest.java')
source_files.extend([r/'apps/docorg/l10n.yaml', r/'apps/docorg/pubspec.yaml', r/'apps/docorg/pubspec.lock', r/'apps/docorg/assets/fonts/manifest.json'])
def source_receipt(name):
 hashes={str(p.relative_to(r)):hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted(source_files) if p.is_file()}
 base=subprocess.check_output(['git','rev-parse','HEAD'],cwd=r,text=True).strip()
 (out/name).write_text(json.dumps({'base_commit':base,'sha256':hashes},indent=2))
source_receipt('inputs-before.json')
results=[]
for name,cwd,cmd in jobs:
 start=time.monotonic()
 with (out/(name+'.log')).open('w') as log:
  process=subprocess.run(cmd,cwd=cwd,stdout=log,stderr=subprocess.STDOUT,pass_fds=(fd,),env=env)
 results.append({'name':name,'command':cmd,'cwd':str(cwd),'exit':process.returncode,'seconds':time.monotonic()-start})
 (out/'report.json').write_text(json.dumps(results,indent=2))
 print(name,process.returncode,flush=True)
 if process.returncode:
  print((out/(name+'.log')).read_text()[-5000:],flush=True)
  break
source_receipt('inputs-after.json')
print(out,flush=True)
sys.exit(process.returncode)
