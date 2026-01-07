//
//  InvitesView.swift
//  GrocerySync
//
//  Created by Codex on 1/5/26.
//

import SwiftUI
import FirebaseAuth

struct InvitesView: View {
    let user: User

    @StateObject private var viewModel = InvitesViewModel()
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            List {
                if viewModel.invites.isEmpty {
                    Text("No pending invites.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(viewModel.invites) { invite in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(invite.groupName)
                                .font(.headline)
                            Text("Invited to join as a member")
                                .font(.caption)
                                .foregroundStyle(.secondary)

                            HStack {
                                Button("Accept") {
                                    Task { await accept(invite) }
                                }
                                .buttonStyle(.borderedProminent)

                                Button("Decline") {
                                    Task { await decline(invite) }
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .navigationTitle("Invites")
            .alert("Error", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
            .onAppear {
                let email = user.email ?? ""
                viewModel.start(invitedEmail: email)
            }
            .onDisappear {
                viewModel.stop()
            }
        }
    }

    private func accept(_ invite: GroupInvite) async {
        do {
            try await FirestoreService.acceptInvite(invite: invite, user: user)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func decline(_ invite: GroupInvite) async {
        do {
            try await FirestoreService.declineInvite(invite: invite)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
