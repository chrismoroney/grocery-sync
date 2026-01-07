//
//  ViewModels.swift
//  GrocerySync
//
//  Created by Codex on 1/5/26.
//

import Foundation
import Combine
import FirebaseFirestore

@MainActor
final class UserGroupsViewModel: ObservableObject {
    @Published private(set) var groups: [UserGroup] = []
    private var listener: ListenerRegistration?

    func start(userId: String) {
        listener?.remove()
        listener = FirestoreService.db
            .collection("users")
            .document(userId)
            .collection("groups")
            .order(by: "joinedAt", descending: false)
            .addSnapshotListener { [weak self] snapshot, _ in
                let groups = snapshot?.documents.compactMap { document in
                    UserGroup(id: document.documentID, data: document.data())
                } ?? []
                self?.groups = groups
            }
    }

    func stop() {
        listener?.remove()
        listener = nil
    }

    deinit {
        listener?.remove()
    }
}

@MainActor
final class InvitesViewModel: ObservableObject {
    @Published private(set) var invites: [GroupInvite] = []
    private var listener: ListenerRegistration?

    func start(invitedEmail: String) {
        listener?.remove()
        listener = FirestoreService.db
            .collectionGroup("invites")
            .whereField("invitedEmail", isEqualTo: invitedEmail.lowercased())
            .whereField("status", isEqualTo: "pending")
            .order(by: "createdAt", descending: false)
            .addSnapshotListener { [weak self] snapshot, _ in
                let invites = snapshot?.documents.compactMap { document in
                    GroupInvite(id: document.documentID, data: document.data())
                } ?? []
                self?.invites = invites
            }
    }

    func stop() {
        listener?.remove()
        listener = nil
    }

    deinit {
        listener?.remove()
    }
}

@MainActor
final class GroupItemsViewModel: ObservableObject {
    @Published private(set) var items: [GroupItem] = []
    private var listener: ListenerRegistration?

    func start(groupId: String) {
        listener?.remove()
        listener = FirestoreService.db
            .collection("groups")
            .document(groupId)
            .collection("items")
            .order(by: "createdAt", descending: false)
            .addSnapshotListener { [weak self] snapshot, _ in
                let items = snapshot?.documents.compactMap { document in
                    GroupItem(id: document.documentID, data: document.data())
                } ?? []
                self?.items = items
            }
    }

    func stop() {
        listener?.remove()
        listener = nil
    }

    deinit {
        listener?.remove()
    }
}
