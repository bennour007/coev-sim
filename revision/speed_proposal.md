# Speed proposal: what would make the pipeline faster

Date: 2026-12-21. Sources:
- `_archive/results/review_3_cpp_engine.md` (C++ review, measured on 2 pinned cores);
- the 10,000-world prod run.

Status:
- **Change 1 is implemented and checked.** `simulate_world()` returns plain lists, which `bind_columns()` binds once per cell. Old and new `simulate_cell()` gave identical output on 24 cells and ran about twice as fast (4.0 s → 1.9 s).
- **Change 2 (A–D) is implemented and checked.** The code is in `src/coev_engine.cpp`. `tests/test_fast.R` passes: the engine is still identical to the R core (353 assertions).
- **The extended engine is merged into the main engine.**
  - There is no patch file and no second library any more.
  - `run_world_fast()` takes `exit_pool = TRUE` and honours `config$m3_freeze_init_1bit`.
  - The checks moved to `R/pipe_checks_fast.R` and are tested by `tests/test_fast_checks.R` (804 assertions, all pass).
  - `build_fast_engine()` now accepts an absolute `out_dir`.
- Changes 3–5 are not applied. The full pipeline has not been run.

## 1. Where the time goes now

Prod run with 10,000 worlds per cell, 12 workers: **1 h 09 min wall time**, about **7 h 01 min of worker time**.

| Target | Worker time | What runs |
|:--|--:|:--|
| `exp2_sim` | 2 h 23 | C++ engine, 3 schedules × 8 cells, T = 120 |
| `exp1_sim` | 1 h 42 | C++ engine, 5 regimes × 8 cells, T = 30 |
| `sens_sim` | 1 h 37 | C++ engine, sensitivity cells |
| `d7_sim` | 14 min | C++ engine |
| `best_ever_holder` | 14 min | per-world re-runs |
| `m3_sim` | 5 min | replays |
| `bench_sim` + `m3_frozen_sim` | 3 min | extended engine (was 46 min on the R core) |

Per world (review 3, in ms):

| Cell | C++ `.Call` | + `observer_finalize` | + tibbles in `simulate_world` |
|:--|--:|--:|--:|
| Exp 1, 111 | 1.2 | 5.2 | 14.8 |
| Exp 2, 111 | 24.4 | 26.0 | 31.9 |

- **Exp 1 and the sensitivity cells:** the C++ engine is about 8% of a world's time. The rest is R:
  - about 50% is building tibbles (`tibble::tibble()`);
  - about 25% is `observer_finalize()`;
  - about 8% is `debt_diagnostics()`.
- **Exp 2:** C++ dominates when S1 is on, because noise keeps about 30 firms alive. Inside C++, the observer step takes 9.3 ms, consumer choice 6.4 ms (mostly the Gumbel draws), and innovation 4.0 ms.
- **Wall time vs. worker time:** 7 h / 12 workers would be about 35 min, but the run took 69 min. The rest is probably:
  - long Exp 2 branches finishing last;
  - targets that run in the main process (aggregation, reports).

  This is not measured.

## 2. Proposed changes, in order of gain per effort

| # | Change | Where | Expected gain | Changes results? |
|:--|:--|:--|:--|:--|
| 1 | Build world and period rows as plain lists, then turn them into a data frame once (`tibble::new_tibble()` or `vctrs`), instead of calling `tibble::tibble()` for every world | `R/pipe_simulate.R`, `simulate_world()` | about −7 to −9 ms per Exp 1 world, so Exp 1 and sensitivity drop to roughly half | No: same numbers, check with `identical()` on the outputs |
| 2 | C++ changes A–D from review 3: (A) reuse consumer ranks for equal rows; (B) one-pass `last_beta` accumulation; (C) `std::move` on firm push; (D) one-pass niche Borda sums | `src/coev_engine.cpp` | about −20% on Exp 2 and −14% on Exp 1. No gain in the mixed regime. | No: bit-identical according to the reviewer; must be re-verified with `tests/test_fast.R` |
| 3 | Move the work of `observer_finalize()` (and `debt_diagnostics()`) into C++ and return finished vectors | `R/fast_engine.R` + engine | removes most of the remaining 25–33% of R time per Exp 1 world | No, if the outputs are compared with `identical()` against the R versions |
| 4 | Smaller batches for Exp 2 only (for example 125 worlds instead of 250), so the slowest branches finish sooner and workers stay busy at the end | `R/pipe_design.R` (`per_batch` by experiment) | shorter tail; wall time closer to worker time / 12 | No for the results; the seeds per world stay the same, only the grouping changes |
| 5 | Check which targets still call the R core or re-run worlds (`best_ever_holder`, `chk_sim`) and move them to the C++ engine or the extended engine | `R/pipe_checks.R` | up to −14 min of worker time | No |

Not worth doing:
- `-O3`/`-march=native`: no gain.
- Rust, Zig or plain C: the hot path is already native, and identity needs the same libm, OpenBLAS and 80-bit `long double` sums.
- Vectorising the Gumbel draws or replacing BLAS calls: either would break bit identity.
- E (scratch-vector reuse) is small and untested.

## 3. Expected overall effect (estimate, not measured)

| Target | Now | After changes 1–3 |
|:--|--:|--:|
| `exp1_sim` | 1 h 42 | about 0 h 35–45 |
| `sens_sim` | 1 h 37 | about 0 h 40–60 |
| `exp2_sim` | 2 h 23 | about 1 h 50 |
| Total worker time | about 7 h | about 3 h 30 – 4 h |
| Wall time, 12 workers | 1 h 09 | about 25–35 min (with change 4) |

## 4. What is needed

1. **One branch of work:** changes 1–3, then 4–5.
2. **Identity checks, before any run:**
   - `tests/test_fast.R` (C++ = R core) and `tests/test_fast_checks.R` must pass unchanged;
   - for change 1, compare the old and new `simulate_world()` outputs with `identical()` on a few hundred seeds per scenario.
3. **One timing check:** time 100 worlds per cell before and after, on the same machine, to confirm the gains.
4. **One full prod rerun (about 30–70 min).** Any edit to `src/coev_engine.cpp` changes the engine's md5 name and invalidates every simulation target, and the store now holds dev results anyway. Bundling all the changes into one rerun avoids paying for this twice.
