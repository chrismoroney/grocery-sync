//
//  PasswordReset.swift
//  GrocerySync
//

import Foundation
import Supabase

/// Changes a forgotten password with an emailed code. The code signs in a temporary
/// connection, so the app itself isn't signed in until the new password is saved.
@MainActor
final class PasswordReset {
    private let client = Backend.temporaryClient()
    private var isCodeAccepted = false
    private var savedPassword: String?

    func sendCode(to email: String) async throws {
        try await client.auth.resetPasswordForEmail(email)
        isCodeAccepted = false
    }

    /// Safe to call again after a failure: a code only works once, so finished steps are skipped.
    func finish(email: String, code: String, newPassword: String) async throws {
        if !isCodeAccepted {
            try await client.auth.verifyOTP(email: email, token: code, type: .recovery)
            isCodeAccepted = true
        }
        if savedPassword != newPassword {
            try await client.auth.update(user: UserAttributes(password: newPassword))
            savedPassword = newPassword
        }
    }
}
