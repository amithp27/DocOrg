#!/usr/bin/env python3
"""Run a prebuilt unprivileged probe ONLY on the owned DocSafe emulator.
No compilation/emulator overlap, personal files, app keys or permission grants.
"""
from pathlib import Path
import argparse,subprocess,json,re,time,uuid,hashlib,shlex,sys,os
from resource_job import inherited_lease_fd
ROOT=Path(__file__).resolve().parents[1];lease=inherited_lease_fd();SDK=ROOT/'.toolchains/android-sdk';PACKAGE='dev.docsafe.externalprobe'
p=argparse.ArgumentParser(description=__doc__);p.add_argument('--serial',required=True);p.add_argument('--output',type=Path,required=True);args=p.parse_args()
dest=args.output.resolve()
if not dest.is_relative_to((ROOT/'.local/verification').resolve()) or dest.exists():raise RuntimeError('Use fresh owned evidence path')
if args.serial!='emulator-5580':raise RuntimeError('Only the owned DocSafe emulator is permitted')
def adb(*items,check=True):return subprocess.run([str(SDK/'platform-tools/adb'),'-s',args.serial,*items],capture_output=True,text=True,check=check,timeout=30,pass_fds=(lease,))
expected_avd=os.environ.get('DOCSAFE_TEST_AVD','docsafe-api35')
assert expected_avd=='docsafe-api35' or re.fullmatch(r'docsafe-workflow-[0-9a-f]{16}',expected_avd)
assert adb('emu','avd','name').stdout.splitlines()==[expected_avd,'OK']
assert adb('shell','getprop','ro.kernel.qemu').stdout.strip()=='1'
assert 'package:' in adb('shell','pm','path','dev.docorg.docorg').stdout
assert 'package:' not in adb('shell','pm','path',PACKAGE,check=False).stdout,'Existing probe preserved'
built=json.loads((ROOT/json.loads((ROOT/'.local/verification/workflow-validation-20261113/latest-external-build.json').read_text())['report']).read_text());apk=ROOT/built['apk']
assert apk.resolve().is_relative_to((ROOT/'.local/verification').resolve()) and apk.name=='externalprobe.apk'
assert built['status']=='PASS_BUILD_ONLY' and hashlib.sha256(apk.read_bytes()).hexdigest()==built['apk_sha256']
assert hashlib.sha256((ROOT/'tools/source-proof/ExternalAccessProbe.java').read_bytes()).hexdigest()==built['source_sha256']
owner=adb('shell','run-as','dev.docorg.docorg','pwd',check=False)
if owner.returncode:raise RuntimeError('Own-UID fixture prerequisite failed: '+owner.stderr.strip()[:500])
private_root=owner.stdout.strip();assert private_root in ['/data/user/0/dev.docorg.docorg','/data/data/dev.docorg.docorg']
nonce=uuid.uuid4().hex;private='no_backup/docsafe-adversarial-'+nonce;shared='cache/docsafe-share/'+nonce
files=[private+'/ciphertext.bin',shared+'/probe.bin'];canary='DOCSAFE-GENERATED-PRIVATE-CANARY-'+nonce;digest=hashlib.sha256(canary.encode()).hexdigest()
for name in [private,shared]:assert adb('shell','run-as','dev.docorg.docorg','test','-e',name,check=False).returncode==1
journal=dest.with_name(dest.stem+'-state.json')
if journal.exists() or journal.is_symlink():raise RuntimeError('Preserve previous ownership journal')
state={'status':'PREPARING','nonce':nonce,'private_fixture':private,'share_fixture':shared,'probe_installed':False};journal.write_text(json.dumps(state,indent=2)+'\n')
installed=False;result=None
try:
 command='set -e; umask 077; mkdir -p no_backup cache/docsafe-share; mkdir '+shlex.quote(private)+' '+shlex.quote(shared)+'; '+ '; '.join('printf %s '+shlex.quote(canary)+' > '+shlex.quote(name) for name in files)
 adb('shell','run-as','dev.docorg.docorg','sh','-c',shlex.quote(command))
 for name in files:assert adb('shell','run-as','dev.docorg.docorg','sha256sum',name).stdout.split()[0]==digest,'Target fixture missing'
 assert 'Success' in adb('install',str(apk)).stdout;installed=True;state.update(status='RUNNING',probe_installed=True);journal.write_text(json.dumps(state,indent=2)+'\n')
 adb('shell','am','start','-W','-n',PACKAGE+'/.ExternalAccessProbe','--es','runNonce',nonce)
 pid=adb('shell','pidof',PACKAGE).stdout.strip();assert pid.isdigit()
 found=None
 for _ in range(40):
  text=adb('logcat','--pid',pid,'-d','-s','DocSafeExternalProbe:I','-t','100').stdout
  matches=[line for line in text.splitlines() if 'PASS_EXTERNAL_APP' in line or 'FAIL_EXTERNAL_APP' in line]
  if matches:found=matches[-1];break
  time.sleep(.25)
 assert found and 'PASS_EXTERNAL_APP checks=14' in found,found or 'No executed probe result'
 result={'status':'PASS_EXTERNAL_APP_14','serial':args.serial,'checks':found,'permissions_requested':[],
   'target_fixture_verified_from_own_debug_uid':True,'fixture_pre_and_post_hash_verified':True,'probe_apk_sha256':built['apk_sha256'],'probe_source_sha256':built['source_sha256'],
   'scope':'Separate ordinary emulator UID; generated private canaries, not personal documents',
   'limits':['No real phone or hardware key extraction','No legitimate recipient grant/read-through','Traversal tried without a grant; scoped-grant traversal remains separate']}
finally:
 cleanup=True
 try:
  if installed:
   assert 'Success' in adb('uninstall',PACKAGE).stdout
   assert 'package:' not in adb('shell','pm','path',PACKAGE,check=False).stdout
  for name in files:
   exists=adb('shell','run-as','dev.docorg.docorg','test','-f',name,check=False)
   if exists.returncode==0:
    assert adb('shell','run-as','dev.docorg.docorg','sha256sum',name).stdout.split()[0]==digest,'Private canary changed'
    adb('shell','run-as','dev.docorg.docorg','rm',name)
   else:assert exists.returncode==1
  for name in [private,shared]:
   exists=adb('shell','run-as','dev.docorg.docorg','test','-d',name,check=False)
   if exists.returncode==0:adb('shell','run-as','dev.docorg.docorg','rmdir',name)
   else:assert exists.returncode==1
 except BaseException:cleanup=False;raise
 finally:
  state.update(status='CLEANED' if cleanup else 'CLEANUP_REQUIRED',probe_installed=not cleanup,cleanup_verified=cleanup);journal.write_text(json.dumps(state,indent=2)+'\n')
if result is not None:result['probe_uninstalled']=True;result['private_canaries_removed']=True;dest.write_text(json.dumps(result,indent=2)+'\n');print(found)
