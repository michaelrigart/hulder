# Acting on the test audit: the layout feed, the release suite in CI — design

**Date:** 2026-12-06
**Status:** Implemented ([PR #10](https://github.com/michaelrigart/hulder/pull/10))
**Sign-off:** Michael, 2026-12-06, in this line's pane: "looks good, I follow your recommendations" (the spec at 1ffc16a, with the review record under "Decisions made without you" kept)
**Size:** about 150 lines of non-test code: `LayoutFeed` in HulderCore (about 90, with its doc
comments), `AppComposition.swift` (about 45 removed, 10 added), `.github/workflows/ci.yml` (about
2). The estimate rests on the code it moves: `AppComposition.scanned`, `startOrderIfNeeded`,
`stopOrder` and the reordering lines of `capabilitiesChanged` (about 45 lines). The release suite,
the fakes and the tests are test code.

## Mandate

- **Goal.** Close the two gaps a test audit of 2026-11-28 ranked highest: the scan chain and the
  order-controller lifecycle that `AppComposition` runs get a tested home in HulderCore, and the
  release dry-run suite runs in CI on every pull request; plus two cheap test cleanups.
- **Done when.**
  1. A HulderCore type, `LayoutFeed`, holds the scan chain (memory → inventory → divider →
     sightings) and the order-controller lifecycle (the generation guard, the unobtainable case,
     `requestScan` when waiting ended, the store's changes → `menuBar.order`); `AppComposition`
     only forwards to it. `rg "orderGeneration|InventoryMemory|SightingRecorder" Hulder/` finds
     nothing.
  2. Its tests in HulderCoreTests run on the existing fakes plus a fake platform, and assert that a
     pass sets the divider, that a late store from a revoked grant is dropped, that an order already
     on its way when reordering is lost never reaches `menuBar.order`, and that a late store that
     could not be opened leaves a newer opening alone. Revert check: removing any one of the three
     generation comparisons (after `orderStore()`, in its failure branch, in the `changes()` loop)
     fails a test.
  3. `LayoutActionsTests.scan` is gone; its three tests drive `LayoutFeed`.
  4. CI runs `scripts/tests/test-release-dry-run` on every pull request and every push to `main`,
     and it passes there. CI skips scenario a, the one signed build, through an explicit
     `--skip-signed-build`; without it, a still runs. `scripts/release` is unchanged.
  5. `LayoutActionsTests` compares against the `LayoutActions.*Text` constants and
     `OrderController.noAccessText`; the literal copies at lines 7-9, 306, 732 and 848 are gone.
  6. Platform `SmokeTests.linksCore` is deleted; Core `SmokeTests` checks that
     `HulderCore.bundleID` equals `PRODUCT_BUNDLE_IDENTIFIER` in `project.yml` (revert check:
     changing either fails it).
  7. On the final commit both Swift suites, the Python tests, the full release suite run locally
     with the signing certificate, and CI pass.
- **May touch.** This repository only: `Hulder/AppComposition.swift`,
  `Packages/HulderCore/Sources/HulderCore/` (the new type), `Packages/HulderCore/Tests/`,
  `Packages/HulderPlatform27/Tests/HulderPlatform27Tests/SmokeTests.swift`,
  `scripts/tests/test-release-dry-run`, `.github/workflows/ci.yml`, `AGENTS.md` (the release suite
  command), `docs/superpowers/`. Not touched: `scripts/release`, `project.yml`, the HulderPlatform27
  sources, `CHANGELOG.md` (nothing a user sees changes), and the sibling apps' release suites.
- **Increments.** One.
- **Dependencies.** none
- **Pre-authorised actions.** none
- **Decisions I expect to make without you.**
  1. A lifecycle test can only be made to fail by timing: give the fakes the hook it needs (a
     synchronous emit on `FakeOrderStore`, a held `orderStore()` on the fake platform) instead; never
     a sleep.
  2. The suite fails on CI's shallow checkout: `fetch-depth: 0` in `ci.yml`.
  3. The CI runner's tools answer differently from this Mac's (`openssl` output, `mise` trust):
     adapt the suite, never `scripts/release`. If only `scripts/release` could fix it, the CI step
     is left out, done-when 4 is reported unmet with the reason, and everything else finishes.
  4. The suite pushes the CI job near its 30-minute limit: raise `timeout-minutes` rather than
     split the job.
  5. A scan-driven test in `LayoutActionsTests` needs the controller earlier than the feed would
     install it: it drives the scan through `LayoutFeed` and installs the controller directly, as
     now; the lifecycle has its own tests.

## Why

The audit's findings, re-checked against `main` at `3b2ad5b`. Only the release suite changed since
the audit's `6d0b36a`: four scenarios moved to the fast build stub, so scenario a is the one real
signed build.

- **`AppComposition` holds untested decisions** (finding 1). The `orderGeneration` guard in
  `startOrderIfNeeded` and `stopOrder` drops a store or an order that arrives after reordering was
  lost; `requestScan` follows an ended wait; a scan pass sets the divider. The app target has no
  tests, and `LayoutActionsTests.scan`, which calls itself the chain `AppComposition.scanned` runs,
  leaves out `menuBar.divider = platform.ownItemKey(in: snapshot)`. Cancelling the order task does
  not make the loop's check redundant: an order the store already yielded is still delivered after
  the cancel, and would put a stale order back in the layout window.
- **The release suite never runs in CI** (finding 2). It guards "never pushes `main`" and the merge
  pinned to the release commit, for the one script that pushes and merges. It needs no network,
  but `scripts/release:291` checks the keychain for a signing identity of team `CX4MWR5579` in its
  first step, so on a CI runner every scenario would stop there, not only scenario a.
- **Smoke tests that cannot fail** (finding 3). `linksCore` asserts a suffix of a constant; 18
  platform test files that import HulderCore already prove the link. `bundleIdentifier` compares a
  constant with its own literal, while the break that matters is drift from `project.yml`'s
  `PRODUCT_BUNDLE_IDENTIFIER`: the state file's folder and the backups folder are named after the
  constant, and `PlatformFactory` falls back to it.
- **Copied refusal texts** (finding 5). `LayoutActionsTests` holds literal copies of five
  `LayoutActions` texts and of `OrderController.noAccessText`, all reachable through
  `@testable import`, so a copy edit breaks about 20 assertions that test which refusal came back,
  not its words.

## Design

### `LayoutFeed`

A `@MainActor` final class in HulderCore (`Engine/`), beside `InventoryMemory` and
`SightingRecorder`, which it uses:

```swift
public init(platform: any MenuBarPlatform, state: StateModel, menuBar: MenuBarModel,
            actions: LayoutActions, clock: any Clock<Duration> = ContinuousClock())
/// One pass: the inventory memory, the inventory, Hulder's own item as the divider, the sightings.
public func scanned(_ pass: ScanPass) async
/// Tells `LayoutActions`, asks for a scan when that ended a wait, then opens the order store when
/// reordering is available and closes it otherwise.
public func reorderingChanged(_ availability: Availability)
/// Closes the order store; a store or an order that arrives later is ignored.
public func stop()
```

It owns what `AppComposition` holds for these today: the `InventoryMemory`, the order task and its
generation. The bodies are `AppComposition`'s, moved: `scanned` as it stands (with the divider),
`reorderingChanged` as the reordering lines of `capabilitiesChanged` followed by
`startOrderIfNeeded`/`stopOrder`, `stop` as `stopOrder`. `clock` goes to each `OrderController` it
creates.

### `AppComposition` after

It creates one `LayoutFeed`; `followScans` forwards each pass to `scanned`; `capabilitiesChanged`
calls `reorderingChanged(capabilities.reordering)` where it now calls
`layoutActions.reorderingChanged`, and no longer starts or stops the order at its end (nothing
between those two places reads the controller or `menuBar.order`, and the start only creates a
task that runs after the method returns); `shutdown` calls `stop`. Its `inventory`, `orderTask`,
`orderGeneration`, `scanned`, `startOrderIfNeeded` and `stopOrder` go. The onboarding edge, the
saved-settings failures and `releaseAll` stay where they are.

### Tests

- **A fake platform** in `Tests/HulderCoreTests/Support/`: a `MenuBarPlatform` whose
  `orderStore()` returns a scripted store or nil and can be held until released, that counts
  `orderStore()` and `requestScan` calls, and whose `ownItemKey(in:)` returns the key of the item
  Hulder owns; the streams it is never asked for are empty.
- **`FakeOrderStore`** gets a synchronous emit callable from the main actor, so a test can put an
  order on its way and revoke reordering in the same turn.
- **`LayoutFeedTests`**, on those fakes and `ManualClock`:
  - a pass sets the inventory and the divider and records a new app's sighting;
  - available reordering installs the controller, asks for a scan when that ended a wait, and the
    store's orders reach `menuBar.order`;
  - a store that cannot be opened marks it unobtainable and asks for a scan;
  - reordering lost while the store is opening drops the late store (no controller, no order);
  - an order emitted and then, in the same turn, revoked never reaches `menuBar.order`;
  - a store that could not be opened, arriving after reordering was lost and regained, leaves the
    newer opening alone: no unobtainable mark (no extra `requestScan`), and one more availability
    after it opens no further store;
  - a second availability while one is open opens no second store.
- **`LayoutActionsTests`**: the three hidden-new-app tests drive passes through a `LayoutFeed` over
  the harness's models instead of `scan`, which goes. The literal copies give way to the
  constants, and the comment that names `stopOrder()` names `LayoutFeed` instead.
- **Smoke tests**: `linksCore` goes; Core's test reads `project.yml` beside the package (from
  `#filePath`) and compares its `PRODUCT_BUNDLE_IDENTIFIER` with `HulderCore.bundleID`.

### The release suite in CI

- **A throwaway identity.** When the suite starts it makes a self-signed certificate with
  `OU=CX4MWR5579` in its work folder with `openssl`, and a `security` stub that answers
  `find-identity -v -p codesigning` with that certificate's SHA-1 and
  `find-certificate -a -c "Apple Development" -p` with its PEM, and fails any other call. The stub
  is on `PATH` for every scenario except a, so `has_team_identity` runs its real matching against
  it; scenario a, the signed build, keeps the real keychain. Scenarios that stub `security` to fail
  still put theirs first. No key or certificate is committed.
- **The fast-build guard on every scenario except a,** with or without the flag, so a scenario
  that reaches a real build fails by name, on this Mac as in CI; its message names the scenario
  without calling it `--fast`. `--fast` keeps its other job, the `verify-app` stub.
- **`--skip-signed-build`.** The suite takes this one argument: scenario a is skipped with a line
  that says so. Without it the suite runs as now.
- **A checkout CI makes.** When the root has no local `main` (CI's checkout is detached and has
  none), the suite's origin gets a `main` at the root's `HEAD`; otherwise it keeps the root's
  `main`, as now. The suite gives git an identity
  in its `GIT_CONFIG_*` block, because `scripts/release` commits in the tap clone, which has none on
  a runner without a global identity.
- **CI.** `ci.yml` gets a step that runs `scripts/tests/test-release-dry-run --skip-signed-build`.
  `AGENTS.md`'s command for the suite says what the flag is for.

## Out of scope

The audit's other top actions (one copy-table test per message family, the cross-file duplicates,
a parameterised refusal matrix), the other decisions in `AppComposition`, `scripts/release`, and
the sibling apps that share the release suite. Accepted cost: Hulder's suite then differs from
theirs in its argument, `new_scenario`'s `PATH`, scenario a and the identity stub, so the next
change ported between them is merged by hand.

## Checks

- `swift test --package-path Packages/HulderCore` and `--package-path Packages/HulderPlatform27`.
- `scripts/tests/test-release-dry-run` with the signing certificate, and with
  `--skip-signed-build` from a clone shaped as CI's checkout: detached, no local `main`, and
  shallow unless decision 2 made CI's checkout full.
- The Python tests, a Debug build, and CI on the pull request.
- The revert checks named in done-when 2 and 6.

## Decisions made without you

1. **Who reviewed this spec before sign-off.** The usual review was unavailable, so an
   independent one stood in, cold, over two rounds. Its findings are folded in above: the
   loop's generation check and the failure branch's are tested (cancelling the task does not stop
   a delivered order); the suite gives git an identity and a root without `main` a `main`; the
   guard covers every scenario but a; one more copied text; the Why of finding 3; the divergence
   from the sibling suites. Reverse by running the usual review on this spec once it is
   available.
