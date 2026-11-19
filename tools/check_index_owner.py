#!/usr/bin/env python3
"""SDK compilation of the private index client; no app/process-death admission."""
from pathlib import Path
import datetime,hashlib,json,subprocess
from resource_job import inherited_lease_fd
ROOT=Path(__file__).resolve().parents[1]
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def main():
 lease=inherited_lease_fd();folder=ROOT/'.local/verification'/('index-owner-'+datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%SZ'));folder.mkdir(mode=0o700)
 cache=ROOT/'.toolchains/gradle-cache/caches/modules-2/files-2.1'
 def jar(group,name,version):
  found=list((cache/group/name/version).glob('*/*.jar'))
  if len(found)!=1:raise RuntimeError('Expected exact cached compiler artifact: '+name)
  return found[0]
 compiler=[jar('org.jetbrains.kotlin',name,'2.4.0') for name in ['kotlin-compiler-embeddable','kotlin-build-tools-api','kotlin-stdlib','kotlin-script-runtime','kotlin-daemon-embeddable']]
 compiler += [jar('org.jetbrains.kotlin','kotlin-reflect','1.6.10'),jar('org.jetbrains.kotlinx','kotlinx-coroutines-core-jvm','1.8.0'),jar('org.jetbrains','annotations','23.0.0')]
 std=compiler[2];annotation=compiler[-1];java=ROOT/'.toolchains/jdk-21.0.13+9/Contents/Home/bin';android=ROOT/'.toolchains/android-sdk/platforms/android-36/android.jar'
 owner=ROOT/'apps/docorg/android/app/src/debug/kotlin/dev/docorg/docorg/IndexWorkerOwner.kt'
 bridge=owner.with_name('ExperimentalIndexBridge.kt');flutter=ROOT/'.toolchains/flutter/bin/cache/artifacts/engine/android-arm64/flutter.jar'
 sources=sorted((ROOT/'apps/docorg/android/app/src/debug/java/dev/docorg/docorg/index').glob('*.java'))
 proof=ROOT/'tools/index-owner-proof/IndexOwnerProof.kt';stubs=sorted((proof.parent/'stubs').rglob('*.java'))
 inputs=[owner,bridge,flutter,*sources,*stubs,proof,android,*compiler,Path(__file__)]
 state={'status':'RUNNING','scope':'SDK36 Java/Kotlin compile only; Binder/device NOT_RUN','inputs':{str(p.relative_to(ROOT)):sha(p) for p in inputs},'steps':[]}
 def run(label,args):
  with (folder/(label+'.log')).open('w') as log:
   p=subprocess.Popen(list(map(str,args)),cwd=folder,stdout=log,stderr=subprocess.STDOUT,pass_fds=(lease,))
   try:rc=p.wait(timeout=90)
   except subprocess.TimeoutExpired:
    p.terminate()
    try:p.wait(timeout=5)
    except subprocess.TimeoutExpired:p.kill();p.wait(timeout=5)
    rc=124
  state['steps'].append({'label':label,'command':list(map(str,args)),'exit':rc});print(label,rc,flush=True)
  if rc:print((folder/(label+'.log')).read_text()[-3500:],flush=True);raise RuntimeError(label)
 try:
  classes=folder/'classes';classes.mkdir();output=folder/'kotlin';output.mkdir()
  run('java',[java/'javac','-J-Xmx96m','-source','17','-target','17','-cp',android,'-d',classes,*sources])
  run('kotlin',[java/'java','-Xmx384m','-XX:ActiveProcessorCount=2','-cp',':'.join(map(str,compiler)),'org.jetbrains.kotlin.cli.jvm.K2JVMCompiler','-no-stdlib','-no-reflect','-jvm-target','17','-classpath',':'.join(map(str,[android,flutter,classes,std,annotation])),'-d',output,owner,bridge])
  host=folder/'host';host.mkdir()
  wire=ROOT/'apps/docorg/android/app/src/debug/java/dev/docorg/docorg/index/IndexWire.java'
  run('host-java',[java/'javac','-J-Xmx96m','-d',host,*stubs,wire])
  run('host-kotlin',[java/'java','-Xmx384m','-XX:ActiveProcessorCount=2','-cp',':'.join(map(str,compiler)),'org.jetbrains.kotlin.cli.jvm.K2JVMCompiler','-no-stdlib','-no-reflect','-jvm-target','17','-classpath',':'.join(map(str,[host,std,annotation])),'-d',host,owner,bridge,proof])
  state['artifacts_before_execution']={str(p.relative_to(folder)):sha(p) for p in folder.rglob('*.class')}
  (folder/'report.json').write_text(json.dumps(state,indent=2)+'\n')
  run('ownership-runtime',[java/'java','-Xmx96m','-XX:ActiveProcessorCount=2','-cp',':'.join(map(str,[host,std,annotation])),'dev.docorg.docorg.IndexOwnerProofKt'])
  if 'PASS_INDEX_OWNER cases=11' not in (folder/'ownership-runtime.log').read_text():raise RuntimeError('Missing owner result')
  if 'PASS_INDEX_BRIDGE cases=7' not in (folder/'ownership-runtime.log').read_text():raise RuntimeError('Missing bridge result')
  state['artifacts_unchanged']=state['artifacts_before_execution']=={str(p.relative_to(folder)):sha(p) for p in folder.rglob('*.class')}
  state['status']='SDK_COMPILED_HOST_VALIDATED_ONLY'
 finally:
  state['source_unchanged']=state['inputs']=={str(p.relative_to(ROOT)):sha(p) for p in inputs}
  (folder/'report.json').write_text(json.dumps(state,indent=2)+'\n');print(folder,flush=True)
if __name__=='__main__':main()
