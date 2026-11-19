#!/usr/bin/env python3
"""Real host JVM/JNI encrypted metadata gate; no app/device/source admission."""
from pathlib import Path
import datetime,hashlib,json,subprocess
from resource_job import inherited_lease_fd
from build_sqlcipher_android_reference import HOST,HEADER_SHA,AMALGAMATION_SHA
from probe_sqlcipher_commoncrypto import FLAGS
ROOT=Path(__file__).resolve().parents[1]
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def main():
 lease=inherited_lease_fd();folder=ROOT/'.local/verification'/('index-jni-'+datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%SZ'));folder.mkdir(mode=0o700)
 native=ROOT/'apps/docorg/android/app/src/debug/jni/index'
 java=ROOT/'.toolchains/jdk-21.0.13+9/Contents/Home'
 java_source=ROOT/'apps/docorg/android/app/src/debug/java/dev/docorg/docorg/index/NativeIndex.java'
 proof=ROOT/'tools/index-engine-proof/NativeIndexProof.java'
 inputs=[native/'docsafe_index.h',native/'docsafe_index.c',native/'docsafe_index_jni.c',java_source,proof,Path(__file__)]
 state={'status':'RUNNING','scope':'Real host JNI/generated metadata; no Android/Keystore/service/app claim','inputs':{str(p.relative_to(ROOT)):sha(p) for p in inputs},'steps':[]}
 def run(label,args,timeout=120):
  args=list(map(str,args))
  with (folder/(label+'.log')).open('w') as log:
   p=subprocess.Popen(args,cwd=folder,stdout=log,stderr=subprocess.STDOUT,pass_fds=(lease,))
   try:rc=p.wait(timeout=timeout)
   except subprocess.TimeoutExpired:
    p.terminate()
    try:p.wait(timeout=5)
    except subprocess.TimeoutExpired:p.kill();p.wait(timeout=5)
    rc=124
  state['steps'].append({'label':label,'command':args,'cwd':str(folder),'exit':rc});(folder/'report.json').write_text(json.dumps(state,indent=2)+'\n');print(label,rc,flush=True)
  if rc:print((folder/(label+'.log')).read_text()[-4500:],flush=True);raise RuntimeError('JNI gate failed: '+label)
 try:
  if sha(HOST/'sqlite3.h')!=HEADER_SHA or sha(HOST/'sqlite3.c')!=AMALGAMATION_SHA:raise RuntimeError('Pinned SQLCipher differs')
  sdk=subprocess.check_output(['/usr/bin/xcrun','--sdk','macosx','--show-sdk-path'],text=True).strip()
  sqlflags=[v for v in FLAGS if v!='-O0']+['-O1','-fPIC','-isysroot',sdk,'-I',str(HOST)]
  run('sqlcipher-compile',['/usr/bin/clang',*sqlflags,'-c',HOST/'sqlite3.c','-o',folder/'sqlcipher.o'])
  common=['-O1','-fPIC','-std=c11','-D_DARWIN_C_SOURCE=1','-DSQLITE_HAS_CODEC','-Wall','-Wextra','-Werror','-I',native,'-I',HOST]
  run('engine-compile',['/usr/bin/clang',*common,'-c',native/'docsafe_index.c','-o',folder/'engine.o'])
  run('jni-compile',['/usr/bin/clang',*common,'-I',java/'include','-I',java/'include/darwin','-c',native/'docsafe_index_jni.c','-o',folder/'jni.o'])
  names=['open','begin','putBatch','remove','flush','finish','admit','query','interrupt','close']
  export=folder/'exports.list';export.write_text(''.join('_Java_dev_docorg_docorg_index_NativeIndex_'+n+'\n' for n in names))
  library=folder/'libdocsafe_index.dylib'
  run('shared-link',['/usr/bin/clang','-dynamiclib',folder/'sqlcipher.o',folder/'engine.o',folder/'jni.o','-framework','Security','-framework','CoreFoundation','-Wl,-exported_symbols_list,'+str(export),'-o',library])
  run('exports',['/usr/bin/nm','-gU',library])
  lines=(folder/'exports.log').read_text().splitlines();symbols={line.split()[-1] for line in lines if line.strip()}
  if symbols!=set(export.read_text().splitlines()):raise RuntimeError('JNI export inventory differs')
  classes=folder/'classes';classes.mkdir()
  run('java-compile',[java/'bin/javac','-J-Xmx96m','-encoding','UTF-8','-d',classes,java_source,proof])
  state['artifacts_before_execution']={p.name:sha(p) for p in [library,folder/'sqlcipher.o',folder/'engine.o',folder/'jni.o']}
  (folder/'report.json').write_text(json.dumps(state,indent=2)+'\n')
  run('jvm-runtime',[java/'bin/java','-Xmx128m','-XX:ActiveProcessorCount=2','-cp',classes,'dev.docorg.docorg.index.NativeIndexProof',library,folder/'generated.db'])
  if 'PASS_INDEX_JNI' not in (folder/'jvm-runtime.log').read_text():raise RuntimeError('No actual JNI success marker')
  state['status']='PASS'
 except BaseException as e:state['status']='FAIL';state['failure_type']=type(e).__name__;raise
 finally:
  state['source_unchanged']=state['inputs']=={str(p.relative_to(ROOT)):sha(p) for p in inputs}
  if 'artifacts_before_execution' in state:state['artifacts_unchanged']=state['artifacts_before_execution']=={p.name:sha(p) for p in [library,folder/'sqlcipher.o',folder/'engine.o',folder/'jni.o']}
  (folder/'report.json').write_text(json.dumps(state,indent=2)+'\n');print(folder,flush=True)
if __name__=='__main__':main()
