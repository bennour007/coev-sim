# Coev: resume at Stage 2

## State
- T-1 is DONE and PASSED (Gate G0): R/core_rng.R, R/core_landscape.R,
  R/core_observer.R, R/core_engine.R, tests/test_g0.R (875 assertions, 0 failures).
  Do not modify any of these.
- Next: T-2 (S1 noise), T-3 (S2 debt), T-4 (S3 co-option), then T-5 (_targets.R),
  then T-6 (report.qmd + results/agent_handoff.md).

## Sources of truth (open only the section you need)
- khawarzm/locked_record.md: LOCKED D-1..D-6, D-8, M-1, M-2, M-4.
  OPEN (keep as config switches): D-7, M-3, P-1..P-4. Never edit khawarzm/.
- docs/model_and_experiment_spec.md: §2.2 switch rules, §4 tests, §5 design.
- docs/swarm_handover_post_g0.md: §3 hook contract (exact signatures; this is the API),
  §4 gate checks per task.

## Rules
1. Extensions plug in only through hooks: make_s1_hooks(), make_s2_hooks(),
   make_s3_hooks(), composed with merge_hooks(). Never edit R/core_*.R.
2. RNG: S1 draws only on "choice_noise", S3 only on "search_coopt", S2 draws nothing.
   Always inside with_rng_stream(). Zero draws when a switch is off.
3. Off must be bit-for-bit identical to S0 (identical()). S3 must also be identical
   to S0 under flat tastes (beta_mode = 1/F).
4. Open signs stay configurable: D-7 entrant_propensity_mode = "redraw" (default)
   or "inherit"; M-3 via run_m3_replays().
5. Never call tar_source("R"). Source files explicitly, in order.
6. Verdicts, runtimes and candidate R- rows go in results/agent_handoff.md.
7. Extension files follow the core's base-R style. Pipeline and report code: tidyverse,
   packages via pacman::p_load(), comments on their own line, never trailing.

## Work order: one session, sequential
For each of T-2, T-3, T-4:
  write R/ext_*.R + tests/test_s*.R -> run its test -> fix -> commit.
Then one review sub-agent for all three, given only the diffs and the gate checks
in handover §4. Then rerun tests/test_g0.R once as a regression.
Then T-5 in dev mode, one review. Then T-6, one review.

## Token discipline
- Read sections, not whole documents.
- Trim test output: Rscript tests/test_s1.R 2>&1 | tail -n 30
- test_g0.R (about 133 s): once after Stage 2, not per task.
- dev mode only (N_REPS = 200). Never run prod without asking.
- Reviewers get the diff and the checklist, not the repo.

## Stop and ask the author before
- changing any locked rule, threshold or step order;
- running prod;
- anything touching khawarzm/.