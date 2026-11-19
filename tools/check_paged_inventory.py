#!/usr/bin/env python3
"""Finite actual host-directory inventory gate; no app/native admission."""
from pathlib import Path
import datetime,hashlib,json,subprocess
from resource_job import inherited_lease_fd
ROOT=Path(__file__).resolve().parents[1]
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def main():
 lease=inherited_lease_fd();folder=ROOT/'.local/verification'/('paged-inventory-'+datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%SZ'));folder.mkdir(mode=0o700)
 java=ROOT/'.toolchains/jdk-21.0.13+9/Contents/Home/bin';coordinator=ROOT/'apps/docorg/android/app/src/debug/java/dev/docorg/docorg/storage/ExperimentalStorageCoordinator.java';proof=ROOT/'tools/storage-proof/PagedInventoryProof.java'
 sources=[coordinator,proof,Path(__file__)];state={'status':'RUNNING','scope':'JDK actual host directories, generated10000opaqueobjects; no Android/adoption/AEAD','inputs':{str(p.relative_to(ROOT)):sha(p) for p in sources},'steps':[]}
 def run(label,args,timeout=90):
  with (folder/(label+'.log')).open('w') as log:
   p=subprocess.Popen(list(map(str,args)),cwd=folder,stdout=log,stderr=subprocess.STDOUT,pass_fds=(lease,))
   try:rc=p.wait(timeout=timeout)
   except subprocess.TimeoutExpired:p.terminate();p.wait(timeout=5);rc=124
  state['steps'].append({'label':label,'command':list(map(str,args)),'exit':rc});print(label,rc,flush=True)
  if rc:print((folder/(label+'.log')).read_text()[-3500:],flush=True);raise RuntimeError(label)
 try:
  classes=folder/'classes';classes.mkdir();fixtures=folder/'fixtures';fixtures.mkdir()
  run('compile',[java/'javac','-J-Xmx96m','-d',classes,coordinator,proof])
  run('inventory',[java/'java','-Xmx96m','-XX:ActiveProcessorCount=2','-cp',classes,'PagedInventoryProof',fixtures])
  if 'PASS_PAGED_INVENTORY objects=10000 pages=79' not in (folder/'inventory.log').read_text():raise RuntimeError('Missing executed inventory')
  state['status']='PASS_HOST_ONLY'
 finally:
  state['source_unchanged']=state['inputs']=={str(p.relative_to(ROOT)):sha(p) for p in sources};(folder/'report.json').write_text(json.dumps(state,indent=2)+'\n');print(folder,flush=True)
if __name__=='__main__':main()
