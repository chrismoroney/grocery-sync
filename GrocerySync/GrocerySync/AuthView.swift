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
    @State private var isResettingPassword = false

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                VStack(spacing: 6) {
                    Image(.basketMascot)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 170)
                        .accessibilityHidden(true)
                    Text("GrocerySync")
                        .font(.largeTitle.weight(.black))
                    Text(isSignUp ? "Set up your spot at the market" : "Welcome back to the market")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.marketInkSoft)
                }

                VStack(spacing: 12) {
                    if isSignUp {
                        TextField("Your name", text: $name, prompt: .marketPrompt("Your name"))
                            .textContentType(.givenName)
                            .marketField()
                    }

                    TextField("Email", text: $email, prompt: .marketPrompt("Email"))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textContentType(.emailAddress)
                        .keyboardType(.emailAddress)
                        .marketField()

                    SecureField("Password", text: $password, prompt: .marketPrompt("Password"))
                        .textContentType(isSignUp ? .newPassword : .password)
                        .marketField()
                }

                if let errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(Color.marketTomato)
                        .font(.footnote.weight(.semibold))
                        .multilineTextAlignment(.center)
                }

                if let notice {
                    Text(notice)
                        .font(.footnote.weight(.semibold))
                        .multilineTextAlignment(.center)
                }

                Button {
                    Task {
                        await submit()
                    }
                } label: {
                    Group {
                        if isLoading {
                            ProgressView()
                        } else {
                            Text(isSignUp ? "Sign up" : "Sign in")
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(ChunkyButtonStyle())
                .disabled(isLoading || email.isEmpty || password.isEmpty || (isSignUp && trimmedName.isEmpty))

                Button {
                    isSignUp.toggle()
                    errorMessage = nil
                    notice = nil
                } label: {
                    Text(isSignUp ? "Already have an account? Sign in" : "Need an account? Sign up")
                        .font(.subheadline.weight(.bold))
                }

                if !isSignUp {
                    Button("Forgot password?") { isResettingPassword = true }
                        .font(.subheadline.weight(.bold))
                }
            }
            .foregroundStyle(Color.marketInk)
            .frame(maxWidth: 420)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 0) {
                Color.marketWood
                    .frame(height: 10)
                    .background(Color.marketWood.ignoresSafeArea(edges: .top))
                Awning()
                    .frame(height: 56)
            }
        }
        .background(Color.marketSky.ignoresSafeArea())
        .sheet(isPresented: $isResettingPassword) { ResetPasswordView(email: email) }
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
