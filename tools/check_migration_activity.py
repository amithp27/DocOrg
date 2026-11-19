#!/usr/bin/env python3
"""Fresh storage+Activity compilation and actual routing with host lifecycle shims."""
from pathlib import Path
import datetime,hashlib,json,subprocess,os
from resource_job import inherited_lease_fd
ROOT=Path(__file__).resolve().parents[1]
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def main():
 lease=inherited_lease_fd();out=ROOT/'.local/verification'/('migration-activity-'+datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%SZ'));out.mkdir(mode=0o700)
 java=ROOT/'.toolchains/jdk-21.0.13+9/Contents/Home/bin';src=ROOT/'apps/docorg/android/app/src/debug/java/dev/docorg/docorg/storage';tests=ROOT/'apps/docorg/android/app/src/test/java/dev/docorg/docorg/storage'
 sources=[src/n for n in ['ExperimentalStorageCoordinator.java','ExperimentalPreservationBridgeOwner.java','ExperimentalMigrationPair.java']]+[tests/n for n in ['PreservationBridgeOwnerProof.java','MigrationPairOwnerProof.java']]
 activity=ROOT/'apps/docorg/android/app/src/debug/kotlin/dev/docorg/docorg/CatalogBridgeProbeActivity.kt'
 stubRoot=ROOT/'tools/archive-channel-proof/stubs';shims=tests/'pair_host'
 fixture=[stubRoot/n for n in ['android/os/Handler.java','android/os/Looper.java','io/flutter/plugin/common/MethodCall.java']]+list(shims.rglob('*.java'))
 prior=ROOT/'.local/verification/native-preservation-candidate-20261118T153640Z/report.json'
 recipe=list(next(row['argv'] for row in json.loads(prior.read_text()) if row['name']=='kotlin'))
 originalcp=recipe[recipe.index('-classpath')+1].split(os.pathsep)
 borrowed=[]
 for name in originalcp[1:]+recipe[recipe.index('-cp')+1].split(os.pathsep):
  p=Path(name)
  if p.is_dir():borrowed+=list(p.rglob('*.class'))
  elif p.is_file():borrowed.append(p)
 for base in ['apps/docorg/build/app/tmp/kotlin-classes/debug','apps/docorg/build/app/intermediates/javac/debug/compileDebugJavaWithJavac/classes']:borrowed+=list((ROOT/base).rglob('*.class'))
 inputs=[*sources,activity,*fixture,*borrowed,prior,Path(__file__)];state={'status':'RUNNING','scope':'Fresh Activity/storage + borrowed unchanged compiled bridge dependencies; Android/IPC/lifecycle are HOST SHIMS','inputs':{str(p):sha(p) for p in inputs},'steps':[]}
 def run(label,args,timeout=120):
  with (out/(label+'.log')).open('w') as log:
   p=subprocess.Popen(list(map(str,args)),cwd=ROOT,stdout=log,stderr=subprocess.STDOUT,pass_fds=(lease,))
   try:rc=p.wait(timeout=timeout)
   except subprocess.TimeoutExpired:
    p.terminate()
    try:p.wait(timeout=5)
    except subprocess.TimeoutExpired:p.kill();p.wait(timeout=5)
    rc=124
  state['steps'].append({'label':label,'command':list(map(str,args)),'exit':rc});print(label,rc,flush=True)
  if rc:print((out/(label+'.log')).read_text()[-3500:],flush=True);raise RuntimeError(label)
 try:
  classes=out/'classes';classes.mkdir();kotlin=out/'kotlin';kotlin.mkdir();host=out/'host';host.mkdir()
  run('javac',[java/'javac','-J-Xmx96m','-d',classes,*sources])
  run('owner',[java/'java','-Xmx96m','-cp',classes,'dev.docorg.docorg.storage.PreservationBridgeOwnerProof'])
  run('pair',[java/'java','-Xmx96m','-cp',classes,'dev.docorg.docorg.storage.MigrationPairOwnerProof'])
  cp=[str(classes),*originalcp[1:]];recipe[recipe.index('-classpath')+1]=os.pathsep.join(cp);recipe[recipe.index('-d')+1]=str(kotlin);recipe[-1]=str(activity)
  run('kotlin',recipe)
  runtimeCp=[kotlin,classes,ROOT/'apps/docorg/build/app/tmp/kotlin-classes/debug',ROOT/'apps/docorg/build/app/intermediates/javac/debug/compileDebugJavaWithJavac/classes',*map(Path,cp[1:])]
  runtime=os.pathsep.join(map(str,runtimeCp))
  run('host-javac',[java/'javac','-J-Xmx96m','-cp',runtime,'-d',host,*fixture])
  state['artifacts_before_execution']={str(p.relative_to(out)):sha(p) for p in out.rglob('*.class')}
  run('activity',[java/'java','-Xmx96m','-cp',str(host)+os.pathsep+runtime,'CatalogMigrationPairProof'])
  state['artifacts_unchanged']=state['artifacts_before_execution']=={str(p.relative_to(out)):sha(p) for p in out.rglob('*.class')};state['status']='PASS_HOST_ONLY'
 finally:
  state['source_unchanged']=state['inputs']=={str(p):sha(p) for p in inputs};(out/'report.json').write_text(json.dumps(state,indent=2)+'\n');print(out,flush=True)
if __name__=='__main__':main()
