//
//  ItemSplitter.swift
//  GrocerySync
//

import Foundation

/// Turns what was typed or pasted in the add field into item names.
nonisolated enum ItemSplitter {
    /// The server refuses names longer than this.
    static let maximumNameLength = 200

    /// One name for each part between commas and line breaks, in the order typed.
    static func names(in text: String) -> [String] {
        lines(in: text).flatMap(parts).map(limited)
    }

    /// Everything as one name, for a name that has a comma in it.
    static func singleName(in text: String) -> String {
        let separators = CharacterSet.whitespaces.union(CharacterSet(charactersIn: ",，、"))
        let lines = lines(in: text).map { $0.trimmingCharacters(in: separators) }
        return limited(lines.filter { !$0.isEmpty }.joined(separator: ", "))
    }

    /// The text to submit if the change came from the return key, which adds a line break and
    /// may correct the word before it. Returns nil for typing and pasting.
    static func submittedText(from old: String, to new: String) -> String? {
        let before = Array(old), after = Array(new)
        let shorter = min(before.count, after.count)
        let start = (0..<shorter).first { before[$0] != after[$0] } ?? shorter
        let end = (0..<(shorter - start)).first {
            before[before.count - 1 - $0] != after[after.count - 1 - $0]
        } ?? shorter - start
        let removed = before[start..<(before.count - end)]
        let added = after[start..<(after.count - end)]

        guard !old.isEmpty, added.last?.isNewline == true, !added.dropLast().contains(where: \.isNewline),
              !removed.contains(where: \.isNewline)
        else { return nil }
        // A correction changes or finishes a word. Anything else was pasted.
        let isCorrection = !removed.isEmpty || (start > 0 && before[start - 1].isLetter)
        guard added.count == 1 || isCorrection else { return nil }
        return String(after[..<(after.count - end - 1)] + after[(after.count - end)...])
    }

    private static func lines(in text: String) -> [String] {
        // Bullets, dashes and checkboxes, then a list number, then perhaps a checkbox after it.
        // "1." needs a space or a letter next, so "1.5 l milk" keeps its quantity.
        let mark = #"(?:(?:[-–—−‐‑*•·‣⁃∙◦●○▪▫■□◻◼⬜☐☑☒✓✔✅]\x{FE0F}?|\[[ xX✓]?\]|\+(?=\s))\s*)*"#
        let number = #"(?:[0-9]{1,3}(?:\)|\.(?=\s|\p{L}|$))\s*)?"#
        return text.split(whereSeparator: \.isNewline).map { line in
            line.trimmingCharacters(in: .whitespaces)
                .replacingOccurrences(of: "^" + mark + number + mark, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
        }
    }

    private static func parts(of line: String) -> [String] {
        let characters = Array(line)
        var parts = [""]
        for (index, character) in characters.enumerated() {
            // The comma in "1,5 l milk" or "1,000 napkins" is part of the number.
            let isInNumber = character == "," && index > 0 && index + 1 < characters.count
                && characters[index - 1].isNumber && characters[index + 1].isNumber
            if ",，、".contains(character), !isInNumber {
                parts.append("")
            } else {
                parts[parts.count - 1].append(character)
            }
        }
        return parts.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    private static func limited(_ name: String) -> String {
        String(name.prefix(maximumNameLength))
    }
}

/// What adding several names at once would do.
nonisolated struct NewItems: Equatable, Sendable {
    /// How many can be added at a time.
    static let maximumCount = 50

    var names: [String] = []
    /// How many were left out because they are on the list, or came earlier in the same text.
    var skippedCount = 0
    /// What didn't fit.
    var leftover: [String] = []

    var question: String {
        switch names.count {
        case 0: "Already on the list"
        case 1: "Add 1 item?"
        default: "Add \(names.count) items?"
        }
    }

    var details: String {
        var sentences: [String] = []
        if names.isEmpty {
            sentences.append("There's nothing new to add separately.")
        } else if skippedCount > 0 {
            sentences.append("\(skippedCount) already on the list will be skipped.")
        }
        if !leftover.isEmpty {
            sentences.append("Only \(Self.maximumCount) fit at a time, so \(leftover.count) will stay in the add field.")
        }
        return sentences.joined(separator: " ")
    }

    var result: String {
        var result = "\(names.count) added"
        if skippedCount > 0 { result += ", \(skippedCount) skipped" }
        if !leftover.isEmpty { result += ", \(leftover.count) left in the add field" }
        return result
    }
}

extension GroceryGroup {
    /// Leaves out what is on the list already, and stops at the limit.
    nonisolated func newItems(from names: [String]) -> NewItems {
        var new = NewItems()
        for (index, name) in names.enumerated() {
            if new.names.count == NewItems.maximumCount {
                new.leftover = Array(names[index...])
                break
            }
            if uncheckedItem(named: name) != nil || new.names.contains(where: { Usual.isSameThing($0, name) }) {
                new.skippedCount += 1
            } else {
                new.names.append(name)
            }
        }
        return new
    }
}
