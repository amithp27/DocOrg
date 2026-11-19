#!/usr/bin/env python3
"""Finite JDK opaque-pack candidate proof. Invoke under primary resource_job.py.
No Android, authenticated-layout, migration/adoption or reclaimed-space acceptance.
"""
from pathlib import Path
import argparse
import datetime
import hashlib
import json
import subprocess
from resource_job import inherited_lease_fd

ROOT = Path(__file__).resolve().parents[1]

def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--java-home', type=Path,
                        default=ROOT / '.toolchains/jdk-21.0.13+9/Contents/Home')
    args = parser.parse_args()
    lease = inherited_lease_fd()
    folder = ROOT / '.local/verification' / ('ciphertext-pack-' + datetime.datetime.now(
        datetime.timezone.utc).strftime('%Y%m%dT%H%M%S%fZ'))
    folder.mkdir(mode=0o700, parents=True)
    codec = ROOT / 'apps/docorg/android/app/src/debug/java/dev/docorg/docorg/storage/ExperimentalCiphertextPack.java'
    proof = ROOT / 'tools/storage-proof/CiphertextPackProof.java'
    sources = [codec, proof, Path(__file__).resolve()]
    state = {'status': 'RUNNING', 'scope': 'JDK generated opaque bytes; candidate only; no Android/authentication/adoption/reclamation',
             'inputs': {str(p.relative_to(ROOT)): sha(p) for p in sources}, 'steps': []}

    def run(label, command, timeout=120):
        with (folder / (label + '.log')).open('w') as log:
            process = subprocess.Popen(list(map(str, command)), cwd=folder,
                                       stdout=log, stderr=subprocess.STDOUT, pass_fds=(lease,))
            try:
                rc = process.wait(timeout=timeout)
            except subprocess.TimeoutExpired:
                process.terminate()
                try:
                    process.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait(timeout=5)
                rc = 124
        state['steps'].append({'label': label, 'command': list(map(str, command)), 'exit': rc})
        print(label, rc, flush=True)
        if rc:
            print((folder / (label + '.log')).read_text()[-3500:], flush=True)
            raise RuntimeError(label)

    try:
        classes = folder / 'classes'
        classes.mkdir()
        fixtures = folder / 'fixtures'
        fixtures.mkdir()
        java = args.java_home / 'bin'
        run('compile', [java / 'javac', '-J-Xmx96m', '-d', classes, codec, proof])
        run('proof', [java / 'java', '-Xmx96m', '-XX:ActiveProcessorCount=2', '-cp', classes,
                      'CiphertextPackProof', fixtures])
        if 'PASS_CIPHERTEXT_PACK objects=10000 assertions=' not in (folder / 'proof.log').read_text():
            raise RuntimeError('Missing executed pack proof')
        state['status'] = 'PASS_HOST_ONLY'
    except BaseException:
        state['status'] = 'FAIL'
        raise
    finally:
        state['source_unchanged'] = state['inputs'] == {str(p.relative_to(ROOT)): sha(p) for p in sources}
        if not state['source_unchanged']:
            state['status'] = 'FAIL_SOURCE_CHANGED'
        (folder / 'report.json').write_text(json.dumps(state, indent=2) + '\n')
        print(folder, flush=True)
    if state['status'] != 'PASS_HOST_ONLY':
        raise RuntimeError(state['status'])

if __name__ == '__main__':
    main()
