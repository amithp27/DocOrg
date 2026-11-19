#!/usr/bin/env python3
"""Serial source-built arm64 index JNI candidate; no packaging or key admission.
Pinned SQLCipher/LTC/owned sodium entropy. Run with shared resource guard.
"""
from pathlib import Path
import datetime,hashlib,json,shutil,subprocess
from resource_job import inherited_lease_fd
from build_sqlcipher_owned_reference import sources,LTC,SODIUM,SODIUM_SHA
from build_sqlcipher_android_reference import HOST,HEADER_SHA,AMALGAMATION_SHA
from probe_sqlcipher_entropy import extract_sodium_headers
ROOT=Path(__file__).resolve().parents[1]
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def main():
 lease=inherited_lease_fd();selected=sources()
 if sha(SODIUM)!=SODIUM_SHA or sha(HOST/'sqlite3.h')!=HEADER_SHA or sha(HOST/'sqlite3.c')!=AMALGAMATION_SHA:raise RuntimeError('Pinned provider/source differs')
 folder=ROOT/'.local/verification'/('index-android-'+datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%SZ'));folder.mkdir(mode=0o700);objects=folder/'objects';objects.mkdir()
 native=ROOT/'apps/docorg/android/app/src/debug/jni/index';entropy=ROOT/'tools/sqlcipher-proof'
 owned=[native/n for n in ['docsafe_index.c','docsafe_index.h','docsafe_index_jni.c','index_android_init.c','index-android.map']]+[entropy/'EntropyBridge.c',entropy/'EntropyBridge.h',Path(__file__)]
 state={'status':'RUNNING','scope':'Arm64 JNI source build only; Binder/app/device NOT_RUN','sodium_artifact_sha256':SODIUM_SHA,'inputs':{str(p.relative_to(ROOT)):sha(p) for p in owned},'steps':[]}
 ndk=ROOT/'.toolchains/android-sdk/ndk/28.2.13676358/toolchains/llvm/prebuilt/darwin-x86_64/bin';cc=ndk/'aarch64-linux-android23-clang'
 def run(label,args,timeout=120):
  with (folder/(label+'.log')).open('w') as log:
   p=subprocess.Popen(list(map(str,args)),cwd=folder,stdout=log,stderr=subprocess.STDOUT,pass_fds=(lease,))
   try:rc=p.wait(timeout=timeout)
   except subprocess.TimeoutExpired:
    p.terminate()
    try:p.wait(timeout=5)
    except subprocess.TimeoutExpired:p.kill();p.wait(timeout=5)
    rc=124
  state['steps'].append({'label':label,'exit':rc,'command':list(map(str,args))})
  if rc:print((folder/(label+'.log')).read_text()[-3000:],flush=True);raise RuntimeError(label)
 try:
  include=folder/'include/sodium';state['sodium_headers']=extract_sodium_headers(include)
  common=['-O2','-fPIC','-ffunction-sections','-fdata-sections','-fstack-protector-strong','-D_FORTIFY_SOURCE=2']
  ltc_headers=LTC/'source/src/headers';compiled=[]
  for i,source in enumerate(selected):
   target=objects/f'ltc-{i:04d}.o';run(f'ltc-{i:04d}',[cc,*common,'-DLTC_SOURCE','-DLTC_NO_TEST','-I',ltc_headers,'-c',source,'-o',target]);compiled.append(target)
   if (i+1)%100==0:print('LTC',i+1,'/',len(selected),flush=True)
  archive=folder/'libtomcrypt.a';run('archive',[ndk/'llvm-ar','rcs',archive,*compiled])
  run('ltc-symbols',[ndk/'llvm-nm','--defined-only',archive])
  if any(line.split()[-1:]==['rng_get_bytes'] for line in (folder/'ltc-symbols.log').read_text().splitlines()):raise RuntimeError('LTC fallback present')
  flags=['-DSQLITE_HAS_CODEC','-DSQLCIPHER_CRYPTO_LIBTOMCRYPT','-DSQLITE_TEMP_STORE=3','-DSQLITE_THREADSAFE=1','-DSQLITE_EXTRA_INIT=sqlcipher_extra_init','-DSQLITE_EXTRA_SHUTDOWN=sqlcipher_extra_shutdown','-DSQLCIPHER_OMIT_LOG_DEVICE','-DSQLCIPHER_OMIT_DEFAULT_LOGGING','-DSQLITE_OMIT_LOAD_EXTENSION']
  sql=objects/'sqlcipher.o';run('sqlcipher',[cc,*common,*flags,'-I',ltc_headers,'-c',HOST/'sqlite3.c','-o',sql],180)
  own=[]
  for name,source in [('entropy',entropy/'EntropyBridge.c'),('engine',native/'docsafe_index.c'),('jni',native/'docsafe_index_jni.c'),('init',native/'index_android_init.c')]:
   target=objects/(name+'.o');run(name,[cc,*common,'-std=c11','-Wall','-Wextra','-Werror','-DSQLITE_HAS_CODEC','-I',HOST,'-I',native,'-I',entropy,'-I',include.parent,'-c',source,'-o',target]);own.append(target)
  shutil.copyfile(SODIUM,folder/'libsodium.so');library=folder/'libdocsafe_index.so'
  run('shared-link',[cc,'-shared',*own,sql,archive,'-L',folder,'-lsodium','-Wl,--no-undefined','-Wl,--gc-sections','-Wl,-z,relro,-z,now','-Wl,-z,max-page-size=16384','-Wl,-z,common-page-size=16384','-Wl,-soname,libdocsafe_index.so','-Wl,--version-script='+str(native/'index-android.map'),'-o',library])
  run('exports',[ndk/'llvm-readelf','--dyn-syms','--dynamic',library]);names=['open','begin','putBatch','remove','flush','finish','admit','query','interrupt','close']
  exports={row[7].split('@')[0] for line in (folder/'exports.log').read_text().splitlines() if len(row:=line.split())>=8 and row[3]=='FUNC' and row[4] in ('GLOBAL','WEAK') and row[6]!='UND'}
  if exports!={'JNI_OnLoad',*['Java_dev_docorg_docorg_index_NativeIndex_'+n for n in names]}:raise RuntimeError('Unexpected exports')
  run('elf',[ndk/'llvm-readelf','--program-headers',library,folder/'libsodium.so'])
  loads=[line.split() for line in (folder/'elf.log').read_text().splitlines() if line.strip().startswith('LOAD ')]
  if not loads or any(int(row[-1],16)<16384 for row in loads):raise RuntimeError('16KiB load alignment')
  if sources()!=selected or sha(SODIUM)!=SODIUM_SHA:raise RuntimeError('Provider changed')
  state['artifacts']={p.name:sha(p) for p in [library,folder/'libsodium.so',archive,sql,*own]};state['exports']=sorted(exports);state['status']='BUILT_NOT_RUNTIME_ADMITTED'
 finally:
  state['source_unchanged']=state['inputs']=={str(p.relative_to(ROOT)):sha(p) for p in owned}
  (folder/'report.json').write_text(json.dumps(state,indent=2)+'\n');print(folder,flush=True)
if __name__=='__main__':main()
