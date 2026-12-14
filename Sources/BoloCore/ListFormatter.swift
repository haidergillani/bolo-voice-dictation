import Foundation

/// Turns spoken enumerations into real lists.
///
///   "I need three things: first, milk, second, eggs, and third, bread."
///   ->
///   I need three things:
///   1. Milk
///   2. Eggs
///   3. Bread
public enum ListFormatter {
    enum Kind { case numbered, bullets }

    struct Marker { let index: Int; let length: Int }

    static let ordinals: [String: Int] = [
        "first": 1, "firstly": 1, "second": 2, "secondly": 2, "third": 3, "thirdly": 3,
        "fourth": 4, "fourthly": 4, "fifth": 5, "sixth": 6, "seventh": 7, "eighth": 8, "ninth": 9, "tenth": 10,
    ]
    static let numberWords: [String: Int] = [
        "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10,
    ]
    static let listNouns: Set<String> = [
        "things", "items", "steps", "points", "reasons", "list", "agenda", "priorities", "options", "ideas",
        "questions", "tasks", "goals", "todos", "to-dos", "groceries", "updates", "takeaways", "notes",
    ]

    public static func apply(_ text: String) -> String {
        let tokens = Tokens.split(text)
        if let (markers, kind) = findList(tokens) {
            return build(tokens: tokens, markers: markers, kind: kind)
        }
        return text
    }

    // MARK: - Finding

    static func findList(_ tokens: [String]) -> ([Marker], Kind)? {
        if let m = sequence(tokens, matcher: digitMarker, needsBoundary: false), m.count >= 2 { return (m, .numbered) }
        if let m = sequence(tokens, matcher: numberWordMarker, needsBoundary: false), m.count >= 2 { return (m, .numbered) }
        if let m = sequence(tokens, matcher: ordinalMarker, needsBoundary: true) {
            let introWords = tokens[0..<m[0].index].map(Tokens.word)
            let introEndsColon = m[0].index > 0 && tokens[m[0].index - 1].hasSuffix(":")
            let introHasListNoun = introWords.contains(where: listNouns.contains)
            if m.count >= 3 || (m.count == 2 && (introEndsColon || introHasListNoun)) { return (m, .numbered) }
        }
        let bullets = bulletMarkers(tokens)
        if bullets.count >= 2 { return (bullets, .bullets) }
        return nil
    }

    /// Returns (number, token length) if a list marker starts at i.
    typealias Matcher = ([String], Int) -> (Int, Int)?

    static func digitMarker(_ t: [String], _ i: Int) -> (Int, Int)? {
        let tok = t[i]
        guard tok.count >= 2, let last = tok.last, last == "." || last == ")" else { return nil }
        guard let n = Int(tok.dropLast()), n >= 1, n <= 20 else { return nil }
        // Must be followed by a word.
        guard i + 1 < t.count, !Tokens.isBreak(t[i + 1]) else { return nil }
        return (n, 1)
    }

    static func numberWordMarker(_ t: [String], _ i: Int) -> (Int, Int)? {
        guard Tokens.word(t[i]) == "number", i + 1 < t.count, !Tokens.endsSentence(t[i]) else { return nil }
        let w = Tokens.word(t[i + 1])
        if let n = numberWords[w] ?? Int(w) { return (n, 2) }
        return nil
    }

    static func ordinalMarker(_ t: [String], _ i: Int) -> (Int, Int)? {
        let w = Tokens.word(t[i])
        guard let n = ordinals[w] else { return nil }
        // "first of all"
        if n == 1, i + 2 < t.count, Tokens.word(t[i + 1]) == "of", Tokens.word(t[i + 2]) == "all" { return (1, 3) }
        // "wait a second", "the first time": the next token must exist and the marker can't end a sentence.
        guard i + 1 < t.count, !Tokens.endsSentence(t[i]) else { return nil }
        return (n, 1)
    }

    static func atBoundary(_ t: [String], _ i: Int) -> Bool {
        if i == 0 { return true }
        let prev = t[i - 1]
        if Tokens.endsClause(prev) || Tokens.isBreak(prev) { return true }
        let w = Tokens.word(prev)
        if (w == "and" || w == "then"), i >= 2 {
            let pp = t[i - 2]
            return Tokens.endsClause(pp) || Tokens.word(pp) == "and"
        }
        return false
    }

    static func sequence(_ t: [String], matcher: Matcher, needsBoundary: Bool) -> [Marker]? {
        var expected = 1
        var markers: [Marker] = []
        var i = 0
        while i < t.count {
            if let (n, len) = matcher(t, i), n == expected, !needsBoundary || atBoundary(t, i) {
                markers.append(Marker(index: i, length: len))
                expected += 1
                i += len
                continue
            }
            // "..., and finally, ..." / "lastly" closes an ordinal list.
            if needsBoundary, expected >= 3, ["finally", "lastly"].contains(Tokens.word(t[i])), atBoundary(t, i),
               i + 1 < t.count {
                markers.append(Marker(index: i, length: 1))
                break
            }
            i += 1
        }
        return markers.isEmpty ? nil : markers
    }

    static func bulletMarkers(_ t: [String]) -> [Marker] {
        var markers: [Marker] = []
        var i = 0
        while i < t.count {
            let w = Tokens.word(t[i])
            let next = i + 1 < t.count ? Tokens.word(t[i + 1]) : ""
            if (w == "bullet" && next == "point") || (w == "next" && next == "bullet") {
                if i + 2 < t.count { markers.append(Marker(index: i, length: 2)) }
                i += 2
                continue
            }
            if w == "bullet", atBoundary(t, i), i + 1 < t.count {
                markers.append(Marker(index: i, length: 1))
            }
            i += 1
        }
        return markers
    }

    // MARK: - Building

    static let joiners: Set<String> = ["and", "then", "also", "plus"]

    static func build(tokens: [String], markers: [Marker], kind: Kind) -> String {
        var intro = Array(tokens[0..<markers[0].index])
        while let last = intro.last, joiners.contains(Tokens.word(last)) || Tokens.isBreak(last) { intro.removeLast() }
        if var last = intro.last {
            while let ch = last.last, ch == "," || ch == ";" || ch == "-" { last.removeLast() }
            if let ch = last.last, !(ch == ":" || ch == "." || ch == "!" || ch == "?") { last += ":" }
            intro[intro.count - 1] = last
        }

        var lines: [String] = []
        var trailing: [String] = []
        for (k, marker) in markers.enumerated() {
            let start = marker.index + marker.length
            let end = k + 1 < markers.count ? markers[k + 1].index : tokens.count
            guard start <= end else { continue }
            var item = Array(tokens[start..<end])
            if k == markers.count - 1 {
                // The last item runs to the end of its sentence; anything after is a new paragraph.
                if let stop = item.firstIndex(where: { Tokens.endsSentence($0) && !Tokens.isBreak($0) }) {
                    trailing = Array(item[(stop + 1)...])
                    item = Array(item[...stop])
                } else if let br = item.firstIndex(where: Tokens.isBreak) {
                    trailing = Array(item[br...])
                    item = Array(item[..<br])
                }
            }
            item = cleanItem(item)
            guard !item.isEmpty else { continue }
            let prefix = kind == .numbered ? "\(lines.count + 1). " : "- "
            lines.append(prefix + Tokens.join(item))
        }

        var out = ""
        if !intro.isEmpty { out = Tokens.join(intro) + "\n" }
        out += lines.joined(separator: "\n")
        while let first = trailing.first, Tokens.isBreak(first) { trailing.removeFirst() }
        if !trailing.isEmpty {
            out += "\n\n" + Tokens.join(trailing)
        }
        return out
    }

    static func cleanItem(_ tokens: [String]) -> [String] {
        var item = tokens.filter { !Tokens.isBreak($0) }
        while let first = item.first, Tokens.core(first).isEmpty { item.removeFirst() }
        if let first = item.first {
            item[0] = String(first.drop(while: { $0 == "," || $0 == ":" || $0 == "-" || $0 == ";" }))
        }
        // "first, is to ..." keeps "is"; but "first, the milk" is fine as is.
        while let last = item.last, joiners.contains(Tokens.word(last)) && Tokens.parts(last).trail.isEmpty
                || Tokens.core(last).isEmpty {
            item.removeLast()
        }
        if var last = item.last {
            while let ch = last.last, ch == "," || ch == ";" || ch == "." || ch == ":" { last.removeLast() }
            item[item.count - 1] = last
            // A trailing joiner that carried the comma: "eggs, and" -> "eggs"
            if joiners.contains(Tokens.word(last)), item.count > 1 {
                item.removeLast()
                if var l2 = item.last {
                    while let ch = l2.last, ch == "," || ch == ";" { l2.removeLast() }
                    item[item.count - 1] = l2
                }
            }
        }
        if !item.isEmpty { item[0] = Tokens.capitalizeFirst(item[0]) }
        return item
    }
}
