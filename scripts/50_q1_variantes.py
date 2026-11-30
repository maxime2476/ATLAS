"""Étape 50 : entrées Python des variantes de H1 ajoutées après la revue (exploratoires, liste fixée en annexe C).

Usage : uv run python scripts/50_q1_variantes.py
Entrées : data/raw/hubeau_bnpe/irr_*.csv (volumes d'irrigation par ouvrage, 2012-2023), masque maïs RPG,
          data/interim/weather_cell_month.parquet, panel maïs, résidus de la DML par forêts (étape 28).
Sorties : data/processed/meteo_masques_bnpe.parquet (chaleur et SWI de juillet-août sur deux masques approchés) ;
          data/processed/phase7_dml_lineaire_residus.parquet (DML à nuisances linéaires, mêmes plis que l'étape 28) ;
          reports/tables/phase7_dml_r2_hors_pli.csv (qualité de prédiction des nuisances, forêts et linéaire).

1. Masques « irrigué » et « non irrigué » approchés. Le masque maïs du RPG ne dit pas quelles parcelles sont irriguées.
   On l'approche par l'intensité des prélèvements d'irrigation déclarés (BNPE) autour de chaque maille SIM2 :
     poids irrigué(c)     ∝ maïs_ha(c) × volume annuel moyen prélevé dans la maille / surface de la maille ;
     poids non irrigué(c) ∝ maïs_ha(c) sur les mailles dont l'intensité est sous la médiane départementale (pondérée
                            par le maïs), ou d'intensité nulle si cette médiane est nulle.
   Limites : les volumes portent sur toutes les cultures irriguées, et l'ouvrage n'est pas la parcelle.
2. DML à nuisances linéaires : mêmes résidus à deux effets fixes, mêmes 4 contrôles et mêmes 50 découpages en plis
   d'années que l'étape 28, avec une régression linéaire pondérée au lieu des forêts. Le R² hors pli mesure si les
   nuisances sont bien prédites, ce dont dépend l'interprétation de la DML.
"""

import importlib.util

import numpy as np
import pandas as pd
from pyproj import Transformer

from atlas.download import ROOT

PROC = ROOT / "data" / "processed"
TAB = ROOT / "reports" / "tables"
SEED = 123
GX, GY, STEP = 600, 16170, 80  # origine et pas (hm) de la grille SIM2 en Lambert II étendu
CONTROLS = ["swi_ja", "prec_ja", "etp_ja", "gdd_0_32_ja"]

# Mêmes paires et mêmes résidus à deux effets fixes que l'étape 28 (fonctions reprises telles quelles).
spec = importlib.util.spec_from_file_location("etape28", ROOT / "scripts" / "28_complements_python.py")
etape28 = importlib.util.module_from_spec(spec)
spec.loader.exec_module(etape28)


def masques_bnpe() -> None:
    files = sorted((ROOT / "data" / "raw" / "hubeau_bnpe").glob("irr_*.csv"))
    b = pd.concat([pd.read_csv(f, sep=";", dtype={"code_departement": str}) for f in files], ignore_index=True)
    b = b.dropna(subset=["longitude", "latitude"])
    vol = b.groupby(["code_ouvrage", "code_departement", "longitude", "latitude"]).volume.sum().reset_index()
    vol["volume"] = vol.volume / 12  # moyenne annuelle 2012-2023 (une année sans ligne compte pour 0)
    x, y = Transformer.from_crs("EPSG:4326", "EPSG:27572", always_xy=True).transform(vol.longitude.to_numpy(),
                                                                                    vol.latitude.to_numpy())
    vol["LAMBX"] = (GX + STEP * np.round((x / 100 - GX) / STEP)).astype(int)
    vol["LAMBY"] = (GY + STEP * np.round((y / 100 - GY) / STEP)).astype(int)
    vc = (vol.groupby(["LAMBX", "LAMBY", "code_departement"]).volume.sum().rename("v").reset_index()
          .rename(columns={"code_departement": "dep_code"}))
    deps = sorted(vc.dep_code.unique())
    wm = pd.read_parquet(PROC / "weights_cell_dep_maize.parquet")
    wa = pd.read_parquet(PROC / "weights_cell_dep_area.parquet")[["LAMBX", "LAMBY", "dep_code", "area_m2"]]
    w = wm[wm.dep_code.isin(deps)].merge(wa, on=["LAMBX", "LAMBY", "dep_code"], how="left", validate="one_to_one")
    w = w.merge(vc, on=["LAMBX", "LAMBY", "dep_code"], how="left", validate="one_to_one").fillna({"v": 0})
    print(f"part du volume BNPE localisée sur une maille du masque maïs : "
          f"{w.v.sum() / vc[vc.dep_code.isin(deps)].v.sum():.2f}")
    w["intens"] = w.v / (w.area_m2 / 1e4)  # m³ par ha de territoire

    def mediane_ponderee(g: pd.DataFrame) -> float:
        o = g.sort_values("intens")
        return o.intens[(o.maize_ha.cumsum() / o.maize_ha.sum()) >= 0.5].iloc[0]

    w = w.merge(w.groupby("dep_code").apply(mediane_ponderee, include_groups=False).rename("med"), on="dep_code")
    w["w_irr"] = w.maize_ha * w.intens
    w["w_pluv"] = np.where(w.med > 0, w.maize_ha * (w.intens < w.med), w.maize_ha * (w.intens == 0))
    for c in ["w_maize", "w_irr", "w_pluv"]:
        w[c] = w[c] / w.groupby("dep_code")[c].transform("sum")

    cm = pd.read_parquet(ROOT / "data" / "interim" / "weather_cell_month.parquet",
                         columns=["LAMBX", "LAMBY", "year", "month", "dd_32", "swi"],
                         filters=[("month", "in", [7, 8]), ("year", ">=", 2000)])
    cm = cm.groupby(["LAMBX", "LAMBY", "year"]).agg(dd_32=("dd_32", "sum"), swi=("swi", "mean")).reset_index()
    m = cm.merge(w[["LAMBX", "LAMBY", "dep_code", "w_maize", "w_irr", "w_pluv"]], on=["LAMBX", "LAMBY"])
    rows = []
    for (dep, yr), g in m.groupby(["dep_code", "year"]):
        r = {"dep_code": dep, "annee": yr}
        for k in ["maize", "irr", "pluv"]:
            r[f"dd32_{k}"] = np.average(g.dd_32, weights=g[f"w_{k}"])
            r[f"swi_{k}"] = np.average(g.swi, weights=g[f"w_{k}"])
        rows.append(r)
    out = pd.DataFrame(rows)
    # Contrôle : le masque maïs recalculé ici redonne la chaleur du panel.
    p = pd.read_parquet(PROC / "panel_mais_long.parquet")
    chk = out.merge(p[p.modalite == "irrigue"][["dep_code", "annee", "dd_32_ja"]], on=["dep_code", "annee"],
                    validate="one_to_one")
    ecart = (chk.dd32_maize - chk.dd_32_ja).abs().max()
    assert ecart < 1e-6, f"masque maïs recalculé différent du panel ({ecart})"
    out.to_parquet(PROC / "meteo_masques_bnpe.parquet", index=False)
    plus_chaud = (out.groupby("dep_code").apply(lambda g: (g.dd32_irr - g.dd32_pluv).mean(), include_groups=False) > 0)
    print(f"masques BNPE : {out.dep_code.nunique()} départements, {len(out)} lignes ; masque irrigué plus chaud en "
          f"moyenne dans {plus_chaud.sum()} départements ; écart au panel {ecart:.1e}")


def dml_lineaire() -> None:
    d = etape28.maize_pairs()
    assert len(d) == 435
    w = d.surface_ref_ha.to_numpy(float)
    r = etape28.two_way_residuals(d, ["ecart_log", "dd_32_ja"] + CONTROLS, w)
    Z, ry, rd = r[CONTROLS].to_numpy(), r.ecart_log.to_numpy(), r.dd_32_ja.to_numpy()

    def wls_pred(tr, te, target):
        s = np.sqrt(w[tr])
        coef = np.linalg.lstsq(Z[tr] * s[:, None], target[tr] * s, rcond=None)[0]
        return Z[te] @ coef

    def r2(res, tot):
        return 1 - np.sum(w * res ** 2) / np.sum(w * tot ** 2)

    years = np.sort(d.annee.unique())
    outs, diag = [], []
    for rep in range(etape28.DML_REPETITIONS):  # mêmes plis que l'étape 28 (graine SEED + rep)
        folds = {y: k % 5 for k, y in enumerate(np.random.default_rng(SEED + rep).permutation(years))}
        fold = d.annee.map(folds).to_numpy()
        yres, dres = np.empty(len(d)), np.empty(len(d))
        for k in range(5):
            tr, te = fold != k, fold == k
            yres[te] = ry[te] - wls_pred(tr, te, ry)
            dres[te] = rd[te] - wls_pred(tr, te, rd)
        outs.append(d[["dep_code", "annee", "surface_ref_ha"]].assign(repetition=rep, y_res=yres, d_res=dres))
        diag.append({"repetition": rep, "nuisances": "linéaires", "r2_hors_pli_ecart": r2(yres, ry),
                     "r2_hors_pli_chaleur": r2(dres, rd)})
    pd.concat(outs, ignore_index=True).to_parquet(PROC / "phase7_dml_lineaire_residus.parquet", index=False)

    # R² hors pli des forêts de l'étape 28, à partir de ses résidus (mêmes résidus à deux effets fixes au dénominateur).
    rf = pd.read_parquet(PROC / "phase7_dml_residus.parquet")
    tot = d[["dep_code", "annee"]].assign(ry=ry, rd=rd)
    for rep, g in rf.groupby("repetition"):
        g = g.merge(tot, on=["dep_code", "annee"], validate="one_to_one")
        wg = g.surface_ref_ha.to_numpy()
        diag.append({"repetition": rep, "nuisances": "forêts",
                     "r2_hors_pli_ecart": 1 - np.sum(wg * g.y_res ** 2) / np.sum(wg * g.ry ** 2),
                     "r2_hors_pli_chaleur": 1 - np.sum(wg * g.d_res ** 2) / np.sum(wg * g.rd ** 2)})
    diag = pd.DataFrame(diag)
    diag.to_csv(TAB / "phase7_dml_r2_hors_pli.csv", index=False)
    print("R² hors pli des nuisances (médiane sur 50 découpages) :")
    print(diag.groupby("nuisances")[["r2_hors_pli_ecart", "r2_hors_pli_chaleur"]].median().round(3).to_string())


if __name__ == "__main__":
    masques_bnpe()
    dml_lineaire()
