# One real build in the release dry-run suite (Hulder port) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Status:** Implemented ([PR #9](https://github.com/michaelrigart/hulder/pull/9)). Completed; do not run it again.

**Goal:** Hulder's `scripts/tests/test-release-dry-run` does one real signed build instead of
several: scenarios c, d, d2 and i run on the fast build stub, and a guard `xcodebuild` fails any
`--fast` scenario that reaches a real build.

**Architecture:** No new design. Muninn's commit `SRC` (below; `scripts/tests/test-release-dry-run`
only) is applied to Hulder's suite with Muninn's names mapped to Hulder's. The two suites are the same around the
stubs, `new_scenario`, `run_release` and the four scenarios, so the port is that commit's hunks.

**Tech Stack:** bash (3.2-compatible), git.

**Spec (canonical):** Muninn's deletion-path-tests design, increment I2, sections 4 and 5:
https://github.com/michaelrigart/muninn/blob/test/launch-recovery-probe/docs/superpowers/specs/2026-12-05-deletion-path-tests-design.md
(`docs/superpowers/specs/2026-12-05-deletion-path-tests-design.md` in `michaelrigart/muninn`,
signed at `bde820fac287a5951ad72f35161f04742af6724e`; once Muninn's PR #9 merges, the same path on
`main`). Hulder has no spec of its own for this change.

**Port source:** Muninn commit `152f59e776ba5126df9f33731ab69705fefd1c91`. The commands below
run with `SRC=152f59e776ba5126df9f33731ab69705fefd1c91` and `M=<a Muninn checkout that holds it>`
set in the shell. It was first taken from `8c48a0cc4cbee60e30f5369ace427ff601eb8601`, which a
reworded commit message on Muninn's branch replaced; the two carry the same patch to the suite.

**Precondition:** the spec starts this increment once Muninn's dry-run suite passes on its own
branch with `SRC`. It holds: Muninn's PR #9 records 475 of 475 there. Task 1 Step 3 runs the same
change on Hulder's suite.

## Global Constraints

- Paths this plan may change, and no others: `scripts/tests/test-release-dry-run` and
  `docs/superpowers/plans/`. `scripts/release`, CI and every other file stay as they are. No
  `CHANGELOG.md` entry: nothing a user sees changes.
- The name mapping is exactly `sed -e 's/Muninn/Hulder/g' -e 's/muninn/hulder/g'`, applied to the
  patch, where it touches only context lines.
- Nothing is adapted, fixed or improved beyond `SRC`: a defect found in the ported change goes back
  to Muninn's pull request.
- `scripts/tests/test-release-dry-run` runs outside the agent sandbox, prefixed with
  `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`: scenario a signs with the keychain,
  so a failure inside the sandbox says nothing.
- Bash 3.2-compatible: no `mapfile`, associative arrays, `${x,,}` or `|&`.
- The repository is public: no personal details, machine names or workflow tooling in the script,
  this plan or commit messages.

## Differences from Muninn

- Names: `Hulder.app`, `Hulder-<version>.zip`, `hulder.rb`, `michaelrigart/hulder`. In `SRC` they
  appear only in context lines (scenario d2's `built=` line), so every added and removed line is
  byte-identical to Muninn's.
- Hulder's suite has no zap helper and no zap cases in scenario a; this change does not touch
  either, and it shifts Hulder's lines by 9 (stubs, `new_scenario`, `run_release`) and 19 (the
  scenarios) against Muninn's.
- Anchors in Hulder before the change: `export PATH="$bin:$PATH"` at line 266, `fast_build` at
  289, `new_scenario` at 306, `run_release` at 417; scenarios c at 697, d at 739, d2 at 783, i at
  1190.
- Around the changed hunks nothing else differs: `scripts/release` is Muninn's with the same
  mapping, and the four scenarios assert the same things (tags, pull requests, assets, checksums,
  the cask). Elsewhere, scenario a's changelog-fixture assertion names Hulder's fixture
  (`"Hulder v1: hide other apps"`), and `scripts/verify-app` and the cask template differ from
  Muninn's beyond the names; the change touches none of them, and `--fast` scenarios stub
  `scripts/verify-app`.

## Review Focus

1. A `--fast` scenario that calls the build without a stub prefix: the guard fails it by name. The
   suite passing on the final commit shows no existing `--fast` scenario reaches it; the revert
   check (Task 1, Step 4) shows the guard fires.
2. A scenario without `--fast` after a `--fast` one: `new_scenario` restores the base `PATH`, so
   scenario a and every other real-build scenario still find the real `xcodebuild`.
3. An assertion in c, d, d2 or i that only a real build satisfies (spec decision 2): none is
   expected; a failure that appears only with the stub is taken as decision 2 says and recorded here
   and in the PR.
4. The executable bit: `git diff --summary main` shows no mode change.

---

### Task 1: Port the guard and move the four scenarios

**Depends on:** none

**Files:**
- Modify: `scripts/tests/test-release-dry-run`

**Interfaces:**
- Consumes: `$fast_build`, `new_scenario <name> [--fast]`, `run_release`, `fail`, `$STUB_DIR`,
  `$dir`; Muninn's `SRC:scripts/tests/test-release-dry-run`.
- Produces: `$base_path`, `$fast_guard`.

- [x] **Step 0: Baseline (before any change).** On the start point (`main` at
  `6d0b36aa2de5cb94e744066ec6f0d9ddaf9104b6`):
  Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer /usr/bin/time -p scripts/tests/test-release-dry-run`
  Keep the result line and the `real` time for the PR.
  Result: `471 of 471 cases passed`, `real 382.10` seconds.

- [x] **Step 1: Apply the port.**
  Run: `git -C "$M" show "$SRC" -- scripts/tests/test-release-dry-run | sed -e 's/Muninn/Hulder/g' -e 's/muninn/hulder/g' | git apply -v`
  Expected: hunks 1 to 3 succeed at offset -9 lines, hunks 4 to 11 at offset -19 lines; no fuzz,
  no rejects.
  Result: as expected; applied cleanly.

- [x] **Step 2: Check the port.** Compare the changed lines:
  `diff <(git diff main -- scripts/tests/test-release-dry-run | grep -E '^[-+]' | grep -vE '^(\+\+\+|---) ') <(git -C "$M" show "$SRC" -- scripts/tests/test-release-dry-run | grep -E '^[-+]' | grep -vE '^(\+\+\+|---) ')`
  prints nothing. `rg -i muninn scripts/tests/test-release-dry-run` finds nothing;
  `git diff --summary main` shows no mode change; `bash -n scripts/tests/test-release-dry-run`
  exits 0.
  Result: the 48 changed lines are identical to Muninn's; all checks as expected.

- [x] **Step 3: Run the suite.**
  Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer /usr/bin/time -p scripts/tests/test-release-dry-run`
  Expected: `<n> of <n> cases passed`, exit 0, `<n>` the baseline's count (the guard adds a case
  only when it fires, and no scenario's cases change). Keep the `real` time.
  Result: `471 of 471 cases passed`, exit 0, `real 264.54` seconds.

- [x] **Step 4: Revert check.** Drop the `PATH="$fast_build:$PATH" ` prefix from scenario d's
  first `run_release` (`publish`), run the suite as in Step 3, and see
  `FAIL publish: a --fast scenario reached a real build` and a non-zero exit. Restore the prefix
  (`git diff main` again matches Step 2).
  Result: `FAIL publish: a --fast scenario reached a real build`, then the suite stopped at
  scenario d's tag lookup with exit 128; restored from the commit.

- [x] **Step 5: Commit** the script: "Run four release scenarios on the fast build behind a
  real-build guard".

### Task 2: Carry later Muninn changes

**Depends on:** Task 1 (it edits the same lines)

**Files:**
- Modify: `scripts/tests/test-release-dry-run`, only if Muninn changed it after `SRC`

- [x] **Step 1:** Before the pre-merge review, and again just before the pull request opens, fetch
  Muninn's `test/launch-recovery-probe` (or `main`, once Muninn's pull request has merged) and list
  `git -C "$M" log "$SRC"..origin/test/launch-recovery-probe -- scripts/tests/test-release-dry-run`.
- [x] **Step 2:** Port each commit it lists as Task 1 Steps 1 and 2 port `SRC`, rerun the suite
  (Task 1, Step 3), and commit each with Muninn's subject. Record each one's id under Port source
  above. A hunk that does not apply is made in Hulder's terms and recorded here and in the pull
  request (spec decision 4). A commit carried after the pre-merge review needs a new one. None
  listed: nothing to do.
  Result before the pre-merge review and again before the pull request: none after `SRC`
  (Muninn's branch at `606f59f`).

## Final verification (on the last commit)

- `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer /usr/bin/time -p scripts/tests/test-release-dry-run`:
  `<n> of <n> cases passed`; its `real` time against Step 0's baseline goes in the PR.
- `/usr/bin/python3 -m unittest discover -s scripts/tests -p 'test_*.py'`: passes (unchanged code;
  a sanity run).
- `git diff --stat main` lists only `scripts/tests/test-release-dry-run` and this plan.

Result on the last commit that changed the script and the plan's tasks (`738ab0e`): the suite
`471 of 471 cases passed`, `real 262.80` seconds; the unit tests 9 of 9; the diff as stated. The
closing commit changes only this plan; its own run is in the pull request.

## Decisions made without you

1. **Who reviewed this plan.** The usual cross-model plan review was unavailable (review
   `xr-1796512943-43ab5396`, recorded as out of usage), so an independent model review stood in,
   cold, and approved with six minor findings. Five are folded in above (the differences outside
   the changed hunks, runnable commands in Task 1 Steps 1 and 2, Task 2 run again before the pull
   request opens and its path for a hunk that does not apply, the precondition, the wording of the
   Global Constraints). The sixth, that `PR #9` is a prediction for both repositories, is checked
   when the pull request opens. Reverse by running the cross-model review on this plan once it is
   available.
