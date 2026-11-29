#!/usr/bin/env python3
"""apk_strings.py must see a host stored in a COMPRESSED APK entry.
Run with `python3 e2e/tests/test_apk_strings.py`. No emulator, no network.
"""
import os
import subprocess
import sys
import tempfile
import zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TOOL = os.path.join(ROOT, "apk_strings.py")
FAKE = "203.0.113.77"  # TEST-NET-3 documentation address
fails = []


def check(name, cond):
    print(("PASS " if cond else "FAIL ") + name)
    if not cond:
        fails.append(name)


with tempfile.TemporaryDirectory() as d:
    apk = os.path.join(d, "t.apk")
    with zipfile.ZipFile(apk, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("assets/flutter_assets/kernel_blob.bin",
                   b"\x00\x01" + f"http://{FAKE}/api/".encode() + b"\x00" * 50)
        z.writestr("res/layout/x.xml", b"https://galassapp.com/api/ ignored")
    raw = subprocess.run(["strings", apk], capture_output=True, text=True).stdout
    check("plain `strings` does NOT see the host (the bug)", FAKE not in raw)
    out = subprocess.run([sys.executable, TOOL, apk], capture_output=True, text=True)
    check("apk_strings sees the host in the compressed blob", FAKE in out.stdout)
    check("non-code entries are not scanned", "galassapp.com" not in out.stdout)
    empty = os.path.join(d, "e.apk")
    with zipfile.ZipFile(empty, "w") as z:
        z.writestr("res/x.xml", b"nothing")
    rc = subprocess.run([sys.executable, TOOL, empty], capture_output=True).returncode
    check("APK without code entries exits non-zero", rc == 1)

sys.exit(1 if fails else 0)
