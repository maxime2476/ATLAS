# Étape 34 (R) : H1 sous deux inférences supplémentaires, ajoutées ensuite.
#   - CR2 avec degrés de liberté de Bell-McCaffrey (Bell et McCaffrey 2002 ; Pustejovsky et Tipton 2018), grappes = années ;
#   - wild cluster bootstrap NON restreint (WCU), poids de Webb, grappes = années.
# Taille de chacune sur les 300 permutations placebo de R/14 (graine 123, même boucle de dérangement), avec, comme
# contrôle, le WCR réimplémenté ici : sa taille doit redonner celle publiée par R/14.
# Calcul matriciel direct (effets fixes en indicatrices), sans fixest::demean, ce qui permet le CR2 exact.
# Usage : Rscript R/34_q1_cr2_wcu.R ; sortie : reports/tables/phase7_cr2_wcu.csv

source("R/common.R")

long <- as.data.frame(nanoparquet::read_parquet("data/processed/panel_mais_long.parquet"))
irr <- subset(long, modalite == "irrigue")
non <- subset(long, modalite == "non_irrigue")[, c("dep_code", "annee", "log_rendement")]
names(non)[3] <- "log_non_irrigue"
d <- merge(irr, non, by = c("dep_code", "annee"))
d <- subset(d, echantillon_principal)
d$ecart_log <- d$log_rendement - d$log_non_irrigue
stopifnot(nrow(d) == 435)
WEBB <- c(-sqrt(3/2), -1, -sqrt(1/2), sqrt(1/2), 1, sqrt(3/2))

# p-valeurs unilatérales à droite du coefficient de x dans ecart_log ~ x + swi_ja | dep_code + annee (pondéré).
tests <- function(df, x, B, seed) {
  n <- nrow(df); sw <- sqrt(df$surface_ref_ha); y <- df$ecart_log
  g <- as.integer(factor(df$annee)); G <- max(g)
  X0 <- model.matrix(~ swi_ja + factor(dep_code) + factor(annee), data = df)
  X1 <- cbind(x = x, X0)
  q1 <- qr(sw * X1)
  stopifnot(q1$rank == ncol(X1))
  Q1 <- qr.Q(q1)
  a <- as.vector(sw * (Q1 %*% backsolve(qr.R(q1), diag(ncol(X1)))[1, ]))   # beta_x = a' y
  resid1 <- function(Y) { Yt <- sw * Y; (Yt - Q1 %*% crossprod(Q1, Yt)) / sw }
  coef_se <- function(Y) {             # se CR0 par année (le facteur de petit échantillon se simplifie)
    b <- colSums(a * Y)
    list(b = b, se = sqrt(colSums(rowsum(a * resid1(Y), g)^2)))
  }
  o <- coef_se(matrix(y)); t_obs <- o$b / o$se
  set.seed(seed)
  V <- matrix(sample(WEBB, G * B, replace = TRUE), G, B)[g, , drop = FALSE]
  # WCR : résidus restreints (beta = 0).
  Q0 <- qr.Q(qr(sw * X0))
  fit0 <- as.vector((Q0 %*% crossprod(Q0, sw * y)) / sw)
  s <- coef_se(fit0 + (y - fit0) * V)
  p_wcr <- mean(s$b / s$se >= t_obs)
  # WCU : résidus du modèle complet, statistique centrée sur beta chapeau.
  e1 <- as.vector(resid1(matrix(y)))
  s <- coef_se((y - e1) + e1 * V)
  p_wcu <- mean((s$b - o$b) / s$se >= t_obs)
  # CR2 : A_g = (I - H_gg)^(-1/2) par pseudo-inverse (l'effet fixe année est interne à la grappe) ; ddl de Bell-McCaffrey.
  IH <- diag(n) - tcrossprod(Q1)
  et <- as.vector(IH %*% (sw * y))
  ca <- a / sw
  v2 <- 0; U <- matrix(0, n, G)
  for (k in seq_len(G)) {
    idx <- which(g == k)
    e <- eigen(IH[idx, idx], symmetric = TRUE); keep <- e$values > 1e-10
    A2 <- e$vectors[, keep, drop = FALSE] %*% (e$values[keep]^(-1/2) * t(e$vectors[, keep, drop = FALSE]))
    v2 <- v2 + sum(ca[idx] * (A2 %*% et[idx]))^2
    U[, k] <- t(IH[idx, , drop = FALSE]) %*% (A2 %*% ca[idx])
  }
  UU <- crossprod(U)
  ddl <- sum(diag(UU))^2 / sum(UU^2)
  c(beta = o$b, wcr = p_wcr, wcu = p_wcu, cr2_bm = 1 - pt(o$b / sqrt(v2), ddl), ddl_bm = ddl)
}

obs <- tests(d, d$dd_32_ja, B = 9999, seed = 123)
stopifnot(abs(obs[["beta"]] - 0.0157778591926995) < 1e-10)     # même beta que A1 (R/14)

# Placebo : exactement les permutations de R/14 (set.seed(123), boucle de dérangement, 300 tirages successifs).
years <- sort(unique(d$annee))
field <- tapply(d$dd_32_ja, list(d$dep_code, d$annee), identity)
set.seed(123)
perms <- lapply(seq_len(300), function(r) { p <- sample(years); while (any(p == years)) p <- sample(years); p })
pl <- t(vapply(seq_len(300), function(r) {
  xp <- field[cbind(d$dep_code, as.character(perms[[r]][match(d$annee, years)]))]
  keep <- !is.na(xp)
  tests(d[keep, ], xp[keep], B = 399, seed = r)
}, numeric(5)))

out <- data.frame(
  inference = c("WCR par année (référence, réimplémenté)", "WCU par année (non restreint)", "CR2, ddl de Bell-McCaffrey"),
  p_unilateral_droite = obs[c("wcr", "wcu", "cr2_bm")],
  ddl = c(NA, NA, obs[["ddl_bm"]]),
  taille_5pct = colMeans(pl[, c("wcr", "wcu", "cr2_bm")] < 0.05),
  R = 300, B_observe = 9999, B_placebo = 399, row.names = NULL)
out$erreur_mc_taille <- sqrt(out$taille_5pct * (1 - out$taille_5pct) / 300)
# Contrôle : la taille du WCR réimplémenté redonne celle de R/14 (mêmes permutations).
publiee <- read.csv("reports/tables/phase4bis_q1_taille.csv")
publiee <- publiee$taille_5pct[publiee$inference == "wcr_annee"]
stopifnot(abs(out$taille_5pct[1] - publiee) < 0.02)
write.csv(out, "reports/tables/phase7_cr2_wcu.csv", row.names = FALSE)
print(out, row.names = FALSE, digits = 3)
cat(sprintf("Taille du WCR publiée par R/14 : %.4f\n", publiee))
