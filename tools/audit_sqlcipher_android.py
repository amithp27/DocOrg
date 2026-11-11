#!/usr/bin/env python3
"""Inspect pinned Community Android artifacts; resource guard required. No app dependency."""
from pathlib import Path
import datetime,hashlib,json,os,struct,sys,urllib.request,urllib.error,zipfile,xml.etree.ElementTree as ET
root=Path(__file__).resolve().parents[1];sys.path.insert(0,str(root/'tools'))
from resource_job import inherited_lease_fd,LEASE_FD_ENV,LEASE_VERSION_ENV
from probe_sqlcipher_commoncrypto import run_leased_process
lease=inherited_lease_fd();stamp=datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%S%fZ')+'-'+str(os.getpid())
folder=root/'.toolchains/sqlcipher-android-reference'/stamp;folder.mkdir(parents=True)
def fetch(url,name,maximum):
 target=folder/name;total=0;h=hashlib.sha256()
 req=urllib.request.Request(url,headers={'User-Agent':'DocSafe-Community-artifact-audit'})
 with urllib.request.urlopen(req,timeout=30) as source,target.open('xb') as output:
  while True:
   part=source.read(65536)
   if not part:break
   total+=len(part)
   if total>maximum:raise RuntimeError('Artifact bound')
   h.update(part);output.write(part)
 return {'path':str(target.relative_to(root)),'url':url,'bytes':total,'sha256':h.hexdigest()}
base='https://repo.maven.apache.org/maven2/net/zetetic/sqlcipher-android/4.20.0/sqlcipher-android-4.20.0'
state={'status':'PENDING','version':'4.20.0','scope':'Artifact inspection only, no runtime/app/dependency admission','artifacts':[],'signature_verification':'NOT_RUN'}
evidence=root/'.local/verification/sqlcipher-android-artifacts';evidence.mkdir(exist_ok=True);report=evidence/(stamp+'.json')
with report.open('x') as output:json.dump(state,output)
try:
 for suffix,maximum in [('.pom',65536),('.aar',33554432),('.module',131072)]:
  try:state['artifacts'].append(fetch(base+suffix,'upstream'+suffix,maximum))
  except urllib.error.HTTPError as error:
   if suffix=='.module' and error.code==404:state['module_metadata']='NOT_AVAILABLE';continue
   raise
 try:
  checksum=fetch(base+'.aar.sha256','upstream.aar.sha256',1024);state['artifacts'].append(checksum)
  expected=(root/checksum['path']).read_text().strip().split()[0].lower()
  actual=next(row['sha256'] for row in state['artifacts'] if row['path'].endswith('.aar'))
  if expected!=actual:raise RuntimeError('Maven checksum mismatch')
  state['maven_sha256_match']=True
 except urllib.error.HTTPError as error:
  if error.code!=404:raise
  state['maven_sha256_match']='NOT_AVAILABLE'
 pins={'.aar':'1e57857adfd29e2f5ddb4686e1e5ec6659920220d4bf182fdb5ef085b5577100','.pom':'9d882f462c6fb4063b1c3bfb3df913c5929bf8cf73d7f6787f341672f23c1549','.module':'92a4483933d8406e4de4698e28091c58845579895f897fc522d3ff05df6b37f8'}
 for suffix,digest in pins.items():
  path=folder/('upstream'+suffix)
  if not path.is_file() or hashlib.sha256(path.read_bytes()).hexdigest()!=digest:raise RuntimeError('Pinned artifact mismatch')
 pom=(folder/'upstream.pom').read_bytes()
 if b'<!DOCTYPE' in pom or b'<!ENTITY' in pom:raise RuntimeError('Unsupported XML declarations')
 tree=ET.fromstring(pom);ns={'m':'http://maven.apache.org/POM/4.0.0'}
 state['licenses']=[{child.tag.split('}')[-1]:child.text for child in license} for license in tree.findall('m:licenses/m:license',ns)]
 state['dependencies']=[{child.tag.split('}')[-1]:child.text for child in dep} for dep in tree.findall('m:dependencies/m:dependency',ns)]
 state['native']=[];abi_machine={'arm64-v8a':183,'armeabi-v7a':40,'x86':3,'x86_64':62}
 readelf=root/'.toolchains/android-sdk/ndk/28.2.13676358/toolchains/llvm/prebuilt/darwin-x86_64/bin/llvm-readelf'
 with zipfile.ZipFile(folder/'upstream.aar') as archive:
  entries=archive.infolist();state['archive_entries']=[info.filename for info in entries]
  if len(entries)>4096 or sum(i.file_size for i in entries)>134217728:raise RuntimeError('AAR expansion bound')
  for abi,machine in abi_machine.items():
   name='jni/'+abi+'/libsqlcipher.so';info=archive.getinfo(name)
   if info.file_size>33554432:raise RuntimeError('Native library bound')
   data=archive.read(name)
   if data[:4]!=b'\x7fELF' or data[5]!=1:raise RuntimeError('Unexpected ELF')
   bits=data[4];header=struct.unpack_from('<16sHHIQQQIHHHHHH' if bits==2 else '<16sHHIIIIIHHHHHH',data)
   if bits not in (1,2) or header[2]!=machine or header[1]!=3:raise RuntimeError('Unexpected ABI/ELF kind')
   phoff,entsize,count=header[5],header[9],header[10];segments=[]
   if count>1024:raise RuntimeError('ELF program count')
   for i in range(count):
    values=struct.unpack_from('<IIQQQQQQ' if bits==2 else '<IIIIIIII',data,phoff+i*entsize)
    if values[0]==1:
     offset,address,alignment=(values[2],values[3],values[7]) if bits==2 else (values[1],values[2],values[7])
     segments.append({'offset':offset,'virtual_address':address,'alignment':alignment})
   if not segments or any(s['alignment']<16384 or s['offset']%16384!=s['virtual_address']%16384 for s in segments):raise RuntimeError('16KiB ELF alignment')
   target=folder/abi/'libsqlcipher.so';target.parent.mkdir();target.write_bytes(data)
   row={'abi':abi,'bytes':len(data),'sha256':hashlib.sha256(data).hexdigest(),'load_segments':segments}
   if readelf.is_file():
    log=folder/(abi+'-symbols.log')
    with log.open('x') as output:code=run_leased_process([str(readelf),'--dyn-syms','--dynamic',str(target)],cwd=folder,env={'PATH':'/usr/bin:/bin','LANG':'C',LEASE_FD_ENV:str(lease),LEASE_VERSION_ENV:'1'},output=output,lease=lease,timeout=20)
    if code:raise RuntimeError('ELF symbols inspection')
    text=log.read_text();symbols={line.split()[-1].split('@')[0] for line in text.splitlines() if line.strip() and len(line.split())>=8 and line.split()[6]!='UND'}
    wanted=['sqlite3_open_v2','sqlite3_key','sqlite3_close','sqlite3_prepare_v2','sqlite3_step','sqlite3_finalize','sqlite3_interrupt','sqlite3_bind_blob','sqlite3_bind_text','JNI_OnLoad']
    row['selected_exports']={name:name in symbols for name in wanted}
    row['needed']=[line.strip() for line in text.splitlines() if '(NEEDED)' in line]
    row['symbols_log']=str(log.relative_to(root))
   state['native'].append(row)
 state['status']='INSPECTED_NOT_ADMITTED'
except BaseException as error:
 state['status']='FAIL';state['failure_type']=type(error).__name__;raise
finally:
 report.write_text(json.dumps(state,indent=2)+'\n');print(state['status'],str(report.relative_to(root)),flush=True)
 if state.get('native'):print(json.dumps([{k:v for k,v in row.items() if k in ['abi','bytes','selected_exports','needed']} for row in state['native']],indent=2),flush=True)
