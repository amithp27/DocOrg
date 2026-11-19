#!/usr/bin/env python3
"""Finite real Gradle artifact refusal checks, under the shared resource lease."""
from pathlib import Path
import base64,datetime,hashlib,json,os,subprocess
from resource_job import inherited_lease_fd
ROOT=Path(__file__).resolve().parents[1]
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def main():
 lease=inherited_lease_fd();folder=ROOT/'.local/verification'/('index-app-guards-'+datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%SZ'));folder.mkdir(mode=0o700)
 receipt=ROOT/'apps/docorg/build/app/index-native-receipt.json';original=receipt.read_bytes();baseline=json.loads(original)
 inputs=[ROOT/'apps/docorg/android/app/build.gradle.kts',ROOT/'tools/stage_index_android.py',Path(__file__)]
 state={'status':'RUNNING','scope':'Actual debug Gradle artifact refusal checks; no device/app acceptance','inputs':{str(p.relative_to(ROOT)):sha(p) for p in inputs},'steps':[]}
 env=os.environ.copy();env.update(JAVA_HOME=str(ROOT/'.toolchains/jdk-21.0.13+9/Contents/Home'),ANDROID_HOME=str(ROOT/'.toolchains/android-sdk'),ANDROID_SDK_ROOT=str(ROOT/'.toolchains/android-sdk'),GRADLE_USER_HOME=str(ROOT/'.toolchains/gradle-cache'))
 values=['DOCSAFE_SOURCE_PILOT=true','DOCSAFE_PERSISTENT_INDEX_PILOT=true','DOCSAFE_ISOLATED_TEST_AUTH=true'];encoded=','.join(base64.b64encode(v.encode()).decode() for v in values)
 try:
  for name,key,task,expected in [('positive',None,':app:verifyExperimentalIndexMerged',None),('index-mismatch','index_sha256',':app:verifyExperimentalIndex','Staged index artifact differs'),('sodium-mismatch','sodium_sha256',':app:verifyExperimentalIndexMerged','Merged native index/dependency differs')]:
   data=dict(baseline)
   if key:data[key]='0'*64
   receipt.write_text(json.dumps(data))
   args=['./gradlew','--offline','--no-daemon','--max-workers=1','-Dorg.gradle.jvmargs=-Xmx512m -XX:MaxMetaspaceSize=256m -XX:ActiveProcessorCount=1',task,'-Pflutter.androidSdkRoot='+str(ROOT/'.toolchains/android-sdk'),'-Pflutter.installedNdkVersions=28.2.13676358','-Ptarget=lib/enrolled_wallet_main.dart','-Ptarget-platform=android-arm64','-Pdart-defines='+encoded]
   log=folder/(name+'.log')
   with log.open('w') as out:
    p=subprocess.Popen(args,cwd=ROOT/'apps/docorg/android',env=env,stdout=out,stderr=subprocess.STDOUT,pass_fds=(lease,))
    try:rc=p.wait(timeout=180)
    except subprocess.TimeoutExpired:
     p.terminate()
     try:p.wait(timeout=5)
     except subprocess.TimeoutExpired:p.kill();p.wait(timeout=5)
     raise
   ok=rc==0 if expected is None else rc!=0 and expected in log.read_text()
   state['steps'].append({'name':name,'exit':rc,'expected_refusal':expected,'passed':ok});print(name,ok,flush=True)
   if not ok: print(log.read_text()[-2200:]);raise RuntimeError(name)
  state['status']='PASS_BUILD_GUARDS_ONLY'
 finally:
  receipt.write_bytes(original);state['receipt_restored']=receipt.read_bytes()==original
  state['source_unchanged']=state['inputs']=={str(p.relative_to(ROOT)):sha(p) for p in inputs}
  (folder/'report.json').write_text(json.dumps(state,indent=2)+'\n');print(folder,flush=True)
if __name__=='__main__':main()
