//
//  GroupListView.swift
//  GrocerySync
//
//  Created by Codex on 1/5/26.
//

import SwiftUI
import FirebaseAuth

struct GroupListView: View {
    @EnvironmentObject private var session: SessionStore
    let user: User

    @StateObject private var viewModel = UserGroupsViewModel()
    @State private var showingCreate = false
    @State private var newGroupName = ""
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            List {
                if viewModel.groups.isEmpty {
                    Text("No groups yet. Create one to get started.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(viewModel.groups) { group in
                        NavigationLink {
                            if let groupId = group.id {
                                GroupDetailView(user: user, groupId: groupId, groupName: group.groupName, role: group.role)
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(group.groupName)
                                    .font(.headline)
                                Text(group.role.capitalized)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Groups")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showingCreate = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }

                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Sign out") {
                        do {
                            try session.signOut()
                        } catch {
                            errorMessage = error.localizedDescription
                        }
                    }
                }
            }
            .alert("Error", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
            .sheet(isPresented: $showingCreate) {
                NavigationStack {
                    Form {
                        Section("Group name") {
                            TextField("e.g. Moroney Family", text: $newGroupName)
                        }
                    }
                    .navigationTitle("New Group")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { showingCreate = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Create") {
                                Task { await createGroup() }
                            }
                            .disabled(newGroupName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                }
            }
            .onAppear {
                viewModel.start(userId: user.uid)
            }
            .onDisappear {
                viewModel.stop()
            }
        }
    }

    private func createGroup() async {
        let trimmed = newGroupName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        do {
            try await FirestoreService.createGroup(name: trimmed, user: user)
            newGroupName = ""
            showingCreate = false
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
