#!/usr/bin/env python3
"""Stage existing pinned JS runtime ONLY into the explicit UI-review build."""
from pathlib import Path
import shutil

root = Path(__file__).resolve().parents[1]
output = root / 'apps/docorg/build/web-ui-review'
index = output / 'index.html'
text = index.read_text()
marker = '  <script src="flutter_bootstrap.js" async></script>'
script = '  <script src="ui-review/sodium.js"></script>\n'
if marker not in text:
    raise SystemExit('Expected Flutter bootstrap is missing; review build unchanged.')
assets = output / 'ui-review'
assets.mkdir(exist_ok=True)
vendor = root / 'packages/vault_crypto/test/vendor'
for name in ['sodium.js', 'LICENSE', 'LICENSE.libsodium-js']:
    shutil.copy2(vendor / name, assets / name)
if script not in text:
    index.write_text(text.replace(marker, script + marker))
print('Staged pinned runtime/licenses into fictional UI-review output only.')
