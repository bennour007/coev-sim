# ==============================================================================
# R/paper_compare.R
# Our S0 baseline against the published Frenken & Romagnoli (2026) figures
# ==============================================================================
# Pure library module: zero top-level side effects when sourced.
# Needs R/pipe_plots.R for INK, INK_SOFT, SWITCH_COL and theme_report().

# Values read by eye from the published Figures 3 to 7 (seed_papers/figures).
# `tol` is the reading error: how far off our reading of the printed figure may
# be. A difference within `tol` is a match at the precision of the figure.
PUBLISHED_VALUES <- tibble::tribble(
  ~figure, ~metric,      ~scenario,   ~t,  ~published, ~tol,
  "3A",    "n_firms",    "1/F",        5,   1.20,      0.15,
  "3A",    "n_firms",    "0.5",        5,   2.75,      0.15,
  "3A",    "n_firms",    "0.7",        5,   3.35,      0.15,
  "3A",    "n_firms",    "1.0",        5,   4.50,      0.15,
  "3A",    "n_firms",    "1/F",       15,   1.20,      0.15,
  "3A",    "n_firms",    "0.5",       15,   2.40,      0.15,
  "3A",    "n_firms",    "0.7",       15,   3.00,      0.15,
  "3A",    "n_firms",    "1.0",       15,   4.45,      0.15,
  "3A",    "n_firms",    "1/F",       30,   1.20,      0.15,
  "3A",    "n_firms",    "0.5",       30,   2.20,      0.15,
  "3A",    "n_firms",    "0.7",       30,   2.70,      0.15,
  "3A",    "n_firms",    "1.0",       30,   4.40,      0.15,
  "3B",    "modularity", "1/F",        5,   0.223,     0.005,
  "3B",    "modularity", "0.5",        5,   0.228,     0.005,
  "3B",    "modularity", "0.7",        5,   0.202,     0.005,
  "3B",    "modularity", "1.0",        5,   0.165,     0.005,
  "3B",    "modularity", "1/F",       15,   0.295,     0.005,
  "3B",    "modularity", "0.5",       15,   0.299,     0.005,
  "3B",    "modularity", "0.7",       15,   0.275,     0.005,
  "3B",    "modularity", "1.0",       15,   0.212,     0.005,
  "3B",    "modularity", "1/F",       30,   0.325,     0.005,
  "3B",    "modularity", "0.5",       30,   0.333,     0.005,
  "3B",    "modularity", "0.7",       30,   0.315,     0.005,
  "3B",    "modularity", "1.0",       30,   0.234,     0.005,
  "4A",    "resources",  "1/F",       30, 830,        25,
  "4A",    "resources",  "0.5",       30, 185,        15,
  "4A",    "resources",  "0.7",       30,  45,        10,
  "4A",    "resources",  "1.0",       30,  15,        10,
  "4B",    "components", "1/F",        5,   3.45,      0.15,
  "4B",    "components", "0.5",        5,   3.45,      0.15,
  "4B",    "components", "0.7",        5,   3.10,      0.15,
  "4B",    "components", "1.0",        5,   2.65,      0.15,
  "4B",    "components", "1/F",       15,   6.85,      0.15,
  "4B",    "components", "0.5",       15,   6.40,      0.15,
  "4B",    "components", "0.7",       15,   5.15,      0.15,
  "4B",    "components", "1.0",       15,   3.80,      0.15,
  "4B",    "components", "1/F",       30,  10.70,      0.15,
  "4B",    "components", "0.5",       30,   9.90,      0.15,
  "4B",    "components", "0.7",       30,   7.10,      0.15,
  "4B",    "components", "1.0",       30,   4.60,      0.15,
  "5A",    "attempts_within", "1/F",       30,  38.5,       1.5,
  "5A",    "attempts_within", "0.5",       30,  34.5,       1.5,
  "5A",    "attempts_within", "0.7",       30,  22.5,       1.5,
  "5A",    "attempts_within", "1.0",       30,  10.0,       1.0,
  "5B",    "new_pleio",  "1/F",       30,   3.65,      0.05,
  "5B",    "new_pleio",  "0.5",       30,   3.42,      0.05,
  "5B",    "new_pleio",  "0.7",       30,   3.20,      0.05,
  "5B",    "new_pleio",  "1.0",       30,   4.00,      0.05,
  "6A",    "n_firms",    "30-60-90",  10,  17.1,       0.3,
  "6A",    "n_firms",    "30-60-90",  29,  20.3,       0.3,
  "6A",    "n_firms",    "30-60-90",  59,  13.4,       0.3,
  "6A",    "n_firms",    "30-60-90",  89,  12.3,       0.3,
  "6A",    "n_firms",    "30-60-90", 120,  13.65,      0.3,
  "6B",    "leader_share", "30-60-90", 10, 22.5,       1.5,
  "6B",    "leader_share", "30-60-90", 29, 20.0,       1.5,
  "6B",    "leader_share", "30-60-90", 59, 48.5,       1.5,
  "6B",    "leader_share", "30-60-90", 89, 70.0,       1.5,
  "6B",    "leader_share", "30-60-90", 91, 94.0,       1.5,
  "6B",    "leader_share", "30-60-90", 120, 89.5,      1.5,
  "7A",    "n_firms",    "15-60-105", 14,  18.6,       0.3,
  "7A",    "n_firms",    "15-60-105", 120, 12.5,       0.3,
  "7A",    "n_firms",    "45-60-75",  44,  20.9,       0.3,
  "7A",    "n_firms",    "45-60-75", 120,  15.7,       0.3,
  "7B",    "modularity", "30-60-90",  59,   0.272,     0.008,
  "7B",    "modularity", "15-60-105", 59,   0.300,     0.008,
  "7B",    "modularity", "45-60-75",  59,   0.240,     0.008,
  "7B",    "modularity", "30-60-90", 120,   0.317,     0.008,
  "7B",    "modularity", "15-60-105", 120,  0.333,     0.008,
  "7B",    "modularity", "45-60-75", 120,   0.297,     0.008
) |>
  dplyr::mutate(t = as.integer(t))

PAPER_FIGURES <- c(
  `3` = "seed_papers/figures/m_dtag047f3.jpeg",
  `4` = "seed_papers/figures/m_dtag047f4.jpeg",
  `5` = "seed_papers/figures/m_dtag047f5.jpeg",
  `6` = "seed_papers/figures/m_dtag047f6.jpeg",
  `7` = "seed_papers/figures/m_dtag047f7.jpeg"
)

# The paper's own encodings: black lines, one line type and marker per series
PAPER_REGIMES  <- c("1/F", "0.5", "0.7", "1.0")
PAPER_REG_LAB  <- c(`1/F` = "1/F", `0.5` = "0.5", `0.7` = "0.7", `1.0` = "1")
PAPER_REG_LT   <- c(`1/F` = "longdash", `0.5` = "dashed", `0.7` = "dotted", `1.0` = "solid")
PAPER_REG_SH   <- c(`1/F` = 5, `0.5` = 17, `0.7` = 22, `1.0` = 1)
PAPER_SCHED    <- c("30-60-90", "15-60-105", "45-60-75")
PAPER_SCH_LT   <- c(`30-60-90` = "dotdash", `15-60-105` = "dashed", `45-60-75` = "dotted")
PAPER_SCH_SH   <- c(`30-60-90` = 5, `15-60-105` = 1, `45-60-75` = 2)

#' Our S0 values at the published points, with the difference and a match flag
replication_scorecard <- function(period_means, published = PUBLISHED_VALUES) {
  ours <- period_means |>
    dplyr::filter(variant == "000") |>
    dplyr::select(scenario, metric, t, n, ours = mean, lo, hi)
  published |>
    dplyr::left_join(ours, by = c("scenario", "metric", "t"), relationship = "one-to-one") |>
    dplyr::mutate(
      diff  = ours - published,
      # Match: the published value lies within our 95% CI widened by the reading error
      match = published >= lo - tol & published <= hi + tol
    )
}

#' Share of worlds with 0, 1, 2, 3, 4 and 5+ surviving firms at T (S0, Exp 1)
survivor_distribution <- function(world) {
  world |>
    dplyr::filter(variant == "000", scenario %in% PAPER_REGIMES) |>
    dplyr::mutate(k = dplyr::if_else(n_firms_T >= 5, "5+", as.character(n_firms_T))) |>
    dplyr::count(scenario, k) |>
    dplyr::mutate(share = n / sum(n), .by = scenario)
}

# ---- Figures in the paper's layout ----

theme_paper <- function() {
  theme_report() +
    theme(
      panel.border     = element_rect(colour = INK_SOFT, fill = NA, linewidth = 0.4),
      panel.grid.major = element_line(colour = "#e4e4e4", linewidth = 0.3),
      plot.title       = element_text(face = "bold", hjust = 0.5, size = 12),
      legend.position  = "inside",
      legend.background = element_rect(fill = "white", colour = INK_SOFT, linewidth = 0.3),
      legend.key.width = unit(2.2, "lines")
    )
}

# Our period means for S0, with the starting state added at t = 0 as in the paper
paper_series <- function(period_means, scenarios, metric_name) {
  start <- c(n_firms = 7, modularity = 0, resources = 0, components = 1)
  d <- period_means |>
    dplyr::filter(variant == "000", scenario %in% scenarios, metric == metric_name) |>
    dplyr::select(scenario, t, mean)
  if (metric_name %in% names(start)) {
    d <- dplyr::bind_rows(tibble::tibble(scenario = scenarios, t = 0L, mean = start[[metric_name]]), d)
  }
  d
}

#' One paper-style line panel over time for the four constant regimes
paper_regime_lines <- function(period_means, metric_name, title, ylab, from = 0L,
                               legend_at = c(0.99, 0.99), ylim = NULL) {
  d <- paper_series(period_means, PAPER_REGIMES, metric_name) |>
    dplyr::filter(t >= from) |>
    dplyr::mutate(scenario = factor(scenario, PAPER_REGIMES))
  marks <- dplyr::filter(d, t > 0, t %% 4L == 0L)
  ggplot(d, aes(t, mean, linetype = scenario, shape = scenario, group = scenario)) +
    geom_line(colour = INK, linewidth = 0.6) +
    geom_point(data = marks, colour = INK, fill = "white", size = 2) +
    scale_linetype_manual(values = PAPER_REG_LT, labels = PAPER_REG_LAB, name = "β mode") +
    scale_shape_manual(values = PAPER_REG_SH, labels = PAPER_REG_LAB, name = "β mode") +
    scale_x_continuous(limits = c(0, 30)) +
    expand_limits(y = ylim) +
    labs(title = title, x = "Time", y = ylab) +
    theme_paper() +
    theme(legend.position.inside = legend_at, legend.justification = legend_at,
          legend.title = element_text(size = 8), legend.text = element_text(size = 8),
          legend.key.height = unit(0.8, "lines"))
}

#' One paper-style panel across regimes at t = 5, 15 and 30
paper_regime_points <- function(period_means, metric_name, title, ylab, ylim = NULL) {
  d <- period_means |>
    dplyr::filter(variant == "000", scenario %in% PAPER_REGIMES, metric == metric_name,
                  t %in% c(5L, 15L, 30L)) |>
    dplyr::mutate(scenario = factor(scenario, PAPER_REGIMES, PAPER_REG_LAB),
                  panel = factor(paste("t =", t), paste("t =", c(5, 15, 30))))
  ggplot(d, aes(scenario, mean, group = 1)) +
    geom_line(colour = INK, linewidth = 0.5) +
    geom_point(colour = INK, size = 1.8) +
    facet_wrap(~panel, nrow = 1) +
    expand_limits(y = ylim) +
    labs(title = title, x = "β mode", y = ylab) +
    theme_paper() +
    theme(strip.text = element_text(hjust = 0.5))
}

#' One paper-style panel over time for the Exp 2 schedules
paper_schedule_lines <- function(period_means, metric_name, title, ylab, schedules = PAPER_SCHED,
                                 shifts = TRUE, ylim = NULL) {
  d <- paper_series(period_means, schedules, metric_name) |>
    dplyr::mutate(scenario = factor(scenario, schedules))
  marks <- dplyr::filter(d, t > 0, t %% 10L == 5L)
  p <- ggplot(d, aes(t, mean, linetype = scenario, shape = scenario, group = scenario))
  if (shifts) {
    p <- p + geom_vline(xintercept = c(30, 60, 90), colour = "#9c9c9c", linewidth = 0.4)
  }
  p <- p +
    geom_line(colour = INK, linewidth = 0.6) +
    scale_x_continuous(limits = c(0, 120), breaks = seq(0, 120, 20)) +
    expand_limits(y = ylim) +
    labs(title = title, x = "Time", y = ylab) +
    theme_paper()
  if (length(schedules) > 1L) {
    p <- p +
      geom_point(data = marks, colour = INK, fill = "white", size = 1.8) +
      scale_linetype_manual(values = PAPER_SCH_LT, name = "Transition times") +
      scale_shape_manual(values = PAPER_SCH_SH, name = "Transition times") +
      theme(legend.position = "bottom", legend.title = element_text(size = 8),
            legend.text = element_text(size = 8), legend.background = element_blank())
  } else {
    p <- p + scale_linetype_manual(values = PAPER_SCH_LT, guide = "none") +
      scale_shape_manual(values = PAPER_SCH_SH, guide = "none") +
      geom_point(data = dplyr::filter(d, t > 0, t %% 10L == 0L), colour = INK, shape = 5, size = 1.8)
  }
  p
}

#' Our version of a published figure, stacked like the paper (patchwork)
#'
#' Each panel's y-axis covers at least the published panel's range, so the two
#' versions can be compared at a glance; it extends where our values do.
paper_figure <- function(period_means, fig) {
  switch(
    fig,
    `3` = paper_regime_lines(period_means, "n_firms", "Panel A: Surviving Firms", "N. Firms",
                             ylim = c(0, 8)) /
      paper_regime_points(period_means, "modularity", "Panel B: Product Modularity", "modularity",
                          ylim = c(0.15, 0.35)),
    `4` = paper_regime_lines(period_means, "resources", "Panel A: Resources per Firm", "Resources",
                             legend_at = c(0.01, 0.99), ylim = c(0, 1000)) /
      paper_regime_points(period_means, "components", "Panel B: Product Components", "N. Components",
                          ylim = c(0, 12)),
    `5` = paper_regime_lines(period_means, "attempts_within", "Panel A: Attempts Before Innovation Success",
                             "N. Attempts", from = 1L, legend_at = c(0.01, 0.99), ylim = c(0, 50)) /
      paper_regime_lines(period_means, "new_pleio", "Panel B: New Component Pleiotropy", "Pleiotropy",
                         from = 1L, ylim = c(3, 4.4)),
    `6` = paper_schedule_lines(period_means, "n_firms", "Panel A: Surviving Firms", "N. Firms",
                               schedules = "30-60-90", ylim = c(6, 22)) /
      paper_schedule_lines(period_means, "leader_share", "Panel B: Leader Market Share",
                           "Leader Market Share", schedules = "30-60-90", ylim = c(0, 100)),
    `7` = (paper_schedule_lines(period_means, "n_firms", "Panel A: Surviving Firms", "N. Firms",
                                shifts = FALSE, ylim = c(6, 22)) /
      paper_schedule_lines(period_means, "modularity", "Panel B: Degree of Modularity", "Modularity",
                           shifts = FALSE, ylim = c(0, 0.35))) +
      plot_layout(guides = "collect") & theme(legend.position = "bottom"),
    stop("Unknown figure: ", fig)
  )
}

#' Two other readings of the paper's Exp 2 measures, against the published values
#'
#' Firms counted before entry (ours) or after entry; leader share of the units
#' sold (ours) or of all consumers. Published values are hollow points.
plot_measure_readings <- function(period_means, published = PUBLISHED_VALUES) {
  read_lab <- c(n_firms = "Counted before entry (ours)", n_firms_entry = "Counted after entry",
                leader_share = "Share of units sold (ours)", leader_share_all = "Share of all consumers")
  d <- period_means |>
    dplyr::filter(variant == "000", scenario == "30-60-90", metric %in% names(read_lab)) |>
    dplyr::mutate(
      panel   = dplyr::if_else(grepl("^n_firms", metric), "Surviving firms", "Leader market share (%)"),
      reading = dplyr::if_else(metric %in% c("n_firms", "leader_share"), "ours", "other"),
      label   = read_lab[metric],
      panel   = factor(panel, c("Surviving firms", "Leader market share (%)"))
    )
  pub <- published |>
    dplyr::filter(scenario == "30-60-90", figure %in% c("6A", "6B")) |>
    dplyr::mutate(panel = factor(dplyr::if_else(figure == "6A", "Surviving firms", "Leader market share (%)"),
                                 c("Surviving firms", "Leader market share (%)")))
  ends <- d |>
    dplyr::filter(t == max(t))
  ggplot(d, aes(t, mean, colour = reading)) +
    geom_vline(xintercept = c(30, 60, 90), colour = "#d9d9d9", linewidth = 0.4) +
    geom_line(linewidth = 0.8) +
    geom_point(data = pub, aes(t, published), inherit.aes = FALSE, shape = 21, size = 2.6,
               stroke = 0.9, colour = INK, fill = "white") +
    geom_text(data = ends, aes(label = label), hjust = 1, vjust = -0.7, size = 3, show.legend = FALSE) +
    facet_wrap(~panel, scales = "free_y", ncol = 1) +
    scale_colour_manual(values = c(ours = SWITCH_COL[["S1"]], other = SWITCH_COL[["S2"]]), guide = "none") +
    scale_x_continuous(breaks = seq(0, 120, 30)) +
    labs(x = "Period", y = NULL) +
    theme_report()
}

#' Share of worlds by number of surviving firms at T = 30 (S0)
plot_survivor_distribution <- function(dist) {
  steps <- c(`0` = "#d9d9d9", `1` = "#84b9f3", `2` = "#519ced", `3` = "#2370cd", `4` = "#1757ac", `5+` = "#0e3d7e")
  d <- dist |>
    dplyr::mutate(scenario = factor(scenario, rev(PAPER_REGIMES), REGIME_LAB[rev(PAPER_REGIMES)]),
                  k = factor(k, names(steps)))
  ggplot(d, aes(share, scenario, fill = k)) +
    geom_col(width = 0.62, colour = "white", linewidth = 0.6,
             position = position_stack(reverse = TRUE)) +
    geom_text(data = dplyr::filter(d, share >= 0.06),
              aes(label = scales::percent(share, accuracy = 1),
                  colour = dplyr::if_else(k %in% c("0", "1", "2"), "dark", "light")),
              position = position_stack(vjust = 0.5, reverse = TRUE), size = 3.1, show.legend = FALSE) +
    scale_colour_manual(values = c(dark = INK, light = "white"), guide = "none") +
    scale_fill_manual(values = steps, name = "Surviving firms") +
    scale_x_continuous(labels = scales::percent, expand = expansion(mult = c(0, 0.03))) +
    labs(x = "Share of worlds", y = NULL) +
    theme_report() +
    theme(legend.title = element_text(colour = INK_SOFT, size = 10), panel.grid.major.y = element_blank())
}
