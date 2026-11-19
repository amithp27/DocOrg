#!/usr/bin/env python3
"""Fresh SDK compile + actual pending-hint journal/Root host-shim proof.
No Android authentication, phone, app adoption or power-loss acceptance.
"""
from pathlib import Path
import datetime,hashlib,json,subprocess
from resource_job import inherited_lease_fd
ROOT=Path(__file__).resolve().parents[1]
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def main():
 lease=inherited_lease_fd();folder=ROOT/'.local/verification'/('pending-selection-'+datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%SZ'));folder.mkdir(mode=0o700)
 java=ROOT/'.toolchains/jdk-21.0.13+9/Contents/Home/bin';android=ROOT/'.toolchains/android-sdk/platforms/android-36/android.jar';flutter=ROOT/'.toolchains/flutter/bin/cache/artifacts/engine/android-arm64/flutter.jar';cache=ROOT/'.toolchains/gradle-cache/caches/modules-2/files-2.1'
 def jar(group,name,version):
  found=list((cache/group/name/version).glob('*/*.jar'))
  if len(found)!=1:raise RuntimeError('Expected cached compiler artifact '+name)
  return found[0]
 compiler=[jar('org.jetbrains.kotlin',n,'2.4.0') for n in ['kotlin-compiler-embeddable','kotlin-build-tools-api','kotlin-stdlib','kotlin-script-runtime','kotlin-daemon-embeddable']]+[jar('org.jetbrains.kotlin','kotlin-reflect','1.6.10'),jar('org.jetbrains.kotlinx','kotlinx-coroutines-core-jvm','1.8.0'),jar('org.jetbrains','annotations','23.0.0')]
 std=compiler[2];annotation=compiler[-1];lifecycle=jar('androidx.lifecycle','lifecycle-common','2.7.0');rjar=ROOT/'apps/docorg/build/app/intermediates/compile_r_class_jar/debug/generateDebugRFile/R.jar'
 source=ROOT/'apps/docorg/android/app/src/debug';keys=source/'java/dev/docorg/docorg/keys';coordinator=source/'java/dev/docorg/docorg/storage/ExperimentalStorageCoordinator.java';bridge=source/'kotlin/dev/docorg/docorg/ExperimentalRootKeyBridge.kt'
 strings=source/'kotlin/dev/docorg/docorg/DocSafeInterfaceStrings.kt'
 config=ROOT/'apps/docorg/build/app/generated/source/buildConfig/debug/dev/docorg/docorg/BuildConfig.java'
 sources=[coordinator,*[keys/n for n in ['ExperimentalLocalRootEnvelope.java','ExperimentalLocalRootPolicy.java','ExperimentalEnrollmentRegistry.java','ExperimentalWalletSelectionJournal.java','ExperimentalPendingWalletSelection.java','ExperimentalRetainedWalletStateReader.java']],config]
 proof=ROOT/'apps/docorg/android/app/src/test/java/dev/docorg/docorg/selection_host';base=ROOT/'tools/archive-channel-proof/stubs'
 retained=ROOT/'apps/docorg/android/app/src/test/java/dev/docorg/docorg/retained_host'
 fixtures=[*proof.rglob('*.java'),*retained.rglob('*.java'),*[base/n for n in ['android/os/Build.java','android/os/Looper.java','io/flutter/plugin/common/MethodChannel.java']]]
 extra=[ROOT/'tools/storage-proof'/n for n in ['PendingWalletSelectionProof.java','RootPendingSelectionProof.java']]
 fixtures+=extra
 inputs=[*sources,bridge,strings,*fixtures,*compiler,android,flutter,lifecycle,rjar,Path(__file__).resolve()];state={'status':'RUNNING','scope':'Fresh SDK36 Root/journal compile and actual host-files; Android/auth/codec are shims','inputs':{str(p.relative_to(ROOT)):sha(p) for p in inputs},'steps':[]}
 def run(name,args,timeout=120):
  with (folder/(name+'.log')).open('w') as out:
   p=subprocess.Popen(list(map(str,args)),cwd=folder,stdout=out,stderr=subprocess.STDOUT,pass_fds=(lease,))
   try:rc=p.wait(timeout=timeout)
   except subprocess.TimeoutExpired:
    p.terminate()
    try:p.wait(timeout=5)
    except subprocess.TimeoutExpired:p.kill();p.wait(timeout=5)
    rc=124
  state['steps'].append({'name':name,'command':list(map(str,args)),'exit':rc});print(name,rc,flush=True)
  if rc:print((folder/(name+'.log')).read_text()[-3500:]);raise RuntimeError(name)
 try:
  classes=folder/'classes';classes.mkdir();kotlin=folder/'kotlin';kotlin.mkdir();host=folder/'host';host.mkdir()
  run('java',[java/'javac','-J-Xmx96m','-source','17','-target','17','-cp',android,'-d',classes,*sources])
  run('kotlin',[java/'java','-Xmx384m','-XX:ActiveProcessorCount=2','-cp',':'.join(map(str,compiler)),'org.jetbrains.kotlin.cli.jvm.K2JVMCompiler','-no-stdlib','-no-reflect','-jvm-target','17','-classpath',':'.join(map(str,[android,flutter,classes,std,annotation,lifecycle,rjar])),'-d',kotlin,bridge,strings])
  cp=':'.join(map(str,[kotlin,classes,android,flutter,std,annotation,lifecycle,rjar]));run('host-compile',[java/'javac','-J-Xmx96m','-cp',cp,'-d',host,*fixtures])
  state['compiled_artifacts']={str(p.relative_to(folder)):sha(p) for p in folder.rglob('*.class')}
  run('host-proof',[java/'java','-Xmx96m','-XX:ActiveProcessorCount=2','-cp',str(host)+':'+cp,'RootPendingSelectionProof',folder])
  fixtures_dir=folder/'generated';fixtures_dir.mkdir()
  run('journal-proof',[java/'java','-Xmx96m','-cp',str(host)+':'+cp,'PendingWalletSelectionProof',fixtures_dir])
  for phase in ['pending_synced','pending_renamed','pending_readback']:
   directory=fixtures_dir/phase;directory.mkdir();(directory/'source.keep').write_bytes(bytes([42]))
   with (folder/('halt-'+phase+'.log')).open('w') as output:
    child=subprocess.Popen(list(map(str,[java/'java','-Xmx96m','-cp',str(host)+':'+cp,'PendingWalletSelectionProof',directory,'crash:'+phase])),stdout=output,stderr=subprocess.STDOUT,pass_fds=(lease,))
    try: code=child.wait(timeout=30)
    except subprocess.TimeoutExpired:
     child.kill();child.wait(timeout=5);raise
   state['steps'].append({'name':'halt-'+phase,'exit':code,'expected_exit':75})
   if code!=75:raise RuntimeError('Crash checkpoint not reached')
   run('restart-'+phase,[java/'java','-Xmx96m','-cp',str(host)+':'+cp,'PendingWalletSelectionProof',directory,
       'verify:old' if phase=='pending_synced' else 'verify:new'])
  state['artifacts_unchanged']=state['compiled_artifacts']=={str(p.relative_to(folder)):sha(p) for p in folder.rglob('*.class')};state['status']='PASS_HOST_ONLY'
 except BaseException:
  state['status']='FAIL';raise
 finally:
  state['source_unchanged']=state['inputs']=={str(p.relative_to(ROOT)):sha(p) for p in inputs}
  (folder/'report.json').write_text(json.dumps(state,indent=2)+'\n');print(folder,flush=True)
if __name__=='__main__':main()
