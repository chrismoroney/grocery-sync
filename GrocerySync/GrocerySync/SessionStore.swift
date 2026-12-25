//
//  SessionStore.swift
//  GrocerySync
//
//  Created by Codex on 1/5/26.
//

import Combine
import Foundation
import Supabase

@MainActor
final class SessionStore: ObservableObject {
    @Published private(set) var userId: UUID?
    @Published private(set) var isReady = false

    /// Follows sign-ins and sign-outs until cancelled.
    func run() async {
        for await (_, session) in Backend.client.auth.authStateChanges {
            userId = session?.user.id
            isReady = true
        }
    }

    func signIn(email: String, password: String) async throws {
        try await Backend.client.auth.signIn(email: email, password: password)
    }

    /// Returns false if the person has to confirm their email before signing in.
    func signUp(name: String, email: String, password: String) async throws -> Bool {
        let response = try await Backend.client.auth.signUp(
            email: email, password: password, data: ["name": .string(name)]
        )
        return response.session != nil
    }

    func signOut() async {
        await PushNotifications.shared.forgetThisPhone()
        // This phone is signed out even if the server can't be reached.
        try? await Backend.client.auth.signOut(scope: .local)
    }
}
