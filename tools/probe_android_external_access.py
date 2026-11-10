#!/usr/bin/env python3
"""Build/install a disposable no-permission APK ONLY on an explicit emulator.
Tests a separate UID against DocSafe's private data root/non-exported components.
Never installs on a phone, overwrites an existing probe, reads document contents,
uses the app's keys, grants permissions or changes global emulator settings.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
import time
import zipfile

ROOT=Path(__file__).resolve().parents[1]
SDK=ROOT/'.toolchains/android-sdk'
JAVA=ROOT/'.toolchains/jdk-21.0.13+9/Contents/Home/bin'
PACKAGE='dev.docsafe.externalprobe'
parser=argparse.ArgumentParser()
parser.add_argument('--serial',required=True)
parser.add_argument('--output',type=Path,default=ROOT/'.local/verification/external-app-result.json')
args=parser.parse_args()
destination=args.output.resolve()
if not destination.is_relative_to((ROOT/'.local/verification').resolve()) or destination.exists():
    raise SystemExit('Use a new output file under .local/verification; existing evidence is preserved.')
if not re.fullmatch(r'emulator-[0-9]+',args.serial):
    raise SystemExit('This proof is restricted to an explicit emulator, never a phone.')
def run(command,check=True):
    environment=os.environ.copy();environment['JAVA_HOME']=str(JAVA.parent)
    return subprocess.run(list(map(str,command)),capture_output=True,text=True,check=check,env=environment)
def adb(*args,check=True):
    return run([SDK/'platform-tools/adb','-s',parser_serial,*args],check=check)
parser_serial=args.serial
assert adb('shell','getprop','ro.kernel.qemu').stdout.strip()=='1','Not a verified emulator'
assert 'package:' in adb('shell','pm','path','dev.docorg.docorg').stdout,'Install the DocSafe candidate first'
# Android's per-app mount namespace can hide another app's directory (ENOENT)
# instead of EACCES. Verify the target actually exists from its OWN debug UID;
# a missing/wrong fixture must never become an external-access PASS.
private_root=adb('shell','run-as','dev.docorg.docorg','pwd').stdout.strip()
assert private_root in ('/data/user/0/dev.docorg.docorg','/data/data/dev.docorg.docorg'),private_root
adb('shell','run-as','dev.docorg.docorg','test','-d',private_root)
assert 'package:' not in adb('shell','pm','path',PACKAGE,check=False).stdout,'Existing probe preserved; refusing overwrite'
versions=[]
for directory in (SDK/'build-tools').iterdir():
    if all((directory/name).is_file() for name in ['aapt2','d8','zipalign','apksigner']):
        try: versions.append((tuple(map(int,directory.name.split('.'))),directory))
        except ValueError: pass
build=max(versions)[1]
android=SDK/'platforms/android-36/android.jar'
installed=False
with tempfile.TemporaryDirectory(prefix='docsafe-external-app-') as temporary:
    temp=Path(temporary);classes=temp/'classes';classes.mkdir();dex=temp/'dex';dex.mkdir()
    manifest=temp/'AndroidManifest.xml'
    manifest.write_text('''<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="dev.docsafe.externalprobe">
<uses-sdk android:minSdkVersion="30" android:targetSdkVersion="35"/>
<queries><package android:name="dev.docorg.docorg"/></queries>
<application android:label="DocSafe access probe" android:theme="@android:style/Theme.Material.NoActionBar" android:allowBackup="false">
<activity android:name=".ExternalAccessProbe" android:exported="true"/></application></manifest>''')
    run([JAVA/'javac','-source','17','-target','17','-cp',android,'-d',classes,ROOT/'tools/source-proof/ExternalAccessProbe.java'])
    run([build/'d8','--lib',android,'--min-api','30','--output',dex,*classes.rglob('*.class')])
    unsigned=temp/'unsigned.apk';aligned=temp/'aligned.apk';signed=temp/'probe.apk'
    run([build/'aapt2','link','-I',android,'--manifest',manifest,'-o',unsigned])
    with zipfile.ZipFile(unsigned,'a') as archive: archive.write(dex/'classes.dex','classes.dex')
    run([build/'zipalign','-f','4',unsigned,aligned])
    keystore=temp/'ephemeral-test-signing.p12'
    # Public development-only password; no production signing identity is used.
    run([JAVA/'keytool','-genkeypair','-keystore',keystore,'-storetype','PKCS12','-alias','probe','-keyalg','RSA','-keysize','2048','-validity','2','-dname','CN=DocSafe Synthetic Probe','-storepass','docsafe-probe-only','-keypass','docsafe-probe-only','-noprompt'])
    try:
        run([build/'apksigner','sign','--ks',keystore,'--ks-key-alias','probe','--ks-pass','pass:docsafe-probe-only','--key-pass','pass:docsafe-probe-only','--out',signed,aligned])
        run([build/'apksigner','verify',signed])
        result=adb('install',signed);assert 'Success' in result.stdout;installed=True
        adb('shell','am','start','-W','-n',PACKAGE+'/.ExternalAccessProbe')
        pid=adb('shell','pidof',PACKAGE).stdout.strip();assert pid.isdigit(),'Probe process missing'
        found=None
        for attempt in range(20):
            output=adb('logcat','--pid',pid,'-d','-s','DocSafeExternalProbe:I','-t','100').stdout
            lines=[line for line in output.splitlines() if 'PASS_EXTERNAL_APP' in line or 'FAIL_EXTERNAL_APP' in line]
            if lines: found=lines[-1];break
            time.sleep(.25)
        assert found and 'PASS_EXTERNAL_APP checks=4' in found,found or 'No probe result'
        evidence={'serial':args.serial,'scope':'Separate unprivileged emulator APK; not physical-device/release acceptance',
            'target_exists_verified_from_own_debug_uid':True,
            'probe_apk_sha256':hashlib.sha256(signed.read_bytes()).hexdigest(),'checks':found,'permissions_requested':[],
            'cleanup':'Probe APK uninstalled in finally; temporary signing key/source outputs removed by TemporaryDirectory'}
    finally:
        if installed:
            removed=adb('uninstall',PACKAGE);assert 'Success' in removed.stdout,'Owned probe uninstall failed'
            assert 'package:' not in adb('shell','pm','path',PACKAGE,check=False).stdout,'Probe still installed'
    evidence['probe_uninstalled']=True
    destination.write_text(json.dumps(evidence,indent=2)+'\n')
    print(found)
