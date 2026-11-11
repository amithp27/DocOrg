#!/usr/bin/env python3
"""Fetch exact unadmitted LTC reference into a new cache only.

Run through resource_job.py. Pin acquired from the exact Android gitlink;
archive/inventory observed during initial acquisition, no signature claim.
Existing cache is refused; preserve partial attempts for reconciliation.
"""
from pathlib import Path,PurePosixPath
import urllib.request,tarfile,hashlib,json,sys,datetime,os
root=Path(__file__).resolve().parents[1]
from resource_job import inherited_lease_fd
lease=inherited_lease_fd()
commit='476a9579ae94f32b9ea9e2747bfb04b302370259'
folder=root/'.toolchains/libtomcrypt-reference'/commit;folder.mkdir(mode=0o700,parents=True)
archive=folder/'source.tar.gz';url='https://codeload.github.com/sqlcipher/libtomcrypt/tar.gz/'+commit
h=hashlib.sha256();size=0
with urllib.request.urlopen(urllib.request.Request(url,headers={'User-Agent':'DocSafe-unadmitted-reference'}),timeout=30) as stream, archive.open('xb') as out:
 while True:
  chunk=stream.read(65536)
  if not chunk:break
  size+=len(chunk)
  if size>8388608:raise RuntimeError('archive bound')
  h.update(chunk);out.write(chunk)
if h.hexdigest()!='d4c18f3ad1acb4c13ebde0f0956e792465f0c9cbd5d4862a327e5f0926f523fb':raise RuntimeError('Pinned archive mismatch')
source=folder/'source';source.mkdir(mode=0o700);rows=[];seen=set();total=0
with tarfile.open(archive) as tar:
 members=tar.getmembers()
 if len(members)>4096:raise RuntimeError('member bound')
 roots={PurePosixPath(m.name).parts[0] for m in members}
 if roots!={'libtomcrypt-'+commit}:raise RuntimeError('archive root')
 for member in members:
  p=PurePosixPath(member.name)
  if p.is_absolute() or '\\' in member.name or any(x in ('..','.') for x in p.parts):raise RuntimeError('path')
  rel=Path(*p.parts[1:]);name=str(rel)
  if name=='.':
   if not member.isdir():raise RuntimeError('root type')
   continue
  if name in seen or not(member.isdir() or member.isfile()):raise RuntimeError('duplicate or link/type')
  seen.add(name);target=source/rel
  if member.isdir():target.mkdir(mode=0o700,parents=True,exist_ok=True);continue
  if member.size<0 or member.size>4194304:raise RuntimeError('member size')
  total+=member.size
  if total>33554432:raise RuntimeError('expanded bound')
  target.parent.mkdir(mode=0o700,parents=True,exist_ok=True)
  content=tar.extractfile(member);length=0;digest=hashlib.sha256()
  with target.open('xb') as out:
   while True:
    chunk=content.read(65536)
    if not chunk:break
    length+=len(chunk)
    if length>member.size:raise RuntimeError('member overflow')
    digest.update(chunk);out.write(chunk)
  if length!=member.size:raise RuntimeError('truncated member')
  target.chmod(0o600);rows.append({'path':name,'bytes':length,'sha256':digest.hexdigest()})
manifest={'scope':'First pinned-commit acquisition, no upstream signature or app admission','commit':commit,'url':url,'archive_bytes':size,'archive_sha256':h.hexdigest(),'expanded_bytes':total,'files':rows}
(folder/'manifest.json').write_text(json.dumps(manifest,indent=2)+'\n')
build_url='https://raw.githubusercontent.com/sqlcipher/sqlcipher-android/94bdf2589942b11a53b7d9a005d5c1e66920d4e8/sqlcipher/src/main/jni/libtomcrypt/Android.mk'
with urllib.request.urlopen(build_url,timeout=30) as stream:
 build_file=stream.read(65537)
if len(build_file)!=16115 or hashlib.sha256(build_file).hexdigest()!='ac530e26a3bff3cbdb717430159096651a75e105b375b29ff1ac91fc84cd86da':raise RuntimeError('Pinned native source list mismatch')
(folder/'android-upstream.mk').open('xb').write(build_file)
print(json.dumps({k:v for k,v in manifest.items() if k!='files'}),flush=True);print('files',len(rows),flush=True)
