#!/usr/bin/env python3
"""Automate ONLY DocSafe generated-data save/reopen and Home/resume tests."""
import argparse
from pathlib import Path
import subprocess
import time
import re
import json

ROOT=Path(__file__).resolve().parent.parent
ADB=ROOT/'.toolchains/android-sdk/platform-tools/adb'
PACKAGE='dev.docorg.docorg'
ACTIVITY=PACKAGE+'/.CatalogBridgeProbeActivity'

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--serial',required=True)
    parser.add_argument('--mode',choices=['sequence','large'],default='sequence')
    args=parser.parse_args()
    def adb(*command):
        return subprocess.run([str(ADB),'-s',args.serial,*command],check=True,
            capture_output=True,text=True,timeout=30).stdout
    def wait(stage):
        deadline=time.monotonic()+(180 if args.mode=='large' else 45)
        samples=[];last_sample=0
        while time.monotonic()<deadline:
            try: pids=adb('shell','pidof',PACKAGE).strip().split()
            except subprocess.CalledProcessError: pids=[]
            if pids:
                output=adb('logcat','-d','--pid='+pids[0],'-s','DocSafeCatalogBridge:I','*:S')
                if 'FAIL_' in output: raise RuntimeError('Synthetic bridge failed; inspect DocSafeCatalogBridge diagnostics')
                if time.monotonic()-last_sample>=1:
                    memory=adb('shell','dumpsys','meminfo','--local',pids[0])
                    match=re.search(r'TOTAL PSS:\s*(\d+)',memory)
                    if match:samples.append(int(match.group(1)))
                    last_sample=time.monotonic()
                if stage in output:
                    print(json.dumps({'stage':stage,'sampled_process_pss_kib':max(samples) if samples else None,
                        'samples':len(samples),'result_line':next(line for line in output.splitlines() if stage in line)}),flush=True)
                    return
            time.sleep(.25)
        raise TimeoutError('Did not reach '+stage+'; phone may need manual unlock')
    previous=adb('shell','settings','get','global','stay_on_while_plugged_in').strip()
    try:
        # Prevent idle sleep while plugged in; never changes/unlocks screen lock.
        adb('shell','settings','put','global','stay_on_while_plugged_in','2')
        adb('shell','input','keyevent','KEYCODE_WAKEUP')
        for mode in (['large'] if args.mode=='large' else ['normal','background','normal']):
            adb('shell','am','start','-S','-n',ACTIVITY,'--ez','runSynthetic','true','--es','mode',mode)
            if mode=='background':
                wait('READY_BACKGROUND')
                adb('shell','input','keyevent','KEYCODE_HOME')
                time.sleep(.5)
                adb('shell','am','start','--activity-reorder-to-front','--activity-single-top','-n',ACTIVITY)
            wait('PASS_BACKGROUND' if mode=='background' else 'PASS_LARGE' if mode=='large' else 'PASS_NORMAL')
            print('PASS: Android catalog bridge '+mode,flush=True)
    finally:
        if previous=='null':adb('shell','settings','delete','global','stay_on_while_plugged_in')
        else:adb('shell','settings','put','global','stay_on_while_plugged_in',previous)
        restored=adb('shell','settings','get','global','stay_on_while_plugged_in').strip()
        if restored!=previous:raise RuntimeError('Restore the original plugged-in wake setting: '+previous)
        print('Restored original plugged-in wake setting.',flush=True)

if __name__=='__main__':main()
