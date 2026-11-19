#!/usr/bin/env python3
"""Finite actual host-directory recovery-scale gate; no app/native admission."""
from pathlib import Path
import datetime,hashlib,json,subprocess
from resource_job import inherited_lease_fd
ROOT=Path(__file__).resolve().parents[1]
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def main():
 lease=inherited_lease_fd();folder=ROOT/'.local/verification'/('wallet-selection-'+datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%SZ'));folder.mkdir(mode=0o700)
 java=ROOT/'.toolchains/jdk-21.0.13+9/Contents/Home/bin';coordinator=ROOT/'apps/docorg/android/app/src/debug/java/dev/docorg/docorg/storage/ExperimentalStorageCoordinator.java';journal=ROOT/'apps/docorg/android/app/src/debug/java/dev/docorg/docorg/keys/ExperimentalWalletSelectionJournal.java';proof=ROOT/'tools/storage-proof/WalletSelectionProof.java'
 interop=ROOT/'tools/storage-proof/WalletSelectionInteropProof.java';emit=ROOT/'packages/vault_crypto/tool/wallet_selection_interop.dart'
 sources=[coordinator,journal,proof,interop,emit,ROOT/'packages/vault_crypto/lib/experimental_wallet_selection.dart',Path(__file__)];state={'status':'RUNNING','scope':'JDK native selection journal syntax/CAS; synthetic verification/sync faults, no MAC/Android/power-loss','inputs':{str(p.relative_to(ROOT)):sha(p) for p in sources},'steps':[]}
 def run(label,args,timeout=90,cwd=None):
  with (folder/(label+'.log')).open('w') as log:
   p=subprocess.Popen(list(map(str,args)),cwd=cwd or folder,stdout=log,stderr=subprocess.STDOUT,pass_fds=(lease,))
   try:rc=p.wait(timeout=timeout)
   except subprocess.TimeoutExpired:p.terminate();p.wait(timeout=5);rc=124
  state['steps'].append({'label':label,'command':list(map(str,args)),'exit':rc});print(label,rc,flush=True)
  if rc:print((folder/(label+'.log')).read_text()[-3500:],flush=True);raise RuntimeError(label)
 try:
  classes=folder/'classes';classes.mkdir();fixtures=folder/'fixtures';fixtures.mkdir()
  run('compile',[java/'javac','-J-Xmx96m','-d',classes,coordinator,journal,proof,interop])
  run('recovery',[java/'java','-Xmx96m','-XX:ActiveProcessorCount=2','-cp',classes,'WalletSelectionProof',fixtures])
  if 'PASS_WALLET_SELECTION_HOST' not in (folder/'recovery.log').read_text():raise RuntimeError('Missing executed recovery')
  for phase in ['object_chunk','object_synced','head_synced','head_renamed']:
   root=fixtures/('process-death-'+phase);root.mkdir()
   args=[java/'java','-Xmx96m','-XX:ActiveProcessorCount=2','-cp',classes,'WalletSelectionProof',root,'crash:'+phase]
   with (folder/('crash-'+phase+'.log')).open('w') as log:
    p=subprocess.Popen(list(map(str,args)),cwd=folder,stdout=log,stderr=subprocess.STDOUT,pass_fds=(lease,))
    try:rc=p.wait(timeout=30)
    except subprocess.TimeoutExpired:
     p.kill();p.wait(timeout=5);raise
   state['steps'].append({'label':'process-death-'+phase,'exit':rc,'expected_exit':75})
   if rc!=75:raise RuntimeError('Process-death checkpoint did not halt')
   run('restart-'+phase,[java/'java','-Xmx96m','-cp',classes,'WalletSelectionProof',root,'verify:new' if phase=='head_renamed' else 'verify:old'])
  run('portable-emit',[ROOT/'tools/dartw','run',emit,fixtures],cwd=ROOT/'packages/vault_crypto')
  run('interop',[java/'java','-Xmx96m','-cp',classes,'WalletSelectionInteropProof',fixtures])
  state['status']='PASS_HOST_ONLY' 
 finally:
  state['source_unchanged']=state['inputs']=={str(p.relative_to(ROOT)):sha(p) for p in sources};(folder/'report.json').write_text(json.dumps(state,indent=2)+'\n');print(folder,flush=True)
if __name__=='__main__':main()
