#!/usr/bin/env python3
"""Stage verified generated-runtime JNI for the explicit debug index pilot only.
No build, device access, root key, source vault or release admission.
"""
from pathlib import Path
import json, os, sys, uuid
from build_index_runtime_probe import load_native, ROOT
from probe_index_runtime_owned_emulator import load_build
from probe_sqlcipher_commoncrypto import sha

def main():
    if len(sys.argv) != 2: raise SystemExit('Pass a successful generated runtime report')
    report = Path(sys.argv[1]).resolve(strict=True)
    if report.is_symlink() or not report.is_relative_to(ROOT/'.local/verification') or report.stat().st_size > 1048576:
        raise RuntimeError('Runtime report scope/bounds')
    state = json.loads(report.read_text())
    if (state.get('status') != 'PASS_INDEX_RUNTIME_COMPONENT_ONLY' or
        state.get('inputs_unchanged') is not True or state.get('package_cleanup_required') is not False or
        state.get('owned_emulator_stopped') is not True or state.get('cleanup_unknown') is not False):
        raise RuntimeError('Successful runtime and exact cleanup required')
    build = ROOT/state['build_report']; load_build(build)
    if sha(build) != state['build_report_sha256']: raise RuntimeError('Runtime build changed')
    built = json.loads(build.read_text())
    libraries, native = load_native(ROOT/built['native']['report'])
    if native != built['native']: raise RuntimeError('Native input differs')
    inputs = {**native['inputs'], **built['sources'],
        str(build.relative_to(ROOT)):sha(build), str(report.relative_to(ROOT)):sha(report)}
    destination = ROOT/'apps/docorg/build/app/index-native-libs/arm64-v8a'
    destination.mkdir(parents=True,exist_ok=True)
    if any(p.is_symlink() for p in [destination,*destination.parents] if p != Path('/')):
        raise RuntimeError('Staging directory symlink refused')
    target = destination/'libdocsafe_index.so'
    temporary = destination/('index-'+uuid.uuid4().hex+'.tmp')
    with temporary.open('xb') as out:
        out.write(libraries['libdocsafe_index.so'].read_bytes());out.flush();os.fsync(out.fileno())
    if sha(temporary) != native['artifacts']['libdocsafe_index.so']:
        raise RuntimeError('Staging readback differs')
    os.replace(temporary,target)
    receipt = {'status':'STAGED_GENERATED_RUNTIME_PILOT_ONLY','index_sha256':sha(target),
        'sodium_sha256':native['artifacts']['libsodium.so'],'inputs':inputs}
    path = ROOT/'apps/docorg/build/app/index-native-receipt.json'
    tmp = path.with_suffix('.'+uuid.uuid4().hex+'.tmp')
    with tmp.open('x') as out:
        json.dump(receipt,out,indent=2);out.write('\n');out.flush();os.fsync(out.fileno())
    os.replace(tmp,path)
    print('STAGED_GENERATED_RUNTIME_PILOT_ONLY',str(path.relative_to(ROOT)))
if __name__ == '__main__': main()
