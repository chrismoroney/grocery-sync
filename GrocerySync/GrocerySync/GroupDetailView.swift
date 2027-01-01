//
//  GroupDetailView.swift
//  GrocerySync
//
//  Created by Codex on 1/5/26.
//

import SwiftUI

struct GroupDetailView: View {
    @EnvironmentObject private var store: GroceryStore
    @Environment(\.dismiss) private var dismiss
    let groupId: UUID

    var body: some View {
        let group = store.groups.first { $0.id == groupId }

        Group {
            if let group {
                GroceryListView(group: group)
            } else {
                ContentUnavailableView("This stall isn't available", systemImage: "cart")
            }
        }
        // Goes back to the market after leaving, here or on another phone.
        .onChange(of: group == nil) { _, isGone in
            if isGone { dismiss() }
        }
    }
}

private struct GroceryListView: View {
    @EnvironmentObject private var store: GroceryStore
    let group: GroceryGroup

    /// Something that wasn't added because it's on the list already.
    private struct Duplicate: Equatable {
        /// New each time, so trying again points at the item again.
        let id = UUID()
        /// What was typed, in case it should be added anyway.
        let name: String
        let item: GroceryItem

        var message: String { "“\(item.name)” is already on the list" }
    }

    /// Says how adding several things went, if some were left out.
    private struct Notice: Equatable {
        let id = UUID()
        let message: String
    }

    @State private var newItemName = ""
    /// What is being asked about before adding several things.
    @State private var newItems: NewItems?
    @State private var notice: Notice?
    @State private var duplicate: Duplicate?
    @State private var highlightedItemId: UUID?
    @State private var isCelebrating = false
    @State private var prompt: GroceryRow.Prompt?
    @State private var isRenaming = false
    @State private var isArrangingSections = false
    @AppStorage private var sectionOrder: SectionOrder?
    @State private var isConfirmingLeave = false
    @State private var isLeaving = false
    @State private var memberToRemove: GroupMember?
    /// Why leaving or removing someone didn't work.
    @State private var memberError: String?
    @FocusState private var isAddFieldFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverOn

    init(group: GroceryGroup) {
        self.group = group
        _sectionOrder = SectionOrder.storage(for: group.id)
    }

    private var shopper: UUID? { group.activeShopper() }
    private var isShopping: Bool { shopper == store.userId }
    /// Questions from the shopper come first in their section, so they're harder to miss.
    private var toGet: [GroceryItem] {
        let left = group.items.filter { !$0.isChecked && group.outStatus(of: $0) != .skip }
        guard !isShopping else { return left }
        let waiting = group.waitingItemIds()
        return left.filter { waiting.contains($0.id) } + left.filter { !waiting.contains($0.id) }
    }
    private var skipped: [GroceryItem] { group.items.filter { group.outStatus(of: $0) == .skip } }
    private var inBasket: [GroceryItem] { group.items.filter(\.isChecked) }
    private var undoable: WaitingDelete? {
        store.waitingDelete?.groupId == group.id ? store.waitingDelete : nil
    }
    /// Goes away early if the item is checked off or deleted, here or on another phone.
    private var currentDuplicate: Duplicate? {
        duplicate.flatMap { shown in
            group.items.contains { $0.id == shown.item.id && !$0.isChecked } ? shown : nil
        }
    }

    var body: some View {
        ScrollViewReader { scroller in
            list.task(id: duplicate?.id) { await pointOutDuplicate(with: scroller) }
        }
    }

    @ViewBuilder private var list: some View {
        let newItemIds = group.newItemIds()
        let waitingItemIds = group.waitingItemIds()
        let answeredItemIds = Set(group.items.filter { [.swap, .skip].contains(group.outStatus(of: $0)) }.map(\.id))

        List {
            Group {
                SyncProblemRow()
                shoppingCard

                if !group.items.isEmpty {
                    BasketProgress(done: inBasket.count, total: inBasket.count + toGet.count)
                }

                if toGet.isEmpty {
                    emptyShelf
                }
            }
            .marketRow()

            ForEach(StoreSection.shelves(
                for: toGet, in: group, order: sectionOrder?.sections ?? StoreSection.allCases
            )) { shelf in
                Text(shelf.section.title)
                    .font(.subheadline.weight(.heavy))
                    .foregroundStyle(Color.marketInkSoft)
                    .padding(.top, 6)
                    .accessibilityAddTraits(.isHeader)
                    .marketRow()

                ForEach(shelf.items) { row(for: $0, isNew: newItemIds.contains($0.id)) }
                    .onDelete { offsets in store.delete(offsets.map { shelf.items[$0] }, from: group.id) }
                    .marketRow()
            }

            if !skipped.isEmpty {
                Text("Skipping this time")
                    .font(.headline.weight(.heavy))
                    .foregroundStyle(Color.marketInk)
                    .padding(.top, 10)
                    .marketRow()

                ForEach(skipped) { row(for: $0) }
                    .onDelete { offsets in store.delete(offsets.map { skipped[$0] }, from: group.id) }
                    .marketRow()
            }

            if !inBasket.isEmpty {
                HStack {
                    Text("In the basket")
                        .font(.headline.weight(.heavy))
                        .foregroundStyle(Color.marketInk)
                    Spacer()
                    Button("Empty basket") { store.delete(inBasket, from: group.id) }
                        .buttonStyle(.borderless)
                        .font(.subheadline.weight(.bold))
                }
                .padding(.top, 10)
                .marketRow()

                ForEach(inBasket) { row(for: $0) }
                    .onDelete { offsets in store.delete(offsets.map { inBasket[$0] }, from: group.id) }
                    .marketRow()
            }

            villagers
                .padding(.top, 14)
                .marketRow()

            arrangeButton
                .marketRow()

            HStack {
                renameButton
                leaveButton
            }
            .marketRow()
        }
        .listStyle(.plain)
        .scrollDismissesKeyboard(.interactively)
        .animation(reduceMotion ? nil : .bouncy(duration: 0.35), value: group.items)
        .safeAreaInset(edge: .bottom, spacing: 0) { addBar }
        .onChange(of: undoable) { _, delete in
            if let delete { announce("\(delete.message). Undo is above the add field.") }
        }
        // The bar goes away with the list, so there's nothing left to wait for.
        .onDisappear { store.sendWaitingDelete() }
        .marketScreen(title: group.name, awning: Village.awning(for: group.id))
        .overlay {
            if isCelebrating {
                StickerRain(stickers: inBasket.map { GroceryEmoji.emoji(for: $0.name) })
            }
        }
        .sheet(item: $prompt) { sheet(for: $0) }
        .sheet(isPresented: $isArrangingSections) { ArrangeSectionsView(groupId: group.id) }
        .sheet(isPresented: $isRenaming) {
            TextPromptView(
                title: "Rename this stall", hint: "Everyone in the group will see the new name.",
                placeholder: "e.g. Moroney Family", action: "Save name", initialText: group.name
            ) { try await store.renameGroup(group.id, to: String($0.prefix(100))) }
        }
        .alert("That didn't work", isPresented: Binding { memberError != nil } set: { _ in memberError = nil }) {
            Button("OK") {}
        } message: {
            Text(memberError ?? "")
        }
        .onChange(of: toGet.count) { _, left in
            if left == 0, !inBasket.isEmpty, !reduceMotion { isCelebrating = true }
        }
        .task(id: isCelebrating) {
            guard isCelebrating else { return }
            try? await Task.sleep(for: .seconds(2.8))
            isCelebrating = false
        }
        .sensoryFeedback(.impact(weight: .light), trigger: inBasket.count)
        // Buzz everyone else's when the bell rings.
        .sensoryFeedback(trigger: group.lastCallAt) { _, rang in
            rang != nil && !isShopping ? .warning : nil
        }
        // Buzz the shopper's phone when someone adds to the list mid-trip.
        .sensoryFeedback(trigger: newItemIds) { old, new in
            isShopping && !new.subtracting(old).isEmpty ? .success : nil
        }
        // Buzz everyone else's when something is out, and the shopper's when there's an answer.
        .sensoryFeedback(trigger: waitingItemIds) { old, new in
            !isShopping && !new.subtracting(old).isEmpty ? .warning : nil
        }
        .sensoryFeedback(trigger: answeredItemIds) { old, new in
            isShopping && !new.subtracting(old).isEmpty ? .success : nil
        }
    }

    @ViewBuilder private var shoppingCard: some View {
        if let lastCallAt = group.lastCallAt {
            // Notices when the countdown runs out.
            TimelineView(.periodic(from: lastCallAt, by: 1)) { _ in
                shoppingCard(lastCall: group.lastCall())
            }
        } else {
            shoppingCard(lastCall: nil)
        }
    }

    private func shoppingCard(lastCall: GroceryGroup.LastCall?) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                if let shopper {
                    VillagerBadge(userId: shopper)
                } else {
                    Text("🛒")
                        .font(.system(size: 30))
                        .accessibilityHidden(true)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(shoppingTitle(lastCall))
                        .font(.headline.weight(.heavy))
                        .foregroundStyle(Color.marketInk)
                    Text(shoppingHint(lastCall))
                        .font(.footnote)
                        .foregroundStyle(Color.marketInkSoft)
                }
                Spacer(minLength: 0)

                if isShopping {
                    Button("Done") { store.endTrip(in: group.id) }
                        .buttonStyle(ChunkyButtonStyle())
                } else if shopper == nil {
                    Button("I'm here") { store.startTrip(in: group.id) }
                        .buttonStyle(ChunkyButtonStyle())
                        .accessibilityLabel("I'm at the store")
                }
            }

            if case .ringing(let end) = lastCall {
                LastCallCountdown(end: end)
            } else if isShopping, lastCall == nil {
                Button {
                    store.ringLastCall(in: group.id)
                } label: {
                    Text("🔔 Ring last call").frame(maxWidth: .infinity)
                }
                .buttonStyle(ChunkyButtonStyle(kind: .mint))
                .accessibilityLabel("Ring last call")
                .accessibilityHint("Gives everyone five minutes to add anything else.")
            }
        }
        .padding(14)
        .marketCard()
    }

    private func shoppingTitle(_ lastCall: GroceryGroup.LastCall?) -> String {
        guard let shopper else { return "At the store?" }
        let name = group.memberName(shopper) ?? "Someone"
        switch lastCall {
        case .ringing: return isShopping ? "Last call!" : "Last call from \(name)!"
        case .over: return isShopping ? "Last call is over" : "\(name) is checking out"
        case nil: return isShopping ? "You're at the store" : "\(name) is at the store"
        }
    }

    private func shoppingHint(_ lastCall: GroceryGroup.LastCall?) -> String {
        guard shopper != nil else { return "Let everyone know so they can add things." }
        switch lastCall {
        case .ringing: return isShopping ? "Hang on for any final requests." : "Add anything you need before time's up."
        case .over: return isShopping ? "Time to check out!" : "New things may have to wait for next time."
        case nil: return isShopping ? "New things will pop up as people add them." : "Quick, add anything you need!"
        }
    }

    private var emptyShelf: some View {
        VStack(spacing: 8) {
            Image(.basketMascot)
                .resizable()
                .scaledToFit()
                .frame(width: 130)
                .accessibilityHidden(true)
            Text(inBasket.isEmpty ? "The shelves are bare" : "Got everything!")
                .font(.title3.weight(.heavy))
                .foregroundStyle(Color.marketInk)
            Text(inBasket.isEmpty ? "Add the first thing you need below." : "Nice shopping. Time to head home.")
                .font(.subheadline)
                .foregroundStyle(Color.marketInkSoft)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
    }

    private func row(for item: GroceryItem, isNew: Bool = false) -> some View {
        GroceryRow(item: item, group: group, isNew: isNew) { prompt = $0 }
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.marketTangerine, lineWidth: 4)
                    .opacity(highlightedItemId == item.id ? 1 : 0)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: highlightedItemId)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }

    @ViewBuilder private func sheet(for prompt: GroceryRow.Prompt) -> some View {
        switch prompt {
        case .note(let item):
            TextPromptView(
                title: item.name, hint: "Add a size, a brand, or how many. Clear it to remove the note.",
                placeholder: "e.g. 2 cartons, oat not almond", action: "Save note",
                initialText: item.note ?? "", allowsEmpty: true
            ) { store.setNote(String($0.prefix(200)), on: item) }
        case .swap(let item):
            TextPromptView(
                title: "Swap for \(item.name)", hint: "What should go in the basket instead?",
                placeholder: "e.g. Almond milk", action: "Send swap"
            ) { store.answer(item, swap: String($0.prefix(200))) }
        }
    }

    private var villagers: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Villagers")
                    .font(.headline.weight(.heavy))
                    .foregroundStyle(Color.marketInk)
                Spacer()
                if !removableMembers.isEmpty { removeMenu }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(group.members, id: \.userId) { member in
                        VStack(spacing: 4) {
                            VillagerBadge(userId: member.userId, size: 52)
                            Text(member.userId == store.userId ? "You" : member.profile.name)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Color.marketInk)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: 84)
                    }
                }
            }

            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Invite code")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.marketInkSoft)
                    Text(group.inviteCode)
                        .font(.system(.title3, design: .monospaced, weight: .heavy))
                        .foregroundStyle(Color.marketInk)
                        .textSelection(.enabled)
                }
                Spacer()
                ShareLink(item: "Join \"\(group.name)\" on GrocerySync with this code: \(group.inviteCode)") {
                    Text("Invite")
                }
                .buttonStyle(ChunkyButtonStyle())
            }
        }
        .padding(16)
        .marketCard()
    }

    private var removableMembers: [GroupMember] {
        group.ownerId == store.userId ? group.members.filter { $0.userId != store.userId } : []
    }

    private var removeMenu: some View {
        Menu {
            ForEach(removableMembers, id: \.userId) { member in
                Button("Remove \(member.profile.name)", systemImage: "person.badge.minus", role: .destructive) {
                    memberToRemove = member
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.body.weight(.heavy))
                .foregroundStyle(Color.marketInkSoft)
                .frame(width: 44, height: 30)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Remove someone")
        .confirmationDialog(
            "Remove \(memberToRemove?.profile.name ?? "them")?",
            isPresented: Binding { memberToRemove != nil } set: { if !$0 { memberToRemove = nil } },
            titleVisibility: .visible, presenting: memberToRemove
        ) { member in
            Button("Remove", role: .destructive) {
                Task { await remove(member) }
            }
        } message: { _ in
            Text("They won't see this list any more. The invite code changes too, so the old one stops working.")
        }
    }

    private func remove(_ member: GroupMember) async {
        do {
            try await store.removeMember(member.userId, from: group.id)
        } catch {
            memberError = error.localizedDescription
        }
    }

    private var arrangeButton: some View {
        Button("Arrange sections") { isArrangingSections = true }
            .buttonStyle(.borderless)
            .font(.subheadline.weight(.bold))
            .frame(maxWidth: .infinity, minHeight: 44)
            .accessibilityHint("Puts the sections in the order you walk through your store.")
    }

    private var renameButton: some View {
        Button("Rename this stall") { isRenaming = true }
            .buttonStyle(.borderless)
            .font(.subheadline.weight(.bold))
            .frame(maxWidth: .infinity, minHeight: 44)
    }

    private var leaveButton: some View {
        Button(isLeaving ? "Leaving…" : "Leave this stall") { isConfirmingLeave = true }
            .buttonStyle(.borderless)
            .font(.subheadline.weight(.bold))
            .foregroundStyle(Color.marketTomato)
            .frame(maxWidth: .infinity, minHeight: 44)
            .disabled(isLeaving)
            .confirmationDialog("Leave \(group.name)?", isPresented: $isConfirmingLeave, titleVisibility: .visible) {
                Button("Leave", role: .destructive) {
                    Task { await leave() }
                }
            } message: {
                Text(group.members.count > 1
                    ? "You'll need the invite code to come back."
                    : "You're the last one here, so the stall and its list will be deleted.")
            }
    }

    private func leave() async {
        isLeaving = true
        defer { isLeaving = false }
        do {
            try await store.leaveGroup(group.id)
        } catch {
            memberError = error.localizedDescription
        }
    }

    /// Sits above the add field, and the list makes room for it.
    private func messageBar(_ message: String, button: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Text(message)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Color.marketInk)
                .lineLimit(2)
                .truncationMode(.middle)
            Spacer(minLength: 0)
            Button(button, action: action)
                .buttonStyle(ChunkyButtonStyle(kind: .mint))
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .padding(.vertical, 6)
        .marketCard()
        .padding(.horizontal, 16)
        .transition(.opacity)
    }

    private func announce(_ message: String) {
        var announcement = AttributedString(message)
        // Otherwise VoiceOver drops it when focus moves, such as off a deleted row.
        announcement.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(announcement).post()
    }

    /// Stays within thumb's reach while the list scrolls.
    private var addBar: some View {
        let usuals = isAddFieldFocused ? group.suggestedUsuals(matching: newItemName) : []

        return VStack(spacing: 10) {
            if let undoable {
                messageBar(undoable.message, button: "Undo") { store.undoDelete() }
            }
            if let currentDuplicate {
                messageBar(currentDuplicate.message, button: "Add anyway") {
                    store.addItem(named: currentDuplicate.name, to: group.id)
                    duplicate = nil
                }
            }
            if let notice {
                messageBar(notice.message, button: "OK") { self.notice = nil }
            }
            if !usuals.isEmpty { usualsShelf(usuals) }
            addField
        }
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(Color.marketWood.ignoresSafeArea(edges: .bottom))
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: usuals)
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: undoable)
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: currentDuplicate)
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: notice)
        .task(id: notice) {
            guard notice != nil else { return }
            try? await Task.sleep(for: .seconds(isVoiceOverOn ? 20 : 6))
            if !Task.isCancelled { notice = nil }
        }
        .alert(
            newItems?.question ?? "", isPresented: Binding { newItems != nil } set: { if !$0 { newItems = nil } },
            presenting: newItems
        ) { new in
            if !new.names.isEmpty {
                Button(new.names.count == 1 ? "Add 1 item" : "Add \(new.names.count) separately", action: addSeparately)
            }
            Button("Add as one item") { addOne(ItemSplitter.singleName(in: newItemName)) }
            Button("Cancel", role: .cancel) {}
        } message: { new in
            Text(new.details)
        }
    }

    /// One tap adds something the group buys a lot.
    private func usualsShelf(_ usuals: [Usual]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("The usuals")
                .font(.caption.weight(.heavy))
                .foregroundStyle(Color.marketCanvas)
                .padding(.horizontal, 16)
                .accessibilityAddTraits(.isHeader)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(usuals) { usual in
                        Button {
                            add(usual.name)
                        } label: {
                            HStack(spacing: 6) {
                                Text(GroceryEmoji.emoji(for: usual.name))
                                    .font(.system(size: 22))
                                Text(usual.name)
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(Color.marketInk)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: 220)
                            .fixedSize()
                            .padding(.horizontal, 12)
                            .frame(minHeight: 44)
                            .marketCard(cornerRadius: 14)
                        }
                        .buttonStyle(SquishButtonStyle())
                        .accessibilityLabel("Add \(usual.name)")
                        .contextMenu {
                            Button("Not a usual", systemImage: "trash", role: .destructive) {
                                store.forget(usual, in: group.id)
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private var addField: some View {
        HStack(spacing: 10) {
            // A field with a single line would turn the line breaks in a pasted list into spaces.
            TextField(
                "What do we need?", text: $newItemName, prompt: .marketPrompt("What do we need?"), axis: .vertical
            )
                .lineLimit(1...4)
                .focused($isAddFieldFocused)
                .submitLabel(.done)
                .onSubmit(addTyped)
                // The return key adds a line break here instead of submitting.
                .onChange(of: newItemName) { old, new in
                    guard let text = ItemSplitter.submittedText(from: old, to: new) else { return }
                    newItemName = text
                    addTyped()
                }
                .padding(.vertical, 10)
                .marketField()
            Button("Add", action: addTyped)
                .buttonStyle(ChunkyButtonStyle())
                .disabled(trimmedName.isEmpty)
        }
        .padding(.horizontal, 16)
    }

    private var trimmedName: String {
        newItemName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func addTyped() {
        let names = ItemSplitter.names(in: newItemName)
        if names.count > 1 {
            // The text stays in the field until there's an answer.
            newItems = group.newItems(from: names)
        } else if let name = names.first {
            addOne(name)
        } else {
            newItemName = ""
        }
    }

    private func addOne(_ name: String) {
        if add(name) { isAddFieldFocused = true }
    }

    private func addSeparately() {
        // The list may have changed since the question was asked.
        let new = group.newItems(from: ItemSplitter.names(in: newItemName))
        store.addItems(named: new.names, to: group.id)
        newItemName = new.leftover.joined(separator: "\n")
        duplicate = nil
        notice = new.skippedCount > 0 || !new.leftover.isEmpty ? Notice(message: new.result) : nil
        announce(new.result)
        isAddFieldFocused = true
    }

    /// Returns false if it's on the list already, and points that out instead.
    @discardableResult private func add(_ name: String) -> Bool {
        newItemName = ""
        notice = nil
        if let item = group.uncheckedItem(named: name) {
            duplicate = Duplicate(name: name, item: item)
            // The keyboard leaves too little room to see the item.
            isAddFieldFocused = false
            return false
        }
        duplicate = nil
        store.addItem(named: name, to: group.id)
        return true
    }

    private func pointOutDuplicate(with scroller: ScrollViewProxy) async {
        highlightedItemId = duplicate?.item.id
        guard let duplicate else { return }
        announce("\(duplicate.message). Add anyway is above the add field.")
        do {
            // The list gets taller as the keyboard goes away, which would throw off the scrolling.
            try await Task.sleep(for: .seconds(0.3))
            withAnimation(reduceMotion ? nil : .snappy) { scroller.scrollTo(duplicate.item.id, anchor: .center) }
            try await Task.sleep(for: .seconds(2.5))
            highlightedItemId = nil
            // Finding the button takes longer with VoiceOver.
            try await Task.sleep(for: .seconds(isVoiceOverOn ? 20 : 4))
            self.duplicate = nil
        } catch {
            // Something else was added, or the list was closed.
        }
    }
}

/// A little basket that travels along as the basket fills up.
private struct BasketProgress: View {
    let done: Int
    let total: Int

    var body: some View {
        HStack(spacing: 10) {
            GeometryReader { track in
                let cart: CGFloat = 30
                let travel = (track.size.width - cart) * CGFloat(done) / CGFloat(max(total, 1))

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.marketCard)
                    Capsule()
                        .fill(Color.marketLeaf)
                        .frame(width: travel + cart)
                    Text("🧺")
                        .font(.system(size: 22))
                        .frame(width: cart)
                        .offset(x: travel, y: -3)
                }
            }
            .frame(height: 18)

            Text("\(done) of \(total)")
                .font(.subheadline.weight(.heavy))
                .monospacedDigit()
                .foregroundStyle(Color.marketInk)
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(done) of \(total) in the basket")
    }
}

/// A swinging bell and the time left to add things.
private struct LastCallCountdown: View {
    let end: Date
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 10) {
            Text("🔔")
                .font(.system(size: 26))
                .phaseAnimator([-14.0, 14.0]) { bell, angle in
                    bell.rotationEffect(.degrees(reduceMotion ? 0 : angle), anchor: .top)
                } animation: { _ in
                    .easeInOut(duration: 0.35)
                }
                .accessibilityHidden(true)
            Text(timerInterval: end.addingTimeInterval(-GroceryGroup.lastCallDuration)...end, countsDown: true)
                .font(.title2.weight(.black))
                .monospacedDigit()
            Text("left to add things")
                .font(.subheadline.weight(.bold))
            Spacer(minLength: 0)
        }
        .foregroundStyle(Color.marketOnSun)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.marketSun, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Says so when the list on screen may be out of date.
struct SyncProblemRow: View {
    @EnvironmentObject private var store: GroceryStore

    var body: some View {
        if let problem = store.syncProblem {
            Label(problem, systemImage: "wifi.exclamationmark")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.marketInkSoft)
        }
    }
}
