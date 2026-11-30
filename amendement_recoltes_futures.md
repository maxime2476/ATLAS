# Amendement 1 à la spécification figée : précisions sur le test du maïs

*Cet amendement complète `specification_recoltes_futures.md` (enregistrée sur OSF, doi:10.17605/OSF.IO/QKNAV), qui reste inchangée. Il ne modifie aucune règle : il précise trois points que la spécification laissait ouverts, avant la publication des rendements définitifs de 2026. Il est déposé sur OSF comme document distinct.*

## Ce qui était connu au moment de l'amendement

Les rendements définitifs des récoltes 2026 à 2030 ne sont pas publiés. Sont connus : la météo de l'été 2026 (SIM2), qui donne 12,8 degrés-jours au-dessus de 32 °C en moyenne simple sur les 17 départements de l'échantillon principal (10,6 en moyenne pondérée par la surface de référence), et les estimations provisoires de conjoncture d'Agreste pour 2026, qui n'entrent pas dans le test. Les précisions ci-dessous portent sur la chaleur et sur la mise en œuvre, jamais sur les rendements.

## 1. Critère « non informatif » (§ 1 (ii))

La spécification déclare le test non informatif « si aucun été chaud (moyenne de `dd_32_ja` < 2 degrés-jours) ne survient sur ces 5 années », sans dire de quelle moyenne il s'agit.

**Précision :** la moyenne est la **moyenne simple** de `dd_32_ja` sur les département-années de l'échantillon testé (17 départements de l'échantillon principal, années 2026-2030), sans pondération. C'est la lecture littérale de la spécification.

Même si les quatre étés suivants n'apportaient aucun degré-jour, l'été 2026 suffirait à porter cette moyenne à au moins 2,6 degrés-jours sur les cinq années (2,1 avec la moyenne pondérée par `surface_ref_ha`) ; un critère année par année conclurait de même. La précision ne peut donc pas changer le caractère informatif du test.

## 2. Placebo de taille (§ 1 (ii))

La spécification demande une taille « mesurée par le même placebo (années permutées) » que l'analyse principale, sans fixer le nombre de permutations.

**Précision :**
- avec 5 années, il n'existe que 44 permutations sans point fixe (dérangements) : **toutes** sont utilisées, sans tirage aléatoire ;
- avec 10 années (cas où le test est reporté), 300 dérangements sont tirés comme dans l'analyse principale (graine 123) ;
- pour chaque placebo, le bootstrap sauvage par année utilise 399 tirages, comme dans l'analyse principale ; le test sur les données utilise 9 999 tirages, comme le fixe la spécification.

## 3. Récoltes « définitives » et mise en œuvre

- Une récolte entre dans le test lorsque la Statistique agricole annuelle publie ses chiffres **définitifs** (en général à l'automne de l'année suivante). Les versions provisoires et les estimations de conjoncture n'y entrent pas.
- Le test est programmé dans `R/35_test_recoltes_futures.R`, avec la liste des récoltes définitives disponibles tenue à la main dans ce script. Une répétition à blanc sur une fenêtre passée (`tests/test_r_inference.R`, section 6) vérifie qu'il fonctionne avec 5 grappes.
- La prévision figée du blé 2026 (§ 2) est celle de la graine `SEED_FIGEE` ; `scripts/40_recolte_2026.py` vérifie que le code la redonne à 10⁻⁶ près, sans jamais réécrire le fichier enregistré.
