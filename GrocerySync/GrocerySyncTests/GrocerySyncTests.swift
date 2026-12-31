//
//  GrocerySyncTests.swift
//  GrocerySyncTests
//
//  Created by Chris Moroney on 1/5/26.
//

import Foundation
import Supabase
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
