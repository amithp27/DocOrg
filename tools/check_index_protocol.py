#!/usr/bin/env python3
"""Finite portable native-index wire gate; no app/native admission."""
from pathlib import Path
import datetime,hashlib,json,subprocess,sys
from resource_job import inherited_lease_fd
ROOT=Path(__file__).resolve().parents[1]
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def main():
 mode=sys.argv[1:];
 if mode not in ([], ['--key'], ['--controller'], ['--selection'], ['--append'], ['--append-import'], ['--adoption'], ['--enrolled-selection']): raise SystemExit('Use --key, --controller, --selection, --append, --append-import, --adoption, --enrolled-selection, or no option')
 enrolled_selection=mode==['--enrolled-selection'];adoption=mode==['--adoption'];append_import=mode==['--append-import'];append=mode==['--append'];selection=mode==['--selection'];key=mode==['--key'];controller=mode==['--controller'];lease=inherited_lease_fd();folder=ROOT/'.local/verification'/(('enrolled-selection-' if enrolled_selection else 'wallet-adoption-' if adoption else 'paged-append-import-' if append_import else 'paged-append-' if append else 'wallet-selection-crypto-' if selection else 'index-controller-' if controller else 'index-key-' if key else 'index-protocol-')+datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%SZ'));folder.mkdir(mode=0o700)
 package=ROOT/('packages/vault_crypto' if key or controller or selection or append or append_import or adoption or enrolled_selection else 'packages/vault_core');files=[*package.joinpath('lib').rglob('*.dart'),*package.joinpath('test').rglob('*.dart'),Path(__file__)]
 if key or controller or selection or append or append_import or adoption or enrolled_selection:files+=list((ROOT/'packages/vault_core/lib').rglob('*.dart'))+list(package.joinpath('test').glob('*.html'))
 state={'status':'RUNNING','scope':'Portable codec vectors/malformed replies on VM/Chrome; no Android admission','inputs':{str(p.relative_to(ROOT)):sha(p) for p in files},'steps':[]}
 def run(label,args):
  with (folder/(label+'.log')).open('w') as log:
   p=subprocess.Popen(list(map(str,args)),cwd=package,stdout=log,stderr=subprocess.STDOUT,pass_fds=(lease,))
   try:rc=p.wait(timeout=120)
   except subprocess.TimeoutExpired:
    p.terminate()
    try:p.wait(timeout=5)
    except subprocess.TimeoutExpired:p.kill();p.wait(timeout=5)
    rc=124
  state['steps'].append({'label':label,'command':list(map(str,args)),'exit':rc});print(label,rc,flush=True)
  if rc:print((folder/(label+'.log')).read_text()[-3000:],flush=True);raise RuntimeError(label)
 try:
  run('analyze',[ROOT/'tools/dartw','analyze'])
  test='test/experimental_enrolled_selection_test.dart' if enrolled_selection else 'test/experimental_wallet_adoption_test.dart' if adoption else 'test/experimental_append_import_test.dart' if append_import else 'test/experimental_paged_append_test.dart' if append else 'test/experimental_wallet_selection_test.dart' if selection else 'test/experimental_persistent_index_controller_test.dart' if controller else 'test/experimental_persistent_index_session_test.dart' if key else 'test/experimental_persistent_index_test.dart'
  run('vm',[ROOT/'tools/dartw','test','--concurrency=1',test]);run('chrome',[ROOT/'tools/dartw','test','--platform','chrome','--concurrency=1',test]);state['status']='PASS'
 finally:
  state['source_unchanged']=state['inputs']=={str(p.relative_to(ROOT)):sha(p) for p in files};(folder/'report.json').write_text(json.dumps(state,indent=2)+'\n');print(folder,flush=True)
if __name__=='__main__':main()
