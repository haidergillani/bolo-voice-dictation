import Foundation

/// The words you actually use: names, product terms, jargon.
///
/// Murmur uses it twice: as a hint to Whisper before transcribing, and to fix
/// near-misses afterwards ("Enna" -> "Ena", "day young" -> "Dayoung").
public struct Vocabulary: Codable, Equatable {
    /// Words to spell exactly like this. "Ena", "Dayoung", "GitHub".
    public var terms: [String]
    /// Exact fixes, learned or typed in: heard (lowercased) -> written.
    public var replacements: [String: String]

    public init(terms: [String] = [], replacements: [String: String] = [:]) {
        self.terms = terms
        self.replacements = replacements
    }

    // MARK: - Editing

    public mutating func add(term: String) {
        let t = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        if let idx = terms.firstIndex(where: { $0.caseInsensitiveCompare(t) == .orderedSame }) {
            terms[idx] = t
        } else {
            terms.append(t)
        }
    }

    public mutating func remove(term: String) {
        terms.removeAll { $0.caseInsensitiveCompare(term) == .orderedSame }
        replacements = replacements.filter { $0.value.caseInsensitiveCompare(term) != .orderedSame }
    }

    public mutating func learn(_ correction: Correction) {
        add(term: correction.to)
        let key = correction.from.lowercased()
        if key != correction.to.lowercased() {
            replacements[key] = correction.to
        }
    }

    // MARK: - Whisper prompt

    /// A short, natural sentence containing the vocabulary. Whisper's prompt
    /// window is small (~224 tokens), so keep the most recent terms.
    public func whisperPrompt(maxTerms: Int = 40) -> String? {
        let recent = Array(terms.suffix(maxTerms))
        guard !recent.isEmpty else { return nil }
        return "Names and terms: " + recent.joined(separator: ", ") + "."
    }

    // MARK: - Fixing a transcript

    public func apply(to text: String) -> String {
        var t = applyReplacements(text)
        t = applyTerms(t)
        return t
    }

    func applyReplacements(_ text: String) -> String {
        var t = text
        // Longest phrases first so "day young" wins over "young".
        for (heard, written) in replacements.sorted(by: { $0.key.count > $1.key.count }) {
            let pattern = #"(?<![\p{L}\p{N}])"# + Regex.escape(heard).replacingOccurrences(of: "\\ ", with: #"[\s-]+"#)
                .replacingOccurrences(of: " ", with: #"[\s-]+"#) + #"(?![\p{L}\p{N}])"#
            t = Regex.replace(t, pattern, with: NSRegularExpression.escapedTemplate(for: written))
        }
        return t
    }

    func applyTerms(_ text: String) -> String {
        guard !terms.isEmpty else { return text }
        var tokens = Tokens.split(text)
        let prepared = terms.map { term -> (term: String, core: String, words: Int) in
            (term, Tokens.core(term), max(1, term.split(separator: " ").count))
        }.filter { !$0.core.isEmpty }
            .sorted { $0.core.count > $1.core.count }

        let exact = Set(prepared.map(\.core))
        var i = 0
        while i < tokens.count {
            if Tokens.isBreak(tokens[i]) { i += 1; continue }
            // Already one of your words ("Eva" when you have both Eva and Ena): leave it.
            if let body = Optional(Tokens.parts(tokens[i]).body), exact.contains(Tokens.core(body)),
               terms.contains(body) { i += 1; continue }
            var matched = false
            for p in prepared {
                // Try spans from term length + 1 down to 1 word.
                for span in stride(from: min(p.words + 1, 3), through: 1, by: -1) {
                    guard i + span <= tokens.count else { continue }
                    let window = Array(tokens[i..<(i + span)])
                    if window.contains(where: Tokens.isBreak) { continue }
                    // Inner words of a span can't end a sentence or clause.
                    if span > 1, window.dropLast().contains(where: { Tokens.endsClause($0) }) { continue }
                    let (core, possessive) = spanCore(window)
                    guard isMatch(candidate: core, window: window, term: p.core, termWords: p.words) else { continue }
                    let lead = Tokens.parts(window[0]).lead
                    var trail = Tokens.parts(window[window.count - 1]).trail
                    if possessive { trail = "'s" + trail }
                    let replacement = lead + p.term + trail
                    tokens.replaceSubrange(i..<(i + span), with: [replacement])
                    matched = true
                    break
                }
                if matched { break }
            }
            i += 1
        }
        return Tokens.join(tokens)
    }

    private func spanCore(_ window: [String]) -> (String, Bool) {
        var words = window.map { Tokens.parts($0).body }
        var possessive = false
        if var last = words.last {
            for suffix in ["'s", "\u{2019}s"] where last.lowercased().hasSuffix(suffix) {
                last = String(last.dropLast(suffix.count))
                possessive = true
            }
            words[words.count - 1] = last
        }
        return (Tokens.core(words.joined()), possessive)
    }

    private func isMatch(candidate: String, window: [String], term: String, termWords: Int) -> Bool {
        guard !candidate.isEmpty else { return false }
        if candidate == term {
            // Same letters: fix casing/spacing ("github" -> "GitHub", "day young" -> "Dayoung"),
            // unless it's already written exactly like that.
            return true
        }
        // Fuzzy matches only for words that aren't everyday English.
        if window.count == 1, CommonWords.set.contains(candidate) { return false }
        if window.count > 1, window.allSatisfy({ CommonWords.set.contains(Tokens.core($0)) }) && termWords == 1 {
            // "day you" should not become "Dayoung" unless it's very close.
            if editDistance(candidate, term) > 1 || term.count < 6 { return false }
        }
        // Don't merge words into a short term.
        if window.count > termWords && term.count < 6 { return false }
        let d = editDistance(candidate, term)
        let len = max(candidate.count, term.count)
        if len >= 9 { return d <= 2 }
        if len >= 5 { return d <= 1 && candidate.first == term.first }
        // Short names ("Enna" -> "Ena"): only when Whisper wrote it as a name.
        if len >= 3, window.count == 1, d <= 1, candidate.first == term.first,
           Tokens.parts(window[0]).body.first?.isUppercase == true {
            return true
        }
        return false
    }
}

/// One fix learned from watching you edit what Murmur typed.
public struct Correction: Equatable, Codable {
    public let from: String
    public let to: String
    public init(from: String, to: String) { self.from = from; self.to = to }
}

/// Compares what Murmur typed with what it looks like after you edited it.
public enum CorrectionLearner {
    public static func learn(inserted: String, edited: String) -> [Correction] {
        let a = Tokens.split(inserted).filter { !Tokens.isBreak($0) }
        let b = Tokens.split(edited).filter { !Tokens.isBreak($0) }
        guard !a.isEmpty, !b.isEmpty, a.count <= 400, b.count <= 400 else { return [] }

        let ops = diff(a, b)
        // If the person rewrote a lot, it's an edit, not a spelling fix.
        let changed = ops.filter { !$0.removed.isEmpty || !$0.added.isEmpty }
        guard !changed.isEmpty, changed.count <= 3 else { return [] }

        var out: [Correction] = []
        for op in changed {
            guard (1...2).contains(op.removed.count), op.added.count == 1 else { continue }
            let fromWords = op.removed.map { Tokens.parts($0).body }
            let to = Tokens.parts(op.added[0]).body
            let from = fromWords.joined(separator: " ")
            let fromCore = Tokens.core(fromWords.joined())
            let toCore = Tokens.core(to)
            guard toCore.count >= 2, !from.isEmpty else { continue }
            if fromCore == toCore {
                // Only a casing / spacing change: learn it if it's a name-like word.
                if from != to, to.first?.isUppercase == true || to.contains(where: \.isUppercase) {
                    out.append(Correction(from: from, to: to))
                }
                continue
            }
            // A spelling fix looks similar; a different word does not.
            let d = editDistance(fromCore, toCore)
            let len = max(fromCore.count, toCore.count)
            guard Double(d) <= Double(len) * 0.5, d <= 4 else { continue }
            // Teaching "the" -> "they" would be bad; only learn non-everyday target words.
            guard !CommonWords.set.contains(toCore) else { continue }
            out.append(Correction(from: from, to: to))
        }
        return out
    }

    struct Op { var removed: [String]; var added: [String] }

    /// Word-level LCS diff grouped into replace blocks.
    static func diff(_ aTokens: [String], _ bTokens: [String]) -> [Op] {
        // Compare words without their punctuation, but with their casing.
        let a = aTokens.map { Tokens.parts($0).body }, b = bTokens.map { Tokens.parts($0).body }
        let n = a.count, m = b.count
        var lcs = [[Int]](repeating: [Int](repeating: 0, count: m + 1), count: n + 1)
        for i in stride(from: n - 1, through: 0, by: -1) {
            for j in stride(from: m - 1, through: 0, by: -1) {
                lcs[i][j] = a[i] == b[j] ? lcs[i + 1][j + 1] + 1 : max(lcs[i + 1][j], lcs[i][j + 1])
            }
        }
        var ops: [Op] = []
        var cur = Op(removed: [], added: [])
        var i = 0, j = 0
        func flush() {
            if !cur.removed.isEmpty || !cur.added.isEmpty { ops.append(cur) }
            cur = Op(removed: [], added: [])
        }
        while i < n || j < m {
            if i < n, j < m, a[i] == b[j] {
                flush(); i += 1; j += 1
            } else if j < m, i == n || lcs[i][j + 1] >= lcs[i + 1][j] {
                cur.added.append(bTokens[j]); j += 1
            } else {
                cur.removed.append(aTokens[i]); i += 1
            }
        }
        flush()
        return ops
    }
}
