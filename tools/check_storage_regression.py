#!/usr/bin/env python3
"""Finite serial core/app VM regression after storage integration; no device/build."""
from pathlib import Path
import datetime,hashlib,json,subprocess,platform
from resource_job import inherited_lease_fd
ROOT=Path(__file__).resolve().parents[1]
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def main():
 lease=inherited_lease_fd();folder=ROOT/'.local/verification'/('storage-regression-'+datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%SZ'));folder.mkdir(mode=0o700)
 files=[]
 for base in ['packages/vault_crypto','packages/vault_core','apps/docorg']:
  for sub in ['lib','test']:files+=list((ROOT/base/sub).rglob('*.dart'))
 for suffix in ['*.java','*.kt']:files+=list((ROOT/'apps/docorg/android/app/src').rglob(suffix))
 files+=list((ROOT/'tools/storage-proof').glob('*.java'))
 files+=[Path(__file__)];state={'status':'RUNNING','scope':'Full VM core/app regressions; no native/phone/complete acceptance claim','environment':{'machine':platform.machine(),'macOS':platform.mac_ver()[0]},'inputs':{str(p.relative_to(ROOT)):sha(p) for p in files},'steps':[]}
 def run(label,cwd,args,timeout):
  with (folder/(label+'.log')).open('w') as log:
   p=subprocess.Popen(list(map(str,args)),cwd=cwd,stdout=log,stderr=subprocess.STDOUT,pass_fds=(lease,))
   try:rc=p.wait(timeout=timeout)
   except subprocess.TimeoutExpired:
    p.terminate()
    try:p.wait(timeout=5)
    except subprocess.TimeoutExpired:p.kill();p.wait(timeout=5)
    rc=124
  state['steps'].append({'label':label,'cwd':str(cwd),'command':list(map(str,args)),'exit':rc});print(label,rc,flush=True)
  if rc:print((folder/(label+'.log')).read_text()[-3500:],flush=True);raise RuntimeError(label)
 try:
  run('crypto-analyze',ROOT/'packages/vault_crypto',[ROOT/'tools/dartw','analyze'],120)
  run('app-analyze',ROOT/'apps/docorg',[ROOT/'tools/flutterw','analyze','--no-pub'],120)
  run('crypto',ROOT/'packages/vault_crypto',[ROOT/'tools/dartw','test','--concurrency=1','--reporter=expanded'],900)
  run('core',ROOT/'packages/vault_core',[ROOT/'tools/dartw','test','--concurrency=1','--reporter=expanded'],180)
  run('app',ROOT/'apps/docorg',[ROOT/'tools/flutterw','test','--no-pub','--concurrency=1','--reporter=expanded'],600)
  state['status']='PASS'
 finally:
  state['source_unchanged']=state['inputs']=={str(p.relative_to(ROOT)):sha(p) for p in files}
  (folder/'report.json').write_text(json.dumps(state,indent=2)+'\n');print(folder,flush=True)
if __name__=='__main__':main()
