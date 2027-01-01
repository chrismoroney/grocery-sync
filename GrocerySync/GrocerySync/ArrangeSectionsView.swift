//
//  ArrangeSectionsView.swift
//  GrocerySync
//

import SwiftUI

/// A sheet for dragging the sections into the order of someone's own store. Changes are saved right away.
struct ArrangeSectionsView: View {
    @AppStorage private var order: SectionOrder?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(groupId: UUID) {
        _order = SectionOrder.storage(for: groupId)
    }

    private var sections: [StoreSection] { order?.sections ?? StoreSection.allCases }

    var body: some View {
        NavigationStack {
            List {
                // Scrolls with the sections, to leave room for them with large text.
                VStack(spacing: 4) {
                    Text("Arrange sections")
                        .font(.title2.weight(.heavy))
                        .accessibilityAddTraits(.isHeader)
                    Text("Drag the sections into the order you walk through your store. "
                        + "This order is only for this phone. Nobody else in the group will see it.")
                        .font(.subheadline)
                        .foregroundStyle(Color.marketInkSoft)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

                Section {
                    ForEach(sections, id: \.self) { row(for: $0) }
                        .onMove { offsets, destination in
                            var moved = sections
                            moved.move(fromOffsets: offsets, toOffset: destination)
                            save(moved)
                        }
                }
                .listRowBackground(Color.marketCard)
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            // Shows the drag handles.
            .environment(\.editMode, .constant(.active))
            .safeAreaInset(edge: .bottom, spacing: 0) { standardOrderButton }
            .foregroundStyle(Color.marketInk)
            .background(Color.marketSky.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .fontDesign(.rounded)
    }

    private func row(for section: StoreSection) -> some View {
        let index = sections.firstIndex(of: section) ?? 0

        return Text(section.title)
            .font(.body.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
            .accessibilityValue("\(index + 1) of \(sections.count)")
            // Easier than dragging with VoiceOver.
            .accessibilityActions {
                if index > 0 {
                    Button("Move up") { move(section, to: index - 1) }
                    Button("Move to the top") { move(section, to: 0) }
                }
                if index < sections.count - 1 {
                    Button("Move down") { move(section, to: index + 1) }
                    Button("Move to the bottom") { move(section, to: sections.count - 1) }
                }
            }
    }

    private var standardOrderButton: some View {
        Button {
            withAnimation(reduceMotion ? nil : .snappy) { order = nil }
            announce("Sections are back in the standard order")
        } label: {
            Text("Use the standard order").frame(maxWidth: .infinity)
        }
        .buttonStyle(ChunkyButtonStyle())
        .disabled(order == nil)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.marketSky.ignoresSafeArea(edges: .bottom))
    }

    private func move(_ section: StoreSection, to index: Int) {
        var moved = sections.filter { $0 != section }
        moved.insert(section, at: index)
        withAnimation(reduceMotion ? nil : .snappy) { save(moved) }
        announce("\(section.title) moved to \(index + 1) of \(moved.count)")
    }

    private func save(_ moved: [StoreSection]) {
        // The standard order isn't saved, so it can still change in a later version.
        order = moved == StoreSection.allCases ? nil : SectionOrder(saved: moved)
    }

    private func announce(_ message: String) {
        AccessibilityNotification.Announcement(message).post()
    }
}
