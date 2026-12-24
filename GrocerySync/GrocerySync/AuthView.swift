//
//  AuthView.swift
//  GrocerySync
//
//  Created by Codex on 1/5/26.
//

import SwiftUI

struct AuthView: View {
    @EnvironmentObject private var session: SessionStore
    @State private var name = ""
    @State private var email = ""
    @State private var password = ""
    @State private var isSignUp = false
    @State private var errorMessage: String?
    @State private var notice: String?
    @State private var isLoading = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Text(isSignUp ? "Create an account" : "Welcome back")
                    .font(.title2)
                    .fontWeight(.semibold)

                VStack(spacing: 12) {
                    if isSignUp {
                        TextField("Your name", text: $name)
                            .textContentType(.givenName)
                            .textFieldStyle(.roundedBorder)
                    }

                    TextField("Email", text: $email)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textContentType(.emailAddress)
                        .keyboardType(.emailAddress)
                        .textFieldStyle(.roundedBorder)

                    SecureField("Password", text: $password)
                        .textContentType(isSignUp ? .newPassword : .password)
                        .textFieldStyle(.roundedBorder)
                }

                if let errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                        .font(.footnote)
                        .multilineTextAlignment(.center)
                }

                if let notice {
                    Text(notice)
                        .font(.footnote)
                        .multilineTextAlignment(.center)
                }

                Button {
                    Task {
                        await submit()
                    }
                } label: {
                    if isLoading {
                        ProgressView()
                    } else {
                        Text(isSignUp ? "Sign up" : "Sign in")
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(isLoading || email.isEmpty || password.isEmpty || (isSignUp && trimmedName.isEmpty))

                Button {
                    isSignUp.toggle()
                    errorMessage = nil
                    notice = nil
                } label: {
                    Text(isSignUp ? "Already have an account? Sign in" : "Need an account? Sign up")
                        .font(.footnote)
                }
            }
            .padding()
            .navigationTitle("GrocerySync")
        }
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func submit() async {
        errorMessage = nil
        notice = nil
        isLoading = true
        defer { isLoading = false }

        do {
            if isSignUp {
                let isSignedIn = try await session.signUp(name: trimmedName, email: email, password: password)
                if !isSignedIn {
                    notice = "Check your email to confirm your account, then sign in."
                    isSignUp = false
                }
            } else {
                try await session.signIn(email: email, password: password)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

#Preview {
    AuthView()
        .environmentObject(SessionStore())
}
