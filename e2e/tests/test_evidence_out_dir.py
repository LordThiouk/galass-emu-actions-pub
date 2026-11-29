#!/usr/bin/env python3
"""The evidence archive and summary must follow $OUT (e2e-out-<lane>-<scenario>).

Essai 7 shipped a 569-byte archive because the workflow packed only `e2e-out`
while the harness wrote to `e2e-out-b-lot`. Run with
`python3 e2e/tests/test_evidence_out_dir.py`. No emulator, no network.
"""
import os
import sys

import yaml

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WF = os.path.join(ROOT, "..", ".github", "workflows", "artemis-staging-e2e.yml")
fails = []


def check(name, cond):
    print(("PASS " if cond else "FAIL ") + name)
    if not cond:
        fails.append(name)


wf = yaml.safe_load(open(WF, encoding="utf-8"))
job = wf["jobs"]["e2e"]
check("job env OUT is lane/scenario specific", "e2e-out-" in str(job["env"].get("OUT", "")))
steps = {s.get("name", ""): s for s in job["steps"]}
enc = steps["Chiffrer les preuves"]["run"]
check("evidence tar includes $OUT", '"$OUT"' in enc and "tar czf" in enc)
diag = steps["Publier le diagnostic texte (non chiffré, sans captures)"]["with"]["path"]
check("diag artifact reads ${{ env.OUT }}", "${{ env.OUT }}/summary.md" in diag)
summ = [s for s in job["steps"] if s.get("name", "").startswith("Résumé")][0]["run"]
check("summary reads $OUT/verdict.txt first", '$OUT/verdict.txt' in summ)
check("crash collector wired in ci-opencode-run.sh",
      "trap collect_emulator_crash EXIT" in open(os.path.join(ROOT, "ci-opencode-run.sh")).read())
sys.exit(1 if fails else 0)
