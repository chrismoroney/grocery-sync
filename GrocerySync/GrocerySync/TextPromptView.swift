//
//  TextPromptView.swift
//  GrocerySync
//

import SwiftUI

/// A sheet that asks for one line of text and stays open if submitting fails.
struct TextPromptView: View {
    let title: String
    let hint: String
    let placeholder: String
    let action: String
    var isCode = false
    var initialText = ""
    /// Lets the text be cleared.
    var allowsEmpty = false
    let submit: (String) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var errorMessage: String?
    @State private var isLoading = false
    @FocusState private var isFocused: Bool

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                VStack(spacing: 4) {
                    Text(title)
                        .font(.title2.weight(.heavy))
                    Text(hint)
                        .font(.subheadline)
                        .foregroundStyle(Color.marketInkSoft)
                        .multilineTextAlignment(.center)
                }

                TextField(placeholder, text: $text, prompt: .marketPrompt(placeholder))
                    .textInputAutocapitalization(isCode ? .characters : .words)
                    .autocorrectionDisabled(isCode)
                    .focused($isFocused)
                    .submitLabel(.done)
                    .marketField()

                if let errorMessage {
                    Text(errorMessage)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.marketTomato)
                }

                Button {
                    Task { await run() }
                } label: {
                    Text(action).frame(maxWidth: .infinity)
                }
                .buttonStyle(ChunkyButtonStyle())
                .disabled(isLoading || (trimmed.isEmpty && !allowsEmpty))

                Spacer(minLength: 0)
            }
            .foregroundStyle(Color.marketInk)
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity)
            .background(Color.marketSky.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .fontDesign(.rounded)
        .onAppear {
            text = initialText
            isFocused = true
        }
        .presentationDetents([.medium, .large])
    }

    private func run() async {
        isLoading = true
        defer { isLoading = false }
        do {
            try await submit(trimmed)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
