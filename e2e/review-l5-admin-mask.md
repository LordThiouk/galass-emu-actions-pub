# Task — revue sécu mask L5 admin (Artemis lot)

Agent: **task** (opencode). Lecture seule du diff de cette branche. Aucun commit, aucun push, aucun merge.

## Périmètre
`e2e/lot_flow.sh` (bloc L5), `e2e/tests/test_l5_admin_mask.sh`, câblage `GALASS_E2E_ADMIN_*` dans `.github/workflows/artemis-staging-e2e.yml` (noms de secrets seulement).

## Checklist (VERT ou BLOQUANT)
1. **Pending dérivé** de l’URL approve (remplacement `approve`→`pending`) — pas de second secret URL requis.
2. **`::add-mask::`** émis pour jeton + URL approve (secret + dérivée) + URL pending **avant** tout `curl` ou `log`.
3. **Non-fuite journaux** : aucun `log` / `echo` / `mark` ne contient URL ni jeton ; codes HTTP seulement.
4. **curl quiet** : pas de `curl -v` ; stderr curl redirigé ; pas de `set -x` actif.
5. **Preuve** : `e2e/tests/test_l5_admin_mask.sh` — journal synthétique, grep hôte/jeton = 0.
6. **Secrets** : aucune adresse réelle ni valeur de jeton dans le dépôt / le test (marqueurs synthétiques only).

## Sortie obligatoire (`/tmp/task_done.md` + stdout)
```
VERDICT: PASS|FAIL
FINDINGS:
- [SEVERITY] fichier: résumé (sans adresse, sans valeur)
PREUVE: grep / test mask (résultats numériques only)
```
**INTERDIT** d’écrire URL réelle, hôte staging, jeton. Ne pas appliquer de correctifs.
