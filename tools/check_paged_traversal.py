#!/usr/bin/env python3
"""Finite streaming-proof gate; all generated MemoryStore data, no app admission."""
from pathlib import Path
import datetime,hashlib,json,subprocess,sys,platform
from resource_job import inherited_lease_fd
ROOT=Path(__file__).resolve().parents[1]
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def main():
 lease=inherited_lease_fd();recovery=sys.argv[1:]==['--recovery'];history=sys.argv[1:]==['--history'];mutation=sys.argv[1:]==['--mutation'];backup=sys.argv[1:]==['--backup'];intake=sys.argv[1:]==['--intake'];metadata=sys.argv[1:]==['--metadata'];creation=sys.argv[1:]==['--creation'];memo=sys.argv[1:]==['--memo'];benchmark=sys.argv[1:]==['--benchmark'];folder=ROOT/'.local/verification'/(('paged-recovery-directory-' if recovery else 'paged-history-budget-' if history else 'paged-history-benchmark-' if benchmark else 'paged-memo-' if memo else 'paged-creation-' if creation else 'paged-metadata-streaming-' if metadata else 'paged-intake-streaming-' if intake else 'paged-backup-streaming-' if backup else 'paged-directory-mutation-' if mutation else 'paged-traversal-')+datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%SZ'));folder.mkdir(mode=0o700)
 package=ROOT/'packages/vault_crypto';inputs=[*package.joinpath('lib').rglob('*.dart'),*package.joinpath('test').rglob('*.dart'),*package.joinpath('benchmark').rglob('*.dart'),Path(__file__)]
 state={'status':'RUNNING','scope':'Complete streaming proof, generated memory provider; native/app NOT_RUN','environment':{'machine':platform.machine(),'macOS':platform.mac_ver()[0],'test_workers':1},'inputs':{str(p.relative_to(ROOT)):sha(p) for p in inputs},'steps':[]}
 def run(label,args,timeout=300):
  with (folder/(label+'.log')).open('w') as log:
   p=subprocess.Popen(list(map(str,args)),cwd=package,stdout=log,stderr=subprocess.STDOUT,pass_fds=(lease,))
   try:rc=p.wait(timeout=timeout)
   except subprocess.TimeoutExpired:
    p.terminate()
    try:p.wait(timeout=5)
    except subprocess.TimeoutExpired:p.kill();p.wait(timeout=5)
    rc=124
  state['steps'].append({'label':label,'command':list(map(str,args)),'exit':rc});print(label,rc,flush=True)
  if rc:print((folder/(label+'.log')).read_text()[-4000:],flush=True);raise RuntimeError(label)
 try:
  run('analyze',[ROOT/'tools/dartw','analyze'])
  tests=['test/experimental_paged_traversal_test.dart','test/experimental_paged_read_directory_test.dart','test/experimental_paged_snapshot_test.dart','test/experimental_paged_migration_test.dart']
  if recovery:tests=['test/experimental_enrolled_paged_session_test.dart','test/experimental_paged_read_directory_test.dart','test/experimental_paged_assets_test.dart','test/experimental_original_document_copy_test.dart']
  if history:tests=['test/experimental_paged_migration_test.dart','test/experimental_paged_wallet_read_test.dart']
  if memo:tests=['test/experimental_paged_traversal_memo_test.dart','test/experimental_paged_traversal_test.dart','test/experimental_paged_read_directory_test.dart','test/experimental_paged_snapshot_test.dart','test/experimental_paged_migration_test.dart']
  if benchmark:tests=['benchmark/history_verification_test.dart']
  if creation:tests=['test/experimental_wallet_creation_test.dart','test/experimental_paged_metadata_edges_test.dart']
  if mutation:tests=['test/experimental_paged_directory_mutation_test.dart']
  if metadata:tests=['test/experimental_paged_wallet_read_test.dart','test/experimental_wallet_documents_test.dart','test/experimental_paged_document_import_test.dart','test/experimental_paged_branch_mutation_test.dart']
  if intake:tests=['test/experimental_paged_document_import_test.dart','test/experimental_paged_directory_mutation_test.dart','test/experimental_paged_read_directory_test.dart']
  if backup:tests=['test/experimental_paged_backup_test.dart','test/experimental_paged_migration_test.dart','test/experimental_paged_traversal_test.dart']
  run('vm',(['/usr/bin/time','-l'] if benchmark else [])+[ROOT/'tools/dartw','test','--concurrency=1',*tests])
  if benchmark:
   lines=[line for line in (folder/'vm.log').read_text().splitlines() if line.startswith('TRAVERSAL_EXPERIMENT ')]
   if len(lines)!=1:raise RuntimeError('Missing/duplicate experiment result')
   state['experiment']=json.loads(lines[0].split(' ',1)[1])
   print('median_ratio',state['experiment']['median_ratio'],'target',state['experiment']['target_20_percent'],flush=True)
  if not benchmark:run('chrome',[ROOT/'tools/dartw','test','--platform','chrome','--concurrency=1',*tests])
  state['status']='PASS'
 finally:
  state['source_unchanged']=state['inputs']=={str(p.relative_to(ROOT)):sha(p) for p in inputs}
  (folder/'report.json').write_text(json.dumps(state,indent=2)+'\n');print(folder,flush=True)
if __name__=='__main__':main()
