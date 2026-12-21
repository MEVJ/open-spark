"""Saves a picture of the connected phone or emulator whenever the app asks.

Use an emulator or a spare phone: the test removes the app and its chats.

  adb reverse tcp:8097 tcp:8097
  python tool/phone_shots.py <folder>
  flutter test integration_test/screenshots.dart
"""
import re
import subprocess
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

folder = Path(sys.argv[1])
folder.mkdir(parents=True, exist_ok=True)


class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        name = self.path[1:]
        if not re.fullmatch(r'[a-z-]+', name):
            self.send_error(400)
            return
        # Otherwise Android's question about notifications covers the app.
        subprocess.run(['adb', 'shell', 'pm', 'grant',
                        'io.github.mevj.openspark',
                        'android.permission.POST_NOTIFICATIONS'], check=True)
        png = subprocess.run(['adb', 'exec-out', 'screencap', '-p'],
                             capture_output=True, check=True).stdout
        (folder / f'{name}.png').write_bytes(png)
        self.send_response(204)
        self.end_headers()


HTTPServer(('127.0.0.1', 8097), Handler).serve_forever()
