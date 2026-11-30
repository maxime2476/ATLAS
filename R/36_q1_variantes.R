# Étape 36 (R) : variantes de H1 ajoutées après la revue critique (exploratoires).
# Liste fixée dans l'annexe C du mémoire avant ce calcul à 9 999 tirages ; chaque variante répond à une menace que le
# mémoire nomme lui-même, et toutes sont rapportées quel que soit leur sens :
#   V1  A1 + degrés-jours de croissance 0-32 °C + précipitations de juillet-août (chaleur moyenne, sécheresse ;
#       spécification standard, comme le modèle blé M1) ;
#   V1b la même sans 2003 (l'année dominante) ;
#   V2  A1 + tendances linéaires par département (évolutions propres à un département) ;
#   V3  A1 avec effets fixes région x année au lieu de l'année (chocs et services statistiques régionaux) ;
#   V4  chaleur et SWI mesurés sur le masque irrigué approché par les prélèvements BNPE (scripts/50) ;
#   V5  chaleur et SWI mesurés sur le masque non irrigué approché ;
#   V6  DML à nuisances linéaires (mêmes plis et contrôles que la DML par forêts), médiane de 50 découpages.
# Inférence : WCR par année unilatéral à droite, poids de Webb, B = 9 999, graine 123. La taille n'est pas mesurée
# pour ces variantes (elle l'est pour A1 et pour les inférences de R/14, R/30, R/34).
# Usage : Rscript R/36_q1_variantes.R (après scripts/50_q1_variantes.py) ; sortie : reports/tables/phase7_q1_variantes.csv

source("R/common.R")
B <- 9999
FE <- c("dep_code", "annee")

long <- as.data.frame(nanoparquet::read_parquet("data/processed/panel_mais_long.parquet"))
long <- subset(long, echantillon_principal)
irr <- subset(long, modalite == "irrigue")
non <- subset(long, modalite == "non_irrigue")[, c("dep_code", "annee", "log_rendement")]
names(non)[3] <- "log_non_irrigue"
d <- merge(irr, non, by = c("dep_code", "annee"))
d$ecart_log <- d$log_rendement - d$log_non_irrigue
stopifnot(nrow(d) == 435, !anyDuplicated(d[, c("dep_code", "annee")]))

# Région (découpage de 2016) de chaque département, lue dans le panel blé.
ble <- as.data.frame(nanoparquet::read_parquet("data/processed/panel_ble.parquet"))
reg <- unique(ble[, c("dep_code", "reg_libelle")])
stopifnot(!anyDuplicated(reg$dep_code))
n0 <- nrow(d)
d <- merge(d, reg, by = "dep_code")
stopifnot(nrow(d) == n0, !anyNA(d$reg_libelle))
d$reg_annee <- paste(d$reg_libelle, d$annee)

# Tendances par département : une tendance omise, la tendance commune étant absorbée par l'effet fixe année.
d$t <- d$annee - 2012
deps <- sort(unique(d$dep_code))
tend <- paste0("tend_", deps[-1])
for (k in deps[-1]) d[[paste0("tend_", k)]] <- (d$dep_code == k) * d$t

# Masques BNPE (scripts/50).
mk <- as.data.frame(nanoparquet::read_parquet("data/processed/meteo_masques_bnpe.parquet"))
d <- merge(d, mk, by = c("dep_code", "annee"))
stopifnot(nrow(d) == n0, max(abs(d$dd32_maize - d$dd_32_ja)) < 1e-6)

ligne <- function(code, label, df, x, ctrl, fe = FE) {
  m <- feols(as.formula(paste("ecart_log ~", paste(c(x, ctrl), collapse = " + "), "|", paste(fe, collapse = " + "))),
             data = df, weights = ~surface_ref_ha)
  b <- coef(m)[[x]]
  p <- wcr_pvalue(df, "ecart_log", x, ctrl, fe, "annee", "surface_ref_ha", B = B, seed = 123)$p_right
  data.frame(code = code, variante = label, estimation = b, effet_pct_par_dd = 100 * (exp(b) - 1),
             p_wcr_unilateral_droite = p, n = nobs(m), row.names = NULL)
}

res <- rbind(
  ligne("A1", "Spécification principale", d, "dd_32_ja", "swi_ja"),
  ligne("V1", "+ degrés-jours de croissance et précipitations", d, "dd_32_ja", c("swi_ja", "gdd_0_32_ja", "prec_ja")),
  ligne("V1b", "V1 sans 2003", subset(d, annee != 2003), "dd_32_ja", c("swi_ja", "gdd_0_32_ja", "prec_ja")),
  ligne("V2", "Tendances linéaires par département", d, "dd_32_ja", c("swi_ja", tend)),
  ligne("V3", "Effets fixes région x année", d, "dd_32_ja", "swi_ja", fe = c("dep_code", "reg_annee")),
  ligne("V4", "Chaleur du masque irrigué approché (BNPE)", d, "dd32_irr", "swi_irr"),
  ligne("V5", "Chaleur du masque non irrigué approché (BNPE)", d, "dd32_pluv", "swi_pluv"))
stopifnot(abs(res$estimation[1] - 0.0157778591926995) < 1e-10)

# Coefficient et corrélation intra des degrés-jours de croissance dans V1 (pour lire la baisse de beta).
m1 <- feols(ecart_log ~ dd_32_ja + swi_ja + gdd_0_32_ja + prec_ja | dep_code + annee, d, weights = ~surface_ref_ha)
p_gdd <- wcr_pvalue(d, "ecart_log", "gdd_0_32_ja", c("dd_32_ja", "swi_ja", "prec_ja"), FE, "annee",
                    "surface_ref_ha", B = B, seed = 123)$p
dm <- demean(d[, c("dd_32_ja", "gdd_0_32_ja")], d[, FE], weights = d$surface_ref_ha)
corr_gdd <- cov.wt(as.matrix(dm), wt = d$surface_ref_ha, cor = TRUE)$cor[1, 2]

# V6 : DML à nuisances linéaires, même inférence que la DML par forêts dans R/22.
dl <- as.data.frame(nanoparquet::read_parquet("data/processed/phase7_dml_lineaire_residus.parquet"))
rep6 <- do.call(rbind, lapply(split(dl, dl$repetition), function(x) {
  data.frame(repetition = x$repetition[1],
             estimation = coef(feols(y_res ~ d_res | dep_code + annee, data = x, weights = ~surface_ref_ha))[["d_res"]],
             p = wcr_pvalue(x, "y_res", "d_res", character(0), FE, "annee", "surface_ref_ha", B = B, seed = 123)$p_right)
}))
b6 <- median(rep6$estimation)
res <- rbind(res, data.frame(code = "V6", variante = "DML à nuisances linéaires (médiane de 50 découpages)",
                             estimation = b6, effet_pct_par_dd = 100 * (exp(b6) - 1),
                             p_wcr_unilateral_droite = min(1, 2 * median(rep6$p)),   # Meinshausen et al. (2009)
                             n = nrow(dl) / length(unique(dl$repetition)), row.names = NULL))
res$ecart_a_A1_pct <- 100 * (res$estimation / res$estimation[1] - 1)
res$coef_gdd_V1 <- c(NA, coef(m1)[["gdd_0_32_ja"]], rep(NA, nrow(res) - 2))
res$p_bilat_gdd_V1 <- c(NA, p_gdd, rep(NA, nrow(res) - 2))
res$corr_intra_dd32_gdd <- c(NA, corr_gdd, rep(NA, nrow(res) - 2))
res$B <- B
write.csv(res, "reports/tables/phase7_q1_variantes.csv", row.names = FALSE)
print(res[, 1:7], row.names = FALSE, digits = 3)
cat(sprintf("V1 : coefficient des GDD %.5f (p bilatérale %.3f), corrélation intra dd32-GDD %.2f\n", coef(m1)[["gdd_0_32_ja"]], p_gdd, corr_gdd))
