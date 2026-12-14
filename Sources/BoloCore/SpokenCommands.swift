import Foundation

/// "...see you there, press enter" -> text without the command, and a flag to hit Return.
public enum EnterCommand {
    static let pattern = #"[,.;:!?\s]*\b(?:and\s+)?(?:press|hit|push|tap)\s+(?:enter|return)(?:\s+key)?[.!,]*\s*$"#
    static let sendPattern = #"[,.;:!?\s]*\b(?:and\s+)?(?:send it|send that|send message)[.!]*\s*$"#

    public static func extract(_ text: String, sendPhraseEnabled: Bool = false) -> (text: String, pressEnter: Bool) {
        if Regex.matches(text, pattern) {
            return (Regex.replace(text, pattern, with: ""), true)
        }
        if sendPhraseEnabled, Regex.matches(text, sendPattern) {
            return (Regex.replace(text, sendPattern, with: ""), true)
        }
        return (text, false)
    }
}

/// "new line", "new paragraph", "question mark", "comma" and friends.
public enum SpokenPunctuation {
    struct Rule {
        let words: [String]
        let output: String
        /// Only convert when it can't be an ordinary word ("a period of time").
        let guarded: Bool
    }

    static let rules: [Rule] = [
        Rule(words: ["new", "paragraph"], output: "\n\n", guarded: false),
        Rule(words: ["next", "paragraph"], output: "\n\n", guarded: false),
        Rule(words: ["new", "line"], output: "\n", guarded: false),
        Rule(words: ["newline"], output: "\n", guarded: false),
        Rule(words: ["next", "line"], output: "\n", guarded: true),
        Rule(words: ["question", "mark"], output: "?", guarded: false),
        Rule(words: ["exclamation", "point"], output: "!", guarded: false),
        Rule(words: ["exclamation", "mark"], output: "!", guarded: false),
        Rule(words: ["full", "stop"], output: ".", guarded: true),
        Rule(words: ["semicolon"], output: ";", guarded: false),
        Rule(words: ["semi", "colon"], output: ";", guarded: false),
        Rule(words: ["open", "quote"], output: "\u{201C}", guarded: false),
        Rule(words: ["close", "quote"], output: "\u{201D}", guarded: false),
        Rule(words: ["end", "quote"], output: "\u{201D}", guarded: false),
        Rule(words: ["unquote"], output: "\u{201D}", guarded: false),
        Rule(words: ["open", "paren"], output: "(", guarded: false),
        Rule(words: ["open", "parenthesis"], output: "(", guarded: false),
        Rule(words: ["close", "paren"], output: ")", guarded: false),
        Rule(words: ["close", "parenthesis"], output: ")", guarded: false),
        Rule(words: ["period"], output: ".", guarded: true),
        Rule(words: ["comma"], output: ",", guarded: true),
        Rule(words: ["colon"], output: ":", guarded: true),
    ]

    /// Words that, right before "period"/"comma"/"colon", mean it's a normal noun.
    static let nounContext: Set<String> = [
        "a", "the", "this", "that", "each", "every", "one", "per", "trial", "grace", "time", "waiting",
        "free", "same", "short", "long", "first", "second", "last", "next", "holding", "notice", "review",
        "oxford", "serial", "inverted", "my", "your", "our", "his", "her", "their", "its", "sigmoid", "reporting",
        "transition", "probation", "cooling", "billing", "pay", "test", "testing", "rest", "colon",
    ]

    public static func apply(_ text: String) -> String {
        let tokens = Tokens.split(text)
        var out: [String] = []
        var i = 0
        outer: while i < tokens.count {
            for rule in rules {
                let n = rule.words.count
                guard i + n <= tokens.count else { continue }
                var ok = true
                for k in 0..<n where Tokens.word(tokens[i + k]) != rule.words[k] { ok = false; break }
                guard ok else { continue }
                // Inner words of a multi-word rule must not carry sentence punctuation.
                if n > 1, (0..<(n - 1)).contains(where: { Tokens.endsSentence(tokens[i + $0]) }) { continue }

                if rule.guarded {
                    let prev = out.last.map(Tokens.word) ?? ""
                    let atEnd = i + n == tokens.count
                    let nextToken = atEnd ? nil : tokens[i + n]
                    let nextIsCapital = nextToken.map { Tokens.parts($0).body.first?.isUppercase ?? false } ?? false
                    let nextIsBreak = nextToken.map(Tokens.isBreak) ?? false
                    if out.isEmpty || nounContext.contains(prev) { continue }
                    if let p = out.last, Tokens.endsClause(p) { continue }
                    if rule.output == "." || rule.output == "\n" {
                        guard atEnd || nextIsCapital || nextIsBreak else { continue }
                    }
                }
                emit(rule.output, into: &out)
                i += n
                continue outer
            }
            out.append(tokens[i])
            i += 1
        }
        return Tidy.apply(Tokens.join(out))
    }

    private static func emit(_ symbol: String, into out: inout [String]) {
        if symbol.hasPrefix("\n") {
            // Whisper often puts a comma or period right before "new line": keep a period, drop a comma.
            if let last = out.last, let ch = last.last, ch == "," || ch == ";" {
                out[out.count - 1] = String(last.dropLast())
            }
            out.append(symbol)
            return
        }
        if symbol == "\u{201C}" || symbol == "(" {
            out.append(symbol)
            return
        }
        guard let last = out.last, !Tokens.isBreak(last) else {
            if symbol == "\u{201D}" || symbol == ")" { out.append(symbol) }
            return
        }
        // Replace punctuation Whisper already added ("Tuesday, comma" -> "Tuesday,").
        var base = last
        while let ch = base.last, ch == "," || ch == "." || ch == ";" || ch == ":" || ch == "!" || ch == "?" {
            if symbol == "\u{201D}" || symbol == ")" { break }
            base.removeLast()
        }
        out[out.count - 1] = base + symbol
    }
}
