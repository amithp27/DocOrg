#!/usr/bin/env python3
"""Check generated icon formats and launcher selection from actual build manifests.
This validates artifacts, not launcher caches, iOS runtime or device UI behavior.
"""
import argparse
import json
from pathlib import Path
import struct
import xml.etree.ElementTree as ET
import zlib

ROOT = Path(__file__).resolve().parents[1]
NS = '{http://schemas.android.com/apk/res/android}'


def png(path, expected, opaque=False):
    data = path.read_bytes()
    assert data[:8] == b'\x89PNG\r\n\x1a\n', path
    width, height, depth, kind = struct.unpack('>IIBB', data[16:26])
    assert (width, height, depth) == (expected, expected, 8), path
    if opaque:
        assert kind == 2, (path, 'iOS icon must be RGB without alpha')
    offset = 8
    while offset < len(data):
        length = struct.unpack('>I', data[offset:offset+4])[0]
        assert length <= 4*1024*1024 and offset+12+length <= len(data), path
        block = data[offset+4:offset+8+length]
        assert zlib.crc32(block) == struct.unpack('>I', data[offset+8+length:offset+12+length])[0], path
        offset += length+12
    assert offset == len(data), path


def launcher(path, expected, release=False):
    app = ET.parse(path).getroot().find('application')
    active = []
    for node in app:
        if node.tag not in ('activity', 'activity-alias') or node.get(NS+'enabled', 'true') != 'true':
            continue
        for intent in node.findall('intent-filter'):
            actions = {a.get(NS+'name') for a in intent.findall('action')}
            categories = {a.get(NS+'name') for a in intent.findall('category')}
            if 'android.intent.action.MAIN' in actions and 'android.intent.category.LAUNCHER' in categories:
                active.append(node.get(NS+'name'))
    assert len(active) == 1 and active[0].endswith('.'+expected), (path, active)
    if release:
        assert not any(any(marker in node.get(NS+'name', '') for marker in ('Probe','GeneratedWalletLauncher','ExperimentalCaptureActivity','PrivateRendererService')) for node in app)
        assert not any(node.get(NS+'name')=='android.permission.CAMERA' for node in ET.parse(path).getroot().findall('uses-permission'))
    print('PASS launcher:', path.name, expected)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--generated-manifest', type=Path)
    parser.add_argument('--normal-manifest', type=Path)
    parser.add_argument('--release-manifest', type=Path)
    args = parser.parse_args()
    colors = json.loads((ROOT/'assets/brand/brand.json').read_text())['colors']
    dart = (ROOT/'apps/docorg/lib/brand/brand_colors.dart').read_text()
    for name, value in colors.items():
        assert f'const {name} = Color(0xFF{value});' in dart
    native={node.get('name'):node.text for node in ET.parse(ROOT/'apps/docorg/android/app/src/main/res/values/docsafe_brand_colors.xml').getroot()}
    assert native=={'docsafe_accent':'#'+colors['accent'],'docsafe_ink':'#'+colors['ink']}
    for density, size in [('mdpi',48), ('hdpi',72), ('xhdpi',96), ('xxhdpi',144), ('xxxhdpi',192)]:
        for name in ('ic_launcher', 'ic_launcher_round'):
            png(ROOT/f'apps/docorg/android/app/src/main/res/mipmap-{density}/{name}.png', size)
    icons = ROOT/'apps/docorg/ios/Runner/Assets.xcassets/AppIcon.appiconset'
    for icon in json.loads((icons/'Contents.json').read_text())['images']:
        if 'filename' in icon:
            size = round(float(icon['size'].split('x')[0])*float(icon['scale'][:-1]))
            png(icons/icon['filename'], size, opaque=True)
    for size in (192,512):
        for prefix in ('Icon', 'Icon-maskable'):
            png(ROOT/f'apps/docorg/web/icons/{prefix}-{size}.png',size)
    png(ROOT/'apps/docorg/web/favicon.png',32)
    paths = ET.parse(ROOT/'apps/docorg/android/app/src/main/res/drawable/docsafe_icon_foreground.xml').getroot().findall('path')
    assert len(paths)==3 and paths[-1].get(NS+'fillColor')=='#FFFFFF'
    print('PASS: generated shared colors, all PNG dimensions/CRC, opaque iOS and white native lock')
    for path, name, release in [(args.generated_manifest,'GeneratedWalletLauncher',False), (args.normal_manifest,'MainActivity',False), (args.release_manifest,'MainActivity',True)]:
        if path is not None:
            launcher(path,name,release)


if __name__ == '__main__':
    main()
