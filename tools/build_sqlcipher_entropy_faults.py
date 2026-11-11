#!/usr/bin/env python3
"""Prepare an owned ARM64 combined OS-source-denial test; not app integration."""
from pathlib import Path
import datetime
import json
import os
import shutil
import signal
import sys

from resource_job import inherited_lease_fd, LEASE_FD_ENV, LEASE_VERSION_ENV
from probe_sqlcipher_commoncrypto import run_leased_process, sha, terminated
from probe_sqlcipher_entropy import extract_sodium_headers
from probe_sqlcipher_owned_emulator import reference_inputs, atomic_json, ROOT


def main():
    lease = inherited_lease_fd()
    if len(sys.argv) != 2:
        raise SystemExit('Pass the reviewed owned-source reference build report')
    base = Path(sys.argv[1]).resolve(strict=True)
    inputs, pins, _ = reference_inputs(base, True)
    parent = json.loads(base.read_text())
    proof = ROOT / 'tools/sqlcipher-proof'
    for name in ['EntropyBridge.c', 'EntropyBridge.h']:
        if sha(proof / name) != parent['owned_sources'][name]:
            raise RuntimeError('Entropy adapter changed since owned-source build')
    stamp = datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%S%fZ')
    folder = base.parent / (f'entropy-faults-{stamp}-{os.getpid()}')
    folder.mkdir(mode=0o700)
    report = folder / 'report.json'
    state = {'status': 'PENDING', 'scope': 'Standalone combined OS-source-denial test only',
             'base_report': str(base.relative_to(ROOT)), 'base_report_sha256': sha(base),
             'source_count': 418, 'excluded_fallback_symbol_defined': False,
             'exported_functions': ['docsafe_generated_index_probe'], 'steps': [],
             'os_fault_runtime': 'NOT_RUN'}
    atomic_json(report, state)
    env = {'PATH': '/usr/bin:/bin', 'LANG': 'C', 'TMPDIR': str(folder),
           LEASE_FD_ENV: str(lease), LEASE_VERSION_ENV: '1'}
    previous = signal.signal(signal.SIGTERM, terminated)
    try:
        include = folder / 'include/sodium'
        state['headers'] = extract_sodium_headers(include)
        files = []
        for name, original in inputs.items():
            path = folder / original.name
            shutil.copyfile(original, path)
            if sha(path) != pins[name]:
                raise RuntimeError('Copied reference artifact changed')
            files.append(path)
        state['owned_sources'] = {name: sha(proof / name) for name in
                                  ['EntropyBridge.c', 'EntropyBridge.h', 'EntropyOsFault.c']}
        ndk = ROOT / '.toolchains/android-sdk/ndk/28.2.13676358/toolchains/llvm/prebuilt/darwin-x86_64/bin'
        binary = folder / 'entropy-arm64-proof'
        args = [str(ndk / 'aarch64-linux-android23-clang'), '-std=c11', '-Wall', '-Wextra',
                '-Werror', '-O2', '-fstack-protector-strong', '-D_FORTIFY_SOURCE=2',
                '-I', str(include.parent), str(proof / 'EntropyBridge.c'),
                str(proof / 'EntropyOsFault.c'), '-L', str(folder), '-lsodium',
                '-Wl,--no-undefined', '-Wl,-z,relro,-z,now', '-o', str(binary)]
        log = folder / 'compile.log'
        with log.open('x') as output:
            code = run_leased_process(args, cwd=folder, env=env, output=output,
                                      lease=lease, timeout=45)
        state['steps'].append({'name': 'compile', 'exit': code, 'log': str(log.relative_to(ROOT))})
        if code:
            raise RuntimeError('Entropy fault driver compile failed; see retained log')
        if sha(base) != state['base_report_sha256']:
            raise RuntimeError('Base report changed')
        if any(sha(proof / name) != digest for name, digest in state['owned_sources'].items()):
            raise RuntimeError('Entropy driver source changed')
        state['artifacts'] = [{'path': str(p.relative_to(ROOT)), 'bytes': p.stat().st_size,
                                'sha256': sha(p)} for p in [*files, binary]]
        state['status'] = 'BUILT_NOT_RUNTIME_ADMITTED'
    except BaseException as error:
        state.update(status='FAIL', failure_type=type(error).__name__)
        raise
    finally:
        atomic_json(report, state)
        signal.signal(signal.SIGTERM, previous)
        print(state['status'], str(report.relative_to(ROOT)), flush=True)


if __name__ == '__main__':
    main()
