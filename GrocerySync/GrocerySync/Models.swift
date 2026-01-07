//
//  Models.swift
//  GrocerySync
//
//  Created by Codex on 1/5/26.
//

import Foundation
import FirebaseFirestore

private func firestoreDate(_ value: Any?) -> Date? {
    if let timestamp = value as? Timestamp {
        return timestamp.dateValue()
    }
    return value as? Date
}

struct UserGroup: Identifiable {
    var id: String?
    var groupName: String
    var role: String
    var joinedAt: Date

    init(id: String?, groupName: String, role: String, joinedAt: Date) {
        self.id = id
        self.groupName = groupName
        self.role = role
        self.joinedAt = joinedAt
    }

    init?(id: String?, data: [String: Any]) {
        guard
            let groupName = data["groupName"] as? String,
            let role = data["role"] as? String,
            let joinedAt = firestoreDate(data["joinedAt"])
        else {
            return nil
        }

        self.init(id: id, groupName: groupName, role: role, joinedAt: joinedAt)
    }
}

struct GroupInvite: Identifiable {
    var id: String?
    var groupId: String
    var groupName: String
    var invitedEmail: String
    var inviterId: String
    var status: String
    var createdAt: Date

    init(id: String?, groupId: String, groupName: String, invitedEmail: String, inviterId: String, status: String, createdAt: Date) {
        self.id = id
        self.groupId = groupId
        self.groupName = groupName
        self.invitedEmail = invitedEmail
        self.inviterId = inviterId
        self.status = status
        self.createdAt = createdAt
    }

    init?(id: String?, data: [String: Any]) {
        guard
            let groupId = data["groupId"] as? String,
            let groupName = data["groupName"] as? String,
            let invitedEmail = data["invitedEmail"] as? String,
            let inviterId = data["inviterId"] as? String,
            let status = data["status"] as? String,
            let createdAt = firestoreDate(data["createdAt"])
        else {
            return nil
        }

        self.init(
            id: id,
            groupId: groupId,
            groupName: groupName,
            invitedEmail: invitedEmail,
            inviterId: inviterId,
            status: status,
            createdAt: createdAt
        )
    }
}

struct GroupItem: Identifiable {
    var id: String?
    var name: String
    var isChecked: Bool
    var createdAt: Date
    var createdBy: String

    init(id: String?, name: String, isChecked: Bool, createdAt: Date, createdBy: String) {
        self.id = id
        self.name = name
        self.isChecked = isChecked
        self.createdAt = createdAt
        self.createdBy = createdBy
    }

    init?(id: String?, data: [String: Any]) {
        guard
            let name = data["name"] as? String,
            let isChecked = data["isChecked"] as? Bool,
            let createdAt = firestoreDate(data["createdAt"]),
            let createdBy = data["createdBy"] as? String
        else {
            return nil
        }

        self.init(id: id, name: name, isChecked: isChecked, createdAt: createdAt, createdBy: createdBy)
    }
}
