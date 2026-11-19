#!/usr/bin/env python3
"""Finite integrated Core VM/Chrome gate; PRIMARY under resource_job.py only."""
from pathlib import Path
import datetime, hashlib, json, subprocess, signal, os
from resource_job import inherited_lease_fd
ROOT=Path(__file__).resolve().parents[1]
def main():
 lease=inherited_lease_fd(); package=ROOT/'packages/vault_crypto'
 folder=ROOT/'.local/verification'/('paged-integration-'+datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%SZ'));folder.mkdir(mode=0o700)
 inputs=[*package.joinpath('lib').rglob('*.dart'),*package.joinpath('test').rglob('*.dart'),Path(__file__)]
 def hashes():return {str(p.relative_to(ROOT)):hashlib.sha256(p.read_bytes()).hexdigest() for p in inputs}
 state={'status':'RUNNING','scope':__doc__,'inputs':hashes(),'steps':[]}
 tests=['experimental_paged_traversal_leaf_memo_test','experimental_paged_traversal_test','experimental_paged_traversal_memo_test','experimental_pending_wallet_selection_test','experimental_preference_controller_test','experimental_enrolled_preference_test','experimental_import_projection_test','experimental_packed_layout_test','experimental_packed_device_enrollment_test','experimental_wallet_preference_test','experimental_paged_append_test','experimental_append_import_test']
 def run(label,args):
  with (folder/(label+'.log')).open('w') as log:
   p=subprocess.Popen([str(ROOT/'tools/dartw'),*args],cwd=package,stdout=log,stderr=subprocess.STDOUT,pass_fds=(lease,),start_new_session=True)
   try:rc=p.wait(timeout=180)
   except subprocess.TimeoutExpired:
    os.killpg(p.pid,signal.SIGTERM)
    try:p.wait(timeout=8)
    except subprocess.TimeoutExpired:os.killpg(p.pid,signal.SIGKILL);p.wait(timeout=5)
    rc=124
  # Actual process-group absence, including any browser/compiler children.
  try:os.killpg(p.pid,0);closed=False
  except ProcessLookupError:closed=True
  state['steps'].append({'label':label,'exit':rc,'group_closed':closed,'command':args})
  print(label,rc,'group_closed',closed,flush=True)
  if rc or not closed:
   print((folder/(label+'.log')).read_text()[-3500:],flush=True);raise RuntimeError(label)
 try:
  run('analyze',['analyze'])
  run('vm',['test','--concurrency=1','--reporter=expanded',*[f'test/{t}.dart' for t in tests]])
  run('chrome',['test','--platform','chrome','--concurrency=1','--reporter=expanded',*[f'test/{t}.dart' for t in tests]])
  state['status']='PASS'
 finally:
  state['source_unchanged']=state['inputs']==hashes();(folder/'report.json').write_text(json.dumps(state,indent=2)+'\n');print(folder,flush=True)
if __name__=='__main__':main()
