#!/usr/bin/env python3
"""Local fictional preview, with fresh files on each browser reload."""
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import sys


class PreviewHandler(SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header('Cache-Control', 'no-store')
        super().end_headers()


if __name__ == '__main__':
    directory = Path(sys.argv[2]).resolve(strict=True)
    if not (directory / 'index.html').is_file():
        raise SystemExit('Build the preview before serving it.')
    handler = partial(PreviewHandler, directory=str(directory))
    with ThreadingHTTPServer(('127.0.0.1', int(sys.argv[1])), handler) as server:
        server.serve_forever()
