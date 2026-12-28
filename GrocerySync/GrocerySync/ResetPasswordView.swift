//
//  ResetPasswordView.swift
//  GrocerySync
//

import SwiftUI

struct ResetPasswordView: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.dismiss) private var dismiss
    @State private var email: String
    @State private var code = ""
    @State private var password = ""
    @State private var isCodeSent: Bool
    @State private var errorMessage: String?
    @State private var isLoading = false
    @State private var reset = PasswordReset()

    init(email: String, isCodeSent: Bool = false) {
        _email = State(initialValue: email)
        _isCodeSent = State(initialValue: isCodeSent)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    VStack(spacing: 4) {
                        Text(isCodeSent ? "Check your email" : "Forgot your password?")
                            .font(.title2.weight(.heavy))
                        Text(isCodeSent
                             ? "If \(trimmedEmail) has an account, a code is on its way. It might be in spam."
                             : "We'll email you a code to set a new one.")
                            .font(.subheadline)
                            .foregroundStyle(Color.marketInkSoft)
                            .multilineTextAlignment(.center)
                    }

                    if isCodeSent {
                        TextField("Code", text: $code, prompt: .marketPrompt("Code from the email"))
                            .textContentType(.oneTimeCode)
                            .keyboardType(.numberPad)
                            .marketField()
                        SecureField("New password", text: $password, prompt: .marketPrompt("New password"))
                            .textContentType(.newPassword)
                            .marketField()
                    } else {
                        TextField("Email", text: $email, prompt: .marketPrompt("Email"))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .textContentType(.emailAddress)
                            .keyboardType(.emailAddress)
                            .marketField()
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color.marketTomato)
                            .multilineTextAlignment(.center)
                    }

                    Button {
                        run(isCodeSent ? savePassword : sendCode)
                    } label: {
                        Text(isCodeSent ? "Save and sign in" : "Email me a code")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(ChunkyButtonStyle())
                    .disabled(isLoading || trimmedEmail.isEmpty || (isCodeSent && (trimmedCode.isEmpty || password.isEmpty)))

                    if isCodeSent {
                        Button("Send a new code") { run(sendCode) }
                            .font(.subheadline.weight(.bold))
                            .disabled(isLoading)
                    }
                }
                .foregroundStyle(Color.marketInk)
                .padding(.horizontal, 24)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.marketSky.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .fontDesign(.rounded)
    }

    private var trimmedEmail: String { email.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var trimmedCode: String { code.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func sendCode() async throws {
        try await reset.sendCode(to: trimmedEmail)
        code = ""
        isCodeSent = true
    }

    private func savePassword() async throws {
        try await reset.finish(email: trimmedEmail, code: trimmedCode, newPassword: password)
        try await session.signIn(email: trimmedEmail, password: password)
        dismiss()
    }

    private func run(_ step: @escaping () async throws -> Void) {
        Task {
            errorMessage = nil
            isLoading = true
            defer { isLoading = false }
            do {
                try await step()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
