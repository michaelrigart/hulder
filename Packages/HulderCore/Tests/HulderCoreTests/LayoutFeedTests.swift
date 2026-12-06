import Foundation
import Testing
@testable import HulderCore

@MainActor
struct LayoutFeedTests {
    private static let hulder = AppID("com.michaelrigart.hulder")
    private static let appX = AppID("com.example.x")
    private let hulderItem = MenuBarItem(
        key: ItemKey(raw: "D"), owner: .app(LayoutFeedTests.hulder, name: "Hulder"), barPosition: 10)
    private let itemX = MenuBarItem(
        key: ItemKey(raw: "x1"), owner: .app(LayoutFeedTests.appX, name: "X"), barPosition: 50)
    private let order0 = BarOrder(keys: [ItemKey(raw: "D"), ItemKey(raw: "x1")], pinned: [])
    private let order1 = BarOrder(keys: [ItemKey(raw: "x1"), ItemKey(raw: "D")], pinned: [])

    @MainActor
    private final class Harness {
        let directory: URL
        let state: StateModel
        let menuBar = MenuBarModel()
        let store: FakeOrderStore
        let platform: FakePlatform
        let actions: LayoutActions
        let feed: LayoutFeed

        init(order: BarOrder, stores: (FakeOrderStore) -> [(any OrderStore)?]) {
            directory = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString, isDirectory: true)
            state = StateModel(store: StateStore(fileURL: directory.appendingPathComponent("state.json")))
            store = FakeOrderStore(order: order, drawn: Set(order.keys))
            platform = FakePlatform(stores: stores(store))
            actions = LayoutActions(state: state, menuBar: menuBar, order: nil)
            feed = LayoutFeed(
                platform: platform, state: state, menuBar: menuBar, actions: actions, clock: ManualClock())
        }

        deinit {
            try? FileManager.default.removeItem(at: directory)
        }
    }

    private func harness(_ stores: (FakeOrderStore) -> [(any OrderStore)?] = { _ in [] }) -> Harness {
        Harness(order: order0, stores: stores)
    }

    @Test func aPassSetsTheInventoryAndTheDividerAndRecordsANewApp() async {
        let h = harness()
        h.feed.reorderingChanged(.unavailable("none"))

        await h.feed.scanned(
            ScanPass(
                drawn: [
                    OwnerItems(owner: hulderItem.owner, items: [hulderItem]),
                    OwnerItems(owner: itemX.owner, items: [itemX]),
                ], concealed: [], orderEntriesAvailable: true))

        #expect(h.menuBar.divider == ItemKey(raw: "D"))
        #expect(Set(h.menuBar.inventory.items.map(\.key.raw)) == ["D", "x1"])
        #expect(Set(h.state.state.layout.apps.keys) == [Self.appX])
    }

    @Test func availableReorderingOpensTheStoreAndFeedsItsOrders() async {
        let h = harness { [$0] }

        h.feed.reorderingChanged(.available)
        #expect(await waitUntil { h.menuBar.order == order0 })

        #expect(h.platform.scanRequests == 1)
        #expect(h.platform.orderStoreCalls == 1)
        await h.store.emitChanges(order1)
        #expect(await waitUntil { h.menuBar.order == order1 })
    }

    @Test func aStoreThatCannotBeOpenedIsMarkedUnobtainable() async {
        let h = harness { [nil, $0] }

        h.feed.reorderingChanged(.available)
        #expect(await waitUntil { h.platform.scanRequests == 1 })

        #expect(h.menuBar.order == nil)
        #expect(h.platform.orderStoreCalls == 1)
        h.feed.reorderingChanged(.available)
        #expect(await waitUntil { h.menuBar.order == order0 })
    }

    @Test func aStoreArrivingAfterReorderingWasLostIsDropped() async {
        let h = harness { [$0] }
        h.platform.holdNextOrderStore()

        h.feed.reorderingChanged(.available)
        #expect(await waitUntil { h.platform.orderStoreIsHeld })
        h.feed.reorderingChanged(.unavailable("lost"))
        #expect(h.platform.scanRequests == 1)
        h.platform.releaseOrderStore()

        #expect(!(await waitUntil { h.store.changeSubscriptions > 0 || h.menuBar.order != nil }))
        #expect(h.platform.scanRequests == 1)
    }

    @Test func anOrderOnItsWayWhenReorderingIsLostIsDropped() async {
        let h = harness { [$0] }
        h.feed.reorderingChanged(.available)
        #expect(await waitUntil { h.menuBar.order == order0 })

        h.store.emitSynchronously(order1)
        h.feed.reorderingChanged(.unavailable("lost"))

        #expect(h.menuBar.order == nil)
        #expect(!(await waitUntil { h.menuBar.order != nil }))
        #expect(await h.actions.tidy() == .unavailable(LayoutActions.noReorderingText))
    }

    @Test func aLateFailedOpeningLeavesANewerOneAlone() async {
        let h = harness { [nil, $0] }
        h.platform.holdNextOrderStore()
        h.feed.reorderingChanged(.available)
        #expect(await waitUntil { h.platform.orderStoreIsHeld })
        h.feed.reorderingChanged(.unavailable("lost"))
        h.feed.reorderingChanged(.available)
        #expect(await waitUntil { h.menuBar.order == order0 })
        #expect(h.platform.scanRequests == 2)

        h.platform.releaseOrderStore()

        // Catches a late failure clearing a newer opening's task: the call in the predicate would open a second store.
        #expect(
            !(await waitUntil {
                h.feed.reorderingChanged(.available)
                return h.platform.orderStoreCalls > 2
            }))
        #expect(h.platform.scanRequests == 2)
    }

    @Test func aSecondAvailabilityOpensNoSecondStore() async {
        let h = harness { [$0] }
        h.feed.reorderingChanged(.available)
        #expect(await waitUntil { h.menuBar.order == order0 })

        h.feed.reorderingChanged(.available)

        #expect(!(await waitUntil { h.platform.orderStoreCalls > 1 }))
    }
}
