//
//  GroupDetailView.swift
//  GrocerySync
//
//  Created by Codex on 1/5/26.
//

import SwiftUI

struct GroupDetailView: View {
    @EnvironmentObject private var store: GroceryStore
    let groupId: UUID

    var body: some View {
        if let group = store.groups.first(where: { $0.id == groupId }) {
            GroceryListView(group: group)
        } else {
            ContentUnavailableView("This group isn't available", systemImage: "cart")
        }
    }
}

private struct GroceryListView: View {
    @EnvironmentObject private var store: GroceryStore
    let group: GroceryGroup

    @State private var newItemName = ""
    @FocusState private var isAddFieldFocused: Bool

    private var shopper: UUID? { group.activeShopper() }
    private var isShopping: Bool { shopper == store.userId }
    private var toGet: [GroceryItem] { group.items.filter { !$0.isChecked } }
    private var inCart: [GroceryItem] { group.items.filter(\.isChecked) }

    var body: some View {
        let newItemIds = group.newItemIds()

        List {
            SyncProblemRow()
            shoppingSection

            Section("To get") {
                HStack {
                    TextField("Add item", text: $newItemName)
                        .focused($isAddFieldFocused)
                        .submitLabel(.done)
                        .onSubmit(addItem)
                    Button("Add", action: addItem)
                        .disabled(trimmedName.isEmpty)
                }

                if toGet.isEmpty {
                    Text(inCart.isEmpty ? "Nothing on the list yet." : "Got everything!")
                        .foregroundStyle(.secondary)
                }

                ForEach(toGet) { row(for: $0, isNew: newItemIds.contains($0.id)) }
                    .onDelete { offsets in store.delete(offsets.map { toGet[$0] }, from: group.id) }
            }

            if !inCart.isEmpty {
                Section {
                    ForEach(inCart) { row(for: $0, isNew: newItemIds.contains($0.id)) }
                        .onDelete { offsets in store.delete(offsets.map { inCart[$0] }, from: group.id) }
                    Button("Clear checked items", role: .destructive) { store.delete(inCart, from: group.id) }
                } header: {
                    Text("In the cart")
                }
            }

            Section {
                ShareLink(item: "Join \"\(group.name)\" on GrocerySync with this code: \(group.inviteCode)") {
                    Label("Share invite code", systemImage: "person.badge.plus")
                }
            } header: {
                Text("Invite")
            } footer: {
                Text("Code: \(group.inviteCode). In this group: \(group.members.map(\.profile.name).sorted().formatted()).")
            }
        }
        .navigationTitle(group.name)
        // Buzz the shopper's phone when someone adds to the list mid-trip.
        .sensoryFeedback(trigger: newItemIds) { old, new in
            isShopping && !new.subtracting(old).isEmpty ? .success : nil
        }
    }

    private var shoppingSection: some View {
        Section {
            if let shopper, !isShopping {
                Label {
                    VStack(alignment: .leading) {
                        Text("\(group.memberName(shopper) ?? "Someone") is at the store")
                            .font(.headline)
                        Text("Add anything you need now.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: "cart.fill")
                        .foregroundStyle(.green)
                }
            } else if isShopping {
                Label("You're at the store", systemImage: "cart.fill")
                    .font(.headline)
                Button("I'm done shopping") {
                    store.endTrip(in: group.id)
                }
            } else {
                Button {
                    store.startTrip(in: group.id)
                } label: {
                    Label("I'm at the store", systemImage: "cart")
                }
            }
        }
    }

    private func row(for item: GroceryItem, isNew: Bool) -> some View {
        Button {
            store.toggle(item)
        } label: {
            HStack {
                Image(systemName: item.isChecked ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(item.isChecked ? .green : .secondary)
                VStack(alignment: .leading) {
                    Text(item.name)
                        .strikethrough(item.isChecked)
                    if item.createdBy != store.userId, let addedBy = group.memberName(item.createdBy) {
                        Text("Added by \(addedBy)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if isNew {
                    Text("New")
                        .font(.caption.bold())
                        .foregroundStyle(.orange)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var trimmedName: String {
        newItemName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func addItem() {
        guard !trimmedName.isEmpty else { return }
        // The server refuses names longer than this.
        store.addItem(named: String(trimmedName.prefix(200)), to: group.id)
        newItemName = ""
        isAddFieldFocused = true
    }
}

/// Says so when the list on screen may be out of date.
struct SyncProblemRow: View {
    @EnvironmentObject private var store: GroceryStore

    var body: some View {
        if let problem = store.syncProblem {
            Label(problem, systemImage: "wifi.exclamationmark")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}
