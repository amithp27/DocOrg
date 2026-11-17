#!/usr/bin/env python3
"""Render self-contained README diagrams; stdlib only, no runtime renderer."""
from pathlib import Path
from html import escape
import json

OUT = Path(__file__).resolve().parents[1] / 'assets/docs'
GOLD = '#' + json.loads((OUT.parents[1] / 'assets/brand/brand.json').read_text())['colors']['accent']
WHITE, MUTED = '#F6F3ED', '#B8BAC4'


class Diagram:
    def __init__(self, width, height, title, description):
        self.width, self.height = width, height
        self.parts = [f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {width} {height}" role="img" aria-labelledby="title desc">',
                      f'<title id="title">{escape(title)}</title><desc id="desc">{escape(description)}</desc>',
                      f'<defs><marker id="arrow" markerWidth="10" markerHeight="10" refX="8" refY="5" orient="auto"><path d="M0 0L10 5L0 10" fill="{GOLD}"/></marker></defs>',
                      f'<rect width="{width}" height="{height}" rx="24" fill="#141820"/>']
        self.text(width / 2, 48, title, 28, GOLD)

    def text(self, x, y, text, size=20, color=WHITE, anchor='middle'):
        self.parts.append(f'<text x="{x}" y="{y}" text-anchor="{anchor}" font-family="Arial, sans-serif" font-size="{size}" fill="{color}">{escape(text)}</text>')

    def box(self, x, y, w, h, title, lines=(), accent=False):
        self.parts.append(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="16" fill="{ "#302B22" if accent else "#252A36"}" stroke="{GOLD if accent else "#495060"}" stroke-width="2"/>')
        self.text(x + w / 2, y + 32, title, 22, GOLD if accent else WHITE)
        for i, line in enumerate(lines):
            self.text(x + w / 2, y + 61 + i * 25, line, 18, MUTED)

    def arrow(self, x1, y1, x2, y2):
        self.parts.append(f'<path d="M{x1} {y1}L{x2} {y2}" stroke="{GOLD}" stroke-width="2.5" fill="none" marker-end="url(#arrow)"/>')

    def save(self, name):
        OUT.mkdir(parents=True, exist_ok=True)
        (OUT / name).write_text('\n'.join(self.parts + ['</svg>']) + '\n')


def render():
    d = Diagram(760, 1240, 'Your document: upload to download',
                'Select or capture a file. Encrypt a copy with its own random key, verify it and save ciphertext privately. Authenticate on entry, verify and decrypt only a selected file. View privately or confirm a readable download/share copy. Original and exported copies remain outside wallet protection.')
    d.box(50, 85, 660, 110, '1  Select a file or capture a photo',
          ['Choose its name, type and family members.', 'The selected original is not deleted.'])
    d.arrow(380, 195, 380, 225)
    d.box(50, 230, 660, 110, '2  Encrypt a copy',
          ['A new random key protects this file.', 'Encryption also makes changes detectable.'], True)
    d.arrow(380, 340, 380, 370)
    d.box(50, 375, 660, 110, '3  Verify, then save privately',
          ['Check the encrypted copy before publishing it.', 'Files, names and family details are encrypted.'], True)
    d.box(50, 515, 660, 110, 'Who protects the keys?',
          ['Android Keystore protects the wallet master key.', 'That master key protects the individual file keys.'])
    d.arrow(380, 625, 380, 655)
    d.box(50, 660, 660, 110, '4  Open DocSafe and choose a file',
          ['Phone authentication unlocks the entry session.', 'Search reads metadata, not every original file.'])
    d.arrow(380, 770, 380, 800)
    d.box(50, 805, 660, 110, '5  Check and decrypt the selected file',
          ['Wrong key, altered or incomplete file? Stop.', 'Only a fully verified file is accepted.'], True)
    d.arrow(260, 915, 205, 955)
    d.arrow(500, 915, 555, 955)
    d.box(50, 960, 310, 110, 'View inside DocSafe', ['Private temporary view.', 'Encrypted original stays safe.'])
    d.box(400, 960, 310, 110, 'Download or Share', ['Confirm a readable copy.', 'Outside wallet protection.'])
    d.box(50, 1100, 660, 95, 'Moving to a new phone?',
          ['Keep a verified encrypted backup and its backup password.'])
    d.text(380, 1220, 'Android developer pilot; complete production validation remains open.', 15, MUTED)
    d.save('document-safety-workflow.svg')

    d = Diagram(1100, 1050, 'Technical: which key protects what?',
                'Android Keystore AES-256-GCM wraps a random 32-byte root. BLAKE2b KDF derives catalog, head and inventory keys. Independent file keys encrypt secretstream chunks and live inside the encrypted catalog. Separate recovery secret wraps the root.')
    d.box(300, 80, 500, 100, 'Android Keystore AES-256 key', ['Non-exportable; biometric / device-credential entry'])
    d.arrow(550, 180, 550, 215)
    d.box(300, 220, 500, 100, 'K_root: random 32 bytes', ['Stored as AES-256-GCM wrapped envelope'], True)
    for x, target in [(30, 'catalog'), (395, 'head'), (760, 'inventory')]:
        d.arrow(550, 320, x + 155, 370)
    d.box(30, 375, 310, 115, 'K_catalog: 32 bytes', ['BLAKE2b KDF: DSCATA01 / 0', 'XChaCha20-Poly1305 AEAD'])
    d.box(395, 375, 310, 115, 'K_head: 32 bytes', ['BLAKE2b KDF: DSHEAD01 / 0', 'XChaCha20-Poly1305 AEAD'])
    d.box(760, 375, 310, 115, 'K_inventory: 32 bytes', ['BLAKE2b KDF: DSINV001 / 1', 'Encrypted backup inventory'])
    d.arrow(185, 490, 185, 535)
    d.arrow(550, 490, 550, 535)
    d.box(30, 540, 310, 140, 'Encrypted catalog', ['Names, types, owners, links', 'Per-payload K_file + IDs', 'Lengths + ciphertext digests'], True)
    d.box(395, 540, 310, 140, 'Encrypted head', ['Snapshot + catalog ID', 'Catalog length + digest', 'CAS publication anchor'], True)
    d.box(760, 540, 310, 140, 'Recovery secret: 32 bytes', ['Independent random secret', 'XChaCha20 wraps K_root', 'Password wraps recovery kit'])
    d.arrow(185, 680, 185, 735)
    d.box(30, 740, 1040, 110, 'K_file: new random 32-byte key for every new payload',
          ['XChaCha20-Poly1305 secretstream encrypts ordered chunks.', 'Vault + document + payload IDs authenticate the file context.'], True)
    d.box(30, 885, 1040, 110, 'Private Android storage: noBackupFilesDir',
          ['Opaque .enc objects + head.enc; enrollment stores wrapped root, never the Keystore key.', 'Unwrapped keys and search metadata exist only in the live session.'])
    d.text(550, 1030, 'Device key and backup password are separate. AES wraps the root, not every document.', 18, MUTED)
    d.save('technical-key-hierarchy.svg')

    d = Diagram(1100, 610, 'Technical: 64 KiB streaming chunks',
                'Normalize input into chunks of at most 65536 bytes. Secretstream encrypts ordered MESSAGE frames and a final FINAL frame. Each frame has a 4-byte length and 17-byte crypto overhead. Whole-file length, digest, final tag and EOF must match.')
    d.box(30, 85, 1040, 85, 'Input stream → normalize to at most 65,536 plaintext bytes per chunk')
    for x, title, line in [(30, 'Chunk 1', 'MESSAGE'), (395, 'Chunk 2 …', 'MESSAGE'), (760, 'Last chunk', 'FINAL; may be shorter')]:
        d.arrow(x + 155, 170, x + 155, 210)
        d.box(x, 215, 310, 105, title, [line], True)
        d.arrow(x + 155, 320, x + 155, 355)
        d.box(x, 360, 310, 100, 'Encrypted frame', ['4-byte length + ciphertext', '+ 17-byte crypto overhead'])
    d.text(550, 500, 'One K_file + evolving stream state • authenticated context binds all three IDs', 21)
    d.text(550, 538, 'Complete check: expected length + ciphertext digest + every frame + FINAL + EOF', 20, GOLD)
    d.text(550, 577, 'Framed size = P + 37 + 21 × max(1, ceil(P / 65536)); catalog/history costs are additional.', 18, MUTED)
    d.save('technical-stream-chunks.svg')

    d = Diagram(1100, 1250, 'Technical: import, durable publication and export',
                'Upload generates file identity and key, encrypts chunks to unpublished ciphertext, installs catalog and verifies full candidate before atomic head publication. View/export pins current scope, verifies complete source, replays verified plaintext to private renderer or user-approved destination; Share grants one read-only temporary URI.')
    d.text(280, 100, 'IMPORT / WRITE', 22, GOLD)
    d.text(820, 100, 'VIEW / DOWNLOAD / SHARE', 22, GOLD)
    left = [
        ('Source + name/type/owners', ['Freeze reviewed head and action.', 'Fresh IDs and per-payload K_file.']),
        ('Encrypt bounded 64 KiB chunks', ['Secretstream + authenticated context.', 'Accumulate ciphertext length/digest.']),
        ('Install unpublished ciphertext', ['File objects first, then encrypted catalog.', 'K_file stays inside the catalog.']),
        ('Verify complete candidate', ['Read back catalog and file ciphertext.', 'Reject changed, truncated or stale state.']),
        ('Publish authenticated head', ['CAS expected head; fsync files.', 'Atomic head replacement; fsync directory.']),
    ]
    right = [
        ('Existing authenticated entry session', ['Pin exact document/payload/head.', 'Unwrap catalog keys from live K_root.']),
        ('Verify full selected source', ['Expected IDs, length and digest.', 'All frames, FINAL and exact EOF.']),
        ('Decrypt verified original', ['Bounded replay + frame fingerprints.', 'No whole large file buffered in Dart.']),
        ('Choose output boundary', ['View: private bounded renderer.', 'Export: explicit plaintext consent.']),
        ('Download / Share', ['Download: chosen system destination.', 'Share: read-only temporary FileProvider URI.']),
    ]
    for x, steps in [(30, left), (580, right)]:
        for i, (title, lines) in enumerate(steps):
            y = 130 + i * 175
            d.box(x, y, 490, 120, title, lines, i in (1, 3))
            if i < len(steps) - 1:
                d.arrow(x + 245, y + 120, x + 245, y + 168)
    d.box(30, 1040, 1040, 120, 'Failure and recovery boundaries',
          ['Stale scope, altered bytes, missing FINAL or failed verification: reject the operation.',
           'Uncertain publication: preserve originals and reopen/reconcile; never silently reset.',
           'Exports are readable copies. Recipient copies / open handles cannot be recalled.'])
    d.text(550, 1210, 'Share: new opens expire after 10 minutes; process death can defer cache cleanup until startup.', 17, MUTED)
    d.save('technical-publication-export.svg')

    d = Diagram(760, 1180, 'Technical: password to restored wallet',
                'Argon2id derives a temporary password key. It authenticates and decrypts a recovery kit. The independent recovery key unwraps the wallet root; derived catalog, head and inventory keys and per-file keys verify the complete archive before publication. A fresh device key protects the restored root.')
    steps = [
        ('Backup password → K_password (32 bytes)',
         ['Unicode 17 NFC → UTF-8; random 16-byte salt.',
          'Argon2id v1.3: 64 MiB, 3 passes. Password not saved.']),
        ('K_password opens the protected recovery kit',
         ['XChaCha20-Poly1305; nonce 24 bytes, tag 16 bytes.',
          'Kit yields K_recovery + vault/envelope identities.']),
        ('K_recovery opens the recovery envelope → K_root',
         ['Independent random 32-byte recovery key.',
          'XChaCha20-Poly1305 binds the vault/envelope IDs.']),
        ('K_root derives three independent-purpose keys',
         ['BLAKE2b KDF: DSCATA01 / 0, DSHEAD01 / 0,',
          'DSINV001 / 1 → catalog, head and inventory.']),
        ('Catalog yields each K_file → verified documents',
         ['Random file keys; XChaCha20-Poly1305 secretstream.',
          'Verify objects, frames, final tags and archive EOF.']),
        ('Publish a separate verified wallet',
         ['New phone: Keystore AES-256-GCM wraps K_root.',
          'No original device key or online account is needed.']),
    ]
    for i, (title, lines) in enumerate(steps):
        y = 90 + i * 165
        d.box(30, y, 700, 125, title, lines, i in (1, 2, 5))
        if i < len(steps) - 1:
            d.arrow(380, y + 125, 380, y + 158)
    d.text(380, 1100, 'The public hint and salt are not keys. The hint cannot reset a password.', 17, MUTED)
    d.text(380, 1140, 'Current pilot format. Paged-storage integration is still pending.', 17, MUTED)
    d.save('technical-password-recovery.svg')


if __name__ == '__main__':
    render()
    print('Rendered five self-contained SVG diagrams into assets/docs.')
