#!/usr/bin/env python3
"""Check translation drafts without enabling them or rewriting source catalogs.

Flutter gen-l10n remains the ICU syntax/type validator. This check adds exact
message coverage, duplicate/empty-value detection and flat-placeholder parity so a
draft cannot quietly rely on English fallback. Language admission is separate.
"""
import argparse
import json
from pathlib import Path
import re


LANGUAGES = {'en', 'hi', 'ml', 'ta', 'kn', 'as', 'bn', 'gu', 'ur'}
PARAMETER = re.compile(r'\{\s*([A-Za-z_]\w*)\s*(?:,|\})')
ICU_FORMAT = re.compile(r'\{\s*[A-Za-z_]\w*\s*,')


def read_catalog(path):
    def unique(pairs):
        result = {}
        for key, value in pairs:
            if key in result:
                raise ValueError(f'{path.name}: duplicate key {key}')
            result[key] = value
        return result

    catalog = json.loads(path.read_text(encoding='utf-8'), object_pairs_hook=unique)
    if not isinstance(catalog, dict):
        raise ValueError(f'{path.name}: expected a catalog object')
    locale = path.stem.removeprefix('app_')
    if locale not in LANGUAGES or catalog.get('@@locale') != locale:
        raise ValueError(f'{path.name}: unexpected or mismatched locale')
    for key, value in catalog.items():
        if not key.startswith('@') and (not isinstance(value, str) or not value.strip()):
            raise ValueError(f'{path.name}: empty or invalid message {key}')
    return catalog


def validate(folder):
    template = read_catalog(folder / 'app_en.arb')
    expected = {k for k in template if not k.startswith('@')}
    if not expected:
        raise ValueError('English template contains no messages')
    result = {}
    for path in sorted(folder.glob('app_*.arb')):
        catalog = read_catalog(path)
        actual = {k for k in catalog if not k.startswith('@')}
        if actual != expected:
            raise ValueError(f'{path.name}: missing={sorted(expected - actual)}, extra={sorted(actual - expected)}')
        for key in expected:
            # A plural/select branch body can look like a simple placeholder
            # (e.g. one{One}). Do not pretend a regex is an ICU parser. Flutter
            # gen-l10n validates all formatted ICU messages and their parameters.
            if ICU_FORMAT.search(template[key]) or ICU_FORMAT.search(catalog[key]):
                continue
            if set(PARAMETER.findall(catalog[key])) != set(PARAMETER.findall(template[key])):
                raise ValueError(f'{path.name}: placeholder mismatch for {key}')
        result[catalog['@@locale']] = len(actual)
    return result


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('folder', nargs='?', type=Path, default=Path(__file__).resolve().parents[1] / 'apps/docorg/lib/l10n/catalogs')
    args = parser.parse_args()
    try:
        print(json.dumps(validate(args.folder), sort_keys=True))
        print('Catalog structure checked; translation quality, interface coverage and locale admission are separate gates.')
    except (ValueError, OSError) as error:
        parser.exit(1, f'{error}\n')
