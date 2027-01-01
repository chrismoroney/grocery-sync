//
//  ScreenshotTests.swift
//  GrocerySyncTests
//
//  Saves pictures of the main screens when SCREENSHOT_DIR is set, as it is in CI.
//

import SwiftUI
import Testing
import UIKit
@testable import GrocerySync

@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SCREENSHOT_DIR"] != nil))
struct ScreenshotTests {
    private let you = UUID(uuidString: "11111111-1111-4111-8111-111111111111")!
    private let mom = UUID(uuidString: "22222222-2222-4222-8222-222222222225")!
    private let sam = UUID(uuidString: "33333333-3333-4333-8333-333333333337")!

    private func group(_ name: String, id: String, shopper: UUID?, items: [(String, UUID, Bool)]) -> GroceryGroup {
        let id = UUID(uuidString: id)!
        let start = Date().addingTimeInterval(-600)
        return GroceryGroup(
            id: id, name: name, inviteCode: "PEAR2345", shopperId: shopper,
            shoppingStartedAt: shopper == nil ? nil : start,
            members: [(you, "Chris"), (mom, "Mom"), (sam, "Sam")].map {
                GroupMember(userId: $0.0, profile: .init(name: $0.1))
            },
            items: items.enumerated().map { index, item in
                GroceryItem(
                    id: UUID(), groupId: id, name: item.0, isChecked: item.2, createdBy: item.1,
                    // The last one arrives mid-trip.
                    createdAt: start.addingTimeInterval(index == items.count - 1 ? 60 : Double(index) - 100)
                )
            }
        )
    }

    private var family: GroceryGroup {
        group("Moroney Family", id: "A0000000-0000-4000-8000-000000000001", shopper: you, items: [
            ("Milk", you, true), ("Sourdough bread", mom, true), ("Strawberries", you, false),
            ("Eggs", mom, false), ("Coffee", you, false), ("Ice cream", sam, false)
        ])
    }

    private var store: GroceryStore {
        GroceryStore(previewing: [
            family,
            group("Beach House", id: "A0000000-0000-4000-8000-000000000002", shopper: mom, items: [
                ("Watermelon", sam, false), ("Hot dogs", mom, false), ("Lemonade", you, false), ("Sunscreen", mom, false)
            ]),
            group("Book Club", id: "A0000000-0000-4000-8000-000000000003", shopper: nil, items: [])
        ], as: you)
    }

    @Test(arguments: [UIUserInterfaceStyle.light, .dark])
    func screens(style: UIUserInterfaceStyle) async throws {
        let empty = GroceryStore(previewing: [], as: you)
        try await save("sign-in", style, AuthView())
        try await save("reset-password", style, ResetPasswordView(email: "chris@example.com", isCodeSent: true))
        try await save("market", style, GroupListView().environmentObject(store))
        try await save("empty-market", style, GroupListView().environmentObject(empty))
        var rung = family
        rung.lastCallAt = Date().addingTimeInterval(-40)
        for (name, viewer) in [("last-call-shopper", you), ("last-call-family", mom)] {
            try await save(name, style, NavigationStack {
                GroupDetailView(groupId: rung.id)
            }.environmentObject(GroceryStore(previewing: [rung], as: viewer)))
        }
        var stocked = family
        stocked.usuals = ["Milk", "Bananas", "Yogurt", "Cheese", "Tortilla chips"].enumerated().map { index, name in
            Usual(name: name, key: Usual.key(for: name), timesBought: 9 - index, lastBoughtAt: Date())
        }
        try await save("usuals", style, NavigationStack {
            GroupDetailView(groupId: stocked.id)
        }.environmentObject(GroceryStore(previewing: [stocked], as: mom)), isTyping: true)
        var asking = family
        asking.items[2].note = "The big box"
        asking.items[3].outStatus = .waiting
        asking.items[4].note = "Decaf, whole bean"
        asking.items[4].outStatus = .swap
        asking.items[4].swap = "Green tea"
        asking.items[5].outStatus = .skip
        for (name, viewer) in [("swaps-shopper", you), ("swaps-family", mom)] {
            try await save(name, style, NavigationStack {
                GroupDetailView(groupId: asking.id)
            }.environmentObject(GroceryStore(previewing: [asking], as: viewer)))
        }
        try await save("note", style, TextPromptView(
            title: "Milk", hint: "Add a size, a brand, or how many. Clear it to remove the note.",
            placeholder: "e.g. 2 cartons, oat not almond", action: "Save note", initialText: "2 cartons", allowsEmpty: true
        ) { _ in })
        var short = family
        short.items = []
        short.shopperId = nil
        short.ownerId = you
        try await save("villagers", style, NavigationStack {
            GroupDetailView(groupId: short.id)
        }.environmentObject(GroceryStore(previewing: [short], as: you)))
        try await save("arrange-sections", style, ArrangeSectionsView(groupId: family.id))
        try await save("arrange-sections-large-text", style, ArrangeSectionsView(groupId: family.id)
            .dynamicTypeSize(.accessibility3))
        let bought = family
        let emptied = GroceryStore(previewing: [bought], as: you)
        emptied.delete(bought.items.filter(\.isChecked), from: bought.id)
        try await save("undo", style, NavigationStack {
            GroupDetailView(groupId: bought.id)
        }.environmentObject(emptied))
        // Long enough that the match starts off screen.
        let long = group("Moroney Family", id: "A0000000-0000-4000-8000-000000000001", shopper: nil, items: [
            "Apples", "Bananas", "Carrots", "Bread", "Bagels", "Salmon", "Milk", "Butter", "Rice", "Pasta", "Ice cream", "Soap"
        ].map { ($0, you, false) })
        try await save("duplicate", style, NavigationStack {
            GroupDetailView(groupId: long.id)
        }.environmentObject(GroceryStore(previewing: [long], as: you)), isTyping: true, submitting: "pastas")
        try await save("add-several", style, NavigationStack {
            GroupDetailView(groupId: long.id)
        }.environmentObject(GroceryStore(previewing: [long], as: you)), isTyping: true, submitting: "- [ ] 2 lemons\n- [ ] milk\n- [ ] eggs")
        // Pushed, so the back button is in the picture.
        try await save("list", style, NavigationStack(path: .constant([family.id])) {
            Color.clear.navigationDestination(for: UUID.self) { GroupDetailView(groupId: $0) }
        }.environmentObject(store))
    }

    private func save(
        _ name: String, _ style: UIUserInterfaceStyle, _ view: some View, isTyping: Bool = false, submitting text: String? = nil
    ) async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.overrideUserInterfaceStyle = style
        window.rootViewController = UIHostingController(
            rootView: view.environmentObject(SessionStore()).fontDesign(.rounded)
        )
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        try await Task.sleep(for: .seconds(1.5))
        if isTyping {
            try #require(textField(in: window)).becomeFirstResponder()
            try await Task.sleep(for: .seconds(1.5))
        }
        if let text {
            let field = try #require(textField(in: window))
            field.insertText(text)
            try await Task.sleep(for: .seconds(0.3))
            // What the return key sends.
            field.insertText("\n")
            try await Task.sleep(for: .seconds(1.5))
        }

        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            // Alerts are in a window of their own.
            for other in scene.windows where other !== window && !other.isHidden && other.windowLevel > window.windowLevel {
                other.drawHierarchy(in: other.bounds, afterScreenUpdates: true)
            }
        }
        let directory = try #require(ProcessInfo.processInfo.environment["SCREENSHOT_DIR"])
        try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let file = "\(name)-\(style == .dark ? "dark" : "light").png"
        try #require(image.pngData()).write(to: URL(filePath: directory).appending(path: file))
    }

    private func textField(in view: UIView) -> UITextView? {
        view as? UITextView ?? view.subviews.lazy.compactMap { textField(in: $0) }.first
    }
}
