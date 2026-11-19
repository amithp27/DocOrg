#!/usr/bin/env python3
"""Finite paged preservation adapter/portable gate. No physical acceptance."""
from pathlib import Path
import datetime,hashlib,json,subprocess
from resource_job import inherited_lease_fd
ROOT=Path(__file__).resolve().parents[1]
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def main():
 lease=inherited_lease_fd();folder=ROOT/'.local/verification'/('preservation-paging-'+datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%SZ'));folder.mkdir(mode=0o700)
 files=[]
 for base in ['packages/vault_crypto','packages/vault_core','apps/docorg']:
  for sub in ['lib','test']:files+=list((ROOT/base/sub).rglob('*.dart'))
 files+=list((ROOT/'apps/docorg/android/app/src').rglob('*.java'))+list((ROOT/'apps/docorg/android/app/src').rglob('*.kt'))+[Path(__file__)]
 state={'status':'RUNNING','scope':'Portable/mocked channel/native Java host; actual Android migration NOT_RUN','inputs':{str(p.relative_to(ROOT)):sha(p) for p in files},'steps':[]}
 def run(label,cwd,args,timeout=180):
  with (folder/(label+'.log')).open('w') as log:
   p=subprocess.Popen(list(map(str,args)),cwd=cwd,stdout=log,stderr=subprocess.STDOUT,pass_fds=(lease,))
   try:rc=p.wait(timeout=timeout)
   except subprocess.TimeoutExpired:
    p.terminate()
    try:p.wait(timeout=5)
    except subprocess.TimeoutExpired:p.kill();p.wait(timeout=5)
    rc=124
  state['steps'].append({'label':label,'command':list(map(str,args)),'exit':rc});print(label,rc,flush=True)
  if rc:print((folder/(label+'.log')).read_text()[-4000:],flush=True);raise RuntimeError(label)
 try:
  run('crypto-analyze',ROOT/'packages/vault_crypto',[ROOT/'tools/dartw','analyze'])
  run('app-analyze',ROOT/'apps/docorg',[ROOT/'tools/flutterw','analyze','--no-pub'])
  tests=['test/experimental_preservation_copy_test.dart','test/experimental_paged_migration_test.dart','test/experimental_owned_archive_host_test.dart']
  run('vm',ROOT/'packages/vault_crypto',[ROOT/'tools/dartw','test','--concurrency=1',*tests])
  run('chrome',ROOT/'packages/vault_crypto',[ROOT/'tools/dartw','test','--platform','chrome','--concurrency=1',*tests[:2]])
  run('flutter',ROOT/'apps/docorg',[ROOT/'tools/flutterw','test','--no-pub','--concurrency=1','test/android_ciphertext_store_test.dart','test/android_migration_pair_test.dart'])
  java=ROOT/'.toolchains/jdk-21.0.13+9/Contents/Home/bin';classes=folder/'classes';classes.mkdir()
  base=ROOT/'apps/docorg/android/app/src/debug/java/dev/docorg/docorg/storage'
  proof=ROOT/'apps/docorg/android/app/src/test/java/dev/docorg/docorg/storage/PreservationBridgeOwnerProof.java'
  run('java',ROOT,[java/'javac','-J-Xmx96m','-d',classes,base/'ExperimentalStorageCoordinator.java',base/'ExperimentalPreservationBridgeOwner.java',proof])
  run('owner',ROOT,[java/'java','-Xmx96m','-XX:ActiveProcessorCount=2','-cp',classes,'dev.docorg.docorg.storage.PreservationBridgeOwnerProof'])
  state['status']='PASS'
 finally:
  state['source_unchanged']=state['inputs']=={str(p.relative_to(ROOT)):sha(p) for p in files};(folder/'report.json').write_text(json.dumps(state,indent=2)+'\n');print(folder,flush=True)
if __name__=='__main__':main()
