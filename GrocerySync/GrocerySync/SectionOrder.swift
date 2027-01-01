//
//  SectionOrder.swift
//  GrocerySync
//

import SwiftUI

/// The order someone walks through their store. Saved only on this phone, once for each group.
nonisolated struct SectionOrder: RawRepresentable, Equatable, Sendable {
    /// Always has every section exactly once.
    let sections: [StoreSection]

    /// Sections missing from `saved`, such as ones added in a later version, go right after the
    /// section they follow in the standard order.
    init(saved: [StoreSection]) {
        var sections = saved
        var previous: StoreSection?
        for section in StoreSection.allCases {
            if !sections.contains(section) {
                let index = previous.flatMap { sections.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
                sections.insert(section, at: index)
            }
            previous = section
        }
        self.sections = sections
    }

    /// Nil if the saved text is damaged.
    init?(rawValue: String) {
        let names = rawValue.split(separator: ",", omittingEmptySubsequences: false)
        let saved = names.compactMap { StoreSection(rawValue: String($0)) }
        guard saved.count == names.count, Set(saved).count == saved.count else { return nil }
        self.init(saved: saved)
    }

    var rawValue: String { sections.map(\.rawValue).joined(separator: ",") }

    static func key(for groupId: UUID) -> String { "sectionOrder-\(groupId.uuidString)" }

    /// Nil means the standard order, also when what was saved is damaged.
    @MainActor static func storage(for groupId: UUID, in defaults: UserDefaults? = nil) -> AppStorage<SectionOrder?> {
        AppStorage(key(for: groupId), store: defaults)
    }
}
