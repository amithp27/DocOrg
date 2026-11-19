#!/usr/bin/env python3
"""Compile Android worker against SDK36; execute bounded host ownership races.
Host stubs exercise actual service code, not Binder/Android process behavior.
"""
from pathlib import Path
import datetime,hashlib,json,subprocess
from resource_job import inherited_lease_fd
ROOT=Path(__file__).resolve().parents[1]
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def main():
 lease=inherited_lease_fd();folder=ROOT/'.local/verification'/('index-service-'+datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%SZ'));folder.mkdir(mode=0o700)
 sources=sorted((ROOT/'apps/docorg/android/app/src/debug/java/dev/docorg/docorg/index').glob('*.java'))
 proof=ROOT/'tools/index-engine-proof/IndexServiceOwnershipProof.java';stubs=sorted((proof.parent/'stubs').rglob('*.java'));inputs=[*sources,*stubs,proof,Path(__file__)]
 state={'status':'RUNNING','scope':'SDK compilation and host ownership only; native Binder NOT_RUN','inputs':{str(p.relative_to(ROOT)):sha(p) for p in inputs},'steps':[]}
 java=ROOT/'.toolchains/jdk-21.0.13+9/Contents/Home/bin'
 def run(label,args):
  with (folder/(label+'.log')).open('w') as log:
   p=subprocess.Popen(list(map(str,args)),cwd=folder,stdout=log,stderr=subprocess.STDOUT,pass_fds=(lease,))
   try:rc=p.wait(timeout=60)
   except subprocess.TimeoutExpired:
    p.terminate()
    try:p.wait(timeout=5)
    except subprocess.TimeoutExpired:p.kill();p.wait(timeout=5)
    rc=124
  state['steps'].append({'label':label,'exit':rc,'command':list(map(str,args))});print(label,rc,flush=True)
  if rc:print((folder/(label+'.log')).read_text()[-3500:],flush=True);raise RuntimeError(label)
 try:
  android=ROOT/'.toolchains/android-sdk/platforms/android-36/android.jar';state['android_sha256']=sha(android)
  android_classes=folder/'android';android_classes.mkdir();host=folder/'host';host.mkdir()
  run('sdk36-compile',[java/'javac','-J-Xmx96m','-source','17','-target','17','-cp',android,'-d',android_classes,*sources])
  run('host-compile',[java/'javac','-J-Xmx96m','-d',host,*stubs,*sources,proof])
  state['artifacts_before_execution']={str(p.relative_to(host)):sha(p) for p in host.rglob('*.class')}
  (folder/'report.json').write_text(json.dumps(state,indent=2)+'\n')
  run('ownership-races',[java/'java','-Xmx96m','-XX:ActiveProcessorCount=2','-cp',host,'dev.docorg.docorg.index.IndexServiceOwnershipProof'])
  if 'PASS_INDEX_SERVICE_OWNERSHIP' not in (folder/'ownership-races.log').read_text():raise RuntimeError('Missing marker')
  state['status']='PASS'
 finally:
  state['source_unchanged']=state['inputs']=={str(p.relative_to(ROOT)):sha(p) for p in inputs}
  (folder/'report.json').write_text(json.dumps(state,indent=2)+'\n');print(folder,flush=True)
if __name__=='__main__':main()
