//
//  GroupListView.swift
//  GrocerySync
//
//  Created by Codex on 1/5/26.
//

import SwiftUI

struct GroupListView: View {
    private enum Prompt: Identifiable {
        case create, join
        var id: Self { self }
    }

    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var store: GroceryStore
    @State private var prompt: Prompt?

    var body: some View {
        NavigationStack {
            List {
                SyncProblemRow()

                if !store.hasLoaded {
                    if store.syncProblem == nil { ProgressView() }
                } else if store.groups.isEmpty {
                    Text("No groups yet. Create one, or join with a code from someone in your family.")
                        .foregroundStyle(.secondary)
                }

                ForEach(store.groups) { group in
                    NavigationLink(value: group.id) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(group.name)
                                .font(.headline)
                            Text(summary(of: group))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                Section {
                    Button("Create a group") { prompt = .create }
                    Button("Join with a code") { prompt = .join }
                }
            }
            .navigationTitle("Groups")
            .navigationDestination(for: UUID.self) { GroupDetailView(groupId: $0) }
            .refreshable { await store.sync() }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Sign out") {
                        Task { await session.signOut() }
                    }
                }
            }
            .sheet(item: $prompt) { prompt in
                switch prompt {
                case .create:
                    TextPromptView(
                        title: "New Group", placeholder: "e.g. Moroney Family", action: "Create",
                        submit: store.createGroup(named:)
                    )
                case .join:
                    TextPromptView(
                        title: "Join a Group", placeholder: "Invite code", action: "Join", isCode: true,
                        submit: store.joinGroup(code:)
                    )
                }
            }
        }
    }

    private func summary(of group: GroceryGroup) -> String {
        if let shopper = group.activeShopper() {
            return shopper == store.userId
                ? "You're at the store" : "\(group.memberName(shopper) ?? "Someone") is at the store"
        }
        let count = group.items.filter { !$0.isChecked }.count
        return count == 0 ? "Nothing to get" : "\(count) to get"
    }
}

/// A sheet that asks for one line of text and stays open if submitting fails.
private struct TextPromptView: View {
    let title: String
    let placeholder: String
    let action: String
    var isCode = false
    let submit: (String) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var errorMessage: String?
    @State private var isLoading = false

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(placeholder, text: $text)
                        .textInputAutocapitalization(isCode ? .characters : .words)
                        .autocorrectionDisabled(isCode)
                } footer: {
                    if let errorMessage {
                        Text(errorMessage).foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(action) {
                        Task { await run() }
                    }
                    .disabled(isLoading || trimmed.isEmpty)
                }
            }
        }
    }

    private func run() async {
        isLoading = true
        defer { isLoading = false }
        do {
            try await submit(trimmed)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
