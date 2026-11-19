#!/usr/bin/env python3
"""Bounded independent DSPK oracle; reads fixtures, creates one fresh JSON report.

Use --fixtures for the original Java proof directory and --report for a NEW path.
This is byte-format interoperability evidence, not MAC, adoption or mobile evidence.
No Java reader, crypto library, fixture writes, network or background work is used.
"""
import argparse
import datetime
import hashlib
import json
import os
from pathlib import Path
import platform
import stat
import struct
import subprocess
import sys

HEADER, ENTRY, FOOTER = 44, 64, 88
MAX_OBJECT, MAX_CONTENT, MAX_COUNT = 262228106, 8 * 1024**3, 100000
# Deliberately narrower than protocol limits: this runner accepts only tiny proof data.
MAX_FIXTURE = 2 * 1024**2
STORE, GENERATION = (900001).to_bytes(16, 'big'), (900002).to_bytes(16, 'big')
NAMES = ('basic', 'scale', 'large', 'empty', 'rehashed')


class Invalid(ValueError):
    pass


def require(condition, message):
    if not condition:
        raise Invalid(message)


def digest(value):
    return hashlib.sha256(value).digest()


def parse(data, store=STORE, generation=GENERATION, expected=None):
    """Unsigned wire decoding plus explicit bounds; no implementation imports."""
    size = len(data)
    require(HEADER + FOOTER <= size <= MAX_FIXTURE, 'file size')
    magic, version, actual_store, actual_generation, reserved = struct.unpack_from('>4sI16s16sI', data)
    require(magic == b'DSPK' and version == 1 and reserved == 0, 'header')
    require(any(store) and any(generation), 'expected identities nonzero')
    require(actual_store == store and actual_generation == generation, 'store/generation binding')
    f = size - FOOTER
    end, count, toc_length, content_sha, toc_sha, footer_length, zero = struct.unpack_from('>4sIQ32s32sII', data, f)
    require(end == b'DSPF' and footer_length == FOOTER and zero == 0, 'footer')
    require(count <= MAX_COUNT and toc_length == count * ENTRY, 'TOC budget/count')
    require(toc_length <= f - HEADER, 'TOC file bounds')
    toc = f - toc_length
    require(toc - HEADER <= MAX_CONTENT, 'content budget')
    require(digest(memoryview(data)[:toc]) == content_sha, 'content digest')
    require(digest(memoryview(data)[toc:f]) == toc_sha, 'TOC digest')
    rows, previous = [], bytes(16)
    for n in range(count):
        object_id, offset, length, payload_sha = struct.unpack_from('>16sQQ32s', data, toc + n * ENTRY)
        require(object_id > previous, 'strict nonzero unique sorted ID')
        previous = object_id
        require(HEADER <= offset <= toc and length <= MAX_OBJECT and length <= toc - offset, 'member bounds')
        require(digest(memoryview(data)[offset:offset + length]) == payload_sha, 'member digest')
        rows.append((object_id, offset, length))
    cursor = HEADER
    for _, offset, length in sorted(rows, key=lambda row: (row[1], row[2])):
        require(offset == cursor, 'payload gap/overlap')
        cursor += length
    require(cursor == toc, 'complete payload coverage')
    descriptor = {'store': actual_store.hex(), 'generation': actual_generation.hex(),
                  'length': size, 'sha256': digest(data).hex()}
    if expected is not None:
        require(descriptor == expected, 'original descriptor binding')
    return rows, descriptor


def read_fixture(path):
    # No symlink following, including a second replacement between stat and open.
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW)
    with os.fdopen(fd, 'rb') as stream:
        before = os.fstat(stream.fileno())
        require(stat.S_ISREG(before.st_mode) and before.st_size <= MAX_FIXTURE, 'bounded regular fixture')
        data = stream.read(MAX_FIXTURE + 1)
        after = os.fstat(stream.fileno())
        identity = lambda st: (st.st_dev, st.st_ino, st.st_size, st.st_mtime_ns, st.st_ctime_ns)
        require(len(data) == before.st_size and identity(before) == identity(after), 'fixture changed while reading')
        return data


def java_random_bytes(seed, length):
    """java.util.Random's specified 48-bit LCG/nextBytes, independently expressed."""
    mask = (1 << 48) - 1
    state = (seed ^ 0x5DEECE66D) & mask
    out = bytearray()
    while len(out) < length:
        state = (state * 0x5DEECE66D + 0xB) & mask
        word = state >> 16
        out.extend(word.to_bytes(4, 'little')[:min(4, length - len(out))])
    return bytes(out)


def expected_members(name):
    if name in ('basic', 'rehashed'):
        # Java writes ID3, empty ID2, ID1, so physical and canonical order differ.
        return {1: (47, b'\x01\x02\x03'), 2: (47, b''),
                3: (44, b'\x08\x08\x07' if name == 'rehashed' else b'\x09\x08\x07')}
    if name == 'scale':
        return {n: (44 + 3 * (10000 - n), n.to_bytes(3, 'little')) for n in range(1, 10001)}
    if name == 'large':
        return {1: (44, java_random_bytes(7, 180000))}
    return {}


def verify_members(data, rows, expected):
    require(len(rows) == len(expected), 'expected inventory count')
    for object_id, offset, length in rows:
        n = int.from_bytes(object_id, 'big')
        require(n in expected, 'unexpected member ID')
        expected_offset, payload = expected[n]
        require(offset == expected_offset and length == len(payload), 'expected placement/length')
        require(data[offset:offset + length] == payload, 'independently generated member bytes')


def repair(data):
    """Only for known small in-memory mutations; refresh section checksums."""
    f = len(data) - FOOTER
    toc = f - struct.unpack_from('>Q', data, f + 8)[0]
    require(HEADER <= toc <= f, 'mutation repair bounds')
    data[f + 16:f + 48] = digest(data[:toc])
    data[f + 48:f + 80] = digest(data[toc:f])
    return bytes(data)


def malformed_variants(original):
    f, toc = len(original) - FOOTER, len(original) - FOOTER - 3 * ENTRY
    variants = {}

    def change(label, start, value, rehash=False):
        data = bytearray(original)
        data[start:start + len(value)] = value
        variants[label] = repair(data) if rehash else bytes(data)

    for label, pos in [('magic', 0), ('version', 7), ('header_reserved', 43),
                       ('footer_magic', f), ('footer_reserved', f + 87),
                       ('footer_length', f + 83), ('content_sha', f + 16), ('toc_sha', f + 48)]:
        change(label, pos, bytes([original[pos] ^ 1]))
    change('payload_without_rehash', 44, b'\xff')
    change('wrong_store_rehashed', 8, (123).to_bytes(16, 'big'), True)
    change('zero_store_rehashed', 8, bytes(16), True)
    change('wrong_generation_rehashed', 24, (123).to_bytes(16, 'big'), True)
    change('zero_generation_rehashed', 24, bytes(16), True)
    change('zero_id', toc, bytes(16), True)
    change('duplicate_id', toc + ENTRY, original[toc:toc + 16], True)
    data = bytearray(original)
    data[toc:toc + ENTRY], data[toc + ENTRY:toc + 2 * ENTRY] = data[toc + ENTRY:toc + 2 * ENTRY], data[toc:toc + ENTRY]
    variants['unsorted_ids'] = repair(data)
    for label, pos, value in [
        ('offset_before_header', toc + 16, 43), ('offset_after_content', toc + 16, 51),
        ('offset_unsigned_max', toc + 16, 2**64 - 1), ('offset_signed_max', toc + 16, 2**63 - 1),
        ('length_unsigned_max', toc + 24, 2**64 - 1), ('object_budget', toc + 24, MAX_OBJECT + 1),
        ('member_gap', toc + 16, 48), ('member_overlap', toc + 16, 44),
        ('empty_inside_previous_region', toc + ENTRY + 16, 45),
        ('empty_before_header', toc + ENTRY + 16, 43)]:
        change(label, pos, struct.pack('>Q', value), True)
    # Keep hashes correct to isolate the exact-coverage oracle from digest checks.
    for label, offset, length in [('coverage_gap', 48, 2), ('coverage_overlap', 46, 3)]:
        data = bytearray(original)
        struct.pack_into('>QQ', data, toc + 16, offset, length)
        data[toc + 32:toc + 64] = digest(data[offset:offset + length])
        variants[label] = repair(data)
    change('member_sha_rehashed', toc + 32, bytes(32), True)
    change('count_budget', f + 4, struct.pack('>I', MAX_COUNT + 1))
    change('count_unsigned_max', f + 4, struct.pack('>I', 2**32 - 1))
    change('count_toc_disagree', f + 4, struct.pack('>I', 2))
    change('toc_unsigned_max', f + 8, struct.pack('>Q', 2**64 - 1))
    change('toc_before_header', f + 8, struct.pack('>Q', f))
    variants.update(truncated=original[:-1], trailing=original + b'\x00', too_short=original[:131])
    # Rehash both sections after changing payload but retain stale per-member digest.
    change('payload_rehashed_stale_member', 44, b'\xff', True)
    return variants


def git_identity(root):
    return {key: subprocess.check_output(['git', '-C', str(root), *args], text=True).strip()
            for key, args in [('head', ['rev-parse', 'HEAD']), ('branch', ['branch', '--show-current'])]}


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument('--fixtures', required=True, type=Path)
    cli.add_argument('--report', required=True, type=Path)
    args = cli.parse_args()
    # Reserve the output first; never replace existing evidence, even on failure.
    report_fd = os.open(args.report, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW, 0o600)
    state = {'status': 'RUNNING', 'utc': datetime.datetime.now(datetime.timezone.utc).isoformat(),
             'command': sys.argv, 'cwd': os.getcwd(), 'python': sys.version, 'platform': platform.platform(),
             'script_sha256': digest(Path(__file__).read_bytes()).hex(), 'checks': [],
             'scope': 'finite Java-writer/Python-parser interoperability; no Java Reader calls',
             'limitations': ['No MAC/root authentication, layout publication/adoption/reclamation or Android/phone gate',
                             'No Java malformed-reader acceptance claim: negative controls exercise this Python oracle',
                             'No performance/stress/maximum-capacity claim; all 10000 generated scale members checked',
                             'Protocol 8GiB/100k maximum not allocated; runner refuses files above 2MiB'],
             'coverage': {'unit': 'APPLICABLE: parser boundary controls', 'ui': 'NOT_APPLICABLE: binary codec has no UI',
                          'ux': 'NOT_APPLICABLE: binary codec has no user journey',
                          'functional': 'APPLICABLE: full payload/inventory and descriptor binding',
                          'feature': 'NOT_APPLICABLE: adoption/full wallet is outside candidate scope',
                          'stress': 'NOT_APPLICABLE: no overload authorized',
                          'performance': 'NOT_APPLICABLE: no timing question or benchmark',
                          'interop': 'APPLICABLE: actual Java fixtures consumed by independent Python',
                          'scale': 'APPLICABLE: exhaustive 10000-member correctness only'}}
    inputs, source_paths = {}, {}
    try:
        state['oracle_git'] = git_identity(Path(__file__).resolve().parents[1])
        primary = args.fixtures.resolve().parents[3]
        state['candidate_git'] = git_identity(primary)
        source_paths = {name: primary / relative for name, relative in {
            'codec': 'apps/docorg/android/app/src/debug/java/dev/docorg/docorg/storage/ExperimentalCiphertextPack.java',
            'proof': 'tools/storage-proof/CiphertextPackProof.java'}.items()}
        state['candidate_sources_sha256_before'] = {n: digest(read_fixture(p)).hex() for n, p in source_paths.items()}
        inputs = {name: read_fixture(args.fixtures / (name + '.pack')) for name in NAMES}
        state['fixture_sha256_before'] = {n: digest(d).hex() for n, d in inputs.items()}
        descriptors = {}
        for name, data in inputs.items():
            rows, descriptor = parse(data)
            verify_members(data, rows, expected_members(name))
            descriptors[name] = descriptor
            state['checks'].append({'criterion': name + '_all_members_structure_and_bytes', 'status': 'PASS',
                                    'members': len(rows), 'descriptor': descriptor})
        for name, data in malformed_variants(inputs['basic']).items():
            try:
                parse(data)
            except Invalid as error:
                state['checks'].append({'criterion': 'reject_' + name, 'status': 'PASS', 'rejection': str(error),
                                        'mutation_sha256': digest(data).hex()})
            else:
                raise Invalid('negative control accepted: ' + name)
        require(descriptors['basic'] != descriptors['rehashed'], 'substitution must alter full descriptor')
        try:
            parse(inputs['rehashed'], expected=descriptors['basic'])
        except Invalid as error:
            require(str(error) == 'original descriptor binding', 'substitution rejected for intended reason')
            state['checks'].append({'criterion': 'self_consistent_substitution_fails_original_descriptor', 'status': 'PASS'})
        else:
            raise Invalid('original descriptor accepted substituted pack')
        parse(inputs['basic'], expected=descriptors['basic'])
        state['checks'].append({'criterion': 'original_descriptor_positive_control', 'status': 'PASS'})
        state['status'] = 'PASS_INTEROP_ONLY'
    except Exception as error:
        state['status'] = 'FAIL'
        state['error'] = type(error).__name__ + ': ' + str(error)
    finally:
        try:
            state['candidate_sources_sha256_after'] = {n: digest(read_fixture(p)).hex() for n, p in source_paths.items()}
            state['candidate_sources_unchanged'] = bool(source_paths) and state.get('candidate_sources_sha256_before') == state['candidate_sources_sha256_after']
            if not state['candidate_sources_unchanged']:
                state['status'] = 'FAIL_SOURCE_CHANGED'
            after = {name: digest(read_fixture(args.fixtures / (name + '.pack'))).hex() for name in NAMES}
            state['fixture_sha256_after'] = after
            state['fixture_unchanged'] = bool(inputs) and state.get('fixture_sha256_before') == after
            if not state['fixture_unchanged']:
                state['status'] = 'FAIL_FIXTURE_CHANGED'
        except Exception as error:
            state['status'] = 'FAIL_FIXTURE_RECHECK'
            state['recheck_error'] = str(error)
        with os.fdopen(report_fd, 'w') as stream:
            json.dump(state, stream, indent=2)
            stream.write('\n')
        print(state['status'], args.report)
    return 0 if state['status'] == 'PASS_INTEROP_ONLY' else 1


if __name__ == '__main__':
    sys.exit(main())
