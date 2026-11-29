# Agreste — SAA, séries longues départementales et régionales 2010-2025

- Source : https://agreste.agriculture.gouv.fr/agreste-web/disaron/SAA-SeriesLongues/detail/
- Fichier : `SAA-SeriesLongues-2010-2025_DonneesProvisoires-DepartementalesRegionales.zip` (version **provisoire 2025**, données arrêtées au 30/03/2026)
- Le téléchargement exige le certificat intermédiaire fourni dans `certs/` (géré par `scripts/01_download_raw.py`).
- Toute la chaîne lit le fichier désigné par `SAA_ZIP` dans `src/atlas/saa.py` ; le classeur départemental est repéré dans l'archive quel que soit son nom.

## Passage à la version définitive 2025

Agreste publie la version définitive à l'automne qui suit la version provisoire. Ne jamais écraser l'ancien fichier.

1. **Télécharger** la nouvelle archive dans ce dossier, sous son nom d'origine. Si le site refuse les accès automatiques (« Accès non autorisé »), la télécharger depuis un navigateur sur la page source.
2. **Comparer** les deux versions avant tout recalcul :
   `uv run python scripts/49_comparer_saa.py data/raw/agreste_saa/<ancien>.zip data/raw/agreste_saa/<nouveau>.zip`
   Le script liste les surfaces, rendements, productions et statuts de qualité modifiés pour les cultures utilisées (détail dans `data/interim/comparaison_saa.csv`). Un changement de statut de qualité du maïs irrigué modifie l'échantillon principal : le signaler.
3. **Basculer** : dans `src/atlas/saa.py`, faire pointer `SAA_ZIP` sur la nouvelle archive et vider `PROVISIONAL_YEARS` ; dans `scripts/01_download_raw.py`, mettre à jour `SAA_URL`. Ajouter la nouvelle archive au manifeste (taille et SHA-256) en gardant l'ancienne ligne.
4. **Relancer** la chaîne de `data/README.md` à partir de l'étape 3 (`03_build_saa_long.py`), puis `26_tables_memoire.py`, `46_verifier_chiffres_memoire.py` et `pytest`.
5. **Mettre à jour les textes** qui qualifient 2025 de provisoire (README, mémoire, `docs/`), et décrire les révisions observées.
