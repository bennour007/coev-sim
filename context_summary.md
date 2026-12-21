# Co-evolution study: context summary

State on 2026-12-21, branch `pdep`, commit `b95333b`. Written so the whole context can be taken into a chat. IDs (D-, M-, P-, Q-, R-) follow `khawarzm/locked_record.md` and `docs/model_and_experiment_spec.md`. File list: `repo_map.md`.

## 1. Objective

Base model: Frenken & Romagnoli (2026), "Co-evolution of market structure and product architecture", ICC, doi:10.1093/icc/dtag047. Firms search a generalised NK landscape (F = 7 characteristics, components can be added). Consumers (I = 70) buy the product that is best on the characteristics they weight. A firm with no sales for 3 periods exits (the exit rule).

- **Q-1 (selection efficiency).** Does double selection (consumers choose, firms exit) kill high-quality products and lock in inferior designs?
- **Q-2 (mechanisms).** How do three extensions, alone and together, shape survival, selection efficiency, incumbent renewal and modularity?
  - **S1, choice noise (D-2, D-3).** Gumbel noise on consumer utility, μ = δ/ln 9, δ = 0.1.
  - **S2, search debt (D-4).** Firms can search on credit down to −D, D = 3.
  - **S3, co-option (D-5, D-6).** A firm can re-use an existing component for a new characteristic: propensity p ~ U(0,1), threshold θ = 1/F.

## 2. Design (locked unless noted)

| ID | What |
|:--|:--|
| D-1 | Five demand regimes: β = 1/F, 0.5, 0.7, 1.0, and mixed (β ~ U(1/F, 1) per consumer). |
| D-8 | 2×2×2 factorial over S1, S2, S3: 8 cells, `000` … `111`. |
| Exp 1 | T = 30, J0 = 7 firms, no entry. Run in each of the 5 regimes. |
| Exp 2 | T = 120, 3 entrants per period, β steps 1 → 0.7 → 0.5 → 1/F. Schedules 30-60-90, 15-60-105, 45-60-75. |
| Sensitivity | δ 0.05/0.20; D 1/5; θ 1/(2F). |
| D-7 (open) | Entrant propensity is either redrawn (default) or inherited. Cell `001_inherit`. |
| M-1, M-2, M-4 | Observer: dual quality ranking, killed-superior rate, historical regret, renewal. |
| M-3 (open) | Path dependence: replays with the initial state frozen. |
| P-1…P-4 (open) | Configurable switches. |
| CRN | Five L'Ecuyer streams (init, choice_noise, search_add, search_coopt, entry), so all cells share common random numbers. S1 draws only on choice_noise, S3 only on search_coopt, S2 draws nothing. Each switch, when off, is bit-identical to S0. |
| N | prod 10,000 worlds per cell (as in the paper); dev 200. |

**Revised D-4 (author, 2026-12-21).**
- A firm with R > 0 searches as in S0.
- A firm with R ≤ 0 may make one try on credit per period, but never below −3.
- At −3 it cannot search until sales repay part of the debt.
- Gate: `R > 0 || (R > -D && (R == 0 || k == 0))`.
- **Unconfirmed interpretation:** a firm that sold this period but is still at R ≤ 0 may also borrow once.
- `khawarzm/locked_record.md` and the spec still state the old rule ("tries continue while R > −D").

## 3. Architecture

```
_targets.R (crew, 12 workers, store _targets_coev)
  ├─ build engine: src/coev_engine.cpp → .so (exit pool and M-3 frozen start are options)
  ├─ gates: test_g0 / test_s1-3 / test_fast must pass; review checks also need test_fast_checks
  ├─ design grids (pipe_design.R): one branch = 1 batch × all 8 cells
  ├─ simulate (pipe_simulate.R → run_world_fast → C++)
  │     per batch: world outcomes + period sufficient stats (n, Σ, Σ²) + paired diffs
  ├─ aggregate (pipe_aggregate.R): means, paired differences, t-intervals
  ├─ checks (pipe_checks*.R): store match, world audit, exit benchmark, M-3 frozen replays
  └─ reports: report.qmd, next_steps.qmd (figures in pipe_plots.R, paper_compare.R)
```

- **Layers.**
  - Locked R core (`R/core_*.R`, never edited).
  - Extensions plug in only through hooks: `make_s1/s2/s3_hooks()`, combined with `merge_hooks()`.
  - The C++ engine reproduces the core plus S1–S3 exactly (`identical()`). It is compiled with `-ffp-contract=off` and uses long double accumulation.
  - The exit pool (for the random-exit benchmark) and the M-3 frozen start are options of the same engine. With them off, the output is unchanged.
- **Full documentation:** `docs/pipeline_architecture.html`.

## 4. Performance

- **Prod 10k run.**
  - 1 h 09 min wall time on 12 workers, 2,418 targets, about 1.2 M worlds.
  - Worker time: Exp 1 1h42, Exp 2 2h23, sensitivity 1h37, M-3 frozen 46 min (R core, before the extended engine), D-7 14 min.
- **Extended engine speed-ups.**
  - Exit benchmark: ×49 on Exp 2, ×3 on Exp 1.
  - Frozen M-3 replays: ×25.
  - Rerunning both took 3 min.
- **Where time goes (review 3).**
  - Exp 1: C++ is only about 8% of a world. About 50% is `tibble()` and about 25% is `observer_finalize` (R).
  - Exp 2: C++ dominates when S1 is on, because more firms survive. The Gumbel draws and the observer step are the cost.
- **Available, not applied.**
  - C++ changes A–D: about −20% on Exp 2, bit-identical according to the reviewer (not re-verified).
  - In R: a plain list instead of a tibble in `simulate_world`.
  - `-O3`/`-march` give no gain. Rust/Zig/C would not be faster.
  - Any change to the C++ source invalidates the store, so it means a full rerun of about 1 h.

## 5. Results (10,000 worlds per cell)

### Replication of the paper (S0)

- **Scorecard.** 12 of 69 published points fall inside our 95% CI plus the reading error (27/69 at 200 worlds). The intervals narrowed and the means did not move, so the gaps are in the specification, not noise.

| Figure | 3A | 3B | 4A | 4B | 5A | 5B | 6A | 6B | 7A | 7B |
|:--|:--|:--|:--|:--|:--|:--|:--|:--|:--|:--|
| matched | 1/12 | 1/12 | 2/4 | 2/12 | 4/4 | 1/4 | 1/5 | 0/6 | 0/4 | 0/6 |

- **Exp 1 surviving firms at T.**

| β | 1/F | 0.5 | 0.7 | 1.0 |
|:--|:--|:--|:--|:--|
| Ours | 1.00 (all 10k worlds) | 1.40 | 2.35 | 4.71 |
| Published | ~1.2 | ~2.2 | ~2.7 | ~4.4 |

  - At β = 0.5: 61.5% of worlds end with one firm, 36.8% with two.
  - The published count already drops at t = 1, which a 3-period exit rule cannot produce.
- **Exp 2 firm counts.** Ours peaks at about 27 (published about 20) and ends at 7.6 (published 13.6).
- **Patterns.** The ordering across regimes replicates, but the levels do not.
- **Fig 5A.** The within-period attempts count matches the paper (4/4). The across-period count does not.

### Extension effects

Main effects, paired by world. Read from the 10k run.

| | Exp 1 | Exp 2 |
|:--|:--|:--|
| **S1 noise** | firms +1.4 to +2.4; regret −0.03 to −0.12; killed-superior lower (except 1/F: +0.10); modularity mostly lower | firms about +18 to +21; regret lower; modularity lower; renewal lower |
| **S2 debt (new rule)** | killed-superior about +0.04; firms +0.18 at 1.0 and mixed; no effect on regret; tiny modularity decrease | killed-superior +0.003 to +0.005; about 190 firms per world ever borrow |
| **S3 co-option** | lower modularity; otherwise about 0; exactly 0 under 1/F | modularity down by up to −0.047 (15-60-105); otherwise about 0 |

- **Exit benchmark (observed − random).** −0.09 to −0.27 in every scenario: exiting firms are *less* often superior than chance. The killed-superior rate is therefore not evidence of inefficient selection.
- **Regret.** Historical regret in Exp 1 is not elimination: the best-ever product usually belongs to a surviving firm, often the leader. In Exp 2 it usually belonged to an exited firm.

## 6. What the reviews said

- **Review 1 (methodology), confirmed by Review 2 (against code and data).**
  - M1: the S1 gain comes from flat demand, not from demand shifts.
  - M2: the killed-superior rate is below chance and rises with exposure.
  - M3: lock-in is never measured, so half of Q-1 is unanswered.
  - M4: the M-3 replays (as reviewed then) did not hold the start fixed. The frozen replays now do.
  - M5: the switches have unequal strength, and S3 can rarely operate.
  - M6: the S3 modularity effect is partly built in.
  - M7: "renewal" measures persistence.
  - M8: the cause of the Exp 2 gap cannot be settled.
  - M9: one average-quality scale is used where there is no single best product.
  - M10: nulls and additivity are claimed too firmly.
  - M11: Exp 2 has one direction of change only; reversing it changes the S3 result.
  - M12: "the same worlds" is true only at t = 0.
- **Review 2, issues found only in the code.**
  - C1: Exp 1 levels differ from the paper.
  - C2: the flat-demand tie rule (a random target each period) is not in the paper. The S1 regret effect shrinks 27–45% under nearly flat demand and loses significance in Exp 1.
  - C3: noise helps consumers only under 1/F and 0.5.
  - C4: S3 needs a change of target before it can operate.
  - C5: debt pays for uninformed search by entrants.
- **Review 3 (C++).** See §4. No change applied.
- **Directory audit.** Four generations are mixed together (v0 replication, investor study, live pipeline, scratch). Archive proposal: `results/directory_audit.md`.

## 7. Open issues

1. **The S0 levels gap to the paper (Exp 1 and Exp 2) is unexplained.** Candidates:
   - exit timing;
   - the tie rule (C2);
   - entry details.

   Asking the authors for their code is the clean fix.
2. **D-4 interpretation** (borrowing when the firm sold but is at R ≤ 0): unconfirmed. The locked record and spec still describe the old rule.
3. **Open switches.** D-7 (inherit or redraw) and M-3 still need a decision.
4. **Measures.**
   - Lock-in is not measured (Q-1).
   - The killed-superior rate is 0 in worlds with no exits.
   - The best-ever killed rate is always 1 in Exp 2.
   - Renewal is persistence.
   - "Rescued by debt" is parked.
5. **Design.**
   - Switch doses are not calibrated against each other.
   - Exp 2 has only one direction of demand change.
   - S3 rarely triggers.
   - The co-option share falls after the second shift (the handover expected a spike).
6. **Report.**
   - The `report.qmd` text still describes 200 worlds and the old D-4 rule; its tables and figures are 10k.
   - The `next_steps.qmd` text may be stale.
   - `CLAUDE.md` still says "Stage 2".
7. **Repository.**
   - Cleanup and archiving are pending.
   - Scratch and store metadata are committed (`_rp_preview/`, `_targets*/meta`).
   - `.gitignore` is minimal.
   - Owner to place: the docx and the SSRN pdf.
   - Decide what happens to the old `_targets/` store.
8. **Speed.** Optional C++ and R speed-ups (§4), each costing a full rerun.
