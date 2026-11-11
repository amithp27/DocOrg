#!/usr/bin/env python3
"""Fetch pinned unadmitted Community reference; run through resource_job.py.

New cache only; existing cache is never overwritten. Probe verifies its pins.
"""
from pathlib import Path,PurePosixPath
import urllib.request,json,hashlib,tarfile,os
root=Path(__file__).resolve().parents[1]
base=root/'.toolchains/sqlcipher-reference';base.mkdir(exist_ok=True)
commit='355d4db92d3404e71faa8088d071a71d767807f4'
tag='52252487a5cada9b430e8d4b20025790c5a6ba20'
expected_sha='fc5394c916beeabb1f43e2ac97d0827f36e8917f6675a00cca54537c32cb36a2'
folder=base/commit;folder.mkdir()
archive=folder/'source.tar.gz';url='https://codeload.github.com/sqlcipher/sqlcipher/tar.gz/'+commit
request=urllib.request.Request(url,headers={'User-Agent':'DocSafe-reference-feasibility'})
size=0;digest=hashlib.sha256()
with urllib.request.urlopen(request,timeout=30) as incoming,archive.open('xb') as out:
 while True:
  chunk=incoming.read(65536)
  if not chunk:break
  size+=len(chunk)
  if size>33554432:raise RuntimeError('Source archive bound')
  digest.update(chunk);out.write(chunk)
if digest.hexdigest()!=expected_sha:raise RuntimeError('Pinned source archive mismatch')
source=folder/'source';source.mkdir()
files=0;total=0;seen=set();inventory=[]
with tarfile.open(archive,'r:gz') as tar:
 members=tar.getmembers()
 if len(members)>16000:raise RuntimeError('Source count bound')
 roots={PurePosixPath(m.name).parts[0] for m in members}
 if len(roots)!=1 or not next(iter(roots)).startswith('sqlcipher-'):raise RuntimeError('Source root')
 for member in members:
  path=PurePosixPath(member.name)
  if path.is_absolute() or any(part in ('..','.') for part in path.parts) or '\\' in member.name:raise RuntimeError('Source path')
  relative=Path(*path.parts[1:])
  if str(relative)=='.':
   if not member.isdir():raise RuntimeError('Source root type')
   continue
  if str(relative) in seen:raise RuntimeError('Duplicate source member')
  seen.add(str(relative));target=source/relative
  if not(member.isdir() or member.isfile()):raise RuntimeError('Unsupported source link/type')
  total+=member.size
  if total>268435456:raise RuntimeError('Expanded source bound')
  if member.isdir():target.mkdir(parents=True,exist_ok=True);continue
  target.parent.mkdir(parents=True,exist_ok=True);content=tar.extractfile(member)
  h=hashlib.sha256();written=0
  with target.open('xb') as output:
   while True:
    chunk=content.read(65536)
    if not chunk:break
    output.write(chunk);h.update(chunk);written+=len(chunk)
  if written!=member.size:raise RuntimeError('Incomplete source member')
  target.chmod(0o700 if member.mode&0o100 else 0o600)
  inventory.append({'path':str(relative),'bytes':written,'sha256':h.hexdigest()});files+=1
manifest={'scope':'Unadmitted isolated Community source feasibility; no application dependency','tag':'v4.20.0','tag_object':tag,'commit':commit,'url':url,'archive_bytes':size,'archive_sha256':digest.hexdigest(),'source_files':files,'expanded_bytes':total,'signature_verification':'NOT_RUN','files':inventory}
(folder/'manifest.json').write_text(json.dumps(manifest,indent=2)+'\n')
(root/'.local/verification/sqlcipher-reference-location.json').write_text(json.dumps({'folder':str(folder.relative_to(root)),'commit':commit,'archive_sha256':digest.hexdigest()},indent=2)+'\n')
print('SOURCE_REFERENCE',commit,'archive_bytes',size,'sha256',digest.hexdigest(),'files',files,'expanded_bytes',total,flush=True)
