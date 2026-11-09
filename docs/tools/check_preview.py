#!/usr/bin/env python3
"""Bounded local Firefox checks for the fictional HTML design preview.

Uses only Python's standard library and an already-installed Firefox's
loopback Marionette endpoint. No geckodriver, package install, real clipboard,
account, document, mail composer or product/native test is involved.
"""
from __future__ import annotations

import argparse
import base64
from datetime import datetime, timedelta, timezone
import hashlib
import json
import os
from pathlib import Path
import shutil
import signal
import socket
import subprocess
import tempfile
import time
from urllib.parse import urlencode


SCREENS = ("wallet", "identity", "trips", "trip", "review", "share", "settings", "profile")
ELEMENT_KEY = "element-6066-11e4-a52e-4f735466cecf"
PROBE = r"""
window.__previewProbe={clipboardWrites:0,clipboardReads:0,shares:0,opens:0,fetches:0,xhr:0,mailtos:0};
const p=window.__previewProbe;
Object.defineProperty(navigator,'clipboard',{configurable:true,value:{
  writeText:async()=>{p.clipboardWrites++;},write:async()=>{p.clipboardWrites++;},
  readText:async()=>{p.clipboardReads++;return '';},read:async()=>{p.clipboardReads++;return [];}
}});
Object.defineProperty(navigator,'share',{configurable:true,value:async()=>{p.shares++;}});
window.open=()=>{p.opens++;return null;};
window.fetch=()=>{p.fetches++;return Promise.reject(new Error('Blocked by preview check'));};
window.XMLHttpRequest=function(){p.xhr++;throw new Error('Blocked by preview check');};
document.addEventListener('click',e=>{if(e.target.closest('a[href^="mailto:"]')){p.mailtos++;e.preventDefault();}},true);
return true;
"""


class Browser:
    def __init__(self, executable: str, settle: float, reduced_motion: bool = False):
        self.executable = executable
        self.settle = settle
        self.reduced_motion = reduced_motion
        self.sock = None
        self.proc = None
        self.ident = 0
        self.stopped = False
        self.info = {}

    def __enter__(self):
        self.temp = tempfile.TemporaryDirectory(prefix="docwallet-preview-")
        temporary = Path(self.temp.name)
        profile = temporary / "profile"
        profile.mkdir()
        with socket.socket() as reservation:
            reservation.bind(("127.0.0.1", 0))
            port = reservation.getsockname()[1]
        prefs = {
            "marionette.port": port,
            "marionette.host": "127.0.0.1",
            "browser.shell.checkDefaultBrowser": False,
            "browser.startup.page": 0,
            "browser.startup.homepage": "about:blank",
            "browser.aboutwelcome.enabled": False,
            "browser.newtabpage.enabled": False,
            "browser.startup.homepage_override.mstone": "ignore",
            "datareporting.policy.dataSubmissionEnabled": False,
            "datareporting.healthreport.uploadEnabled": False,
            "toolkit.telemetry.enabled": False,
            "app.update.auto": False,
            "app.normandy.enabled": False,
            "app.shield.optoutstudies.enabled": False,
            "browser.safebrowsing.downloads.enabled": False,
            "network.dns.disablePrefetch": True,
            "network.prefetch-next": False,
            "network.trr.mode": 5,
            # Fail closed through a local discard endpoint for non-loopback HTTP(S).
            "network.proxy.type": 1,
            "network.proxy.http": "127.0.0.1",
            "network.proxy.http_port": 9,
            "network.proxy.ssl": "127.0.0.1",
            "network.proxy.ssl_port": 9,
            "network.proxy.no_proxies_on": "localhost,127.0.0.1",
            "ui.prefersReducedMotion": int(self.reduced_motion),
        }
        (profile / "user.js").write_text("\n".join(
            "user_pref(" + json.dumps(key) + "," + json.dumps(value) + ");"
            for key, value in prefs.items()
        ) + "\n")
        self.log = (temporary / "firefox.log").open("w")
        try:
            self.proc = subprocess.Popen(
                [self.executable, "--headless", "--no-remote", "--marionette", "--profile", str(profile)],
                stdout=self.log, stderr=self.log, start_new_session=True,
            )
            deadline = time.monotonic() + 30
            while time.monotonic() < deadline:
                try:
                    self.sock = socket.create_connection(("127.0.0.1", port), timeout=1)
                    break
                except OSError:
                    if self.proc.poll() is not None:
                        raise RuntimeError("Fresh Firefox exited before local automation was ready")
                    time.sleep(.2)
            if self.sock is None:
                raise RuntimeError("Firefox loopback automation unavailable after 30 seconds")
            self.sock.settimeout(20)
            self._recv()  # Protocol greeting, deliberately not copied to evidence.
            response = self.command("WebDriver:NewSession", capabilities={})
            capabilities = response.get("capabilities", response.get("value", {}).get("capabilities", {}))
            self.info = {key: capabilities.get(key) for key in ("browserName", "browserVersion", "platformName")}
            self.command("WebDriver:SetWindowRect", width=470, height=1000)
            return self
        except BaseException:
            self.close()
            raise

    def _recv(self):
        header = bytearray()
        while not header.endswith(b":"):
            byte = self.sock.recv(1)
            if not byte:
                raise RuntimeError("Firefox automation connection closed")
            header.extend(byte)
        count = int(header[:-1])
        data = bytearray()
        while len(data) < count:
            part = self.sock.recv(count - len(data))
            if not part:
                raise RuntimeError("Incomplete Firefox automation response")
            data.extend(part)
        return json.loads(data)

    def command(self, name, **params):
        self.ident += 1
        data = json.dumps([0, self.ident, name, params]).encode()
        self.sock.sendall(str(len(data)).encode() + b":" + data)
        response = self._recv()
        if response[2]:
            problem = response[2]
            raise RuntimeError(name + ": " + str(problem.get("error", "automation error")))
        return response[3]

    def js(self, script, *args):
        result = self.command("WebDriver:ExecuteScript", script=script, args=list(args),
                              newSandbox=False, sandbox="default", line=1,
                              filename="docwallet-preview-check")
        return result.get("value", result) if isinstance(result, dict) else result

    def wait(self, condition, timeout=4):
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            value = condition()
            if value:
                return value
            time.sleep(.05)
        raise AssertionError("Timed out waiting for fictional preview state")

    def navigate(self, samples, screen="wallet", **params):
        query = {"screen": screen, "embed": "1", **params}
        self.command("WebDriver:Navigate", url=(samples / "index.html").as_uri() + "?" + urlencode(query))
        self.wait(lambda: self.js("return !!document.querySelector('#screen-content h1');"))
        # Let the 160-ms arrival animation finish before any screenshot.
        time.sleep(self.settle)
        self.js(PROBE)

    def click(self, selector):
        """Real WebDriver find/click, including scrolling into the phone scroller."""
        found = self.command("WebDriver:FindElement", using="css selector", value=selector)
        element = found.get("value", found)
        self.command("WebDriver:ElementClick", id=element[ELEMENT_KEY])
        time.sleep(.06)

    def dom_click(self, selector):
        """Explicit DOM fallback for checks that need no pointer hit testing."""
        self.js("const e=document.querySelector(arguments[0]);if(!e)throw Error('Missing control');e.click();", selector)
        time.sleep(.06)

    def input(self, selector, value):
        self.js("const e=document.querySelector(arguments[0]);e.value=arguments[1];e.dispatchEvent(new Event('input',{bubbles:true}));", selector, value)

    def key(self, value, shift=False):
        actions = []
        if shift:
            actions.append({"type": "keyDown", "value": "\ue008"})
        actions += [{"type": "keyDown", "value": value}, {"type": "keyUp", "value": value}]
        if shift:
            actions.append({"type": "keyUp", "value": "\ue008"})
        self.command("WebDriver:PerformActions", actions=[{"type": "key", "id": "preview-keyboard", "actions": actions}])
        self.command("WebDriver:ReleaseActions")
        time.sleep(.06)

    def confirm(self):
        self.wait(lambda: self.js("return document.querySelector('dialog').open;"))
        self.click("#dialog-confirm")
        self.wait(lambda: self.js("return !document.querySelector('dialog').open;"))

    def screenshot(self, output):
        time.sleep(self.settle)
        result = self.command("WebDriver:TakeScreenshot", full=True)
        encoded = result.get("value", result) if isinstance(result, dict) else result
        output.write_bytes(base64.b64decode(encoded))

    def close(self):
        self.stopped = False
        root_group_stopped = False
        if self.sock:
            try:
                self.command("WebDriver:DeleteSession")
            except (OSError, RuntimeError, ValueError):
                pass
            self.sock.close()
            self.sock = None
        if self.proc:
            try:
                # This group belongs to the fresh start_new_session process.
                # It may outlive its root, so do not key group cleanup on poll().
                try:
                    os.killpg(self.proc.pid, signal.SIGTERM)
                except ProcessLookupError:
                    pass
                self.proc.wait(timeout=8)
            except subprocess.TimeoutExpired:
                try:
                    os.killpg(self.proc.pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
                self.proc.wait(timeout=4)
            except ProcessLookupError:
                pass
            def group_exists():
                try:
                    os.killpg(self.proc.pid, 0)
                    return True
                except ProcessLookupError:
                    return False
            deadline = time.monotonic() + 3
            while group_exists() and time.monotonic() < deadline:
                time.sleep(.05)
            if group_exists():
                os.killpg(self.proc.pid, signal.SIGKILL)
                deadline = time.monotonic() + 3
                while group_exists() and time.monotonic() < deadline:
                    time.sleep(.05)
            root_group_stopped = self.proc.poll() is not None and not group_exists()
        if hasattr(self, "log"):
            self.log.close()
        if hasattr(self, "temp"):
            self.temp.cleanup()
        self.stopped = root_group_stopped

    def __exit__(self, *_):
        self.close()


class Evidence:
    def __init__(self):
        self.checks = []

    def check(self, label, result, method="WebDriver DOM inspection", detail=None):
        self.checks.append({"check": label, "status": "pass" if result else "fail", "method": method, **({"detail": detail} if detail else {})})
        if not result:
            raise AssertionError(label)

    def case(self, label, action):
        print("Checking " + label, flush=True)
        try:
            action()
        except Exception as error:
            # No raw WebDriver response, session, process or profile location.
            self.checks.append({"check": label + " completed", "status": "fail", "method": "bounded case", "detail": type(error).__name__})


def no_external_calls(browser, evidence, label):
    probe = browser.js("return window.__previewProbe;")
    evidence.check(label + ": no clipboard/mail/share/network API invocation", bool(probe) and not any(probe.values()),
                   "Blocked API spies plus WebDriver DOM inspection", probe)
    resources = browser.js("return performance.getEntriesByType('resource').map(x=>x.name);")
    evidence.check(label + ": page resources remain local files", all(value.startswith("file:") for value in resources))


def interactions(b, e, samples, out, skip_expiry):
    def wallet_case():
        b.navigate(samples)
        b.input("#wallet-search", "aadhaar")
        e.check("Wallet search narrows fictional names", b.js("return document.querySelectorAll('.id-tile').length===1 && document.querySelector('.id-tile h3').textContent==='Aadhaar';"), "DOM input event + WebDriver DOM inspection")
        b.click(".id-tile")
        b.wait(lambda: b.js("return document.querySelector('h1').textContent==='Aadhaar';"))
        e.check("Wallet opens correct identity context", b.js("return location.search.includes('template=aadhaar');"), "WebDriver findElement/click + DOM inspection")
        b.click(".action-row a")
        b.wait(lambda: b.js("return location.search.includes('screen=share');"))
        e.check("Aadhaar sharing preserves selected document", b.js("return document.querySelector('.art-label').textContent.includes('AADHAAR') && document.querySelector('.back-link').textContent.includes('Aadhaar');"))
        b.navigate(samples)
        b.click('[data-filter="favorites"]')
        e.check("Favorites filter and focus stay on chosen control", b.js("return document.querySelectorAll('.id-tile').length===2 && document.activeElement.dataset.filter==='favorites';"))
        b.click('[data-filter="travel"]')
        e.check("Travel filter finds passport and preserves focus", b.js("return document.querySelectorAll('.id-tile').length===1 && document.activeElement.dataset.filter==='travel';"))
        no_external_calls(b, e, "Wallet")
    e.case("wallet and selected-document navigation", wallet_case)

    def identity_case():
        b.navigate(samples, "identity")
        e.check("Identity starts with source and fields concealed", b.js("return !!document.querySelector('.concealed-stamp') && !document.querySelector('.art-number') && document.querySelectorAll('.field-value.concealed').length===3;"))
        e.check("Concealed source caption layers above generic illustration", b.js("return Number(getComputedStyle(document.querySelector('.concealed-stamp')).zIndex)>Number(getComputedStyle(document.querySelector('.art-content')).zIndex);"), "Computed CSS stacking levels; human render review remains separate")
        b.click('[data-action="reveal-field"][data-field="number"]')
        e.check("Reveal requires mock presence dialog", b.js("return document.querySelector('dialog').open && document.querySelector('dialog').contains(document.activeElement);"))
        b.key("\ue004", shift=True)
        e.check("Modal Shift-Tab keeps focus inside dialog", b.js("return document.querySelector('dialog').contains(document.activeElement);"), "WebDriver key actions + DOM inspection")
        b.key("\ue00c")
        b.wait(lambda: b.js("return !document.querySelector('dialog').open;"))
        e.check("Escape cancels reveal and restores invoking focus", b.js("return document.activeElement.dataset.action==='reveal-field' && document.activeElement.dataset.field==='number' && document.querySelector('.field-value').classList.contains('concealed');"), "WebDriver key actions + DOM inspection")
        b.click('[data-action="reveal-field"][data-field="number"]'); b.confirm()
        e.check("Confirmed field reveal is scoped", b.js("return document.querySelector('.field-value').textContent==='DEMO-PASSPORT-0001' && document.querySelectorAll('.field-value.concealed').length===2 && !!document.querySelector('.concealed-stamp');"))
        b.click('[data-action="copy"][data-field="number"]'); b.confirm()
        e.check("Copy feedback is explicitly simulated without value echo", b.js("return document.querySelector('#toast').textContent==='Copy simulated · clipboard unchanged.';"))
        no_external_calls(b, e, "Identity copy")
        b.click('[data-action="reveal-source"]'); b.confirm()
        e.check("Source reveal shows only intentionally invalid sample", b.js("return document.querySelector('.art-number').textContent==='DEMO-PASSPORT-0001';"))
        b.screenshot(out / "identity-revealed.png")
        b.js("window.dispatchEvent(new Event('blur'));return true;")
        e.check("Synthetic background blur immediately conceals source", b.js("return !document.querySelector('.art-number') && !!document.querySelector('.concealed-stamp');"), "Synthetic window blur + WebDriver DOM inspection")
        b.click('[data-action="reveal-field"][data-field="number"]'); b.confirm()
        if skip_expiry:
            e.checks.append({"check": "30-second foreground expiry", "status": "unrun", "method": "skipped explicitly by CLI"})
        else:
            print("Waiting for the actual 30-second foreground reveal lease", flush=True)
            started=time.monotonic()
            b.wait(lambda: b.js("return document.querySelector('.field-value').classList.contains('concealed');"), timeout=33)
            elapsed=time.monotonic()-started
            e.check("Actual 30-second foreground lease expires", 28.5 <= elapsed <= 33, "Real elapsed time + WebDriver polling", {"elapsed_seconds": round(elapsed, 2)})
        b.click('[data-action="reveal-source"]'); b.confirm()
        b.click('.bottom-nav a[href*="screen=wallet"]')
        b.wait(lambda: b.js("return location.search.includes('screen=wallet');"))
        e.check("Navigation removes revealed document context", b.js("return !document.querySelector('.art-number') && !document.querySelector('.field-value');"))
        b.navigate(samples, "identity", template="pan")
        b.click('[data-action="source-options"]')
        e.check("Tax PAN options preserve Device & Drive meaning", b.js("return document.querySelector('#dialog-extra').textContent.includes('Device & Drive');"))
        b.confirm()
    e.case("identity presence/copy/lifetime/focus", identity_case)

    def trip_case():
        b.navigate(samples, "trip")
        e.check("Trip begins three of four offline on this device", b.js("return document.querySelector('.offline-top h2').textContent==='3 of 4 originals offline' && document.querySelector('.info-note').textContent.includes('link is only on this device');"))
        for item, expected in (("ticket","FLIGHT TICKET"),("visa","VISA COPY"),("booking","STAY BOOKING")):
            b.navigate(samples, "trip")
            b.click('a[href*="item=' + item + '"]')
            b.wait(lambda: b.js("return location.search.includes('screen=share');"))
            e.check("Trip " + item + " opens correct copy context", b.js("return document.querySelector('.art-label').textContent.includes(arguments[0]);", expected))
        b.navigate(samples, "trip")
        b.click('[data-action="offline"]')
        e.check("Offline simulation preserves local-only passport", b.js("return document.querySelector('.offline-top h2').textContent.includes('4 of 4') && document.querySelector('.info-note').textContent.includes('did not upload') && document.querySelector('#toast').textContent.includes('no download');"))
        no_external_calls(b, e, "Trip")
    e.case("trip links and offline simulation", trip_case)

    def review_case():
        b.navigate(samples,"review")
        b.click('[data-action="review-save"]')
        e.check("Review save requires acknowledgment", b.js("return !document.querySelector('.review-banner') && document.activeElement.id==='review-ack';"))
        b.input("#review-number", "DEMO-PASSPORT-0001")
        b.click("#review-ack"); b.click('[data-action="review-save"]')
        e.check("Corrected fictional field is retained after save", b.js("return !!document.querySelector('.review-banner') && document.querySelector('#review-number').value==='DEMO-PASSPORT-0001';"))
        b.input("#review-holder", "EDITED DEMO HOLDER")
        e.check("Editing invalidates visible review and acknowledgment", b.js("return !document.querySelector('.review-banner') && !document.querySelector('#review-ack').checked;"))
        b.click('[data-action="manual"]')
        e.check("Manual fallback has empty optional fields and correct origin", b.js("return document.querySelector('#review-number').value==='' && document.querySelector('.origin').textContent==='Manual entry';"))
        b.click("#review-ack"); b.click('[data-action="review-save"]')
        e.check("Optional blank manual fields can be saved in preview", b.js("return !!document.querySelector('.review-banner') && document.querySelector('#review-number').value==='';"))
        no_external_calls(b, e, "Review")
    e.case("manual and mock extraction review", review_case)

    def share_case():
        b.navigate(samples,"wallet")
        b.click('a[href*="mode=bulk"]')
        b.wait(lambda: b.js("return location.search.includes('mode=bulk');"))
        b.js(PROBE)
        e.check("Bulk selection names the four IDs only", b.js("return document.querySelector('.bulk-selection').textContent.includes('Passport · Aadhaar · Tax PAN · Driving licence');"))
        b.click('input[value="original"]')
        e.check("Original selection waits for confirmation", b.js("return document.querySelector('dialog').open && !document.querySelector('.art-number');"))
        b.confirm()
        e.check("Original confirmation restores radio focus", b.js("return document.querySelector('.art-number') && document.activeElement.name==='copy-kind' && document.activeElement.value==='original';"))
        b.click('[data-action="prepare"]')
        e.check("Preparation remains explicitly simulated", b.js("return document.querySelector('.inline-status').textContent.includes('simulated');"))
        b.click('input[value="masked"]')
        e.check("Changing copy mode invalidates prepared state", b.js("return !document.querySelector('.inline-status') && !document.querySelector('.art-number') && !!document.querySelector('[data-action=prepare]');"))
        b.click('[data-action="prepare"]')
        b.screenshot(out / "share-prepared.png")
        b.click('[data-action="email"]')
        e.check("Email review uses fixed invalid recipient and no server email", b.js("return document.querySelector('#dialog-extra').textContent.includes('design-recipient@sample.invalid') && document.querySelector('#dialog-description').textContent.includes('not email documents from our server');"))
        b.screenshot(out / "email-review.png")
        b.confirm()
        e.check("Email handoff reports no composer or send", b.js("return document.querySelector('#toast').textContent==='Email handoff simulated · no composer opened or email sent.' && location.search.includes('screen=share');"))
        b.click('[data-action="mock-share"]')
        e.check("Mock Share performs no real handoff", b.js("return document.querySelector('#toast').textContent.includes('no share sheet');"))
        b.click('[data-action="mock-save"]')
        e.check("Mock Save creates no download", b.js("return document.querySelector('#toast').textContent.includes('no file created');"))
        no_external_calls(b,e,"Bulk email/share/save")
        b.click('input[value="original"]');b.confirm();b.click('[data-action="prepare"]')
        b.js("window.dispatchEvent(new Event('blur'));return true;")
        e.check("Synthetic background resets full-copy preview/preparation", b.js("return !document.querySelector('.art-number') && !document.querySelector('.inline-status') && document.querySelector('input[value=masked]').checked;"), "Synthetic window blur + WebDriver DOM inspection")
    e.case("bulk original/masked/email handoff simulation", share_case)

    def account_case():
        b.navigate(samples,"settings")
        e.check("Settings offers exactly Google and Apple plus no-login local use", b.js("return [...document.querySelectorAll('[data-action=login]')].map(e=>e.dataset.provider).join(',')==='Google,Apple' && document.querySelector('.settings-local-note').textContent.includes('without login');"))
        for provider in ("Google","Apple"):
            b.click('[data-provider="' + provider + '"]');b.confirm()
            e.check(provider+" login does not implicitly connect Drive", b.js("return document.querySelector('.provider-buttons').previousElementSibling.textContent.includes(arguments[0]) && document.querySelector('.card-heading .pill').textContent==='Not connected';",provider))
        b.click('[data-action="drive"]')
        e.check("Drive has its own permission explanation", b.js("return document.querySelector('#dialog-description').textContent.includes('separate choice');"))
        b.confirm()
        e.check("Drive consent remains simulated and preserves local items", b.js("return document.querySelector('.card-heading .pill').textContent==='Simulated' && document.querySelector('#toast').textContent.includes('no consent or upload');"))
        no_external_calls(b,e,"Account and Drive")
        b.click('.profile-entry')
        b.wait(lambda:b.js("return location.search.includes('screen=profile');"))
        b.js(PROBE)
        e.check("Profile email starts concealed and is distinct from provider", b.js("return document.querySelector('.profile-hero h2').textContent==='Alex Example' && !!document.querySelector('.field-value.concealed') && !document.querySelector('.field-list').textContent.includes('demo@sample.invalid') && document.querySelector('.info-note').textContent.includes('does not overwrite');"))
        b.click('[data-action="reveal-field"][data-field="profileEmail"]'); b.confirm()
        e.check("Profile email reveal is a fixed invalid sample", b.js("return document.querySelector('.field-list').textContent.includes('demo@sample.invalid');"))
        b.click('[data-action="copy"][data-field="profileEmail"]'); b.confirm()
        e.check("Profile copy is simulated and reconceals the email", b.js("return !!document.querySelector('.field-value.concealed') && document.querySelector('#toast').textContent==='Copy simulated · clipboard unchanged.';"))
        b.click('[data-action="reveal-field"][data-field="profileEmail"]'); b.confirm()
        b.js("window.dispatchEvent(new Event('blur'));return true;")
        e.check("Synthetic background immediately conceals profile email", b.js("return !!document.querySelector('.field-value.concealed');"), "Synthetic window blur + WebDriver DOM inspection")
        b.click('[data-action="profile-edit"]');b.confirm()
        e.check("Fixed profile edit is separate from identity fields", b.js("return document.querySelector('.profile-hero h2').textContent==='A. Example' && document.querySelector('#toast').textContent.includes('no profile saved');"))
        no_external_calls(b,e,"Profile")
    e.case("provider/Drive/profile separation", account_case)


def layouts(b,e,samples):
    # Firefox's desktop minimum outer width can differ from requested size.
    # Actual 320/390 CSS-pixel iframe viewports avoid misreporting that as a phone.
    for width in (320,390):
        for screen in SCREENS:
            # Gallery explicitly permits local frames; the single-screen CSP does not.
            b.command("WebDriver:Navigate",url=(samples/'galleryboard.html').as_uri())
            url=(samples/'index.html').as_uri()+'?'+urlencode({"screen":screen,"embed":"1",**({"mode":"bulk"} if screen=="share" else {})})
            b.js("document.body.replaceChildren();const f=document.createElement('iframe');f.id='layout-fixture';f.style.cssText='border:0;width:'+arguments[0]+'px;height:884px;display:block';f.src=arguments[1];document.body.append(f);",width,url)
            b.wait(lambda:b.js("const f=document.querySelector('iframe');return !!f.contentDocument?.querySelector('#screen-content h1');"))
            info=b.js("const w=document.querySelector('iframe').contentWindow,d=w.document,p=d.querySelector('.phone'),s=d.querySelector('.phone-screen');return {width:w.innerWidth,documentOverflow:d.documentElement.scrollWidth>w.innerWidth,phoneOverflow:p.scrollWidth>p.clientWidth,contentOverflow:s.scrollWidth>s.clientWidth};")
            e.check(f"{screen} actual {width}px iframe has no horizontal overflow",info['width']==width and not any(info[k] for k in ('documentOverflow','phoneOverflow','contentOverflow')),"Actual iframe viewport + WebDriver DOM inspection",info)
    b.command("WebDriver:SetWindowRect",width=1440,height=1100)
    b.command("WebDriver:Navigate",url=(samples/'index.html').as_uri()+'?screen=wallet')
    time.sleep(b.settle)
    e.check("Wide desktop exposes sidebar without horizontal overflow",b.js("return innerWidth>=1200 && getComputedStyle(document.querySelector('.desktop-rail')).display!=='none' && document.documentElement.scrollWidth<=innerWidth;"))


def captures(b,e,samples,out):
    b.command("WebDriver:SetWindowRect",width=470,height=1000)
    for screen in SCREENS:
        b.navigate(samples,screen,**({"mode":"bulk"} if screen=='share' else {}))
        info=b.js("return {content:document.querySelector('#screen-content').textContent.length,opacity:getComputedStyle(document.querySelector('.page')).opacity,overflow:document.documentElement.scrollWidth>innerWidth,resources:performance.getEntriesByType('resource').map(x=>x.name)};")
        e.check(screen+" settled render is opaque and local",info['content']>100 and float(info['opacity'])==1 and not info['overflow'] and all(r.startswith('file:') for r in info['resources']),"WebDriver DOM inspection after navigation settle")
        b.screenshot(out/(screen+'.png'))
    b.command("WebDriver:SetWindowRect",width=1760,height=2200)
    b.command("WebDriver:Navigate",url=(samples/'galleryboard.html').as_uri())
    b.wait(lambda:b.js("return document.querySelectorAll('iframe').length===8 && [...document.querySelectorAll('iframe')].every(f=>f.contentDocument?.querySelector('.page') && getComputedStyle(f.contentDocument.querySelector('.page')).opacity==='1');"))
    time.sleep(b.settle)
    e.check("Gallery contains eight loaded opaque sample frames",b.js("return document.querySelectorAll('iframe[title]').length===8;"))
    b.screenshot(out/'screen-collection.png')


def write_evidence(out,e,browsers,stopped,settle,skip_expiry,samples):
    recorded = datetime.now(timezone.utc)
    local_date = recorded.astimezone(timezone(timedelta(hours=5,minutes=30))).date().isoformat()
    stopped_ok = bool(stopped) and all(stopped)
    counts={status:sum(c['status']==status for c in e.checks) for status in ('pass','fail','unrun')}
    hashes={name:hashlib.sha256((samples/name).read_bytes()).hexdigest() for name in ('index.html','styles.css','preview.js','galleryboard.html','gallery.css')}
    report={
        "date":local_date,
        "recorded_at_utc":recorded.isoformat(timespec='seconds').replace('+00:00','Z'),
        "display_timezone":"Asia/Kolkata (UTC+05:30)",
        "scope":"Fictional offline HTML design preview only",
        "browsers":browsers,
        "counts":counts,
        "navigation_settle_seconds":settle,
        "method":"Python stdlib + fresh headless Firefox; WebDriver findElement/click/key actions; explicitly named DOM input/synthetic blur; iframe layout inspection",
        "external_operation_controls":"File URLs only; fresh throwaway profiles; HTTP(S) proxy fails closed to loopback; sample CSP; clipboard/share/open/fetch/XHR spies block and count calls",
        "owned_browser_processes_stopped":stopped_ok,
        "cleanup_check":"Success requires each attempted Firefox root to exit, its owned process group to cease existing, and temporary profile cleanup to complete. OS-spawned helpers outside the owned group are not enumerated.",
        "sample_sha256":hashes,
        "checks":e.checks,
        "limits":["No native build, real user presence, clipboard, mail composer, account, cloud, encryption or redaction execution.","Synthetic window blur is a DOM lifecycle check, not an OS background/capture test.","Narrow widths are actual 320/390px iframe CSS viewports, not physical devices.","API spies and local resource timing are not process-wide packet capture or a complete security audit.","Keyboard modal checks are bounded; VoiceOver/TalkBack, large text and novice studies remain unrun.","No pixel-diff or visual acceptance is asserted by this script; renders require human inspection."],
    }
    (out/'render-evidence.json').write_text(json.dumps(report,indent=2,ensure_ascii=False)+'\n')
    rows='\n'.join('| '+c['check'].replace('|','/')+' | '+c['status'].upper()+' | '+c['method']+' |' for c in e.checks)
    browser_text=', '.join(str(info.get('browserName'))+' '+str(info.get('browserVersion')) for info in browsers)
    (out/'preview-evidence.md').write_text(
        '# Fictional preview browser evidence\n\n'+local_date+' (Asia/Kolkata); recorded '+report['recorded_at_utc']+'. '+browser_text+'. Fresh headless profiles, local file fixtures, loopback automation only.\n\n'
        f"**{counts['pass']} passed; {counts['fail']} failed; {counts['unrun']} unrun named assertions.** Owned browser roots/process groups stopped and temporary profile removal verified: {stopped_ok}. OS-spawned helpers outside the owned groups were not enumerated. Navigation settles {settle}s before screenshots; actual foreground-expiry check {'skipped' if skip_expiry else 'included'}.\n\n"
        'Run: `python3 docs/tools/check_preview.py --browser /Applications/Firefox.app/Contents/MacOS/firefox` (existing Firefox required; no install).\n\n'
        'No session UUID, process ID or temporary profile path is retained. See [JSON evidence](render-evidence.json) for sample hashes and methods. Browser render/DOM checks are not native acceptance, encryption, secure redaction, OS clipboard/mail behavior, accessibility conformance or a user study. Synthetic blur and iframe widths are explicitly bounded simulations. No screenshot pixel-diff/visual acceptance is claimed.\n\n'
        '| Named assertion | Outcome | Method |\n| --- | --- | --- |\n'+rows+'\n'
    )
    return report


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--browser',help='Existing Firefox executable; no install is performed')
    parser.add_argument('--samples',type=Path,default=Path(__file__).resolve().parents[1]/'design'/'samples')
    parser.add_argument('--out',type=Path,help='Evidence/renders directory; defaults to samples/renders')
    parser.add_argument('--settle-seconds',type=float,default=.35)
    parser.add_argument('--skip-expiry',action='store_true',help='Mark real 30-second expiry unrun')
    args=parser.parse_args()
    executable=args.browser or shutil.which('firefox')
    if not executable and Path('/Applications/Firefox.app/Contents/MacOS/firefox').exists():
        executable='/Applications/Firefox.app/Contents/MacOS/firefox'
    if not executable:
        parser.error('No existing Firefox found; provide --browser. Nothing was installed.')
    if not .3<=args.settle_seconds<=2:
        parser.error('--settle-seconds must be between .3 and 2')
    samples=args.samples.resolve();out=(args.out or samples/'renders').resolve();out.mkdir(parents=True,exist_ok=True)
    e=Evidence();browsers=[];attempted=[]
    try:
        normal=Browser(executable,args.settle_seconds)
        attempted.append(normal)
        with normal as b:
            browsers.append(b.info)
            e.case('settled screenshots',lambda:captures(b,e,samples,out))
            b.command('WebDriver:SetWindowRect',width=470,height=1000)
            interactions(b,e,samples,out,args.skip_expiry)
            e.case('responsive layout matrix',lambda:layouts(b,e,samples))
        reduced=Browser(executable,args.settle_seconds,reduced_motion=True)
        attempted.append(reduced)
        with reduced as b:
            browsers.append(b.info)
            b.navigate(samples,'identity')
            e.check('Reduced Motion media query and arrival animation disabled',b.js("return matchMedia('(prefers-reduced-motion: reduce)').matches && getComputedStyle(document.querySelector('.page')).animationName==='none';"),'Fresh Firefox reduced-motion preference + computed CSS')
            b.js("document.querySelector('#toast').classList.add('show');return true;")
            e.check('Reduced Motion removes toast transition',b.js("return getComputedStyle(document.querySelector('#toast')).transitionDuration.split(',').every(v=>parseFloat(v)===0);"),'Computed CSS under real media preference')
    except Exception as error:
        e.checks.append({'check':'browser harness completion','status':'fail','method':'harness','detail':type(error).__name__})
    stopped=[browser.stopped for browser in attempted]
    e.checks.append({'check':'Every attempted browser root/group stopped and temporary profile removed','status':'pass' if attempted and all(stopped) else 'fail','method':'Owned process poll + killpg(0) + TemporaryDirectory cleanup'})
    report=write_evidence(out,e,browsers,stopped,args.settle_seconds,args.skip_expiry,samples)
    print(json.dumps({'counts':report['counts'],'browsers':browsers,'owned_browsers_stopped':report['owned_browser_processes_stopped'],'evidence':'renders/render-evidence.json'},ensure_ascii=False),flush=True)
    return 1 if report['counts']['fail'] else 0


if __name__=='__main__':
    raise SystemExit(main())
