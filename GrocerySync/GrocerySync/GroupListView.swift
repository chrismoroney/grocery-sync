//
//  GroupListView.swift
//  GrocerySync
//
//  Created by Codex on 1/5/26.
//

import SwiftUI

struct GroupListView: View {
    private enum Prompt: Identifiable {
        case create, join
        var id: Self { self }
    }

    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var store: GroceryStore
    @ObservedObject private var push = PushNotifications.shared
    @State private var prompt: Prompt?
    @State private var path: [UUID] = []

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(spacing: 18) {
                    SyncProblemRow()
                    if push.canOffer, !store.groups.isEmpty { notificationOffer }

                    if !store.hasLoaded {
                        if store.syncProblem == nil { ProgressView().padding(40) }
                    } else if store.groups.isEmpty {
                        emptyMarket
                    }

                    ForEach(store.groups) { group in
                        NavigationLink(value: group.id) {
                            // Keeps "last call" from lingering after it ends.
                            TimelineView(.everyMinute) { _ in
                                GroupStall(group: group, summary: summary(of: group))
                            }
                        }
                        .buttonStyle(SquishButtonStyle())
                    }

                    HStack(spacing: 12) {
                        Button { prompt = .create } label: {
                            Text("New stall").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(ChunkyButtonStyle())
                        Button { prompt = .join } label: {
                            Text("Join with code").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(ChunkyButtonStyle(kind: .card))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .marketScreen(title: "Your Market")
            .navigationDestination(for: UUID.self) { GroupDetailView(groupId: $0) }
            .refreshable { await store.sync() }
            .onChange(of: push.groupToOpen, initial: true) { _, groupId in
                guard let groupId else { return }
                path = [groupId]
                push.groupToOpen = nil
            }
            .toolbar {
                if #available(iOS 26.0, *) {
                    // Without this, a pale glass capsule hides the cream text.
                    ToolbarItem(placement: .topBarTrailing) { signOutButton }
                        .sharedBackgroundVisibility(.hidden)
                } else {
                    ToolbarItem(placement: .topBarTrailing) { signOutButton }
                }
            }
            .sheet(item: $prompt) { prompt in
                switch prompt {
                case .create:
                    TextPromptView(
                        title: "Open a new stall", hint: "One shared list for your family or group.",
                        placeholder: "e.g. Moroney Family", action: "Open stall",
                        submit: store.createGroup(named:)
                    )
                case .join:
                    TextPromptView(
                        title: "Join a stall", hint: "Ask someone in the group for their invite code.",
                        placeholder: "Invite code", action: "Join", isCode: true,
                        submit: store.joinGroup(code:)
                    )
                }
            }
        }
    }

    private var notificationOffer: some View {
        HStack(spacing: 12) {
            Text("🔔")
                .font(.system(size: 28))
                .accessibilityHidden(true)
            Text("Hear when someone's at the store")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Color.marketInk)
            Spacer(minLength: 0)
            Button("Turn on") {
                Task { await push.turnOn() }
            }
            .buttonStyle(ChunkyButtonStyle())
        }
        .padding(14)
        .marketCard()
    }

    private var signOutButton: some View {
        Button {
            Task { await session.signOut() }
        } label: {
            Text("Sign out")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Color.marketCanvas)
        }
    }

    private var emptyMarket: some View {
        VStack(spacing: 10) {
            Image(.basketMascot)
                .resizable()
                .scaledToFit()
                .frame(width: 150)
                .accessibilityHidden(true)
            Text("Your market is empty")
                .font(.title3.weight(.heavy))
            Text("Open a stall for your family, or join one with their code.")
                .font(.subheadline)
                .foregroundStyle(Color.marketInkSoft)
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(Color.marketInk)
        .padding(.vertical, 28)
    }

    private func summary(of group: GroceryGroup) -> String {
        if let shopper = group.activeShopper() {
            if case .ringing = group.lastCall() {
                return shopper == store.userId
                    ? "Last call is ringing!" : "Last call from \(group.memberName(shopper) ?? "Someone")!"
            }
            return shopper == store.userId
                ? "You're at the store" : "\(group.memberName(shopper) ?? "Someone") is at the store"
        }
        let count = group.items.filter { !$0.isChecked }.count
        return count == 0 ? "Nothing to get" : "\(count) to get"
    }
}

/// A group drawn as a market stall, with what's on its list set out on the counter.
private struct GroupStall: View {
    let group: GroceryGroup
    let summary: String

    private var goods: [String] {
        var seen = Set<String>()
        return group.items
            .filter { !$0.isChecked }
            .map { GroceryEmoji.emoji(for: $0.name) }
            .filter { seen.insert($0).inserted }
    }

    var body: some View {
        VStack(spacing: 0) {
            Awning(color: Village.awning(for: group.id), stripes: 9)
                .frame(height: 34)
                .zIndex(1)

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(group.name)
                        .font(.title3.weight(.heavy))
                        .foregroundStyle(Color.marketInk)
                    Text(summary)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.marketInkSoft)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if let shopper = group.activeShopper() {
                    VillagerBadge(userId: shopper, size: 46)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 10)

            if !goods.isEmpty {
                HStack(spacing: 8) {
                    ForEach(goods.prefix(7), id: \.self) { Text($0) }
                    Spacer(minLength: 0)
                }
                .font(.system(size: 26))
                .frame(minHeight: 34)
                .padding(.horizontal, 16)
                .accessibilityHidden(true)
            }

            Color.marketWood
                .frame(height: 14)
        }
        .background(Color.marketCard)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.marketCardEdge)
                .offset(y: 4)
        )
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// A sheet that asks for one line of text and stays open if submitting fails.
private struct TextPromptView: View {
    let title: String
    let hint: String
    let placeholder: String
    let action: String
    var isCode = false
    let submit: (String) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var errorMessage: String?
    @State private var isLoading = false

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
                .disabled(isLoading || trimmed.isEmpty)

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
