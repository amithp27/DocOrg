#!/usr/bin/env python3
"""Build disposable generated-image Share receiver (no app permissions)."""
from pathlib import Path
import os,subprocess,tempfile,zipfile,datetime,json,hashlib
from resource_job import inherited_lease_fd,blockers
ROOT=Path(__file__).resolve().parents[1];lease=inherited_lease_fd()
if blockers():raise RuntimeError('Defer actor compilation while other heavy tools run')
SDK=ROOT/'.toolchains/android-sdk';JAVA=ROOT/'.toolchains/jdk-21.0.13+9/Contents/Home/bin'
folder=ROOT/'.local/verification/workflow-validation-20261113'/('receiver-build-'+datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%SZ'));folder.mkdir()
source=ROOT/'tools/source-proof/WorkflowShareReceiver.java'
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
source_sha=sha(source)
build=max((p for p in (SDK/'build-tools').iterdir() if all((p/n).is_file() for n in ['aapt2','d8','zipalign','apksigner'])),key=lambda p:tuple(map(int,p.name.split('.'))))
env=os.environ.copy();env.update(JAVA_HOME=str(JAVA.parent),JAVA_TOOL_OPTIONS='-Xmx192m -XX:ActiveProcessorCount=1')
def run(args):subprocess.run(list(map(str,args)),env=env,check=True,capture_output=True,text=True,timeout=90,pass_fds=(lease,))
with tempfile.TemporaryDirectory(prefix='docsafe-receiver-build-') as tmp:
 temp=Path(tmp);classes=temp/'classes';classes.mkdir();dex=temp/'dex';dex.mkdir()
 manifest=temp/'AndroidManifest.xml';manifest.write_text('''<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="dev.docsafe.workflowreceiver"><uses-sdk android:minSdkVersion="30" android:targetSdkVersion="35"/><queries><package android:name="dev.docorg.docorg"/></queries><application android:label="DocSafe QA Receiver" android:theme="@android:style/Theme.Material.NoActionBar" android:allowBackup="false"><activity android:name=".WorkflowShareReceiver" android:exported="true"><intent-filter><action android:name="android.intent.action.SEND"/><category android:name="android.intent.category.DEFAULT"/><data android:mimeType="image/*"/></intent-filter></activity></application></manifest>''')
 android=SDK/'platforms/android-36/android.jar'
 run([JAVA/'javac','-source','17','-target','17','-cp',android,'-d',classes,source])
 run([build/'d8','--lib',android,'--min-api','30','--output',dex,*classes.rglob('*.class')])
 unsigned=temp/'unsigned.apk';aligned=temp/'aligned.apk';apk=folder/'workflowreceiver.apk'
 run([build/'aapt2','link','-I',android,'--manifest',manifest,'-o',unsigned])
 with zipfile.ZipFile(unsigned,'a') as out:out.write(dex/'classes.dex','classes.dex')
 run([build/'zipalign','-f','4',unsigned,aligned])
 key=temp/'ephemeral-test-signing.p12'
 # Public test-only password; ephemeral key never becomes an app signing identity.
 run([JAVA/'keytool','-genkeypair','-keystore',key,'-storetype','PKCS12','-alias','probe','-keyalg','RSA','-keysize','2048','-validity','2','-dname','CN=DocSafe Synthetic Probe','-storepass','docsafe-probe-only','-keypass','docsafe-probe-only','-noprompt'])
 run([build/'apksigner','sign','--ks',key,'--ks-key-alias','probe','--ks-pass','pass:docsafe-probe-only','--key-pass','pass:docsafe-probe-only','--out',apk,aligned]);run([build/'apksigner','verify',apk])
 assert sha(source)==source_sha
 state={'status':'PASS_BUILD_ONLY','apk':str(apk.relative_to(ROOT)),'apk_sha256':sha(apk),'source_sha256':source_sha,'permissions_requested':[],'ephemeral_key_removed':True,'scope':'Build only; no executed Android test'}
(folder/'report.json').write_text(json.dumps(state,indent=2)+'\n');(folder.parent/'latest-receiver-build.json').write_text(json.dumps({'report':str((folder/'report.json').relative_to(ROOT))},indent=2)+'\n');print(folder)
