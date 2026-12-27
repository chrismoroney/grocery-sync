//
//  GroceryRow.swift
//  GrocerySync
//

import SwiftUI

/// One thing on the list. Tapping it checks it off; the "…" menu has everything else.
struct GroceryRow: View {
    enum Prompt: Identifiable {
        case note(GroceryItem)
        case swap(GroceryItem)

        var id: String {
            switch self {
            case .note(let item): "note-\(item.id)"
            case .swap(let item): "swap-\(item.id)"
            }
        }
    }

    @EnvironmentObject private var store: GroceryStore
    let item: GroceryItem
    let group: GroceryGroup
    let isNew: Bool
    /// Asks for text. The list shows the sheet, because rows come and go.
    let ask: (Prompt) -> Void

    private var shopper: UUID? { group.activeShopper() }
    private var isShopping: Bool { shopper == store.userId }
    private var outStatus: GroceryItem.OutStatus? { group.outStatus(of: item) }
    private var swap: String? { outStatus == .swap ? item.swap : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Button { store.toggle(item) } label: { label }
                    .buttonStyle(SquishButtonStyle())
                    .accessibilityAddTraits(item.isChecked ? .isSelected : [])
                menu
            }
            if outStatus == .waiting, !isShopping {
                question
            }
        }
        .marketCard()
    }

    private var label: some View {
        HStack(spacing: 12) {
            Text(GroceryEmoji.emoji(for: swap ?? item.name))
                .font(.system(size: 28))
                .frame(width: 46, height: 46)
                .background(Color.marketSky, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .rotationEffect(.degrees(item.isChecked ? -8 : 0))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 1) {
                Text(swap ?? item.name)
                    .font(.body.weight(.bold))
                    .strikethrough(item.isChecked)
                    .foregroundStyle(item.isChecked || outStatus == .skip ? Color.marketInkSoft : Color.marketInk)
                if swap != nil {
                    Text("Instead of \(item.name)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.marketInkSoft)
                } else if let note = item.note {
                    // A note is about the original, so it would mislead next to a swap.
                    Text(note)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.marketInkSoft)
                }
                if outStatus == .waiting, isShopping {
                    Text("They're out. Asking everyone…")
                        .font(.caption.weight(.heavy))
                        .foregroundStyle(Color.marketTomato)
                }
                if item.createdBy != store.userId, let addedBy = group.memberName(item.createdBy) {
                    Text("\(Village.animal(for: item.createdBy)) \(addedBy)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.marketInkSoft)
                        .accessibilityLabel("Added by \(addedBy)")
                }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)

            if swap != nil, !item.isChecked {
                tag("Swap!")
            } else if isNew {
                tag("New!")
            }

            Image(systemName: item.isChecked ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(item.isChecked ? Color.marketLeaf : Color.marketInkSoft.opacity(0.6))
                .contentTransition(.symbolEffect(.replace))
                .accessibilityHidden(true)
        }
        .padding(.leading, 10)
        .padding(.vertical, 9)
        .contentShape(Rectangle())
    }

    private func tag(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.heavy))
            .foregroundStyle(Color.marketOnSun)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Color.marketSun, in: Capsule())
            .rotationEffect(.degrees(-6))
    }

    private var menu: some View {
        Menu {
            if isShopping, !item.isChecked {
                if outStatus == nil {
                    Button("They're out", systemImage: "questionmark.bubble") { store.setOut(item, true) }
                } else {
                    Button("Found it after all", systemImage: "checkmark") { store.setOut(item, false) }
                    if outStatus == .swap {
                        Button("They're out of that too", systemImage: "questionmark.bubble") {
                            store.setOut(item, true)
                        }
                    }
                    Button("Pick a swap", systemImage: "arrow.triangle.2.circlepath") { ask(.swap(item)) }
                    if outStatus != .skip {
                        Button("Skip it this time", systemImage: "forward") { store.answer(item, swap: nil) }
                    }
                }
                Divider()
            }
            Button(item.note == nil ? "Add a note" : "Edit note", systemImage: "pencil") { ask(.note(item)) }
            Button("Delete", systemImage: "trash", role: .destructive) { store.delete([item], from: group.id) }
        } label: {
            Image(systemName: "ellipsis")
                .font(.body.weight(.heavy))
                .foregroundStyle(Color.marketInkSoft)
                .frame(width: 44, height: 46)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("More for \(item.name)")
    }

    private var question: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("They're out! What should \(group.memberName(shopper) ?? "the shopper") do?")
                .font(.subheadline.weight(.heavy))
                .foregroundStyle(Color.marketInk)
            HStack(spacing: 10) {
                Button { ask(.swap(item)) } label: {
                    Text("Suggest a swap").frame(maxWidth: .infinity)
                }
                .buttonStyle(ChunkyButtonStyle())
                Button("Skip it") { store.answer(item, swap: nil) }
                    .buttonStyle(ChunkyButtonStyle(kind: .mint))
                    .accessibilityHint("Leaves it on the list for next time.")
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 2)
        .padding(.bottom, 12)
    }
}
