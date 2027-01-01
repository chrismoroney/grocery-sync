//
//  GrocerySyncTests.swift
//  GrocerySyncTests
//
//  Created by Chris Moroney on 1/5/26.
//

import Foundation
import Supabase
import SwiftUI
import Testing
@testable import GrocerySync

@MainActor
struct GrocerySyncTests {
    private let start = Date(timeIntervalSince1970: 1_000_000)
    private let shopper = UUID()
    private let family = UUID()

    private func group(items: [GroceryItem] = []) -> GroceryGroup {
        GroceryGroup(
            id: UUID(), name: "Family", inviteCode: "ABCD2345", shopperId: shopper, shoppingStartedAt: start,
            members: [], items: items
        )
    }

    private func item(by userId: UUID, after seconds: TimeInterval, isChecked: Bool = false) -> GroceryItem {
        GroceryItem(
            id: UUID(), groupId: UUID(), name: "Milk", isChecked: isChecked, createdBy: userId,
            createdAt: start.addingTimeInterval(seconds)
        )
    }

    @Test func forgottenTripExpires() {
        #expect(group().activeShopper(at: start.addingTimeInterval(60 * 60)) == shopper)
        #expect(group().activeShopper(at: start.addingTimeInterval(5 * 60 * 60)) == nil)
    }

    @Test func lastCallRingsForFiveMinutesOfTheTrip() {
        var groups = [group()]
        let rungAt = start.addingTimeInterval(600)
        func apply(_ action: PendingChange.Action) {
            PendingChange(groupId: groups[0].id, action: action).apply(to: &groups)
        }

        #expect(groups[0].lastCall(at: rungAt) == nil)
        apply(.ringLastCall(at: rungAt))
        #expect(groups[0].lastCall(at: rungAt.addingTimeInterval(299)) == .ringing(until: rungAt.addingTimeInterval(300)))
        #expect(groups[0].lastCall(at: rungAt.addingTimeInterval(301)) == .over)
        apply(.endTrip)
        #expect(groups[0].lastCallAt == nil)
    }

    @Test func onlyOthersItemsAddedDuringTripAreNew() {
        let added = item(by: family, after: 60)
        let trip = group(items: [
            added, item(by: family, after: -60), item(by: shopper, after: 60),
            item(by: family, after: 60, isChecked: true)
        ])
        #expect(trip.newItemIds(at: start.addingTimeInterval(120)) == [added.id])
    }

    @Test func pendingChangesShowOnTopOfServerState() {
        let milk = item(by: family, after: 0)
        let eggs = item(by: shopper, after: 1)
        var groups = [group(items: [milk])]
        let id = groups[0].id
        func apply(_ action: PendingChange.Action) {
            PendingChange(groupId: id, action: action).apply(to: &groups)
        }

        apply(.add(eggs))
        apply(.add(eggs)) // The server may already have it.
        #expect(groups[0].items.map(\.id) == [milk.id, eggs.id])
        apply(.setChecked(itemId: milk.id, isChecked: true))
        #expect(groups[0].items[0].isChecked)
        apply(.delete(itemIds: [milk.id]))
        #expect(groups[0].items.map(\.id) == [eggs.id])
        apply(.endTrip)
        #expect(groups[0].shopperId == nil)
    }

    @Test func usualsAreWhatIsMissingMostBoughtFirst() {
        func usual(_ name: String, _ times: Int) -> Usual {
            Usual(name: name, key: Usual.key(for: name), timesBought: times, lastBoughtAt: start)
        }
        var groups = [group(items: [item(by: family, after: 0)])] // Milk is already listed.
        groups[0].usuals = [usual("Eggs", 2), usual("milk ", 9), usual("Oat Milk", 5), usual("Buttermilk", 1)]

        #expect(groups[0].suggestedUsuals().map(\.name) == ["Oat Milk", "Eggs", "Buttermilk"])
        #expect(groups[0].suggestedUsuals(limit: 1).map(\.name) == ["Oat Milk"])
        #expect(groups[0].suggestedUsuals(matching: " MI").map(\.name) == ["Oat Milk"])
        PendingChange(groupId: groups[0].id, action: .forgetUsual(key: "oat milk")).apply(to: &groups)
        #expect(groups[0].suggestedUsuals().map(\.name) == ["Eggs", "Buttermilk"])
    }

    @Test func listsSavedBeforeUsualsStillLoad() throws {
        let saved = try JSONEncoder().encode(group()) // Leaves out missing values.
        #expect(!String(decoding: saved, as: UTF8.self).contains("usuals"))
        #expect(try JSONDecoder().decode(GroceryGroup.self, from: saved).suggestedUsuals().isEmpty)
    }

    @Test func outItemsAreAnsweredThenResetForTheNextTrip() {
        let milk = item(by: family, after: 0)
        let eggs = item(by: family, after: 1)
        var groups = [group(items: [milk, eggs])]
        let id = groups[0].id
        let during = start.addingTimeInterval(60)
        func apply(_ action: PendingChange.Action) {
            PendingChange(groupId: id, action: action).apply(to: &groups)
        }
        func status(_ index: Int) -> GroceryItem.OutStatus? {
            groups[0].outStatus(of: groups[0].items[index], at: during)
        }

        apply(.answerOut(itemId: milk.id, swap: "Oat milk"))
        #expect(status(0) == nil) // It was never out.
        apply(.setNote(itemId: milk.id, note: "2 cartons"))
        apply(.setOut(itemId: milk.id, isOut: true))
        apply(.setOut(itemId: eggs.id, isOut: true))
        #expect(groups[0].waitingItemIds(at: during) == [milk.id, eggs.id])
        // Nobody is at the store any more once a trip is forgotten.
        #expect(groups[0].waitingItemIds(at: start.addingTimeInterval(5 * 60 * 60)).isEmpty)

        apply(.answerOut(itemId: milk.id, swap: "Oat milk"))
        apply(.answerOut(itemId: eggs.id, swap: nil))
        #expect(status(0) == .swap && groups[0].items[0].swap == "Oat milk")
        #expect(status(1) == .skip)

        apply(.setChecked(itemId: milk.id, isChecked: true))
        apply(.endTrip)
        #expect(groups[0].items[0].swap == "Oat milk") // Already bought.
        #expect(groups[0].items[0].note == "2 cartons")
        #expect(groups[0].items[1].outStatus == nil)
    }

    /// A list with milk and eggs in the basket, and a folder to reopen it from.
    private func storeToDeleteFrom(
        undoWindow: Duration = .seconds(60)
    ) -> (store: GroceryStore, group: GroceryGroup, directory: URL) {
        var milk = item(by: family, after: 0, isChecked: true)
        milk.note = "2 cartons"
        milk.outStatus = .swap
        milk.swap = "Oat milk"
        var eggs = item(by: shopper, after: 1, isChecked: true)
        eggs.name = "Eggs"
        let group = group(items: [milk, eggs])
        let directory = URL.temporaryDirectory.appending(path: "delete-test-\(UUID().uuidString)")
        let store = GroceryStore(previewing: [group], as: shopper, directory: directory, undoWindow: undoWindow)
        return (store, group, directory)
    }

    @Test func undoingADeletePutsEverythingBackAndSendsNothing() async throws {
        let (store, group, directory) = storeToDeleteFrom(undoWindow: .milliseconds(100))
        defer { try? FileManager.default.removeItem(at: directory) }

        store.delete(group.items, from: group.id)
        #expect(store.groups[0].items.isEmpty)
        #expect(store.waitingDelete?.message == "2 items cleared")
        #expect(store.queuedActions.isEmpty)

        store.undoDelete()
        #expect(store.waitingDelete == nil)
        #expect(store.groups == [group]) // Notes, swaps and who added things included.
        try await Task.sleep(for: .milliseconds(300))
        #expect(store.queuedActions.isEmpty)
        let reopened = GroceryStore(userId: shopper, directory: directory, staysOffline: true)
        #expect(reopened.groups == [group])
        #expect(reopened.queuedActions.isEmpty)
    }

    @Test func aDeleteGoesThroughOnceTheBarIsGone() async throws {
        let (store, group, directory) = storeToDeleteFrom(undoWindow: .milliseconds(100))
        defer { try? FileManager.default.removeItem(at: directory) }
        let eggs = group.items[1]

        store.delete([eggs], from: group.id)
        #expect(store.waitingDelete?.message == "Eggs deleted")
        #expect(store.queuedActions.isEmpty)
        for _ in 0..<100 where store.waitingDelete != nil {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(store.waitingDelete == nil)
        #expect(store.queuedActions == [.delete(itemIds: [eggs.id])])

        store.undoDelete() // Too late.
        #expect(store.queuedActions == [.delete(itemIds: [eggs.id])])
        #expect(store.groups[0].items == [group.items[0]])
    }

    @Test func aDeleteLeftWaitingWhenTheAppClosesIsSentNextTime() {
        let (store, group, directory) = storeToDeleteFrom()
        defer { try? FileManager.default.removeItem(at: directory) }
        let milk = group.items[0]

        store.delete([milk], from: group.id)
        #expect(store.waitingDelete?.message == "Oat milk deleted") // The name on the list.

        let reopened = GroceryStore(userId: shopper, directory: directory, staysOffline: true)
        #expect(reopened.waitingDelete == nil)
        #expect(reopened.queuedActions == [.delete(itemIds: [milk.id])])
        #expect(reopened.groups[0].items == [group.items[1]])
    }

    @Test func otherChangesKeepTheirOrderAroundAWaitingDelete() {
        let (store, group, directory) = storeToDeleteFrom()
        defer { try? FileManager.default.removeItem(at: directory) }
        let milk = group.items[0], eggs = group.items[1]
        let deleteMilk = PendingChange.Action.delete(itemIds: [milk.id])
        let deleteEggs = PendingChange.Action.delete(itemIds: [eggs.id])
        let note = PendingChange.Action.setNote(itemId: eggs.id, note: "Free range")

        // Later changes don't wait for the delete.
        store.delete([milk], from: group.id)
        store.setNote("Free range", on: eggs)
        #expect(store.queuedActions == [note])

        // Another delete sends the first, and only the second can be undone.
        store.delete([eggs], from: group.id)
        #expect(store.queuedActions == [note, deleteMilk])
        #expect(store.waitingDelete?.itemIds == [eggs.id])

        // Otherwise the delete would teach the server the usual again.
        store.forget(Usual(name: "Eggs", key: "eggs", timesBought: 3, lastBoughtAt: start), in: group.id)
        #expect(store.queuedActions == [note, deleteMilk, deleteEggs, .forgetUsual(key: "eggs")])
        #expect(store.waitingDelete == nil)
    }

    @Test func goingToTheBackgroundStopsWaiting() async {
        let (store, group, directory) = storeToDeleteFrom()
        defer { try? FileManager.default.removeItem(at: directory) }

        store.delete(group.items, from: group.id)
        await store.sendEverything()
        #expect(store.waitingDelete == nil)
        #expect(store.queuedActions == [.delete(itemIds: group.items.map(\.id))])
    }

    @Test func onlyRefusedChangesAreDropped() {
        #expect(GroceryStore.isPermanent(PostgrestError(code: "23514", message: "bad name")))
        #expect(GroceryStore.isPermanent(PostgrestError(code: "42501", message: "not allowed")))
        #expect(!GroceryStore.isPermanent(PostgrestError(code: "PGRST301", message: "expired")))
        #expect(!GroceryStore.isPermanent(PostgrestError(message: "gateway timeout")))
    }

    @Test(arguments: [
        ("Milk", "🥛"), ("2 dozen eggs", "🥚"), ("Eggplant", "🍆"), ("Peanut butter", "🥜"), ("Tomatoes", "🍅"),
        ("Strawberries", "🍓"), ("Ice cream", "🍦"), ("Cookies", "🍪"), ("Peaches", "🍑"), ("Surprise me", "🛍️")
    ])
    func itemsGetFittingStickers(name: String, emoji: String) {
        #expect(GroceryEmoji.emoji(for: name) == emoji)
    }

    @Test(arguments: [
        ("Peanut butter", StoreSection.pantry), ("Butter", .dairy), ("Butter lettuce", .produce),
        ("Ice cream", .frozen), ("Strawberry ice cream", .frozen), ("Sour cream", .dairy), ("Shaving cream", .household),
        ("Orange juice", .snacksAndDrinks), ("Oranges", .produce), ("Eggplant", .produce), ("2 dozen EGGS", .dairy),
        ("Strawberries", .produce), ("Frozen strawberries", .frozen), ("Strawberry yogurt", .dairy),
        ("Tomatoes", .produce), ("Canned tomatoes", .pantry), ("Tomato soup", .pantry),
        ("Chicken thighs", .meatAndFish), ("Chicken broth", .pantry), ("Chicken nuggets", .frozen),
        ("Banana bread", .bakery), ("Hot dogs", .meatAndFish), ("Hot dog buns", .bakery), ("Dog food", .household),
        ("Potato chips", .snacksAndDrinks), ("Chocolate milk", .dairy), ("Coconut milk", .pantry),
        ("Baking soda", .pantry), ("Ginger ale", .snacksAndDrinks), ("Cookies", .snacksAndDrinks),
        ("Paper towels", .household), ("Dish soap", .household), ("Surprise me", .other), ("", .other)
    ])
    func itemsGoInFittingSections(name: String, section: StoreSection) {
        #expect(StoreSection.section(for: name) == section)
    }

    @Test(arguments: [
        ("Milk", "milk"), ("Milk", "  MILK "), ("Oat milk", "oat   Milk"), ("Eggs", "egg"), ("Tomato", "tomatoes"),
        ("Strawberries", "strawberry"), ("Cookie", "Cookies"), ("Pies", "pie"), ("Peaches", "Peach"),
        ("Paper towels", "paper towel"), ("Hot dog buns", "hot dogs bun"), ("2% milk", "2% Milk"), ("Hummus", "hummus"),
        ("牛乳", "牛乳")
    ])
    func sameThingIsAlreadyOnTheList(listed: String, typed: String) {
        var listedItem = item(by: family, after: 0)
        listedItem.name = listed
        #expect(group(items: [listedItem]).uncheckedItem(named: typed) == listedItem)
        listedItem.name = typed
        #expect(group(items: [listedItem]).uncheckedItem(named: listed) == listedItem)
    }

    @Test(arguments: [
        ("Milk", "Oat milk"), ("Milk", "Buttermilk"), ("Milk", "Milk chocolate"), ("Chocolate milk", "Milk chocolate"),
        ("Almond milk", "Oat milk"), ("Butter", "Peanut butter"), ("Eggs", "Eggplant"), ("Tomatoes", "Canned tomatoes"),
        ("Strawberries", "Blueberries"), ("2% milk", "1% milk"), ("Milk", "2% milk"), ("Vitamin B6", "Vitamin B12"),
        ("Corn", "Popcorn"), ("Glass", "Glue"), ("牛乳", "卵"), ("🍎", "🍌")
    ])
    func differentThingsStaySeparate(listed: String, typed: String) {
        var listedItem = item(by: family, after: 0)
        listedItem.name = listed
        #expect(group(items: [listedItem]).uncheckedItem(named: typed) == nil)
        listedItem.name = typed
        #expect(group(items: [listedItem]).uncheckedItem(named: listed) == nil)
    }

    @Test func thingsInTheBasketCanBeNeededAgain() {
        let bought = item(by: family, after: 0, isChecked: true)
        let needed = item(by: family, after: 1)
        #expect(group(items: [bought]).uncheckedItem(named: "Milk") == nil)
        #expect(group(items: [bought, needed]).uncheckedItem(named: "Milk") == needed)
    }

    @Test(arguments: [
        ("milk, eggs, bread", ["milk", "eggs", "bread"]), ("Milk", ["Milk"]), (" milk,, ,eggs, ", ["milk", "eggs"]),
        ("milk\neggs\r\n\n  \nbread\n", ["milk", "eggs", "bread"]), ("milk, eggs\nbread", ["milk", "eggs", "bread"]),
        ("- milk\n* eggs\n• bread\n– jam\n-rice\n+ tea", ["milk", "eggs", "bread", "jam", "rice", "tea"]),
        ("- [ ] milk\n- [x] eggs\n[] bread\n☐ jam\n☑️ rice\n◦\ttea", ["milk", "eggs", "bread", "jam", "rice", "tea"]),
        ("1. milk\n2) eggs\n10. 2 lemons\n4. [ ] bread\n5.jam", ["milk", "eggs", "2 lemons", "bread", "jam"]),
        ("2 lemons, 12 eggs\n- 3 limes", ["2 lemons", "12 eggs", "3 limes"]),
        ("1.5 l milk\n1,5 l juice\n2% milk\n7-Up", ["1.5 l milk", "1,5 l juice", "2% milk", "7-Up"]),
        ("-\n1.\n- [ ]\nmilk", ["milk"]), ("half-and-half", ["half-and-half"]), ("牛乳、卵", ["牛乳", "卵"]),
        ("", []), (" , \n,", [])
    ])
    func textIsSplitIntoNames(text: String, names: [String]) {
        #expect(ItemSplitter.names(in: text) == names)
    }

    @Test func textCanStayOneName() {
        #expect(ItemSplitter.singleName(in: " Tomatoes, canned ") == "Tomatoes, canned")
        #expect(ItemSplitter.singleName(in: "- milk,\n- 2 lemons\n\n") == "milk, 2 lemons")
    }

    @Test func splitNamesKeepTheLengthLimit() {
        let long = String(repeating: "a", count: 250)
        #expect(ItemSplitter.names(in: "milk, \(long)") == ["milk", String(long.prefix(200))])
        #expect(ItemSplitter.singleName(in: "milk, \(long)").count == 200)
    }

    @Test(arguments: [
        ("milk", "milk\n", "milk"), ("milk\neggs", "milk\neg\ngs", "milk\neggs"), ("milk\n", "milk\n\n", "milk\n"),
        // Corrected on the way.
        ("milk, tomatos", "milk, tomatoes\n", "milk, tomatoes"), ("tomatoe", "tomatoes\n", "tomatoes"),
        // Typed, deleted or pasted.
        ("", "milk\n", nil), ("", "milk\neggs", nil), ("milk, ", "milk, eggs\n", nil), ("milk", "milks", nil),
        ("milk\n", "milk", nil), ("milk", "milk\neggs\n", nil)
    ])
    func onlyTheReturnKeySubmits(old: String, new: String, submitted: String?) {
        #expect(ItemSplitter.submittedText(from: old, to: new) == submitted)
    }

    @Test func addingSeveralSkipsWhatIsListedOrRepeated() {
        let bought = item(by: family, after: 0, isChecked: true)
        let needed = item(by: family, after: 1)
        let names = ["Eggs", "milk", "Bread", "egg"]

        let new = group(items: [needed]).newItems(from: names)
        #expect(new == NewItems(names: ["Eggs", "Bread"], skippedCount: 2))
        #expect(new.question == "Add 2 items?")
        #expect(new.result == "2 added, 2 skipped")
        // Milk in the basket can be needed again.
        #expect(group(items: [bought]).newItems(from: names).names == ["Eggs", "milk", "Bread"])
        #expect(group(items: [needed]).newItems(from: ["milk", "Milk"]) == NewItems(skippedCount: 2))
    }

    @Test func addingSeveralStopsAtFifty() {
        let names = (1...60).map { "Thing \($0)" }
        let new = group(items: [item(by: family, after: 0)]).newItems(from: ["Milk"] + names)
        #expect(new == NewItems(names: Array(names.prefix(50)), skippedCount: 1, leftover: Array(names.suffix(10))))
        #expect(group().newItems(from: Array(names.prefix(50))).leftover.isEmpty)
    }

    @Test func severalItemsAreSavedOfflineInTheOrderTyped() {
        let (store, group, directory) = storeToDeleteFrom()
        defer { try? FileManager.default.removeItem(at: directory) }
        let names = (1...50).map { "Thing \($0)" }

        store.addItems(named: names, to: group.id)
        let reopened = GroceryStore(userId: shopper, directory: directory, staysOffline: true)
        for store in [store, reopened] {
            let added = store.groups[0].items.filter { !$0.isChecked }
            #expect(added.map(\.name) == names)
            #expect(added.allSatisfy { $0.createdBy == shopper })
            // Still in order once the server has them, which is only sent milliseconds.
            let sent = added.map { Int(($0.createdAt.timeIntervalSince1970 * 1000).rounded(.down)) }
            #expect(zip(sent, sent.dropFirst()).allSatisfy { $0 < $1 })
            #expect(store.queuedActions == added.map { .add($0) })
        }
    }

    @Test func shelvesFollowTheStoreAndKeepTheOrderWithinASection() {
        let names = ["Surprise me", "Soap", "Milk", "Bananas", "Ice cream", "Eggs", "Apples", "Peanut butter"]
        let items = names.map {
            GroceryItem(id: UUID(), groupId: UUID(), name: $0, isChecked: false, createdBy: family, createdAt: start)
        }
        let shelves = StoreSection.shelves(for: items, in: group(items: items))

        #expect(shelves.map(\.section) == [.produce, .dairy, .pantry, .frozen, .household, .other])
        #expect(shelves.map { $0.items.map(\.name) } == [
            ["Bananas", "Apples"], ["Milk", "Eggs"], ["Peanut butter"], ["Ice cream"], ["Soap"], ["Surprise me"]
        ])
        #expect(StoreSection.shelves(for: [], in: group()).isEmpty)
    }

    @Test func shelvesFollowTheArrangedOrder() {
        let items = ["Bananas", "Milk", "Ice cream", "Surprise me"].map {
            GroceryItem(id: UUID(), groupId: UUID(), name: $0, isChecked: false, createdBy: family, createdAt: start)
        }
        let order = SectionOrder(saved: [.other, .frozen, .bakery, .dairy, .produce])

        // Everything else can be moved too, and empty sections stay hidden.
        #expect(StoreSection.shelves(for: items, in: group(items: items), order: order.sections).map(\.section)
            == [.other, .frozen, .dairy, .produce])
    }

    @Test func arrangedOrderSurvivesSaving() {
        let order = SectionOrder(saved: StoreSection.allCases.reversed())
        #expect(order.sections == StoreSection.allCases.reversed())
        #expect(SectionOrder(rawValue: order.rawValue) == order)
    }

    @Test func sectionsAddedLaterShowUpInTheirStandardPlace() {
        // Saving the standard order without a section stands in for a version that didn't have it yet.
        for added in StoreSection.allCases {
            let saved = StoreSection.allCases.filter { $0 != added }.map(\.rawValue).joined(separator: ",")
            #expect(SectionOrder(rawValue: saved)?.sections == StoreSection.allCases)
        }
        // In another order, they come after the section they normally follow.
        #expect(SectionOrder(rawValue: "other,household,frozen,dairy,meatAndFish,produce")?.sections == [
            .other, .household, .frozen, .snacksAndDrinks, .dairy, .pantry, .meatAndFish, .produce, .bakery
        ])
    }

    @Test(arguments: ["", ",", "dairy,", "dairy,produce,dairy", "dairy,nonsense,produce", "Dairy", "{\"a\":1}"])
    func damagedOrderIsIgnored(saved: String) throws {
        #expect(SectionOrder(rawValue: saved) == nil)

        let suite = "test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let groupId = UUID()
        defaults.set(saved, forKey: SectionOrder.key(for: groupId))
        #expect(SectionOrder.storage(for: groupId, in: defaults).wrappedValue == nil)
        // Not even text.
        defaults.set(["dairy": 1], forKey: SectionOrder.key(for: groupId))
        #expect(SectionOrder.storage(for: groupId, in: defaults).wrappedValue == nil)
    }

    @Test func eachGroupHasItsOwnOrder() throws {
        let suite = "test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let (home, beach) = (UUID(), UUID())
        let order = SectionOrder(saved: [.frozen, .dairy])

        SectionOrder.storage(for: home, in: defaults).wrappedValue = order
        #expect(SectionOrder.storage(for: home, in: defaults).wrappedValue == order)
        #expect(SectionOrder.storage(for: beach, in: defaults).wrappedValue == nil)

        // Back to the standard order.
        SectionOrder.storage(for: home, in: defaults).wrappedValue = nil
        #expect(defaults.object(forKey: SectionOrder.key(for: home)) == nil)
    }

    @Test func swappedItemsAreShelvedByTheSwap() {
        var milk = item(by: family, after: 0)
        milk.outStatus = .swap
        milk.swap = "Orange juice"
        let trip = group(items: [milk])
        let during = start.addingTimeInterval(60)

        #expect(StoreSection.shelves(for: [milk], in: trip, at: during).map(\.section) == [.snacksAndDrinks])
        // The swap is off once the trip is forgotten.
        let later = start.addingTimeInterval(5 * 60 * 60)
        #expect(StoreSection.shelves(for: [milk], in: trip, at: later).map(\.section) == [.dairy])
    }
}
