# Étape 35 (R) : test du résultat principal sur les récoltes futures, tel que fixé dans specification_recoltes_futures.md
# (§ 1 (ii), enregistrée sur OSF, doi:10.17605/OSF.IO/QKNAV) et précisé par amendement_recoltes_futures.md.
#   - Modèle A1 inchangé : écart log irrigué - log non irrigué ~ dd_32_ja + swi_ja | département + année, poids
#     surface_ref_ha, 17 départements de l'échantillon principal.
#   - Estimé sur les seules nouvelles années (2026-2030), dès que leurs 5 récoltes DÉFINITIVES sont dans le panel ;
#     WCR par année unilatéral à droite, poids de Webb, 9 999 tirages.
#   - Taille : même placebo que R/14 (champ réel de dd_32_ja à années permutées, dérangements), WCR à 399 tirages.
#     Avec 5 années, il n'existe que 44 dérangements : on les utilise tous. Au-delà de 8 années, 300 dérangements tirés
#     comme dans R/14 (graine 123).
#   - Règle : H1 confirmée sur les nouvelles années si beta > 0, p < 0,05 et taille <= 10 %, sinon non confirmée.
#     Non informatif si la moyenne simple de dd_32_ja sur les département-années de l'échantillon testé est < 2 ;
#     le test est alors reporté à 10 récoltes (2026-2035).
# Usage : Rscript R/35_test_recoltes_futures.R ; sortie : reports/tables/phase7_test_recoltes_futures.csv

source("R/common.R")

# Récoltes nouvelles (>= 2026) dont les chiffres SAA DÉFINITIFS sont dans le panel. À compléter à la main à chaque
# publication définitive (le panel ne distingue pas une année provisoire d'une année définitive).
ANNEES_DEFINITIVES_NOUVELLES <- integer(0)
DEPARTEMENTS <- c("01", "03", "18", "26", "28", "36", "37", "38", "39", "41", "45", "58", "63", "67", "68", "69", "89")

derangements <- function(v) {          # toutes les permutations de v sans point fixe (petits vecteurs seulement)
  perms <- function(x) {
    if (length(x) == 1) return(list(x))
    out <- list()
    for (i in seq_along(x)) for (p in perms(x[-i])) out[[length(out) + 1]] <- c(x[i], p)
    out
  }
  Filter(function(p) all(p != v), perms(v))
}

test_nouvelles_annees <- function(d, yrs, B = 9999, B_placebo = 399) {
  w <- subset(d, annee %in% yrs)
  stopifnot(setequal(unique(w$annee), yrs), all(w$dep_code %in% DEPARTEMENTS))
  FE <- c("dep_code", "annee")
  beta <- coef(fit(w, c("dd_32_ja", "swi_ja"), y = "ecart_log"))[["dd_32_ja"]]
  p <- wcr_pvalue(w, "ecart_log", "dd_32_ja", "swi_ja", FE, "annee", "surface_ref_ha", B = B, seed = 123)$p_right
  if (length(yrs) <= 8) {
    der <- derangements(yrs)
  } else {                             # comme R/14 : 300 dérangements tirés successivement après set.seed(123)
    set.seed(123)
    der <- lapply(seq_len(300), function(r) { q <- sample(yrs); while (any(q == yrs)) q <- sample(yrs); q })
  }
  field <- tapply(w$dd_32_ja, list(w$dep_code, w$annee), identity)
  rej <- vapply(seq_along(der), function(k) {
    sim <- w
    sim$x_placebo <- field[cbind(w$dep_code, as.character(der[[k]][match(w$annee, yrs)]))]
    sim <- sim[!is.na(sim$x_placebo), ]
    wcr_pvalue(sim, "ecart_log", "x_placebo", "swi_ja", FE, "annee", "surface_ref_ha",
               B = B_placebo, seed = k)$p_right < 0.05
  }, logical(1))
  chaleur <- mean(w$dd_32_ja)
  taille <- mean(rej)
  statut <- if (chaleur < 2) "non informatif" else if (beta > 0 && p < 0.05 && taille <= 0.10) "H1 confirmée" else "H1 non confirmée"
  data.frame(annees = paste(range(yrs), collapse = "-"), n_annees = length(yrs), n = nrow(w),
             n_departements = length(unique(w$dep_code)), dd32_moyen = chaleur,
             dd32_moyen_pondere = weighted.mean(w$dd_32_ja, w$surface_ref_ha), beta = beta,
             effet_pct_par_dd = 100 * (exp(beta) - 1), p_wcr_droite = p, n_placebos = length(der),
             taille_placebo = taille, statut = statut)
}

if (sys.nframe() == 0) {               # exécuté comme script (et non chargé par tests/test_r_inference.R)
  long <- as.data.frame(nanoparquet::read_parquet("data/processed/panel_mais_long.parquet"))
  long <- subset(long, echantillon_principal)
  irr <- subset(long, modalite == "irrigue")
  non <- subset(long, modalite == "non_irrigue")[, c("dep_code", "annee", "log_rendement")]
  names(non)[3] <- "log_non_irrigue"
  d <- merge(irr, non, by = c("dep_code", "annee"))
  d$ecart_log <- d$log_rendement - d$log_non_irrigue
  stopifnot(setequal(unique(d$dep_code), DEPARTEMENTS))
  nouvelles <- sort(ANNEES_DEFINITIVES_NOUVELLES)
  stopifnot(all(nouvelles >= 2026), all(nouvelles %in% d$annee))
  if (length(nouvelles) < 5) {
    out <- data.frame(annees = "2026-2030", n_annees = length(nouvelles), statut = "en attente",
                      detail = sprintf("%d récolte(s) définitive(s) sur 5", length(nouvelles)))
  } else {
    out <- test_nouvelles_annees(d, 2026:2030)
    if (out$statut == "non informatif" && length(nouvelles) >= 10) out <- test_nouvelles_annees(d, 2026:2035)
  }
  write.csv(out, "reports/tables/phase7_test_recoltes_futures.csv", row.names = FALSE)
  print(out, row.names = FALSE)
}
