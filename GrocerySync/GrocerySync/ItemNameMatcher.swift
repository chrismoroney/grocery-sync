//
//  ItemNameMatcher.swift
//  GrocerySync
//

import Foundation

/// Looks up what an item is from the whole words in its name.
nonisolated struct ItemNameMatcher<Value: Sendable>: Sendable {
    private let entries: [String: Value]
    private let longestEntry: Int

    /// Each value comes with its names, separated by commas.
    init(_ catalog: [(value: Value, names: String)]) {
        let pairs = catalog.flatMap { value, names in
            names.split(separator: ",").map { (Self.words(in: String($0)).joined(separator: " "), value) }
        }
        entries = Dictionary(pairs) { first, _ in first }
        longestEntry = entries.keys.map { $0.split(separator: " ").count }.max() ?? 0
    }

    /// The longest matching entry wins, so "peanut butter" isn't taken for butter.
    func match(_ name: String) -> Value? {
        let words = Self.words(in: name)
        let phrases = words.indices.flatMap { start in
            (start..<min(start + longestEntry, words.count)).map { words[start...$0].joined(separator: " ") }
        }
        return phrases
            .filter { entries[$0] != nil }
            .max { ($0.count, $0) < ($1.count, $1) }
            .flatMap { entries[$0] }
    }

    /// Lowercase singular words.
    private static func words(in text: String) -> [String] {
        text.lowercased().split { !$0.isLetter }.map { ItemWord.singular(String($0)) }
    }
}

/// Plurals of lowercase words.
nonisolated enum ItemWord {
    static func singular(_ word: String) -> String {
        guard word.count > 3, word.hasSuffix("s"), !word.hasSuffix("ss") else { return word }
        if word.hasSuffix("ies") { return word.dropLast(3) + "y" }
        if ["oes", "ches", "shes", "xes", "sses"].contains(where: word.hasSuffix) { return String(word.dropLast(2)) }
        return String(word.dropLast())
    }

    /// Whether two words differ at most by being plural.
    static func isSame(_ first: String, _ second: String) -> Bool {
        if singular(first) == singular(second) { return true }
        // "Cookies" comes from "cookie", but `singular` can't tell it from "cherries".
        let (short, long) = first.count < second.count ? (first, second) : (second, first)
        return short.count > 2 && !short.hasSuffix("s") && long == short + "s"
    }
}
