# Acting on the test audit: the layout feed, the release suite in CI — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Status:** In progress

**Goal:** The scan chain and the order-controller lifecycle move from `AppComposition` into a tested
HulderCore type, `LayoutFeed`; the release dry-run suite runs in CI; two test cleanups.

**Architecture:** `LayoutFeed` takes `AppComposition`'s `scanned`, `startOrderIfNeeded` and
`stopOrder` bodies unchanged, behind `scanned(_:)`, `reorderingChanged(_:)` and `stop()`; tests drive
it through a fake `MenuBarPlatform` and `FakeOrderStore`. The release suite gets a throwaway signing
identity behind a `security` stub, the real-build guard on every scenario but a, a
`--skip-signed-build` argument, and a `main` for a checkout that has none; CI runs it with that
argument.

**Tech Stack:** Swift 6 and Swift Testing (HulderCore, `@MainActor`), bash 3.2, GitHub Actions.

**Spec:** `docs/superpowers/specs/2026-12-06-hulder-test-audit-top-actions-design.md` (signed at
`11a0744`). One increment; this plan covers all of it.

**Batches:** Tasks 1 and 4 together (disjoint files and suites); then Tasks 2 and 3 together.
Task reviews: Task 1 (later tasks call `LayoutFeed` and `FakePlatform`) and Task 4 (the suite that
guards the push and merge tooling). Tasks 2 and 3 get the controller's check.

## Global Constraints

- Paths this plan may change, and no others: `Hulder/AppComposition.swift`,
  `Packages/HulderCore/Sources/HulderCore/` (the new type only),
  `Packages/HulderCore/Tests/`, `Packages/HulderPlatform27/Tests/HulderPlatform27Tests/SmokeTests.swift`,
  `scripts/tests/test-release-dry-run`, `.github/workflows/ci.yml`, `AGENTS.md` (the release suite
  command), `docs/superpowers/`. `scripts/release`, `project.yml`, the HulderPlatform27 sources,
  `CHANGELOG.md` and the sibling apps' suites stay as they are.
- `HulderCore` imports only Foundation and Observation.
- Every `swift`, `xcodebuild` and release-suite command runs outside the agent sandbox, prefixed with
  `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`; every `xcodebuild` that compiles passes
  `-derivedDataPath build/dd.noindex`. Never run `scripts/release` itself.
- Lifecycle tests never sleep: they wait with `waitUntil` (`Tests/HulderCoreTests/Support/WaitUntil.swift`)
  on an observable condition, and a test that something does *not* happen asserts
  `!(await waitUntil { … })`.
- Bash 3.2-compatible: no `mapfile`, associative arrays, `${x,,}` or `|&`. No key or certificate is
  committed.
- The repository is public: no personal details, machine names or workflow tooling in code, this
  plan or commit messages.

## Review Focus

1. **Effects reordered in `capabilitiesChanged`.** The order start or stop now runs where
   `layoutActions.reorderingChanged` ran, before `applyRehide`, the gate, the onboarding window and
   `pushToDriver`. Expected: none of those reads the controller or `menuBar.order` (the spec's
   argument); the Task 2 check reads them to confirm.
2. **A scenario's own `security` stub.** Scenarios that put `$nosec` first must still see it before
   the identity stub, so their "no identity" refusals still fire. Pinned by the suite passing with
   those scenarios' assertions unchanged (Task 4, Step 5).
3. **The subject format of the runner's `openssl`.** LibreSSL prints `subject= /CN=…/OU=…`, OpenSSL 3
   `subject=CN = …, OU = …`; `has_team_identity` accepts both. The throwaway certificate must match
   with whichever `openssl` is first on `PATH`. Pinned by the CI run (Task 4) and decision 3.
4. **The suite from a checkout that has `main`.** On `main` (the usual local case, and CI on a push
   to `main`) the origin keeps the root's own `main`; the new branch runs only without one. Pinned by
   the full local run from this branch, which has a local `main`, and the CI-shaped run (Task 4,
   Steps 5 and 6).
5. **Shutdown while a store is opening.** `shutdown` calls `stop()`, the same path as reordering
   lost; a store that arrives later is dropped. Pinned by `aStoreArrivingAfterReorderingWasLostIsDropped`.

---

### Task 1: `LayoutFeed`, its fakes and its tests

**Depends on:** none

**Files:**
- Create: `Packages/HulderCore/Sources/HulderCore/Engine/LayoutFeed.swift`
- Create: `Packages/HulderCore/Tests/HulderCoreTests/Support/FakePlatform.swift`
- Modify: `Packages/HulderCore/Tests/HulderCoreTests/Support/FakeOrderStore.swift`
- Create: `Packages/HulderCore/Tests/HulderCoreTests/LayoutFeedTests.swift`

**Interfaces:**
- Consumes: `MenuBarPlatform` (`Platform/MenuBarPlatform.swift`), `InventoryMemory.apply(_:)`,
  `SightingRecorder.sightings(in:own:known:)`, `LayoutActions.reorderingChanged(_:)`,
  `setOrderController(_:)`, `orderControllerUnobtainable()`, `removeOrderController()`,
  `recordSightings(_:orderEntriesAvailable:at:)`, `OrderController(store:clock:)`.
- Produces:
  - `@MainActor public final class LayoutFeed` with
    `public init(platform: any MenuBarPlatform, state: StateModel, menuBar: MenuBarModel, actions: LayoutActions, clock: any Clock<Duration> = ContinuousClock())`,
    `public func scanned(_ pass: ScanPass) async`,
    `public func reorderingChanged(_ availability: Availability)`, `public func stop()`.
  - Test support `final class FakePlatform: MenuBarPlatform` (Sendable through a `Mutex`):
    `init(stores: [(any OrderStore)?] = [])` (the answers of successive `orderStore()` calls; past
    the end, nil), `func holdNextOrderStore()`, `func releaseOrderStore()`,
    `var orderStoreIsHeld: Bool`, `var orderStoreCalls: Int`, `var scanRequests: Int`;
    `ownAppID` is `AppID("com.michaelrigart.hulder")`; `ownItemKey(in:)` returns the key of the
    snapshot's first item owned by `ownAppID`; `orderAccess` is nil; `concealment` is a
    `FakeConcealmentBackend()`; every stream finishes at once; `useAccessibility` does nothing.
  - On `FakeOrderStore`: `nonisolated func emitSynchronously(_ order: BarOrder)` (the same as
    `emitChanges`, callable from the main actor without `await`) and
    `nonisolated var changeSubscriptions: Int` (how many `changes()` streams were made).

- [ ] **Step 1: Write the fakes and the failing tests.** `LayoutFeedTests` is `@MainActor`, on a
  small harness: a `StateModel` over a `StateStore` in a fresh temporary folder (as
  `LayoutActionsTests.Harness` makes it, removed in `deinit`), `MenuBarModel()`,
  `LayoutActions(state:menuBar:order: nil)`, `ManualClock()`, a `FakeOrderStore` with
  `order0 = BarOrder(keys: [D, x1], pinned: [])`, a `FakePlatform`, and the `LayoutFeed` over them.
  Hulder's item is `MenuBarItem(key: "D", owner: .app(AppID("com.michaelrigart.hulder"), name: "Hulder"))`;
  app x is `com.example.x` with item `x1`. `order1 = BarOrder(keys: [x1, D], pinned: [])`.
  1. `aPassSetsTheInventoryAndTheDividerAndRecordsANewApp`: `reorderingChanged(.unavailable("none"))`,
     then `scanned` a pass drawing Hulder's item at 10 and `x1` at 50, `orderEntriesAvailable: true`.
     Expect `menuBar.divider == ItemKey(raw: "D")`, `Set(menuBar.inventory.items.map(\.key.raw)) == ["D", "x1"]`,
     `Set(state.state.layout.apps.keys) == [AppID("com.example.x")]`.
  2. `availableReorderingOpensTheStoreAndFeedsItsOrders`: platform `stores: [store]`;
     `reorderingChanged(.available)`; wait until `menuBar.order == order0`; expect
     `scanRequests == 1`, `orderStoreCalls == 1`. `await store.emitChanges(order1)`; wait until
     `menuBar.order == order1`.
  3. `aStoreThatCannotBeOpenedIsMarkedUnobtainable`: `stores: [nil]`; `reorderingChanged(.available)`;
     wait until `scanRequests == 1`; expect `menuBar.order == nil`, `orderStoreCalls == 1`.
  4. `aStoreArrivingAfterReorderingWasLostIsDropped`: `stores: [store]`; `holdNextOrderStore()`;
     `reorderingChanged(.available)`; wait until `orderStoreIsHeld`;
     `reorderingChanged(.unavailable("lost"))`; expect `scanRequests == 1`; `releaseOrderStore()`;
     expect `!(await waitUntil { store.changeSubscriptions > 0 || menuBar.order != nil })`,
     `scanRequests == 1`.
  5. `anOrderOnItsWayWhenReorderingIsLostIsDropped`: `stores: [store]`; `reorderingChanged(.available)`;
     wait until `menuBar.order == order0`; then, with no `await` between them,
     `store.emitSynchronously(order1)` and `reorderingChanged(.unavailable("lost"))`; expect
     `menuBar.order == nil`, then `!(await waitUntil { menuBar.order != nil })`.
  6. `aLateFailedOpeningLeavesANewerOneAlone`: `stores: [nil, store]`; `holdNextOrderStore()`;
     `reorderingChanged(.available)`; wait until `orderStoreIsHeld`;
     `reorderingChanged(.unavailable("lost"))`; `reorderingChanged(.available)`; wait until
     `menuBar.order == order0`; expect `scanRequests == 2`; `releaseOrderStore()`; expect
     `!(await waitUntil { feed.reorderingChanged(.available); return platform.orderStoreCalls > 2 })`
     and `scanRequests == 2`.
  7. `aSecondAvailabilityOpensNoSecondStore`: `stores: [store]`; `reorderingChanged(.available)`; wait
     until `menuBar.order == order0`; `reorderingChanged(.available)`; expect `orderStoreCalls == 1`.

  Add a stub `LayoutFeed` with the Produces signatures and empty bodies so the tests compile.

- [ ] **Step 2: Run them and see them fail.**
  Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path Packages/HulderCore --filter LayoutFeedTests`
  Expected: all 7 fail: nothing is set, opened or held. Tests 4, 5 and 6 end in an assertion that
  something does not happen; Step 5's revert checks are what prove those assertions.

- [ ] **Step 3: Implement `LayoutFeed`.** It holds `InventoryMemory`, the order task and a
  generation counter. `scanned` is `AppComposition.scanned` (`Hulder/AppComposition.swift:186-194`)
  with `stateModel` → `state` and `layoutActions` → `actions`. `reorderingChanged` is
  `if actions.reorderingChanged(availability) { platform.requestScan() }`, then
  `availability == .available ? startIfNeeded() : stop()`. The private `startIfNeeded` and `stop`
  are `startOrderIfNeeded` and `stopOrder` (`AppComposition.swift:276-305`) moved unchanged, with
  all three generation comparisons, and `OrderController(store: store, clock: clock)`. Doc comments
  as the spec's Design section gives them.

- [ ] **Step 4: Run them and see them pass.**
  Run: the command in Step 2. Expected: 7 of 7 pass.

- [ ] **Step 5: Revert checks.** Remove each of these alone, run Step 2's command, see the named test
  fail, and restore it:
  - `menuBar.divider = platform.ownItemKey(in: snapshot)` → test 1;
  - the generation comparison in the `guard` after `orderStore()` → test 4;
  - the `if generation == …` around the failure branch's body (keep the body) → test 6;
  - the generation `guard` in the `changes()` loop → test 5.
  Record each result in this plan.

- [ ] **Step 6: Run the package's suite.**
  Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path Packages/HulderCore`
  Expected: all pass.

- [ ] **Step 7: Commit:** "Move the scan chain and the order lifecycle into a tested LayoutFeed".

### Task 2: `AppComposition` forwards to `LayoutFeed`

**Depends on:** Task 1 (it calls `LayoutFeed`)

**Files:**
- Modify: `Hulder/AppComposition.swift`

**Interfaces:**
- Consumes: Task 1's `LayoutFeed` initialiser, `scanned(_:)`, `reorderingChanged(_:)`, `stop()`.

- [ ] **Step 1: Forward.** A `private let feed: LayoutFeed`, made in `init` after `layoutActions`
  with the default clock. `followScans` calls `await feed.scanned(pass)`. In `capabilitiesChanged`,
  `feed.reorderingChanged(capabilities.reordering)` replaces line 168, and lines 179-183 go.
  `shutdown` calls `feed.stop()`. Remove `orderTask`, `orderGeneration`, `inventory`, `scanned`,
  `startOrderIfNeeded`, `stopOrder` and the `Order access` mark.

- [ ] **Step 2: Check.**
  Run: `rg "orderGeneration|InventoryMemory|SightingRecorder" Hulder/` — expected: no output.
  Run: `mise exec -- xcodegen generate`, then
  `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project Hulder.xcodeproj -scheme Hulder -configuration Debug -derivedDataPath build/dd.noindex -quiet build`
  — expected: exit 0, no warnings from `AppComposition.swift`.
  Read `applyRehide`, `PermissionGate.update`, the onboarding branch and `pushToDriver`: none reads
  the order controller or `menuBar.order` (Review Focus 1). Record the result here.

- [ ] **Step 3: Commit:** "Forward scans and reordering changes to LayoutFeed".

### Task 3: Test cleanups in HulderCore and HulderPlatform27

**Depends on:** Task 1 (its tests use `LayoutFeed` and `FakePlatform`)

**Files:**
- Modify: `Packages/HulderCore/Tests/HulderCoreTests/LayoutActionsTests.swift`
- Modify: `Packages/HulderCore/Tests/HulderCoreTests/SmokeTests.swift`
- Delete: `Packages/HulderPlatform27/Tests/HulderPlatform27Tests/SmokeTests.swift` (its only test is `linksCore`)

**Interfaces:**
- Consumes: Task 1's `LayoutFeed`, `FakePlatform(stores:)`.

- [ ] **Step 1: The hidden-new-app tests drive `LayoutFeed`.** The `scan` helper and its
  `InventoryMemory` variables go. Each of the three tests (`aNewAppHiddenAfterAWaitingPass…`,
  `aNewAppDrawnBeforeTheOrderFileWasRead…`, `aNewAppHiddenWithoutAnOrderEntry…`) makes
  `LayoutFeed(platform: FakePlatform(), state: h.state, menuBar: h.menuBar, actions: h.actions, clock: h.clock)`
  and calls `await feed.scanned(pass)` where it called `scan`. They keep installing the controller
  directly with `h.actions.reorderingChanged(.available)` and `h.actions.setOrderController(h.controller)`
  (spec decision 5). Every assertion stays as it is.

- [ ] **Step 2: Constants for the copied texts.** `noIcon`, `unsavedIcon` and `noReordering`
  (lines 7-9) become `LayoutActions.noDividerText`, `.unsavedDividerText` and `.noReorderingText`;
  line 306's literal becomes `OrderController.noAccessText`; `apart` (732) becomes
  `LayoutActions.uncertainKeyText`; `pinnedText` (848) becomes `LayoutActions.pinnedText`. The
  comment at line 474 names `LayoutFeed.stop()` instead of `stopOrder()`.
  Check: `rg -n '"(Hulder.s icon|macOS hasn.t saved|Reordering needs|No access to the order|Hulder can.t tell|macOS keeps this item)' Packages/HulderCore/Tests/HulderCoreTests/LayoutActionsTests.swift`
  prints nothing.

- [ ] **Step 3: The smoke tests.** Delete the HulderPlatform27 `SmokeTests.swift`. Core's
  `bundleIdentifier` becomes `bundleIdentifierMatchesTheProject`: it reads `project.yml` four
  folders above `#filePath` (`Tests/HulderCoreTests/` → the repository root), takes the value of
  its one `PRODUCT_BUNDLE_IDENTIFIER:` line, and expects it to equal `HulderCore.bundleID`; a
  missing file or line fails the test (`#require`).

- [ ] **Step 4: Run and revert-check.**
  Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path Packages/HulderCore`
  and the same with `--package-path Packages/HulderPlatform27`. Expected: all pass.
  Revert check: change `HulderCore.bundleID` to `com.michaelrigart.hulderx`, run the Core suite,
  see `bundleIdentifierMatchesTheProject` fail, restore it. Then edit `project.yml`'s
  `PRODUCT_BUNDLE_IDENTIFIER` line the same way, run, see it fail, and restore it with
  `git checkout project.yml`. Record both here.

- [ ] **Step 5: Commit:** "Drive the hidden-new-app tests through LayoutFeed and test against the
  real texts and bundle identifier".

### Task 4: The release suite in CI

**Depends on:** none

**Files:**
- Modify: `scripts/tests/test-release-dry-run`
- Modify: `.github/workflows/ci.yml`
- Modify: `AGENTS.md` (the `Script tests` line)

**Interfaces:**
- Consumes: `new_scenario`, `run_release`, `$base_path`, `$fast_guard`, `$nosec`, `$work`, `$team`.
- Produces: `scripts/tests/test-release-dry-run [--skip-signed-build]`.

- [ ] **Step 0: Baseline.**
  Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer /usr/bin/time -p scripts/tests/test-release-dry-run`
  Record the result line and the `real` time.

- [ ] **Step 1: The argument and the identity.** The suite accepts no argument or exactly
  `--skip-signed-build` (anything else: `usage: $0 [--skip-signed-build]`, exit 2). The
  `GIT_CONFIG_*` block adds `user.name` `Release Test` and `user.email`
  `release-test@example.invalid` (`GIT_CONFIG_COUNT=4`).

- [ ] **Step 2: The throwaway identity.** After `$nosec`, in `$work/identity`: `openssl req -x509`
  makes a key and a one-day self-signed certificate with subject
  `/CN=Apple Development: Release Test/OU=CX4MWR5579` (use `$team`); its SHA-1 is computed as
  `has_team_identity` computes it. A `security` stub there answers exactly
  `find-identity -v -p codesigning` with `  1) <SHA-1> "Apple Development: Release Test"` and
  `     1 valid identities found`, exactly `find-certificate -a -c Apple Development -p` with the PEM,
  and anything else with `security stub: unexpected call: <args>` on stderr and exit 99.

- [ ] **Step 3: Scenario a alone keeps the real keychain and build.** `new_scenario <name> [--fast | --signed]`:
  `--signed` (scenario a only) sets `PATH="$base_path"`; every other call sets
  `PATH="$fast_guard:$work/identity:$base_path"`; `--fast` keeps its other job, the `verify-app`
  stub. The guard says `xcodebuild guard: this scenario reached a real build`, and `run_release`
  fails `<scenario>: reached a real build`. The comment above `new_scenario` says this. Scenario a
  calls `new_scenario dry --signed`. With `--skip-signed-build`, scenario a's block does not run and
  prints `== a: skipped (--skip-signed-build)`; its cases are unchanged otherwise.

- [ ] **Step 4: A checkout without `main`.** In `new_scenario`, after the bare clone: when
  `git -C "$root" rev-parse -q --verify refs/heads/main` fails, the bare gets `refs/heads/main` at
  the root's `HEAD` commit and `HEAD` as a symbolic ref to it; otherwise nothing changes.

- [ ] **Step 5: Run the suite here.**
  Run: `bash -n scripts/tests/test-release-dry-run`, then Step 0's command.
  Expected: `<n> of <n> cases passed`, `<n>` the baseline's. Then with `--skip-signed-build`:
  `<m> of <m> cases passed`, `<m>` the baseline's minus scenario a's cases. A scenario the guard
  stops (none expected) moves to `--fast` with `$fast_build` if its assertions hold with the stub,
  as the four scenarios of the earlier port did; record each here.

- [ ] **Step 6: Run it from a checkout shaped as CI's.** Commit Steps 1-4 first (Step 8's message),
  then:
  `git clone --quiet --depth 1 --branch test/audit-top-actions file://<checkout> <scratch>/ci-shape`,
  `git -C <scratch>/ci-shape checkout --quiet --detach`,
  `git -C <scratch>/ci-shape branch -D test/audit-top-actions`, then
  `GIT_CONFIG_GLOBAL=/dev/null DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer <scratch>/ci-shape/scripts/tests/test-release-dry-run --skip-signed-build`.
  Expected: Step 5's `<m> of <m>`. A failure from the shallow history alone is spec decision 2
  (`fetch-depth: 0`); from the tools, decision 3. Record the result here.
  Revert check for Step 4: comment out its `if` block in the scratch copy, rerun, see scenarios
  fail for want of `main`; delete the scratch clone afterwards with `rm -rf` on its literal path
  (the run's cleanup, at the end).

- [ ] **Step 7: CI and AGENTS.md.** In `ci.yml`, after `Test the changelog tool`:
  `- name: Test the release script` / `run: scripts/tests/test-release-dry-run --skip-signed-build`.
  In `AGENTS.md`, the `Script tests` line names `scripts/tests/test-release-dry-run [--skip-signed-build]`
  and says the flag skips the one scenario that builds and signs with the certificate, as CI does.
  Run: `mise exec -- actionlint .github/workflows/ci.yml` — expected: no output.

- [ ] **Step 8: Commit** the suite: "Run the release dry-run suite without the signing certificate";
  then CI and AGENTS.md: "Run the release dry-run suite in CI".

## Final verification (on the last commit)

- `DEVELOPER_DIR=… swift test --package-path Packages/HulderCore` and `--package-path Packages/HulderPlatform27`: all pass.
- `/usr/bin/python3 -m unittest discover -s scripts/tests -p 'test_*.py'`: all pass.
- `DEVELOPER_DIR=… /usr/bin/time -p scripts/tests/test-release-dry-run`: `<n> of <n> cases passed`.
- Task 4 Step 6's CI-shaped run on the last commit: `<m> of <m> cases passed`.
- The Debug build of Task 2 Step 2: exit 0.
- `git diff --stat main...HEAD` lists only Global Constraints' paths;
  `git diff --quiet main...HEAD -- scripts/release project.yml` exits 0.
- CI on the pull request: green, the new step included.

Running the app itself means replacing the installed `/Applications/Hulder.app`, so it is a
check by hand for the maintainer, in the final report and the pull request: install the Debug build, open the layout
window, and see the order and Hulder's icon as the divider.
