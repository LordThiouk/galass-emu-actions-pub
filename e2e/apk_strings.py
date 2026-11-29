#!/usr/bin/env python3
"""Print the printable strings of an APK's code entries, decompressed.

`strings app.apk` reads the compressed zip bytes, so it never sees the
API_BASE_URL baked into the Dart kernel blob. This reads the entries through
zipfile (as run.sh already does for kernel_blob.bin) and prints ASCII runs.

Usage: python3 e2e/apk_strings.py APK > strings.txt
"""
import re
import sys
import zipfile

MIN_RUN = 6
_RUN = re.compile(rb"[\x20-\x7e]{%d,}" % MIN_RUN)


def wanted(name):
    return (
        name == "assets/flutter_assets/kernel_blob.bin"
        or re.fullmatch(r"classes\d*\.dex", name) is not None
        or re.fullmatch(r"lib/[^/]+/libapp\.so", name) is not None
    )


def main(argv):
    if len(argv) != 2:
        sys.stderr.write(__doc__)
        return 2
    with zipfile.ZipFile(argv[1]) as z:
        names = [n for n in z.namelist() if wanted(n)]
        if not names:
            sys.stderr.write("no code entries found in APK\n")
            return 1
        for name in names:
            for m in _RUN.finditer(z.read(name)):
                sys.stdout.write(m.group(0).decode("ascii") + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
