//
//  FirestoreService.swift
//  GrocerySync
//
//  Created by Codex on 1/5/26.
//

import Foundation
import FirebaseAuth
import FirebaseFirestore

enum FirestoreService {
    static let db = Firestore.firestore()

    static func ensureUserProfile(user: User) async throws {
        let ref = db.collection("users").document(user.uid)
        let data: [String: Any] = [
            "email": user.email ?? "",
            "createdAt": Timestamp(date: Date())
        ]
        try await ref.setData(data, merge: true)
    }

    static func createGroup(name: String, user: User) async throws {
        let groupRef = db.collection("groups").document()
        let userGroupRef = db.collection("users").document(user.uid).collection("groups").document(groupRef.documentID)
        let memberRef = groupRef.collection("members").document(user.uid)

        let batch = db.batch()
        batch.setData([
            "name": name,
            "createdBy": user.uid,
            "createdAt": Timestamp(date: Date())
        ], forDocument: groupRef)

        batch.setData([
            "groupName": name,
            "role": "admin",
            "joinedAt": Timestamp(date: Date())
        ], forDocument: userGroupRef)

        batch.setData([
            "role": "admin",
            "joinedAt": Timestamp(date: Date())
        ], forDocument: memberRef)

        try await batch.commit()
    }

    static func sendInvite(groupId: String, groupName: String, inviterId: String, invitedEmail: String) async throws {
        let inviteRef = db.collection("groups").document(groupId).collection("invites").document()
        try await inviteRef.setData([
            "groupId": groupId,
            "groupName": groupName,
            "invitedEmail": invitedEmail.lowercased(),
            "inviterId": inviterId,
            "status": "pending",
            "createdAt": Timestamp(date: Date())
        ])
    }

    static func acceptInvite(invite: GroupInvite, user: User) async throws {
        guard let inviteId = invite.id else { return }
        let inviteRef = db.collection("groups").document(invite.groupId).collection("invites").document(inviteId)
        let userGroupRef = db.collection("users").document(user.uid).collection("groups").document(invite.groupId)
        let memberRef = db.collection("groups").document(invite.groupId).collection("members").document(user.uid)

        let batch = db.batch()
        batch.updateData(["status": "accepted"], forDocument: inviteRef)

        batch.setData([
            "groupName": invite.groupName,
            "role": "member",
            "joinedAt": Timestamp(date: Date())
        ], forDocument: userGroupRef)

        batch.setData([
            "role": "member",
            "joinedAt": Timestamp(date: Date())
        ], forDocument: memberRef)

        try await batch.commit()
    }

    static func declineInvite(invite: GroupInvite) async throws {
        guard let inviteId = invite.id else { return }
        let inviteRef = db.collection("groups").document(invite.groupId).collection("invites").document(inviteId)
        try await inviteRef.updateData(["status": "declined"])
    }

    static func addItem(groupId: String, name: String, userId: String) async throws {
        let itemRef = db.collection("groups").document(groupId).collection("items").document()
        try await itemRef.setData([
            "name": name,
            "isChecked": false,
            "createdAt": Timestamp(date: Date()),
            "createdBy": userId
        ])
    }

    static func toggleItem(groupId: String, item: GroupItem) async throws {
        guard let itemId = item.id else { return }
        let itemRef = db.collection("groups").document(groupId).collection("items").document(itemId)
        try await itemRef.updateData(["isChecked": !item.isChecked])
    }
}
