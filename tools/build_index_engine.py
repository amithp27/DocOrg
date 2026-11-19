#!/usr/bin/env python3
"""Guarded pinned host engine gate. No app admission, network or installs.

All metadata/database inputs generated. Preserves failed runs and limits each
native run to120 seconds. Android worker/ABI integration is a separate gate.
"""
from pathlib import Path
import datetime, hashlib, json, os, subprocess, sys
from resource_job import inherited_lease_fd
from build_sqlcipher_android_reference import HOST, HEADER_SHA, AMALGAMATION_SHA
from probe_sqlcipher_commoncrypto import FLAGS
ROOT=Path(__file__).resolve().parents[1]
def digest(p): return hashlib.sha256(p.read_bytes()).hexdigest()
def main():
    lease=inherited_lease_fd()
    if digest(HOST/'sqlite3.h')!=HEADER_SHA or digest(HOST/'sqlite3.c')!=AMALGAMATION_SHA:
        raise RuntimeError('Pinned SQLCipher amalgamation differs')
    folder=ROOT/'.local/verification'/('index-engine-'+datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%SZ'))
    folder.mkdir(mode=0o700)
    source=ROOT/'apps/docorg/android/app/src/debug/jni/index'
    inputs=[source/'docsafe_index.h',source/'docsafe_index.c',ROOT/'tools/index-engine-proof/IndexEngineProof.c',Path(__file__)]
    hashes={str(p.relative_to(ROOT)):digest(p) for p in inputs}
    state={'scope':'Host persistent encrypted metadata engine only; no app keys or P24/P25 acceptance','status':'RUNNING','inputs':hashes,'steps':[]}
    def run(label,args,timeout=120,expected=0):
        args=list(map(str,args))
        with (folder/(label+'.log')).open('w') as log:
            p=subprocess.Popen(args,cwd=folder,stdout=log,stderr=subprocess.STDOUT,pass_fds=(lease,))
            try: code=p.wait(timeout=timeout)
            except subprocess.TimeoutExpired:
                p.terminate()
                try: p.wait(timeout=5)
                except subprocess.TimeoutExpired: p.kill();p.wait(timeout=5)
                code=124
        state['steps'].append({'label':label,'command':args,'cwd':str(folder),'exit':code,'expected_exit':expected})
        (folder/'report.json').write_text(json.dumps(state,indent=2)+'\n')
        print(label,code,flush=True)
        if code!=expected:
            print((folder/(label+'.log')).read_text()[-5000:],flush=True)
            raise RuntimeError('Index engine gate failed: '+label)
    try:
        sdk=subprocess.check_output(['/usr/bin/xcrun','--sdk','macosx','--show-sdk-path'],text=True).strip()
        # Provider/pins match the established CommonCrypto host reference.
        flags=[v for v in FLAGS if v!='-O0']+['-O1','-isysroot',sdk,'-I',str(HOST)]
        run('sqlcipher-compile',['/usr/bin/clang',*flags,'-c',HOST/'sqlite3.c','-o',folder/'sqlcipher.o'])
        common=['-std=c11','-D_DARWIN_C_SOURCE=1','-DDI_TESTING=1','-DSQLITE_HAS_CODEC','-O1','-Wall','-Wextra','-Werror','-I',source,'-I',HOST]
        run('engine-compile',['/usr/bin/clang',*common,'-c',source/'docsafe_index.c','-o',folder/'index.o'])
        run('proof-link',['/usr/bin/clang',*common,ROOT/'tools/index-engine-proof/IndexEngineProof.c',folder/'index.o',folder/'sqlcipher.o','-framework','Security','-framework','CoreFoundation','-o',folder/'index-proof'])
        for count in [1000,10000]:
            run('generated-'+str(count),['/usr/bin/time','-l',folder/'index-proof',folder/(str(count)+'.db'),count])
            data=(folder/(str(count)+'.db')).read_bytes()
            if len(data)>=128*1024*1024 or b'SQLite format 3' in data or b'generated-index-metadata-only' in data:
                raise RuntimeError('Database size/plaintext output gate')
        run('interrupt-process',[folder/'index-proof',folder/'interrupted.db','interrupt'],expected=79)
        run('interrupted-reopen',[folder/'index-proof',folder/'interrupted.db','verify-interrupted'])
        state['status']='PASS' 
    except BaseException as e:
        state['status']='FAIL';state['failure_type']=type(e).__name__;raise
    finally:
        state['source_unchanged']=hashes=={str(p.relative_to(ROOT)):digest(p) for p in inputs}
        (folder/'report.json').write_text(json.dumps(state,indent=2)+'\n');print(folder,flush=True)
if __name__=='__main__':main()
