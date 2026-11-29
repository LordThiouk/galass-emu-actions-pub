#!/usr/bin/env python3
"""Contrat du mode diag : une seule variable (GPU), le reste du job inchangé."""
import re, subprocess, sys, pathlib
import yaml

root = pathlib.Path(__file__).resolve().parents[2]
wf = yaml.safe_load((root / ".github/workflows/artemis-staging-e2e.yml").read_text())
inp = wf[True]["workflow_dispatch"]["inputs"]
fails = []
def check(c, m):
    if not c: fails.append(m)

check(inp["diag"]["default"] is False, "diag doit valoir false par défaut")
check(inp["gpu"]["default"] == "auto", "gpu doit valoir auto par défaut")
job = wf["jobs"]["e2e"]
gpu = job["env"]["E2E_GPU"]
# auto => comportement historique (swangle pour lot ou lane a, sinon swiftshader)
check("'swangle_indirect'" in gpu and "'swiftshader_indirect'" in gpu, "E2E_GPU doit garder le défaut historique")
step = next(s for s in job["steps"] if str(s.get("name", "")).startswith("E2E "))
w = step["with"]
check("-gpu ${{ env.E2E_GPU }}" in w["emulator-options"], "options émulateur doivent lire E2E_GPU")
check("-camera-back" in w["emulator-options"] and "-no-snapshot" in w["emulator-options"], "autres options conservées")
check(w["ram-size"] == 6144 and w["cores"] == 3 and w["api-level"] == 34, "RAM/cœurs/API inchangés")
check("emu-diag.sh" in w["script"] and "ci-opencode-run.sh run" in w["script"], "script diag/normal")
pre = (root / "e2e/boot-diag-pre.sh").read_text()
check("${E2E_GPU:-swangle_indirect}" in pre, "pré-script doit suivre E2E_GPU")
for n in ("Tests unitaires Flutter", "Installer opencode", "Valider le modèle"):
    st = next(s for s in job["steps"] if str(s.get("name", "")).startswith(n))
    check("inputs.diag" in str(st.get("if")), f"{n} doit être sauté en diag")
d = (root / "e2e/emu-diag.sh").read_text()
check("curl" not in d and "BASE" not in d and "TOKEN" not in d, "diag ne touche ni API ni secrets")
r = subprocess.run(["bash", "-n", str(root / "e2e/emu-diag.sh")])
check(r.returncode == 0, "bash -n emu-diag.sh")
if fails:
    print("FAIL"); [print(" -", f) for f in fails]; sys.exit(1)
print("OK test_emu_diag")
