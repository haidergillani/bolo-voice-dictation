import Foundation

/// Handles corrections said out loud:
///   "Let's meet Tuesday... no wait, Wednesday"  -> "Let's meet Wednesday"
///   "Send it to John, sorry, Jane"             -> "Send it to Jane"
///   "at 3, no, at 4"                            -> "at 4"
///   "Let's do lunch. Scratch that. Dinner."     -> "Dinner."
public enum SelfCorrection {
    enum Strength { case strong, weak, scratch }

    struct Marker {
        let words: [String]
        let strength: Strength
        var afterPause = true
    }

    // Longest first so "no wait" wins over "no".
    static let markers: [Marker] = [
        Marker(words: ["actually", "no", "wait"], strength: .strong),
        Marker(words: ["no", "no", "wait"], strength: .strong),
        Marker(words: ["no", "wait"], strength: .strong),
        Marker(words: ["wait", "no"], strength: .strong),
        Marker(words: ["no", "sorry"], strength: .strong),
        Marker(words: ["sorry", "no"], strength: .strong),
        Marker(words: ["actually", "no"], strength: .strong),
        Marker(words: ["or", "rather"], strength: .strong),
        Marker(words: ["i", "meant"], strength: .strong),
        Marker(words: ["scratch", "that"], strength: .scratch),
        Marker(words: ["delete", "that"], strength: .scratch),
        Marker(words: ["strike", "that"], strength: .scratch),
        Marker(words: ["i", "mean"], strength: .weak),
        Marker(words: ["sorry"], strength: .weak),
        Marker(words: ["no"], strength: .weak),
    ]

    public static func apply(_ text: String) -> String {
        var tokens = Tokens.split(text)
        var guardCount = 0
        var searchFrom = 0
        while guardCount < 12, let (start, marker) = findMarker(in: tokens, from: searchFrom) {
            guardCount += 1
            if let replaced = resolve(tokens: tokens, markerStart: start, marker: marker) {
                tokens = replaced
                searchFrom = 0
            } else {
                searchFrom = start + 1
            }
        }
        return Tidy.apply(Tokens.join(tokens))
    }

    static func findMarker(in tokens: [String], from: Int) -> (Int, Marker)? {
        guard from < tokens.count else { return nil }
        for i in from..<tokens.count where i > 0 {
            // A correction always follows a pause: a comma, dash, period or line break.
            let prev = tokens[i - 1]
            let afterPause = Tokens.endsClause(prev) || Tokens.isBreak(prev)
            for marker in markers {
                // Without a pause, only "no wait"-style markers count, and only for things
                // like days and times (checked in resolve): "meet tuesday no wait wednesday".
                if !afterPause && marker.strength != .strong { continue }
                // Weak markers ("sorry", "no", "I mean") only count right after a comma or dash,
                // never after a question ("Monday? No, Tuesday works better").
                if marker.strength == .weak, let last = prev.last, !(last == "," || last == "-" || last == "\u{2014}" || last == ";") {
                    continue
                }
                let n = marker.words.count
                guard i + n <= tokens.count else { continue }
                var ok = true
                for k in 0..<n {
                    let tok = tokens[i + k]
                    if Tokens.word(tok) != marker.words[k] { ok = false; break }
                    // Inner marker words may not end a sentence ("No. Wait." is fine though).
                    if k < n - 1, let last = tok.last, last == "?" { ok = false; break }
                }
                if ok { return (i, Marker(words: marker.words, strength: marker.strength, afterPause: afterPause)) }
            }
        }
        return nil
    }

    static func resolve(tokens: [String], markerStart: Int, marker: Marker) -> [String]? {
        let markerEnd = markerStart + marker.words.count  // first token after marker
        let before = Array(tokens[0..<markerStart])

        if marker.strength == .scratch {
            // Drop the sentence (or clause) the speaker wants gone.
            var cut = before.count
            // If the marker starts a sentence, scratch the previous sentence.
            var i = before.count - 1
            if i >= 0, Tokens.endsSentence(before[i]) { i -= 1 }
            while i >= 0, !Tokens.endsSentence(before[i]) { i -= 1 }
            cut = i + 1
            var after = Array(tokens[markerEnd...])
            after = dropLeadingPunctTokens(after)
            if let first = after.first { after[0] = stripLeadingPunct(first) }
            return Array(before[0..<cut]) + after
        }

        // Y: what the speaker meant, up to the end of the sentence.
        var rest = Array(tokens[markerEnd...])
        rest = dropLeadingPunctTokens(rest)
        guard !rest.isEmpty else { return nil }
        if let first = rest.first { rest[0] = stripLeadingPunct(first) }
        guard !rest[0].isEmpty else { return nil }
        var yEnd = 0
        while yEnd < rest.count, !Tokens.isBreak(rest[yEnd]) {
            yEnd += 1
            if Tokens.endsSentence(rest[yEnd - 1]) { break }
        }
        let y = Array(rest[0..<yEnd])
        let tail = Array(rest[yEnd...])
        guard !y.isEmpty else { return nil }

        // X: the words before the marker, back to the start of the previous sentence.
        var x = before
        if let last = x.last { x[x.count - 1] = Tokens.stripTrailingPunct(last) }
        while let last = x.last, last.isEmpty || Tokens.isBreak(last) { x.removeLast() }
        guard !x.isEmpty else { return nil }

        // Index where the current sentence of X starts.
        var sentenceStart = x.count - 1
        while sentenceStart > 0, !Tokens.endsSentence(x[sentenceStart - 1]) { sentenceStart -= 1 }

        let yFirstCore = Tokens.core(y[0])
        var replaceFrom: Int? = nil

        // 1) Same kind of thing: weekday for weekday, number for number, month for month.
        if let kind = Category.of(y[0]) {
            var j = x.count - 1
            let limit = max(0, x.count - 14)
            while j >= limit {
                if Category.of(x[j]) == kind { replaceFrom = j; break }
                j -= 1
            }
        }
        // Unpunctuated "no wait" is only trusted for a clear swap of the same kind of thing.
        if !marker.afterPause && replaceFrom == nil { return nil }

        // 2) Same anchor word: "at 3, no, at 4" / "to John, sorry, to Jane".
        if replaceFrom == nil, !yFirstCore.isEmpty, y.count >= 2,
           marker.strength == .strong || !notProper.contains(Tokens.word(y[0])) {
            var j = x.count - 1
            let limit = max(sentenceStart, x.count - 10)
            while j >= limit {
                if Tokens.core(x[j]) == yFirstCore { replaceFrom = j; break }
                j -= 1
            }
        }
        // 3) A name swap: "John, sorry, Jane".
        if replaceFrom == nil, y.count <= 2, isProperNoun(y[0]),
           x.count - sentenceStart >= y.count + 1 {
            var j = x.count - 1
            while j >= sentenceStart {
                if isProperNoun(x[j]) && j > sentenceStart { replaceFrom = j; break }
                j -= 1
            }
            if replaceFrom == nil { replaceFrom = x.count - y.count }
        }
        // 4) Strong markers ("no wait", "I meant"): replace as many words as were said.
        if replaceFrom == nil, marker.strength == .strong {
            let k = min(y.count, x.count - sentenceStart)
            guard k > 0 else { return nil }
            replaceFrom = x.count - k
        }

        guard let from = replaceFrom else { return nil }
        var yOut = y
        // Keep sentence-start capitalisation sensible.
        if from == sentenceStart { yOut[0] = Tokens.capitalizeFirst(yOut[0]) }
        else if !isProperNoun(yOut[0]) && Category.of(yOut[0]) == nil { yOut[0] = Tokens.lowercaseFirst(yOut[0]) }

        return Array(x[0..<from]) + yOut + tail
    }

    static func dropLeadingPunctTokens(_ tokens: [String]) -> [String] {
        var t = tokens
        while let first = t.first, Tokens.core(first).isEmpty, !Tokens.isBreak(first) { t.removeFirst() }
        return t
    }

    static func stripLeadingPunct(_ token: String) -> String {
        String(token.drop(while: { $0 == "," || $0 == ";" || $0 == ":" || $0 == "-" || $0 == "\u{2014}" || $0 == " " }))
    }

    static let notProper: Set<String> = [
        "i", "i'm", "i'll", "i've", "i'd", "the", "a", "an", "we", "you", "it", "it's", "that", "this",
        "they", "he", "she", "my", "our", "your", "no", "yes", "okay", "ok", "so", "and", "but", "or",
        "let's", "can", "could", "would", "will", "please", "thanks", "thank", "hi", "hey", "hello",
    ]

    static func isProperNoun(_ token: String) -> Bool {
        let p = Tokens.parts(token)
        guard let f = p.body.first, f.isUppercase else { return false }
        return !notProper.contains(p.body.lowercased()) && Category.of(token) == nil
    }
}

enum Category: Equatable {
    case weekday, month, number, timeOfDay, relativeDay

    static let weekdays: Set<String> = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday",
                                        "mondays", "tuesdays", "wednesdays", "thursdays", "fridays", "saturdays", "sundays"]
    static let months: Set<String> = ["january", "february", "march", "april", "june", "july", "august",
                                      "september", "october", "november", "december"]
    static let numbers: Set<String> = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten",
                                       "eleven", "twelve", "fifteen", "twenty", "thirty", "forty", "fifty", "hundred",
                                       "noon", "midnight", "half"]
    static let relative: Set<String> = ["today", "tomorrow", "tonight", "yesterday"]
    static let times: Set<String> = ["morning", "afternoon", "evening"]

    static func of(_ token: String) -> Category? {
        let c = Tokens.core(token)
        if c.isEmpty { return nil }
        if weekdays.contains(c) { return .weekday }
        if months.contains(c) { return .month }
        if relative.contains(c) { return .relativeDay }
        if times.contains(c) { return .timeOfDay }
        if numbers.contains(c) { return .number }
        // "3", "3pm", "4:30", "$20", "10%"
        if let f = c.first, f.isNumber { return .number }
        return nil
    }
}
