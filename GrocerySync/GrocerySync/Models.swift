//
//  Models.swift
//  GrocerySync
//
//  Created by Codex on 1/5/26.
//

import Foundation

nonisolated struct GroceryGroup: Codable, Identifiable, Equatable, Sendable {
    /// The columns to request so the response decodes into this type.
    static let columns = """
        id,name,invite_code,created_by,shopper_id,shopping_started_at,last_call_at,\
        group_members(user_id,profiles(name)),\
        items(id,group_id,name,is_checked,created_by,created_at,note,out_status,swap),\
        usuals(name,name_key,times_bought,last_bought_at)
        """

    /// How many usuals to keep on the phone. More than are shown, so typing can find the rest.
    static let maximumUsuals = 100

    /// A trip nobody ended stops counting after this long.
    static let maximumTripDuration: TimeInterval = 4 * 60 * 60

    static let lastCallDuration: TimeInterval = 5 * 60

    var id: UUID
    var name: String
    var inviteCode: String
    var shopperId: UUID?
    var shoppingStartedAt: Date?
    var lastCallAt: Date?
    /// Who can remove people: whoever opened the group, or took over when they left.
    var ownerId: UUID?
    var members: [GroupMember]
    var items: [GroceryItem]
    /// Missing from lists saved by older versions of the app.
    var usuals: [Usual]?

    enum CodingKeys: String, CodingKey {
        case id, name, items, usuals
        case inviteCode = "invite_code"
        case shopperId = "shopper_id"
        case shoppingStartedAt = "shopping_started_at"
        case lastCallAt = "last_call_at"
        case ownerId = "created_by"
        case members = "group_members"
    }

    /// Whoever is at the store right now.
    func activeShopper(at date: Date = Date()) -> UUID? {
        guard let shopperId, let shoppingStartedAt,
              date.timeIntervalSince(shoppingStartedAt) < Self.maximumTripDuration
        else { return nil }
        return shopperId
    }

    nonisolated enum LastCall: Equatable, Sendable {
        case ringing(until: Date)
        case over
    }

    /// Whether the shopper has rung the bell on this trip.
    func lastCall(at date: Date = Date()) -> LastCall? {
        guard let lastCallAt, activeShopper(at: date) != nil else { return nil }
        let end = lastCallAt.addingTimeInterval(Self.lastCallDuration)
        return date < end ? .ringing(until: end) : .over
    }

    /// Where things stand with something the store was out of on this trip.
    func outStatus(of item: GroceryItem, at date: Date = Date()) -> GroceryItem.OutStatus? {
        if item.isChecked { return item.outStatus == .swap ? .swap : nil }
        return activeShopper(at: date) == nil ? nil : item.outStatus
    }

    /// Things the shopper is waiting to hear about.
    func waitingItemIds(at date: Date = Date()) -> Set<UUID> {
        Set(items.filter { outStatus(of: $0, at: date) == .waiting }.map(\.id))
    }

    /// Things other people added after the current trip began.
    func newItemIds(at date: Date = Date()) -> Set<UUID> {
        guard let shopper = activeShopper(at: date), let shoppingStartedAt else { return [] }
        return Set(items.filter {
            !$0.isChecked && $0.createdBy != shopper && $0.createdAt > shoppingStartedAt
        }.map(\.id))
    }

    /// Things the group buys a lot that aren't on the list, most bought first. Once
    /// something is typed, only the ones with a word starting that way.
    func suggestedUsuals(matching text: String = "", limit: Int = 12) -> [Usual] {
        let listed = Set(items.map { Usual.key(for: $0.name) })
        let typed = Usual.key(for: text)
        return Array((usuals ?? [])
            .filter { usual in
                !listed.contains(usual.key)
                    && (typed.isEmpty || usual.key.hasPrefix(typed) || usual.key.contains(" " + typed))
            }
            .sorted { ($0.timesBought, $0.lastBoughtAt) > ($1.timesBought, $1.lastBoughtAt) }
            .prefix(limit))
    }

    /// Something still to get that goes by this name already. Numbers and every other word
    /// count, so "oat milk" isn't milk and "2% milk" isn't "1% milk".
    func uncheckedItem(named name: String) -> GroceryItem? {
        items.first { !$0.isChecked && Usual.isSameThing($0.name, name) }
    }

    func memberName(_ userId: UUID?) -> String? {
        members.first { $0.userId == userId }?.profile.name
    }
}

nonisolated struct GroupMember: Codable, Equatable, Sendable {
    nonisolated struct Profile: Codable, Equatable, Sendable {
        var name: String
    }

    var userId: UUID
    var profile: Profile

    enum CodingKeys: String, CodingKey {
        case userId = "user_id"
        case profile = "profiles"
    }
}

nonisolated struct GroceryItem: Codable, Identifiable, Equatable, Sendable {
    var id: UUID
    var groupId: UUID
    var name: String
    var isChecked: Bool
    var createdBy: UUID?
    var createdAt: Date
    var note: String?
    var outStatus: OutStatus?
    /// What to get instead, when the status is `swap`.
    var swap: String?

    /// What happened after the shopper said the store is out of this.
    nonisolated enum OutStatus: String, Codable, Sendable {
        case waiting, swap, skip
    }

    enum CodingKeys: String, CodingKey {
        case id, name, note, swap
        case outStatus = "out_status"
        case groupId = "group_id"
        case isChecked = "is_checked"
        case createdBy = "created_by"
        case createdAt = "created_at"
    }
}

/// Something the group has bought before. The server counts these as the basket is emptied.
nonisolated struct Usual: Codable, Identifiable, Equatable, Sendable {
    var name: String
    var key: String
    var timesBought: Int
    var lastBoughtAt: Date

    var id: String { key }

    enum CodingKeys: String, CodingKey {
        case name
        case key = "name_key"
        case timesBought = "times_bought"
        case lastBoughtAt = "last_bought_at"
    }

    /// Matches how the server decides two names are the same thing.
    static func key(for name: String) -> String {
        name.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
    }

    /// Looser than comparing keys: plurals are the same thing too.
    static func isSameThing(_ first: String, _ second: String) -> Bool {
        let first = key(for: first).split(separator: " ").map(String.init)
        let second = key(for: second).split(separator: " ").map(String.init)
        return first.count == second.count && zip(first, second).allSatisfy(ItemWord.isSame)
    }
}

/// Items deleted on this phone that can still be brought back. The server hasn't been told.
nonisolated struct WaitingDelete: Codable, Equatable, Sendable {
    var groupId: UUID
    var itemIds: [UUID]
    /// What was removed, such as "Milk deleted".
    var message: String

    var change: PendingChange { PendingChange(groupId: groupId, action: .delete(itemIds: itemIds)) }
}

/// Something done on this phone that the server may not have yet.
nonisolated struct PendingChange: Codable, Equatable, Sendable {
    nonisolated enum Action: Codable, Equatable, Sendable {
        case add(GroceryItem)
        case setChecked(itemId: UUID, isChecked: Bool)
        case delete(itemIds: [UUID])
        case setNote(itemId: UUID, note: String?)
        case setOut(itemId: UUID, isOut: Bool)
        /// No swap means skip it.
        case answerOut(itemId: UUID, swap: String?)
        case forgetUsual(key: String)
        case startTrip(userId: UUID, at: Date)
        case ringLastCall(at: Date)
        case endTrip
    }

    var groupId: UUID
    var action: Action

    /// Shows this change on top of what the server last sent.
    func apply(to groups: inout [GroceryGroup]) {
        guard let index = groups.firstIndex(where: { $0.id == groupId }) else { return }

        func update(_ itemId: UUID, _ change: (inout GroceryItem) -> Void) {
            guard let itemIndex = groups[index].items.firstIndex(where: { $0.id == itemId }) else { return }
            change(&groups[index].items[itemIndex])
        }

        // The server does the same when a trip starts or ends.
        func resetOutItems() {
            for itemIndex in groups[index].items.indices where !groups[index].items[itemIndex].isChecked {
                groups[index].items[itemIndex].outStatus = nil
                groups[index].items[itemIndex].swap = nil
            }
        }

        switch action {
        case .add(let item):
            if !groups[index].items.contains(where: { $0.id == item.id }) {
                groups[index].items.append(item)
            }
        case .setChecked(let itemId, let isChecked):
            update(itemId) { $0.isChecked = isChecked }
        case .setNote(let itemId, let note):
            update(itemId) { $0.note = note }
        case .setOut(let itemId, let isOut):
            update(itemId) {
                $0.outStatus = isOut ? .waiting : nil
                $0.swap = nil
            }
        case .answerOut(let itemId, let swap):
            update(itemId) {
                // The shopper may have found it in the meantime.
                guard $0.outStatus != nil else { return }
                $0.outStatus = swap == nil ? .skip : .swap
                $0.swap = swap
            }
        case .delete(let itemIds):
            groups[index].items.removeAll { itemIds.contains($0.id) }
        case .forgetUsual(let key):
            groups[index].usuals?.removeAll { $0.key == key }
        case .startTrip(let userId, let date):
            groups[index].shopperId = userId
            groups[index].shoppingStartedAt = date
            groups[index].lastCallAt = nil
            resetOutItems()
        case .ringLastCall(let date):
            groups[index].lastCallAt = date
        case .endTrip:
            groups[index].shopperId = nil
            groups[index].shoppingStartedAt = nil
            groups[index].lastCallAt = nil
            resetOutItems()
        }
    }
}
