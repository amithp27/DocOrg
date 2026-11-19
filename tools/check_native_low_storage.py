#!/usr/bin/env python3
"""Actual OS ENOSPC on one private 32MiB HFS+ image, never the host filesystem.
Prepare/review only until root explicitly invokes --execute-owned-image under the
PRIMARY resource guard. No Android F2FS, authentication or physical power-loss gate.
"""
import argparse
import datetime
import hashlib
import json
import os
from pathlib import Path
import plistlib
import secrets
import signal
import subprocess
import time
from resource_job import inherited_lease_fd

ROOT = Path(__file__).resolve().parents[1]
CAPACITY = 64 * 1024 * 1024
DEADLINE = 180


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument('--execute-owned-image', action='store_true', required=True)
    cli.parse_args()
    lease = inherited_lease_fd()
    for required in ['/usr/bin/hdiutil', '/usr/sbin/diskutil']:
        if not Path(required).is_file():
            raise SystemExit('BLOCKED: required macOS disk-image tool unavailable: '+required)
    folder = ROOT / '.local/verification' / ('native-low-storage-'+datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%S%fZ'))
    folder.mkdir(mode=0o700)
    # Canonical path before any mount; only this new child mountpoint is usable.
    folder = folder.resolve(strict=True)
    image, mount = folder/'owned-32MiB.dmg', folder/'owned-mount'
    mount.mkdir(mode=0o700)
    host_device = os.stat(folder).st_dev
    host_available = os.statvfs(folder).f_bavail * os.statvfs(folder).f_frsize
    state = {'status': 'RUNNING', 'scope': __doc__, 'image': str(image), 'mount': str(mount),
        'whole_deadline_seconds': DEADLINE, 'host_available_bytes': host_available,
        'device': None, 'mount_device': None, 'steps': [],
        'limitations': ['Host HFS+ image only; not Android/F2FS, physical power loss or app authentication',
            'OS ENOSPC recognized from actual IOException reason under LANG=C plus verified small mounted filesystem',
            'No filler/source/pending/image deletion; only exact owned attached device is detached',
            'Successful normal reopen after ENOSPC is not evidence of crash/power-loss durability']}
    sources = [Path(__file__).resolve(), ROOT/'tools/storage-proof/NativeLowStorageProof.java',
        ROOT/'apps/docorg/android/app/src/debug/java/dev/docorg/docorg/storage/ExperimentalStorageCoordinator.java']
    state['head'] = subprocess.check_output(['git','rev-parse','HEAD'],cwd=ROOT,text=True).strip()
    state['source_sha256_before'] = {str(p.relative_to(ROOT)):sha(p) for p in sources}
    env = dict(os.environ, LANG='C', LC_ALL='C')
    start = time.monotonic()
    active = None
    attached = False
    java = ROOT/'.toolchains/jdk-21.0.13+9/Contents/Home/bin'
    def checkpoint():
        (folder/'report.json').write_text(json.dumps(state,indent=2)+'\n')
    def run(label, args, timeout=30, cleanup=False):
        nonlocal active
        # Reserve45s for owned-device reconciliation/detach; all work+cleanup
        # shares the180s deadline. Timeout closeout can never become PASS.
        remaining = (DEADLINE if cleanup else DEADLINE-45)-(time.monotonic()-start)
        if remaining <= 0:
            raise TimeoutError('180s whole-job deadline')
        with (folder/(label+'.stdout')).open('wb') as out, (folder/(label+'.stderr')).open('wb') as err:
            active = subprocess.Popen(list(map(str,args)),cwd=ROOT,env=env,stdout=out,stderr=err,pass_fds=(lease,),start_new_session=True)
            step={'label':label,'command':list(map(str,args)),'pid':active.pid,'pgid':active.pid}
            state['steps'].append(step); checkpoint()
            try:
                step['exit']=active.wait(timeout=min(timeout,remaining))
            except subprocess.TimeoutExpired:
                step['timeout']=True
                try: os.killpg(active.pid,signal.SIGTERM)
                except ProcessLookupError: pass
                try: active.wait(timeout=3)
                except subprocess.TimeoutExpired:
                    try: os.killpg(active.pid,signal.SIGKILL)
                    except ProcessLookupError: pass
                    active.wait(timeout=3)
                raise
            if label in ('compile','proof'):
                observed=subprocess.run(['/bin/ps','-axo','pid=,pgid='],capture_output=True,text=True,timeout=5)
                members=[row.split()[0] for row in observed.stdout.splitlines() if len(row.split())==2 and row.split()[1]==str(active.pid)]
                step['group_closed']=observed.returncode==0 and not members
                if not step['group_closed']:raise RuntimeError('Owned Java process-group shutdown unverified')
            active=None
        if step['exit']:
            raise RuntimeError(label+' exit '+str(step['exit'])+'; inspect bounded logs')
        return (folder/(label+'.stdout')).read_bytes()
    def image_info(label):
        data=plistlib.loads(run(label,['/usr/bin/hdiutil','info','-plist'],timeout=10,cleanup=True))
        images=[item for item in data.get('images',[]) if item.get('image-path') and Path(item['image-path']).resolve()==image]
        if len(images)>1: raise RuntimeError('Ambiguous owned disk-image identity')
        return images[0] if images else None
    def owned_entities(info):
        require = lambda value: value is not None and str(value).startswith('/dev/disk') and str(value).replace('/dev/disk','',1).replace('s','').isdigit()
        entities=info.get('system-entities',[])
        mounted=[e for e in entities if e.get('mount-point')==str(mount)]
        if len(mounted)!=1 or not require(mounted[0].get('dev-entry')):
            raise RuntimeError('Owned image does not have exactly the requested mount')
        # Select whole-device entry only from this exact image's own entity list.
        disks=[e['dev-entry'] for e in entities if require(e.get('dev-entry')) and 's' not in e['dev-entry'].removeprefix('/dev/disk')]
        if len(disks)!=1: raise RuntimeError('Cannot bind exactly one whole owned device')
        if not mounted[0]['dev-entry'].startswith(disks[0]+'s') and mounted[0]['dev-entry']!=disks[0]:
            raise RuntimeError('Mounted device is not a partition of owned device')
        return disks[0],mounted[0]['dev-entry']
    try:
        if host_available <= 1024**3: raise RuntimeError('BLOCKED: host filesystem must independently have >1GiB available')
        if image.exists() or os.stat(mount).st_dev!=host_device or list(mount.iterdir()):
            raise RuntimeError('BLOCKED: fresh private image/mount prerequisites differ')
        classes=folder/'classes';classes.mkdir()
        run('compile',[java/'javac','-J-Xmx96m','-d',classes,sources[2],sources[1]],timeout=40)
        run('create',['/usr/bin/hdiutil','create','-size','32m','-fs','HFS+','-type','UDRW','-volname','DocSafeOwnedLowSpace',image],timeout=30)
        if not image.is_file() or image.is_symlink() or image.stat().st_size>CAPACITY:
            raise RuntimeError('BLOCKED: image file exceeds bounded 64MiB fixture')
        # Keep the plist output as an owned handle receipt even if later checks fail.
        attach=plistlib.loads(run('attach',['/usr/bin/hdiutil','attach','-plist','-nobrowse','-noautoopen','-mountpoint',mount,image],timeout=30))
        attached=True
        info=image_info('verify-owned-attach')
        if info is None: raise RuntimeError('BLOCKED: attached image ownership unverified')
        device,partition=owned_entities(info)
        state['device'],state['mount_device']=device,partition; checkpoint()
        if attach.get('system-entities') is None: raise RuntimeError('BLOCKED: missing attach device receipt')
        stats=os.statvfs(mount)
        capacity=stats.f_blocks*stats.f_frsize
        disk=plistlib.loads(run('verify-filesystem',['/usr/sbin/diskutil','info','-plist',mount],timeout=10))
        if (os.stat(mount).st_dev==host_device or not 0<capacity<=CAPACITY or
                disk.get('FilesystemType')!='hfs' or disk.get('MountPoint')!=str(mount) or
                '/dev/'+str(disk.get('DeviceIdentifier'))!=partition):
            raise RuntimeError('BLOCKED: mounted image filesystem/capacity/device identity differs')
        state['verified_capacity_bytes']=capacity
        state['verified_owned_mount']=True
        token=secrets.token_hex(16)
        permit=mount/'runner-permit.txt'
        with permit.open('x') as out: out.write(token);out.flush();os.fsync(out.fileno())
        output=run('proof',[java/'java','-Xmx96m','-XX:ActiveProcessorCount=1','-cp',classes,'NativeLowStorageProof',mount,token],timeout=90).decode()
        records=[json.loads(line[7:]) for line in output.splitlines() if line.startswith('RESULT ')]
        if len(records)!=1 or records[0].get('status')!='PASS_HOST_HFS_OS_ENOSPC_ONLY':
            raise RuntimeError('Missing actual executed OS ENOSPC proof result')
        state['proof']=records[0]
        state['status']='PASS_HOST_HFS_OS_ENOSPC_ONLY'
    except Exception as error:
        state['status']='BLOCKED' if 'BLOCKED:' in str(error) else 'FAIL'
        state['error']=type(error).__name__+': '+str(error)
    finally:
        if active is not None:
            # A Java timeout/anomalous descendant is bounded to this owned group.
            # A hdiutil timeout was already joined; attachment uses its device handle.
            try:os.killpg(active.pid,signal.SIGTERM)
            except ProcessLookupError:pass
            try:active.wait(timeout=2)
            except subprocess.TimeoutExpired:
                try:os.killpg(active.pid,signal.SIGKILL)
                except ProcessLookupError:pass
                active.wait(timeout=2)
        # A timed-out direct child has been joined before reaching detach.
        # Reconcile only this image path; never detach an unbound/other device.
        try:
            info=image_info('cleanup-owned-info')
            if info is not None:
                device,partition=owned_entities(info)
                if state['device'] is not None and device!=state['device']:
                    raise RuntimeError('Owned device changed; refusing detach')
                state['device'],state['mount_device']=device,partition;checkpoint()
                run('detach-owned',['/usr/bin/hdiutil','detach',device],timeout=15,cleanup=True)
                if image_info('verify-detached') is not None or os.stat(mount).st_dev!=host_device:
                    raise RuntimeError('Detach outcome not verified')
                state['detached_verified']=True
            elif not attached:
                state['detached_verified']=True
            else:
                # No longer listed and mount identity restored is sufficient.
                state['detached_verified']=os.stat(mount).st_dev==host_device
                if not state['detached_verified']: raise RuntimeError('Mount still active without owned image receipt')
        except Exception as error:
            state['status']='BLOCKED_ATTACHMENT_SHUTDOWN_UNKNOWN'
            state['detach_error']=str(error)
            state['detached_verified']=False
        state['elapsed_seconds']=time.monotonic()-start
        state['source_sha256_after']={str(p.relative_to(ROOT)):sha(p) for p in sources}
        state['source_unchanged']=state['source_sha256_before']==state['source_sha256_after']
        if not state['source_unchanged']:state['status']='FAIL_SOURCE_CHANGED'
        if state['elapsed_seconds']>DEADLINE and state['status']=='PASS_HOST_HFS_OS_ENOSPC_ONLY':state['status']='FAIL_DEADLINE'
        checkpoint();print(state['status'],folder,flush=True)
    return 0 if state['status']=='PASS_HOST_HFS_OS_ENOSPC_ONLY' else 1


if __name__=='__main__':
    raise SystemExit(main())
