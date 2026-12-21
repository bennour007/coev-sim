# Review 3: C++ engine performance

Date: 2026-12-21. Reviewer: C++ review sub-agent, working on a private copy. No repository file was changed.
Scope: `src/coev_engine.cpp`, `R/fast_engine.R`, and the R work done per world in `simulate_world()`.
Hard constraint: every change must keep `identical()` output against the locked R core (`tests/test_fast.R`). That means the same RNG draw order, the same libm and BLAS calls, 80-bit `long double` accumulation, and `-ffp-contract=off`.

## 1. Where a world's time goes

Measured on 2 pinned cores, in ms per world (minimum over repeats, 100 seeds).

| Cell | C++ `.Call` | `run_world_fast` (+ `observer_finalize`) | `simulate_world` (+ tibbles) |
|:--|--:|--:|--:|
| Exp 1, 111, β = 0.7 | 1.2 | 5.2 | 14.8 |
| Exp 1, 000, β = 0.7 | 0.7 | 3.5 | 14.1 |
| Exp 2, 111, 30-60-90 | 24.4 | 26.0 | 31.9 |
| Exp 2, 000, 30-60-90 | 7.1 | 15.2 | 24.5 |

- **Experiment 1:** C++ is about 8% of a world. Rprof attributes about 50% of `simulate_world` to `tibble::tibble()` (`tibble_quos`, `vec_c`, `.name_spec`, `glue`), about 25% to `observer_finalize`, and about 8% to `debt_diagnostics`.
- **Experiment 2:** C++ dominates only when S1 is on, because noise keeps more firms alive (J around 30).
- **Inside C++, Exp 2 cell 111** (about 24 ms in total):

  | Part | ms |
  |:--|--:|
  | Observer step | 9.3 |
  | Market choice (mostly the Gumbel noise: one `runif` and two `log` calls per eligible consumer-firm pair) | 6.4 |
  | Innovation | 4.0 |
  | Accounting | 1.9 |
  | Entry | 1.2 |
  | Output assembly | 0.5 |

## 2. Optimisations, ranked

Identity check used by the reviewer: `run`, `accuracy` and the debt-log rows compared with `identical()` against the current engine. It ran 250 seeds each on 1/F, 0.7, 1.0 and mixed with several variants, and 100 to 120 seeds each on all three Exp 2 schedules.

| # | Location | Change | Gain | identical() |
|:--|:--|:--|:--|:--|
| R | `simulate_world()`, R/pipe_simulate.R | Build the world and period rows as plain lists turned into frames (`.as_frame()` or `tibble::new_tibble()`) instead of `tibble::tibble()` | Estimated −7 to −9 ms per Exp 1 world, roughly halving its cost | Not tested |
| A | Observer per-consumer ranks, lines 364–368 | Reuse the ranks of an earlier consumer with the same modal characteristic and an exactly equal W row. Outside the mixed regime there are about 7 distinct rows, so about 70 sorts per period become about 7. | A, B and C together: Exp 2 111 24.2 → 19.8 ms (−18%), Exp 2 000 9.6 → 8.2 ms (−15%), Exp 1 1.13 → 0.97 ms. Mixed regime unchanged. | Verified by reviewer |
| B | Accounting `last_beta`, lines 688–692 | One pass over consumers into a J×F `long double` accumulator instead of J×F×I passes. The summation order per (k, f) is unchanged. | Accounting 1.9 → 0.7 ms | Verified by reviewer |
| C | `firms.push_back(fm)`, lines 584 and 748 | Use `std::move(fm)` | Entry 1.2 → 0.85 ms | Verified by reviewer |
| D | Niche Borda loop, lines 387–397 | Compute every segment sum in one I×J pass. The order per sum is unchanged. | A further −0.2 to −0.8 ms on Exp 2 | Verified by reviewer |
| E | `innovate`, `attempt_*` | Reuse scratch vectors instead of allocating them on every call; pack the string keys into integers | Estimated −0.5 to −1 ms on Exp 2 | Not tested |
| F | Compiler flags | `-O3`, `-O3 -march=native` (keeping `-ffp-contract=off`) | None | Bit-identical, but no gain |

Together, A to D make the engine about 20% faster on Exp 2 and about 14% on Exp 1, with the mixed regime unchanged.

Things that cannot be sped up without breaking identity:
- the Gumbel `log(-log(u))` calls (a vectorised libm changes the last bits);
- the OpenBLAS `dgemm` and `dgemv` calls (their kernels use FMA, so a hand-written loop would differ);
- the order of RNG draws.

Rcpp proxy overhead and per-period R object creation are negligible (about 40 µs per world).

## 3. Rust, Zig or plain C

None would make the engine meaningfully faster.

- The hot path is already native code. What remains is libm `log`, OpenBLAS, x87 `long double` sums and allocation, and identity requires exactly those.
  - Rust has no native `f80` type.
  - Zig has `f80`, but switching would mean re-verifying everything.
  - Plain C would compile to essentially the same code.
- Call overhead is about 0.07 ms per world (`create_rng_streams`) plus microseconds for `.Call`.

## 4. Recommendation and status

1. Replace `tibble::tibble()` in `simulate_world()`. This is the largest gain, and it is on the R side.
2. Apply A to D in the C++.
3. Optionally, port the work of `observer_finalize()` to C++.

**Status:** not applied. All of these change code that every simulation depends on, so applying them reruns the whole 10,000-world store, about an hour. Apply them before the next full prod run, then rerun `tests/test_fast.R`.

**Side finding:** `build_fast_engine(out_dir = ...)` treats `out_dir` as relative to the project root. An absolute path, such as `tempdir()`, creates a `tmp/` folder inside the repository. `tests/test_fast_ext.R` now uses `_cpp_build`, and the stray folder was removed.
