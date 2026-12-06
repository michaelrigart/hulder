import Foundation

@MainActor
public final class LayoutFeed {
    private let platform: any MenuBarPlatform
    private let state: StateModel
    private let menuBar: MenuBarModel
    private let actions: LayoutActions
    private let clock: any Clock<Duration>
    private var inventory = InventoryMemory()
    private var orderTask: Task<Void, Never>?
    private var orderGeneration = 0

    public init(
        platform: any MenuBarPlatform, state: StateModel, menuBar: MenuBarModel, actions: LayoutActions,
        clock: any Clock<Duration> = ContinuousClock()
    ) {
        self.platform = platform
        self.state = state
        self.menuBar = menuBar
        self.actions = actions
        self.clock = clock
    }

    /// One pass: the inventory memory, the inventory, Hulder's own item as the divider, the sightings.
    public func scanned(_ pass: ScanPass) async {
        let snapshot = inventory.apply(pass)
        menuBar.divider = platform.ownItemKey(in: snapshot)
        menuBar.inventory = snapshot
        await actions.recordSightings(
            SightingRecorder.sightings(
                in: snapshot, own: platform.ownAppID, known: Set(state.state.layout.apps.keys)),
            orderEntriesAvailable: pass.orderEntriesAvailable, at: Date())
    }

    /// Tells `LayoutActions`, asks for a scan when that ended a wait, then opens the order store when
    /// reordering is available and closes it otherwise.
    public func reorderingChanged(_ availability: Availability) {
        if actions.reorderingChanged(availability) { platform.requestScan() }
        if availability == .available {
            startIfNeeded()
        } else {
            stop()
        }
    }

    /// Closes the order store; a store or an order that arrives later is ignored.
    public func stop() {
        orderGeneration += 1
        orderTask?.cancel()
        orderTask = nil
        actions.removeOrderController()
        menuBar.order = nil
    }

    private func startIfNeeded() {
        guard orderTask == nil else { return }
        orderGeneration += 1
        let generation = orderGeneration
        orderTask = Task {
            guard let store = await platform.orderStore(), generation == orderGeneration else {
                if generation == orderGeneration {
                    orderTask = nil
                    if actions.orderControllerUnobtainable() { platform.requestScan() }
                }
                return
            }
            // A new app left unrecorded by a waiting pass is recorded by the next one, so ask for it.
            if actions.setOrderController(OrderController(store: store, clock: clock)) {
                platform.requestScan()
            }
            for await order in store.changes() {
                guard generation == orderGeneration else { return }
                menuBar.order = order
            }
        }
    }
}
