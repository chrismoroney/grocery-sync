//
//  MarketStyle.swift
//  GrocerySync
//
//  The look of the app: a cozy little market by day, a night market in dark mode.
//  Colors live in Assets.xcassets/Market.
//

import SwiftUI

// MARK: - Villagers and stalls

/// Everyone gets an animal, and every group an awning color. Both come from the id, so
/// they are the same on everybody's phone.
nonisolated enum Village {
    private static let animals = ["🐻", "🐰", "🦊", "🐸", "🐼", "🐨", "🐯", "🐷", "🐹", "🦉", "🐧", "🦦", "🐮", "🐱", "🐶", "🦔"]

    static func animal(for userId: UUID?) -> String {
        guard let userId else { return "🐾" }
        return animals[index(for: userId, count: animals.count)]
    }

    static func awning(for groupId: UUID) -> Color {
        let colors: [Color] = [.marketTomato, .marketBlueberry, .marketTangerine, .marketPlum, .marketLeaf]
        return colors[index(for: groupId, count: colors.count)]
    }

    private static func index(for id: UUID, count: Int) -> Int {
        id.uuidString.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFFFF } % count
    }
}

/// The striped, scalloped edge of a market stall.
struct Awning: View {
    var color: Color = .marketTomato
    var stripes = 11

    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<stripes, id: \.self) { index in
                UnevenRoundedRectangle(bottomLeadingRadius: 14, bottomTrailingRadius: 14)
                    .fill(index.isMultiple(of: 2) ? color : .marketCanvas)
            }
        }
        .compositingGroup()
        .shadow(color: .black.opacity(0.18), radius: 0, y: 3)
        .accessibilityHidden(true)
    }
}

struct VillagerBadge: View {
    let userId: UUID?
    var size: CGFloat = 44

    var body: some View {
        Text(Village.animal(for: userId))
            .font(.system(size: size * 0.6))
            .frame(width: size, height: size)
            .background(Color.marketSun.opacity(0.35), in: Circle())
            .overlay(Circle().strokeBorder(Color.marketSun, lineWidth: 2))
            .accessibilityHidden(true)
    }
}

// MARK: - Surfaces

/// A button with a thick edge that squishes down when pressed.
struct ChunkyButtonStyle: ButtonStyle {
    enum Kind {
        /// The main action.
        case sun
        /// A second choice on the background.
        case card
        /// A second choice on a card, where `card` would blend in.
        case mint
    }

    var kind: Kind = .sun
    @Environment(\.isEnabled) private var isEnabled

    private var face: Color {
        switch kind {
        case .sun: .marketSun
        case .card: .marketCard
        case .mint: .marketSky
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        let drop: CGFloat = 4

        configuration.label
            .font(.headline.weight(.heavy))
            .foregroundStyle(kind == .sun ? Color.marketOnSun : Color.marketInk)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .frame(minHeight: 46)
            .background(face, in: shape)
            .offset(y: configuration.isPressed ? drop : 0)
            .background(shape.fill(kind == .sun ? Color.marketSunEdge : Color.marketCardEdge).offset(y: drop))
            .padding(.bottom, drop)
            .compositingGroup()
            .opacity(isEnabled ? 1 : 0.55)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
            .contentShape(Rectangle())
    }
}

/// Shrinks a whole card slightly while it's pressed.
struct SquishButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

extension View {
    /// A paper card with a thick bottom edge.
    func marketCard(cornerRadius: CGFloat = 18) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return self
            .background(Color.marketCard, in: shape)
            .background(shape.fill(Color.marketCardEdge).offset(y: 3))
            .padding(.bottom, 3)
    }

    func marketField() -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return self
            .font(.body.weight(.semibold))
            .foregroundStyle(Color.marketInk)
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .background(Color.marketCard, in: shape)
            .overlay(shape.strokeBorder(Color.marketCardEdge, lineWidth: 2))
    }

    /// A list row that floats on the background instead of sitting in a table.
    func marketRow() -> some View {
        self
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
    }

    /// A wooden signboard with an awning hanging under it, over the market background.
    func marketScreen(title: String, awning: Color = .marketTomato) -> some View {
        self
            .scrollContentBackground(.hidden)
            .safeAreaInset(edge: .top, spacing: 8) {
                Awning(color: awning)
                    .frame(height: 30)
            }
            .background(Color.marketSky.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(title)
                        .font(.system(.title3, design: .rounded, weight: .heavy))
                        .foregroundStyle(Color.marketCanvas)
                        .lineLimit(1)
                }
            }
            .toolbarBackground(Color.marketWood, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
    }
}

extension Text {
    /// Field placeholders dark enough to read; the system's are too faint on these colors.
    static func marketPrompt(_ text: String) -> Text {
        Text(text).foregroundStyle(Color.marketInkSoft)
    }
}

// MARK: - Celebration

/// Stickers raining down once everything is in the basket.
struct StickerRain: View {
    private struct Piece: Identifiable {
        let id: Int
        let sticker: String
        let x = CGFloat.random(in: 0...1)
        let size = CGFloat.random(in: 22...38)
        let spin = Double.random(in: -260...260)
        let delay = Double.random(in: 0...0.7)
    }

    @State private var pieces: [Piece]
    @State private var hasFallen = false

    init(stickers: [String]) {
        let choices = stickers + ["⭐️", "🎉"]
        _pieces = State(initialValue: (0..<28).map { Piece(id: $0, sticker: choices[$0 % choices.count]) })
    }

    var body: some View {
        GeometryReader { space in
            ForEach(pieces) { piece in
                Text(piece.sticker)
                    .font(.system(size: piece.size))
                    .rotationEffect(.degrees(hasFallen ? piece.spin : 0))
                    .position(x: piece.x * space.size.width, y: hasFallen ? space.size.height + 60 : -60)
                    .animation(.easeIn(duration: 1.7).delay(piece.delay), value: hasFallen)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { hasFallen = true }
    }
}
