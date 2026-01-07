//
//  GroupDetailView.swift
//  GrocerySync
//
//  Created by Codex on 1/5/26.
//

import SwiftUI
import FirebaseAuth

struct GroupDetailView: View {
    let user: User
    let groupId: String
    let groupName: String
    let role: String

    @StateObject private var viewModel = GroupItemsViewModel()
    @State private var newItemName = ""
    @State private var inviteEmail = ""
    @State private var errorMessage: String?

    var body: some View {
        List {
            Section("Items") {
                if viewModel.items.isEmpty {
                    Text("No items yet. Add one below.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(viewModel.items) { item in
                        Button {
                            Task { await toggle(item: item) }
                        } label: {
                            HStack {
                                Image(systemName: item.isChecked ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(item.isChecked ? .green : .secondary)
                                Text(item.name)
                                    .strikethrough(item.isChecked)
                            }
                        }
                    }
                }

                HStack {
                    TextField("Add item", text: $newItemName)
                    Button("Add") {
                        Task { await addItem() }
                    }
                    .disabled(newItemName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }

            if role == "admin" {
                Section("Invite") {
                    TextField("Email address", text: $inviteEmail)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.emailAddress)

                    Button("Send Invite") {
                        Task { await sendInvite() }
                    }
                    .disabled(inviteEmail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .navigationTitle(groupName)
        .alert("Error", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
        .onAppear {
            viewModel.start(groupId: groupId)
        }
        .onDisappear {
            viewModel.stop()
        }
    }

    private func addItem() async {
        let trimmed = newItemName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        do {
            try await FirestoreService.addItem(groupId: groupId, name: trimmed, userId: user.uid)
            newItemName = ""
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func toggle(item: GroupItem) async {
        do {
            try await FirestoreService.toggleItem(groupId: groupId, item: item)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func sendInvite() async {
        let trimmed = inviteEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        do {
            try await FirestoreService.sendInvite(groupId: groupId, groupName: groupName, inviterId: user.uid, invitedEmail: trimmed)
            inviteEmail = ""
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
