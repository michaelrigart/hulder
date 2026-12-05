# One real build in the release dry-run suite (Hulder port) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Status:** In progress — PR #9

**Goal:** Hulder's `scripts/tests/test-release-dry-run` does one real signed build instead of
several: scenarios c, d, d2 and i run on the fast build stub, and a guard `xcodebuild` fails any
`--fast` scenario that reaches a real build.

**Architecture:** No new design. Muninn's commit
`8c48a0cc4cbee60e30f5369ace427ff601eb8601` (`scripts/tests/test-release-dry-run` only) is applied
to Hulder's suite with Muninn's names mapped to Hulder's. The two suites are the same around the
stubs, `new_scenario`, `run_release` and the four scenarios, so the port is that commit's hunks.

**Tech Stack:** bash (3.2-compatible), git.

**Spec (canonical):** Muninn's deletion-path-tests design, increment I2, sections 4 and 5:
https://github.com/michaelrigart/muninn/blob/test/launch-recovery-probe/docs/superpowers/specs/2026-12-05-deletion-path-tests-design.md
(`docs/superpowers/specs/2026-12-05-deletion-path-tests-design.md` in `michaelrigart/muninn`,
signed at `bde820fac287a5951ad72f35161f04742af6724e`; once Muninn's PR #9 merges, the same path on
`main`). Hulder has no spec of its own for this change.

**Port source:** `SRC` = `8c48a0cc4cbee60e30f5369ace427ff601eb8601` in Muninn. `M` = a Muninn
checkout that holds it.

## Global Constraints

- Paths this plan may change, and no others: `scripts/tests/test-release-dry-run` and
  `docs/superpowers/plans/`. `scripts/release`, CI and every other file stay as they are. No
  `CHANGELOG.md` entry: nothing a user sees changes.
- The name mapping is exactly `sed -e 's/Muninn/Hulder/g' -e 's/muninn/hulder/g'`, applied to the
  patch, where it touches only context lines.
- Nothing is adapted, fixed or improved beyond `SRC`: a defect found in the ported change goes back
  to Muninn's line.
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
- Nothing else differs: `scripts/release` is Muninn's with the same mapping, and the four scenarios
  assert the same things (tags, pull requests, assets, checksums, the cask).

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

- [ ] **Step 0: Baseline (before any change).** On the start point (`main` at
  `6d0b36aa2de5cb94e744066ec6f0d9ddaf9104b6`):
  Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer /usr/bin/time -p scripts/tests/test-release-dry-run`
  Keep the result line and the `real` time for the PR.

- [ ] **Step 1: Apply the port.**
  Run: `git -C "$M" show SRC -- scripts/tests/test-release-dry-run | sed -e 's/Muninn/Hulder/g' -e 's/muninn/hulder/g' | git apply`
  Expected: it applies with offsets only, no fuzz or rejects.

- [ ] **Step 2: Check the port.** The added and removed lines of
  `git diff main -- scripts/tests/test-release-dry-run` equal those of
  `git -C "$M" show SRC -- scripts/tests/test-release-dry-run`;
  `rg -i muninn scripts/tests/test-release-dry-run` finds nothing; `git diff --summary main` shows
  no mode change; `bash -n scripts/tests/test-release-dry-run` exits 0.

- [ ] **Step 3: Run the suite.**
  Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer /usr/bin/time -p scripts/tests/test-release-dry-run`
  Expected: `<n> of <n> cases passed`, exit 0, `<n>` the baseline's count (the guard adds a case
  only when it fires, and no scenario's cases change). Keep the `real` time.

- [ ] **Step 4: Revert check.** Drop the `PATH="$fast_build:$PATH" ` prefix from scenario d's
  first `run_release` (`publish`), run the suite as in Step 3, and see
  `FAIL publish: a --fast scenario reached a real build` and a non-zero exit. Restore the prefix
  (`git diff main` again matches Step 2).

- [ ] **Step 5: Commit** the script: "Run four release scenarios on the fast build behind a
  real-build guard".

### Task 2: Carry later Muninn changes

**Depends on:** Task 1 (it edits the same lines)

**Files:**
- Modify: `scripts/tests/test-release-dry-run`, only if Muninn changed it after `SRC`

- [ ] **Step 1:** Before the pre-merge review, fetch Muninn's `test/launch-recovery-probe` and list
  `git -C "$M" log SRC..origin/test/launch-recovery-probe -- scripts/tests/test-release-dry-run`.
- [ ] **Step 2:** Port each commit it lists as Task 1 Steps 1 and 2 port `SRC`, rerun the suite
  (Task 1, Step 3), and commit each with Muninn's subject. Record each one's id under Port source
  above. None listed: nothing to do.

## Final verification (on the last commit)

- `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer /usr/bin/time -p scripts/tests/test-release-dry-run`:
  `<n> of <n> cases passed`; its `real` time against Step 0's baseline goes in the PR.
- `/usr/bin/python3 -m unittest discover -s scripts/tests -p 'test_*.py'`: passes (unchanged code;
  a sanity run).
- `git diff --stat main` lists only `scripts/tests/test-release-dry-run` and this plan.

## Decisions made without you

none yet
