#!/usr/bin/env python3
"""Navigation Rider du scénario lot (essai 12 : le harnais restait sur « Profil »)."""
import os, re, subprocess, sys, tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
src = open(os.path.join(ROOT, "lot_flow.sh"), encoding="utf-8").read()
fails = []
def check(c, m):
    if not c: fails.append(m)

# 1. « Profil » (titre non cliquable) ne doit plus court-circuiter « Modifier le profil ».
check('"Profil" "Modifier le profil"' not in src, "Profil + Modifier le profil dans un même try_tap")
check(src.count('try_tap "$RIDER_PKG" "Modifier le profil" "Éditer"') == 2, "L1 et L2 doivent taper Modifier le profil seul")
check(src.count('tap_photo_badge "$RIDER_PKG"') == 2, "badge photo tapé en L1 et L2")

# 2. Le badge photo (icône sans texte) est trouvé dans un dump réaliste, pas les autres nœuds.
m = re.search(r"<<'PYB'\n(.*?)\nPYB\n", src, re.S)
check(bool(m), "script du badge introuvable")
node = lambda b, c="true": '<node class="android.view.View" text="" content-desc="" clickable="%s" bounds="%s" />' % (c, b)
xml = "<hierarchy>" + "".join([
    node("[30,100][156,226]"),        # bouton retour (au-dessus de 260 px)
    node("[56,2170][1024,2307]"),     # gros bouton du bas
    node("[640,600][745,705]"),       # badge photo : 105 x 105
    node("[640,900][745,1005]", "false"),  # carré non cliquable
]) + "</hierarchy>"
if m:
    with tempfile.NamedTemporaryFile("w", suffix=".xml", delete=False) as fh:
        fh.write(xml)
    out = subprocess.run([sys.executable, "-c", m.group(1), fh.name], capture_output=True, text=True).stdout.strip()
    os.unlink(fh.name)
    check(out == "692 652", "badge attendu 692 652, obtenu %r" % out)

# 3. L'écran de connexion Driver ne peut plus valider un point Driver.
for k in ("lot_driver_camera_profile", "lot_driver_camera_permit", "lot_driver_camera_vehicle", "lot_kyc_refresh"):
    mm = re.search(r"^MARK_%s='([^']*)'" % k, src, re.M)
    check(bool(mm) and "-Envoyer le code" in mm.group(1), k + " doit exclure l'écran de connexion")

# 4. Essai 13 : caméra du système, fermeture après capture, L3 Driver, L5 sans relance.
check('cap lot-rider-camera-ok L1-lot-rider-camera-ok "$CAMERA_PKG"' in src, "L1 doit capturer l'app caméra du système")
check(src.count("\nclose_camera\n") >= 5, "close_camera après chaque capture caméra (L1,L2,L3b,L3c,L4)")
check('try_tap "$DRIVER_PKG" "Photo Permis (Recto)"' in src, "Driver L3/L4 doivent taper Photo Permis (Recto)")
mm = re.search(r"^MARK_lot_rider_camera_ok='([^']*)'", src, re.M)
check(bool(mm) and "+Shutter" in mm.group(1), "marker L1 = Shutter (caméra système)")
i_pend = src.index('curl -sS -o "$OUT/kyc-pending.json"')
i_appr = src.index('curl -sS -o "$OUT/kyc-approve.json"')
between = src[i_pend:i_appr]
check('launch "$DRIVER_PKG"' in between and "sleep 12" in between, "laisser l'app voir l'état en attente avant approve")
i_cap = src.index("cap lot-kyc-refresh L5-lot-kyc-refresh")
after = src[src.index('log "L5 approve HTTP $code"'):i_cap]
check('launch "$DRIVER_PKG"' not in after and "try_tap" not in after, "aucune relance ni tap entre approve et la capture L5")
mk = re.search(r"^MARK_lot_kyc_refresh='([^']*)'", src, re.M).group(1)
check("-en attente" in mk and "+vérifi" not in mk, "marker L5 ne doit pas valider l'écran en attente")

if fails:
    print("FAIL"); [print(" -", f) for f in fails]; sys.exit(1)
print("OK test_lot_flow_ui")
