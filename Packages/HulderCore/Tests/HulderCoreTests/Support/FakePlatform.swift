import Foundation
import Synchronization
@testable import HulderCore

/// A `MenuBarPlatform` that answers `orderStore()` from a script and counts what `LayoutFeed` asks of it.
final class FakePlatform: MenuBarPlatform, Sendable {
    private struct State {
        var stores: [(any OrderStore)?]
        var calls = 0
        var scanRequests = 0
        var holdsNext = false
        var held: CheckedContinuation<Void, Never>?
    }

    private let state: Mutex<State>

    /// `stores` are the answers of successive `orderStore()` calls; past the end, nil.
    init(stores: [(any OrderStore)?] = []) {
        state = Mutex(State(stores: stores))
    }

    var orderStoreCalls: Int { state.withLock { $0.calls } }
    var scanRequests: Int { state.withLock { $0.scanRequests } }
    var orderStoreIsHeld: Bool { state.withLock { $0.held != nil } }

    /// The next `orderStore()` call suspends, ignoring cancellation, until `releaseOrderStore()`; it then returns
    /// the answer it took when it was made.
    func holdNextOrderStore() {
        state.withLock { $0.holdsNext = true }
    }

    func releaseOrderStore() {
        state.withLock { $0.held.take() }?.resume()
    }

    let ownAppID = AppID("com.michaelrigart.hulder")
    let concealment: any ConcealmentBackend = FakeConcealmentBackend()
    var orderAccess: (any OrderAccess)? { nil }

    func orderStore() async -> (any OrderStore)? {
        let (answer, hold) = state.withLock { state -> ((any OrderStore)?, Bool) in
            state.calls += 1
            let answer = state.stores.isEmpty ? nil : state.stores.removeFirst()
            let hold = state.holdsNext
            state.holdsNext = false
            return (answer, hold)
        }
        if hold {
            await withCheckedContinuation { continuation in
                state.withLock { $0.held = continuation }
            }
        }
        return answer
    }

    func ownItemKey(in snapshot: InventorySnapshot) -> ItemKey? {
        snapshot.items.first { $0.owner.appID == ownAppID }?.key
    }

    func requestScan() {
        state.withLock { $0.scanRequests += 1 }
    }

    func useAccessibility(_ granted: Bool) {}

    func capabilityChanges() -> AsyncStream<Capabilities> { Self.finished() }
    func accessibilityGrant() -> AsyncStream<Bool> { Self.finished() }
    func runningApps() -> AsyncStream<Set<AppID>> { Self.finished() }
    func scans() -> AsyncStream<ScanPass> { Self.finished() }
    func menuOpen() -> AsyncStream<Bool> { Self.finished() }
    func sessionEvents() -> AsyncStream<SessionEvent> { Self.finished() }

    private static func finished<Element: Sendable>() -> AsyncStream<Element> {
        AsyncStream { $0.finish() }
    }
}
