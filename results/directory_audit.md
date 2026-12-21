# Directory audit and clean-up proposal

Date: 2026-12-21. Nothing below has been moved or deleted yet. `khawarzm/` is out of scope and stays untouched.

## 1. What is in the folder now

There are four generations of work mixed together:

| Generation | Files | Status |
|:--|:--|:--|
| **A. First replication** (Dec 16) | `co_evolution_replication.R`, `co_evolution_of_market_structure_and_product_architecture_odd_replication.qmd/.html` (3.4 MB), `review/fig5a_right_censoring_note.md` | Superseded by the locked core. The Fig 5A note claims the paper mistook censoring for low search costs; the new within-period attempts measure matches the published values, so the note's conclusion no longer holds. |
| **B. Investor extension** (Dec 16–20, git tag `pre-t5-pipeline`) | `who_shapes_the_product_customers_or_investors.qmd/.html` (5 MB), `R/tar_plotting.R`, `R/tar_sim_engine.R`, `R/tar_simulation.R`, `src/sim_engine.cpp`, `docs/extension.md`, `docs/extended_abstract.md`, `docs/exp1_extension_pipeline.md`, `docs/targets_rcpp_pipeline.md`, `docs/reports/` (5 agent reports), `docs/figs/` (fig1–10), `_targets/` (old store, 126 MB) | A different study that is no longer run. `_targets.R` no longer uses any of it. |
| **C. Current pipeline** (S1/S2/S3 factorial) | `R/core_*`, `R/ext_*`, `R/fast_engine*.R`, `R/pipe_*.R`, `R/paper_compare.R`, `R/next_plots.R`, `src/coev_engine.cpp`, `src/coev_engine_ext.diff`, `tests/`, `_targets.R`, `_targets.yaml`, `_targets_coev/` (185 MB), `report.qmd/.html`, `next_steps.qmd/.html`, `paper_model.qmd/.html`, `results/`, `docs/model_and_experiment_spec.md`, `docs/swarm_handover_post_g0.md`, `docs/pipeline_architecture.qmd/.html`, `seed_papers/` | Live. |
| **D. Scratch** | `_rp_preview/` (24 MB of screenshots), `figures/` (empty), two engine libraries in `_cpp_build/` (one is outdated) | Can be deleted; everything in it can be regenerated. |

Unclear items for the author to place:
- `docs/Follow the money are ideas harder to find, or funded in the wrong place.docx`
- `docs/ssrn_id2745314_code1893664.pdf`

They look like literature or drafts for the investor study (generation B).

## 2. Git problems

| Problem | Effect |
|:--|:--|
| Files the current pipeline needs are **untracked**: `R/paper_compare.R`, `R/pipe_checks.R`, `R/pipe_checks_ext.R`, `R/next_plots.R`, `R/fast_engine_ext.R`, `src/coev_engine_ext.diff`, `tests/test_fast_ext.R`, `docs/model_and_experiment_spec.md`, `docs/swarm_handover_post_g0.md`, `CLAUDE.md`, `.gitignore`, the three new `.qmd` files | A fresh clone of the repository cannot run `_targets.R`. |
| `.Rproj.user/` and `_targets/meta/meta` are **tracked** | Every RStudio session and every old pipeline run shows up as a change. |
| Rendered HTML (`report.html`, the replication HTML) is tracked, with 2–8 MB per version | The repository grows with every render. |
| `dtag047.pdf` is deleted from the root but not committed (it now lives in `seed_papers/`) | A pending change. |
| `CLAUDE.md` still says "resume at Stage 2" | Out of date: Stages 2 to 6 are done, D-4 has been revised, and there is a C++ engine and a 10k prod mode. |

## 3. Proposed structure

```
co_evolution/
├── README.md                  new: what this is, how to run it, where outputs go
├── CLAUDE.md                  refreshed to the current state
├── _targets.R  _targets.yaml  co_evolution.Rproj  .gitignore
├── R/                         core_*, ext_*, fast_engine*, pipe_*, paper_compare, next_plots
├── src/                       coev_engine.cpp, coev_engine_ext.diff
├── tests/                     test_g0, test_s1–s3, test_fast, test_fast_ext
├── report.qmd                 main report (stays at the root: {targets} renders it
├── next_steps.qmd             here and tar_read() looks for _targets.yaml here)
├── paper_model.qmd            translation of the paper's model
├── docs/
│   ├── model_and_experiment_spec.md
│   ├── swarm_handover_post_g0.md
│   └── pipeline_architecture.qmd
├── results/
│   ├── agent_handoff.md
│   ├── directory_audit.md
│   └── reviews/               review_1_methodology, review_2_code_check, review_3_cpp_engine
├── seed_papers/               paper.md, dtag047.pdf, figures/ (used by report.qmd)
│   └── _source/               saved OUP web page, its _files folder, clean_oup.py
├── khawarzm/                  untouched
└── archive/
    ├── README.md              one line per item: what it was and why it was archived
    ├── v0_replication/        co_evolution_replication.R, odd_replication.qmd/.html,
    │                          fig5a_right_censoring_note.md
    └── investor_extension/    who_shapes_*.qmd/.html, R/tar_*.R, src/sim_engine.cpp,
                               docs/{extension,extended_abstract,exp1_extension_pipeline,
                               targets_rcpp_pipeline}.md, docs/reports/, docs/figs/,
                               the .docx and the SSRN pdf (if the author agrees)
```

Ignored by git (added to `.gitignore`): `.Rproj.user/`, `_targets/`, `_targets_coev/`, `_cpp_build/`, `_rp_preview/`, `*_files/`, `.quarto/`, and the rendered `*.html` at the root (they can be rebuilt with `tar_make()`).

## 4. Steps, in order

1. **Wait for the prod run to finish.** `_targets.R` reads `R/` while it runs.
2. **Delete scratch:** `_rp_preview/`, the empty `figures/`, the outdated library in `_cpp_build/`.
3. **Archive generations A and B** with `git mv`, so their history stays. Remove `.Rproj.user/` and `_targets/meta/meta` from tracking. Note the tag `pre-t5-pipeline` in `archive/README.md`.
4. **Old store `_targets/` (126 MB).** Either delete it (the investor pipeline can be rebuilt from the tag) or move it outside the repository. The author decides.
5. **Move reviews into `results/reviews/`.** Update the two paths quoted in `next_steps.qmd`.
6. **Move the `seed_papers/` web-page source files into `seed_papers/_source/`.** The paths in `report.qmd` and `R/paper_compare.R` do not change.
7. **Commit all live but untracked files** listed in section 2, and the rewritten `.gitignore`.
8. **Write `README.md` and refresh `CLAUDE.md`.**
9. **Check:** `tar_validate()`, then a dev `tar_make()` in a copy of the store, to confirm nothing still points at a moved file.

Moving `report.qmd` and the other reports into a `reports/` folder would need a `_quarto.yml` with `execute-dir: project` and new paths in `_targets.R`. That is not worth the risk now.
