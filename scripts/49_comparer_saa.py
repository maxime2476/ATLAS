"""Étape 49 : compare deux versions des séries longues SAA (par exemple provisoire et définitive).

Usage : uv run python scripts/49_comparer_saa.py <ancien.zip> <nouveau.zip>

À lancer avant de faire pointer la chaîne sur une nouvelle version (atlas.saa.SAA_ZIP). Compare, pour les
cultures utilisées par le projet, les surfaces, rendements et productions de chaque département et année,
ainsi que le statut de qualité, qui définit l'échantillon principal du maïs.
Sortie : data/interim/comparaison_saa.csv (une ligne par valeur modifiée ; non versionné) et un résumé à l'écran.
"""

import sys
from pathlib import Path

import pandas as pd

from atlas.download import ROOT
from atlas.saa import departmental_xlsx, read_sheet_wide, to_long

# Cultures lues par la chaîne : feuille COP (01 blé tendre, 14-15 maïs grain irrigué et non irrigué,
# 18 maïs grain et semence pour le masque) et feuille FOU (04-05 maïs fourrage irrigué et non irrigué, 06 total).
CULTURES = {"COP": ["01", "14", "15", "18"], "FOU": ["04", "05", "06"]}
KEY = ["feuille", "dep_code", "culture_code", "annee"]
MEASURES = ["surface_ha", "rendement_q_ha", "production_q"]
OUT = ROOT / "data" / "interim" / "comparaison_saa.csv"


def load(zip_path: Path) -> pd.DataFrame:
    parts = []
    for sheet, codes in CULTURES.items():
        d = to_long(read_sheet_wide(zip_path, sheet))
        d = d[d.metropole & d.culture_code.isin(codes)].assign(feuille=sheet)
        parts.append(d[KEY + ["culture_libelle", "statut_qualite"] + MEASURES])
    return pd.concat(parts, ignore_index=True)


def main() -> None:
    if len(sys.argv) != 3:
        raise SystemExit(__doc__)
    old_zip, new_zip = Path(sys.argv[1]), Path(sys.argv[2])
    print(f"ancien : {old_zip.name} ({departmental_xlsx(old_zip)})")
    print(f"nouveau : {new_zip.name} ({departmental_xlsx(new_zip)})")
    old, new = load(old_zip), load(new_zip)
    if old.duplicated(KEY).any() or new.duplicated(KEY).any():
        raise RuntimeError("clé (feuille, département, culture, année) non unique")

    m = old.merge(new, on=KEY, how="outer", suffixes=("_ancien", "_nouveau"), indicator=True)
    only = m[m._merge != "both"]
    print(f"\nlignes présentes dans une seule version : {len(only)} "
          f"(seulement l'ancienne : {(only._merge == 'left_only').sum()}, seulement la nouvelle : {(only._merge == 'right_only').sum()})")
    both = m[m._merge == "both"]

    # Une valeur est modifiée si elle change, ou si elle apparaît ou disparaît (valeur manquante d'un seul côté).
    rows = []
    for col in MEASURES + ["statut_qualite"]:
        a, b = both[f"{col}_ancien"], both[f"{col}_nouveau"]
        changed = (a != b) & ~(a.isna() & b.isna())
        d = both.loc[changed, KEY].assign(mesure=col, ancien=a[changed], nouveau=b[changed])
        rows.append(d)
    diff = pd.concat(rows, ignore_index=True)
    OUT.parent.mkdir(parents=True, exist_ok=True)
    diff.to_csv(OUT, index=False)

    print(f"valeurs modifiées : {len(diff)} (détail dans {OUT.relative_to(ROOT)})\n")
    if diff.empty:
        print("Les deux versions sont identiques sur les cultures utilisées.")
        return
    # Résumé : nombre de valeurs modifiées par feuille, culture, mesure et année.
    summary = diff.groupby(["feuille", "culture_code", "mesure", "annee"]).size().unstack("annee", fill_value=0)
    print(summary.to_string())

    # Rendements : ampleur des révisions (en q/ha), là où les deux versions ont une valeur.
    y = diff[(diff.mesure == "rendement_q_ha") & diff.ancien.notna() & diff.nouveau.notna()].copy()
    if not y.empty:
        y["ecart"] = pd.to_numeric(y.nouveau) - pd.to_numeric(y.ancien)
        print("\nrévisions de rendement (q/ha), par culture et année :")
        print(y.groupby(["feuille", "culture_code", "annee"]).ecart.agg(["count", "min", "max"]).round(2).to_string())

    # Statut de qualité du maïs irrigué : il définit l'échantillon principal (statut 1).
    s = diff[(diff.mesure == "statut_qualite") & (diff.culture_code == "14")]
    print(f"\nstatut de qualité du maïs irrigué modifié : {s.dep_code.nunique()} département(s) "
          f"{sorted(s.dep_code.unique())}" if not s.empty else "\nstatut de qualité du maïs irrigué : inchangé")


if __name__ == "__main__":
    main()
