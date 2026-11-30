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
check(src.count('tap_text_any "Modifier le profil|Éditer" 15') == 2, "L1 et L2 doivent taper Modifier le profil seul (tap_text_any)")
# 1b. essai 16 : attendre l'écran avant de taper (Driver) et naviguer Menu -> Profil (Rider).
check(src.count('wait_text "Informations chauffeur" 60') == 2, "L3a et L4 doivent attendre « Informations chauffeur »")
check(src.count('wait_text "Partons pour une course|Où allez-vous" 60') == 3, "L1, L2 et L5b doivent attendre l'accueil Rider")
check(src.count('tap_text_any "^Menu" 15') >= 3, "Rider : Menu tapé par tap_text_any (L1, L2, L5b)")
# essai 17 : « COMPTE » (en-tête) était tapé à la place de « Profil » ; L5b ne doit plus passer sur un simple écran Profil.
check(src.count('tap_text_any "^Profil$" 15') == 2, "L1 et L2 doivent taper « Profil » en texte exact")
check('|Mon compte|Compte" 15' not in src, "le motif Compte (en-tête COMPTE) ne doit plus servir de cible")
check('mark lot-rider-kyc-refresh INCONCLUSIVE' in src, "L5b Rider : INCONCLUSIVE tant que la cible ISC-22 Rider n'est pas tranchée")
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
check(src.count("\nclose_camera\n") >= 4, "close_camera après chaque capture caméra (L1,L2,L3b,L4)")
# Essai 14 : champs photo Driver sans libellé dans le dump -> tap par position ; permission -> tout package.
check(src.count("tap_rel 500 470") == 2, "Driver L3a et L4 tapent le champ Photo Permis (Recto) par position")
check(src.count('tap_text_any "$DENY_RE"') == 2, "refus de permission L2 (Rider) et L4 (Driver) sans filtre de package")
check(src.count('tap_text_any "$DENY_RE" 15 0.3') == 2, "lecture de l'écran juste après le refus (le message FR disparaît vite)")
check('try_tap "$RIDER_PKG" "Deny"' not in src and 'try_tap "$DRIVER_PKG" "Deny"' not in src, "plus de refus filtré sur le package de l'app")
check("mark lot-driver-camera-vehicle INCONCLUSIVE" in src, "L3c honnêtement INCONCLUSIVE (écran véhicule non atteint)")
dm = re.search(r'^DENY_RE="([^"]*)"', src, re.M)
check(bool(dm), "DENY_RE absent")
if dm:
    for lab in ("Don\u2019t allow", "Don't allow", "Don&#8217;t allow", "Deny", "Refuser"):
        check(re.search(dm.group(1), lab, re.I) is not None, "DENY_RE ne reconnaît pas " + lab)
# tap_text_any : trouve le bouton de la fenêtre système, ignore le reste.
mt = re.search(r"<<'PYT'\n(.*?)\nPYT\n", src, re.S)
check(bool(mt), "script tap_text_any introuvable")
if mt:
    nd = lambda t, b: '<node class="android.widget.Button" text="%s" content-desc="" clickable="true" bounds="%s" />' % (t, b)
    xml2 = "<hierarchy>" + nd("Allow Galass to take pictures and record video?", "[100,900][980,1100]") + nd("While using the app", "[100,1200][980,1300]") + nd("Don\u2019t allow", "[100,1500][980,1600]") + "</hierarchy>"
    with tempfile.NamedTemporaryFile("w", suffix=".xml", delete=False, encoding="utf-8") as fh:
        fh.write(xml2)
    out = subprocess.run([sys.executable, "-c", mt.group(1), fh.name, dm.group(1) if dm else "x"], capture_output=True, text=True).stdout.strip()
    os.unlink(fh.name)
    check(out == "540 1550", "tap_text_any attendu 540 1550, obtenu %r" % out)
mm = re.search(r"^MARK_lot_rider_camera_ok='([^']*)'", src, re.M)
check(bool(mm) and "+Shutter" in mm.group(1), "marker L1 = Shutter (caméra système)")
i_pend = src.index('curl -sS -o "$OUT/kyc-pending.json"')
i_appr = src.index('curl -sS -o "$OUT/kyc-approve.json"')
between = src[i_pend:i_appr]
check('launch "$DRIVER_PKG"' in between and "sleep 12" in between, "laisser l'app voir l'état en attente avant approve")
check('am force-stop "$DRIVER_PKG"' in between, "relance À FROID du Driver après pending (PendingKycRefresh ne démarre que si pending au chargement)")
i_cap = src.index("cap lot-kyc-refresh L5-lot-kyc-refresh")
after = src[src.index('log "L5 approve HTTP $code"'):i_cap]
check('launch "$DRIVER_PKG"' not in after and "try_tap" not in after, "aucune relance ni tap entre approve et la capture L5")
mk = re.search(r"^MARK_lot_kyc_refresh='([^']*)'", src, re.M).group(1)
check("-en attente" in mk and "+vérifi" not in mk, "marker L5 ne doit pas valider l'écran en attente")

if fails:
    print("FAIL"); [print(" -", f) for f in fails]; sys.exit(1)
print("OK test_lot_flow_ui")
