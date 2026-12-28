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
    @State private var isConfirmingDelete = false
    @State private var isDeleting = false
    @State private var deleteError: String?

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
                    ToolbarItem(placement: .topBarTrailing) { accountMenu }
                        .sharedBackgroundVisibility(.hidden)
                } else {
                    ToolbarItem(placement: .topBarTrailing) { accountMenu }
                }
            }
            .alert("That didn't work", isPresented: Binding { deleteError != nil } set: { _ in deleteError = nil }) {
                Button("OK") {}
            } message: {
                Text(deleteError ?? "")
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

    private var accountMenu: some View {
        Menu {
            Button("Sign out") {
                Task { await session.signOut() }
            }
            Button("Delete account", role: .destructive) { isConfirmingDelete = true }
        } label: {
            Text(isDeleting ? "Deleting…" : "Account")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Color.marketCanvas)
        }
        .disabled(isDeleting)
        .confirmationDialog("Delete your account?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
            Button("Delete account", role: .destructive) {
                Task { await deleteAccount() }
            }
        } message: {
            Text("""
                This can't be undone. You'll leave every stall, and any with nobody else in it will be deleted. \
                Things you added stay on shared lists, without your name.
                """)
        }
    }

    private func deleteAccount() async {
        isDeleting = true
        defer { isDeleting = false }
        do {
            try await store.deleteAccount()
            await session.signOut()
        } catch {
            deleteError = error.localizedDescription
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
            if shopper != store.userId, !group.waitingItemIds().isEmpty {
                return "\(group.memberName(shopper) ?? "Someone") has a question!"
            }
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
