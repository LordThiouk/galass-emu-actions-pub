#!/usr/bin/env python3
"""The public smoke log must never carry the staging host.

GitHub masks secrets in the Actions log but not inside artifact files, so
sanitize() masks the host taken from STAGING_HOST / BASE itself.
Run with `python3 e2e/tests/test_staging_host_mask.py`. No emulator, no network.
"""
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, ROOT)

from sanitize import sanitize  # noqa: E402

FAKE = "203.0.113.77"  # TEST-NET-3 documentation address, not a real host
fails = []


def check(name, cond):
    print(("PASS " if cond else "FAIL ") + name)
    if not cond:
        fails.append(name)


os.environ["STAGING_HOST"] = FAKE
check("host from STAGING_HOST masked",
      FAKE not in sanitize(f"APK rider does not embed staging host ({FAKE})"))
check("placeholder shown", "<STAGING>" in sanitize(f"host {FAKE} down"))
check("host with port masked", FAKE not in sanitize(f"GET http://{FAKE}:8080/api"))

del os.environ["STAGING_HOST"]
os.environ["BASE"] = f"http://{FAKE}/"
check("host derived from BASE masked", FAKE not in sanitize(f"base {FAKE}"))

for k in ("STAGING_HOST", "BASE", "GALASS_STAGING_URL"):
    os.environ.pop(k, None)
check("no env: text unchanged", sanitize("emulator-boot PASS (14 / API 34)") == "emulator-boot PASS (14 / API 34)")

sys.exit(1 if fails else 0)
