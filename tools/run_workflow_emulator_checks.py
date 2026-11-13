#!/usr/bin/env python3
"""Current APK's generated component/ordinary-UID checks on owned read-only AVD.
Run under resource_job.py: lease remains held for the emulator's entire lifetime.
Never starts/resets/kills an unrelated emulator, uses a phone or approves auth.
"""
from pathlib import Path
import datetime,json,subprocess,os,sys,time,hashlib,uuid,shutil
from resource_job import inherited_lease_fd
import argparse
parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument('--camera-only',action='store_true',help='Run only the current camera permission/capture/cancel checks')
options=parser.parse_args()
ROOT=Path(__file__).resolve().parents[1]
lease=inherited_lease_fd()
SDK=ROOT.parent.parent/'tripmate/.toolchains/android-sdk'
ADB=ROOT/'.toolchains/android-sdk/platform-tools/adb'
SERIAL='emulator-5580';AVD='docsafe-workflow-'+uuid.uuid4().hex[:16]
folder=ROOT/'.local/verification/workflow-validation-20261113'/('emulator-'+datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%SZ'));folder.mkdir()
state={'status':'PREPARING','scope':'Owned read-only API35 emulator; generated canaries/component inputs; no hardware/phone acceptance','steps':[],'requested_guest_ram_mib':1024,'gpu':'off','display':'480x800'}
def save():
 (folder/'report.json').write_text(json.dumps(state,indent=2)+'\n')
 (folder.parent/'latest-emulator.json').write_text(json.dumps({'report':str((folder/'report.json').relative_to(ROOT)),'status':state['status']},indent=2)+'\n')
def run(cmd,check=True,timeout=30):return subprocess.run([str(x) for x in cmd],cwd=ROOT,capture_output=True,text=True,check=check,timeout=timeout,pass_fds=(lease,))
def adb(*args,check=True,timeout=30):return run([ADB,'-s',SERIAL,*args],check,timeout)
def sha(p):
 h=hashlib.sha256()
 with p.open('rb') as f:
  for chunk in iter(lambda:f.read(1048576),b''):h.update(chunk)
 return h.hexdigest()
# Verify tested candidate/source identity, and never overwrite an occupied serial.
build=json.loads((ROOT/'.local/verification/current-ux/latest-phone-build.json').read_text());apk=ROOT/build['artifact']
assert build['exit']==0 and sha(apk)==build['sha256']
source=json.loads((ROOT/build['report']).read_text())['sources'];assert all(sha(ROOT/name)==value for name,value in source.items())
state['apk_sha256']=build['sha256'];state['build_report']=build['report'];save()
if adb('get-state',check=False).returncode==0:raise RuntimeError('Reserved serial occupied; preserve it')
assert (SDK/'emulator/emulator').is_file()
assert shutil.disk_usage(ROOT).free > 3*1024**3,'Defer fresh AVD: preserve host disk reserve'
avd_home=folder/'avd-home';avd_home.mkdir();user_home=folder/'android-user';user_home.mkdir()
env=os.environ.copy();env.update(ANDROID_AVD_HOME=str(avd_home),ANDROID_EMULATOR_HOME=str(user_home),ANDROID_USER_HOME=str(user_home),ANDROID_HOME=str(SDK),ANDROID_SDK_ROOT=str(SDK),DOCSAFE_TEST_AVD=AVD,JAVA_HOME=str(ROOT/'.toolchains/jdk-21.0.13+9/Contents/Home'),JAVA_TOOL_OPTIONS='-Xmx192m -XX:ActiveProcessorCount=1')
# Create a brand-new disposable device, never reset or unlock the prior AVD.
manager=SDK/'cmdline-tools/21.0/bin/avdmanager'
with (folder/'create-avd.log').open('w') as output:
 created=subprocess.run([str(manager),'create','avd','--name',AVD,'--package','system-images;android-35;default;arm64-v8a','--path',str(avd_home/(AVD+'.avd')),'--device','pixel_6'],input='no\n',text=True,cwd=ROOT,env=env,stdout=output,stderr=subprocess.STDOUT,timeout=90,pass_fds=(lease,))
if created.returncode!=0:
 state.update(status='BLOCKED_AVD_CREATION',owned_emulator_joined=True,fresh_avd_removed=True);shutil.rmtree(avd_home);save();raise RuntimeError('Fresh AVD creation failed; no existing device changed')
config=avd_home/(AVD+'.avd')/'config.ini';text=config.read_text();values=dict(line.split('=',1) for line in text.splitlines() if '=' in line)
values.update({'hw.ramSize':'1024','hw.cpu.ncore':'1','hw.lcd.density':'240','hw.camera.back':'emulated','hw.camera.front':'emulated','hw.gpu.enabled':'no','hw.gpu.mode':'off','disk.dataPartition.size':'2G'})
config.write_text('\n'.join(k+'='+v for k,v in values.items())+'\n');(folder/'test-avd-config.ini').write_text(config.read_text())
state.update(avd=AVD,fresh_disposable_avd=True,prior_avd_untouched=True);save()
emulator=None
try:
 with (folder/'emulator.log').open('w') as output:
  emulator=subprocess.Popen([str(SDK/'emulator/emulator'),'-avd',AVD,'-port','5580','-read-only','-no-window','-no-audio','-no-boot-anim','-no-snapshot','-memory','1024','-cores','1','-skin','480x800','-dpi-device','240','-gpu','off'],cwd=ROOT,env=env,stdin=subprocess.DEVNULL,stdout=output,stderr=subprocess.STDOUT,start_new_session=True,pass_fds=(lease,))
 state.update(status='BOOTING',owned_pid=emulator.pid,read_only_avd=True);save()
 deadline=time.monotonic()+180
 while True:
  if emulator.poll() is not None:raise RuntimeError('Owned emulator exited while booting')
  boot=adb('shell','getprop','sys.boot_completed',check=False,timeout=10)
  if boot.returncode==0 and boot.stdout.strip()=='1':break
  if time.monotonic()>deadline:raise RuntimeError('Owned emulator boot deadline')
  time.sleep(1)
 assert adb('emu','avd','name').stdout.splitlines()==[AVD,'OK']
 assert adb('shell','getprop','ro.kernel.qemu').stdout.strip()=='1'
 assert adb('shell','getprop','ro.build.version.sdk').stdout.strip()=='35'
 assert adb('shell','getprop','ro.product.cpu.abi').stdout.strip()=='arm64-v8a'
 # The device template's 420dpi overrides -dpi-device. At 480px this made a
 # 183dp-wide display and clipped the platform permission dialog's buttons.
 # Verify the fresh owned AVD's intended 320dp width before any UI input.
 state['display_density']=adb('shell','wm','density').stdout.strip()
 assert state['display_density']=='Physical density: 240',state['display_density']
 state['fingerprint']=adb('shell','getprop','ro.build.fingerprint').stdout.strip();state['user_storage_states']=[line.strip() for line in adb('shell','dumpsys','user').stdout.splitlines() if 'RUNNING_' in line];state['status']='TESTING';save()
 # Dismiss only a positively identified non-credential swipe keyguard; never authenticate.
 policy=adb('shell','dumpsys','window','policy').stdout
 import re
 keyguard=policy.split('KeyguardServiceDelegate:',1)[-1]
 if re.search(r'\bshowing=true\b',keyguard) and re.search(r'\bsecure=false\b',keyguard):
  adb('shell','wm','dismiss-keyguard');state['nonsecure_swipe_dismissed']=True;save()
 assert 'Success' in adb('install','-r',str(apk),timeout=120).stdout
 installed=adb('shell','pm','path','dev.docorg.docorg').stdout.strip().removeprefix('package:')
 assert adb('shell','sha256sum',installed).stdout.split()[0]==build['sha256']
 # Separate UID attack needs neither a wallet key nor a hardware-auth bypass.
 jobs=[('external-app',[sys.executable,ROOT/'tools/probe_android_external_access.py','--serial',SERIAL,'--output',folder/'external-app.json']),
       ('native-source',[sys.executable,ROOT/'tools/probe_emulator_native.py','source']),
       ('native-view',[sys.executable,ROOT/'tools/probe_emulator_native.py','view']),
       *[(f'camera-{mode}',[sys.executable,ROOT/'tools/probe_emulator_camera.py',mode]) for mode in ['permission','capture','cancel','denied']]]
 if options.camera_only:
  jobs=[job for job in jobs if job[0].startswith('camera-')]
  state['scope']='Owned fresh API35 emulator; camera permissions/capture/cancel only; no phone/authentication or security-review acceptance'
 for name,cmd in jobs:
  pressure=run(['sysctl','-n','kern.memorystatus_vm_pressure_level']).stdout.strip()
  if pressure!='1':state.update(status='DEFERRED_MEMORY',next_step=name);save();break
  # Preserve former global component receipts before the existing probe updates them.
  receipt_name='docsafe-emulator-'+name+'.json'
  receipt=ROOT/'.local/verification'/receipt_name
  if receipt.exists(): (folder/('prior-'+name+'.json')).write_bytes(receipt.read_bytes())
  start=time.monotonic();print('START',name,flush=True)
  with (folder/(name+'.log')).open('w') as output:
   result=subprocess.run([str(x) for x in cmd],cwd=ROOT,env=env,stdout=output,stderr=subprocess.STDOUT,timeout=180,pass_fds=(lease,))
  if receipt.exists(): (folder/(name+'-receipt.json')).write_bytes(receipt.read_bytes())
  state['steps'].append({'name':name,'exit':result.returncode,'seconds':time.monotonic()-start});save();print('END',name,result.returncode,flush=True)
  if result.returncode:state['status']='FAIL';save();raise RuntimeError('Emulator check failed: '+name)
 else:state['status']='PASS_EMULATOR_COMPONENT_AND_UID_SCOPE';save()
except BaseException as error:
 state.update(status='FAIL',failure=type(error).__name__);save();raise
finally:
 if emulator is not None and emulator.poll() is None:
  emulator.terminate()
  try:emulator.wait(timeout=45)
  except subprocess.TimeoutExpired:emulator.kill();emulator.wait(timeout=15)
 state['owned_emulator_joined']=emulator is None or emulator.poll() is not None
 state['owned_emulator_exit']=None if emulator is None else emulator.returncode
 if state['owned_emulator_joined']:
  shutil.rmtree(avd_home);state['fresh_avd_removed']=True
 save()
print(folder,flush=True)
if state['status'] != 'PASS_EMULATOR_COMPONENT_AND_UID_SCOPE':
 raise SystemExit(3)  # A memory deferral is incomplete, never a successful gate.
