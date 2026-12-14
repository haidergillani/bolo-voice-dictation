import Foundation

/// How the text should read, picked from the app you're typing into.
public enum WritingStyle: String, Codable, CaseIterable, Identifiable {
    /// Slack, Messages, WhatsApp, Discord: relaxed, no stiff trailing period.
    case casual
    /// Most apps: clean sentences.
    case standard
    /// Mail, Outlook, Gmail: full sentences, greeting and sign-off on their own lines.
    case formal
    /// Code editors and terminals: cleaned up, but nothing added.
    case code

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .casual: return "Casual"
        case .standard: return "Standard"
        case .formal: return "Formal"
        case .code: return "Code"
        }
    }
}

/// Where the cursor is when you start talking.
public struct AppContext: Equatable {
    public var bundleID: String?
    public var appName: String?
    public var windowTitle: String?

    public init(bundleID: String? = nil, appName: String? = nil, windowTitle: String? = nil) {
        self.bundleID = bundleID
        self.appName = appName
        self.windowTitle = windowTitle
    }
}

public enum StyleResolver {
    static let casualApps: Set<String> = [
        "com.tinyspeck.slackmacgap", "com.apple.MobileSMS", "com.apple.iChat", "com.hnc.Discord",
        "net.whatsapp.WhatsApp", "desktop.WhatsApp", "ru.keepcoder.Telegram", "org.telegram.desktop",
        "com.facebook.archon", "com.facebook.archon.developerID", "org.whispersystems.signal-desktop",
        "com.microsoft.teams", "com.microsoft.teams2", "us.zoom.xos", "com.linear", "com.beeper.beeper-desktop",
        "jp.naver.line.mac", "com.viber.osx", "com.skype.skype",
    ]
    static let formalApps: Set<String> = [
        "com.apple.mail", "com.microsoft.Outlook", "com.readdle.smartemail-Mac", "com.superhuman.electron",
        "it.bloop.airmail2", "com.mimestream.Mimestream", "com.google.Gmail", "ch.protonmail.desktop",
        "com.canarymail.mac", "com.microsoft.Word", "com.apple.iWork.Pages", "com.hey.app.desktop",
    ]
    static let codeApps: Set<String> = [
        "com.apple.dt.Xcode", "com.microsoft.VSCode", "com.microsoft.VSCodeInsiders", "com.todesktop.230313mzl4w4u92",
        "dev.zed.Zed", "com.sublimetext.4", "com.sublimetext.3", "com.exafunction.windsurf", "com.apple.Terminal",
        "com.googlecode.iterm2", "dev.warp.Warp-Stable", "com.mitchellh.ghostty", "net.kovidgoyal.kitty",
        "io.alacritty", "com.github.wez.wezterm", "com.panic.Nova", "com.vscodium",
    ]
    static let browsers: Set<String> = [
        "com.google.Chrome", "com.google.Chrome.canary", "com.apple.Safari", "company.thebrowser.Browser",
        "org.mozilla.firefox", "com.brave.Browser", "com.microsoft.edgemac", "com.operasoftware.Opera",
        "com.vivaldi.Vivaldi", "app.zen-browser.zen", "company.thebrowser.dia", "com.openai.atlas",
    ]

    static let formalTitles = ["gmail", "outlook", "proton mail", "superhuman", "yahoo mail", "fastmail", "hey.com", "icloud mail", "compose mail", "new message - ", "google docs", "microsoft word"]
    static let casualTitles = ["slack", "whatsapp", "discord", "messenger", "telegram", "microsoft teams", "google chat", "instagram", "x.com", "/ x", "imessage", "signal"]
    static let codeTitles = ["github.dev", "codespaces", "replit", "codesandbox", "stackblitz", "colab"]

    public static func resolve(_ context: AppContext, overrides: [String: WritingStyle] = [:],
                               fallback: WritingStyle = .standard) -> WritingStyle {
        if let id = context.bundleID, let style = overrides[id] { return style }
        guard let id = context.bundleID else { return fallback }
        if casualApps.contains(id) { return .casual }
        if formalApps.contains(id) { return .formal }
        if codeApps.contains(id) || id.hasPrefix("com.jetbrains.") { return .code }
        if browsers.contains(id) || id.lowercased().contains("browser") {
            let title = (context.windowTitle ?? "").lowercased()
            if formalTitles.contains(where: title.contains) { return .formal }
            if casualTitles.contains(where: title.contains) { return .casual }
            if codeTitles.contains(where: title.contains) { return .code }
        }
        return fallback
    }
}

/// The last pass: capitals, sentence endings, and style.
public enum Finalizer {
    public static func apply(_ text: String, style: WritingStyle, casualLowercase: Bool = false) -> String {
        var t = Tidy.apply(text)
        guard !t.isEmpty else { return t }

        // "i" -> "I", "i'm" -> "I'm"
        t = Regex.replace(t, #"(?<![\p{L}\p{N}'’])i(?=(?:['’](?:m|ll|ve|d|s))?(?![\p{L}\p{N}]))"#, with: "I", caseInsensitive: false)

        // Days and (unambiguous) months are always capitalised.
        t = Regex.replace(t, #"\b(monday|tuesday|wednesday|thursday|friday|saturday|sunday|january|february|june|july|august|september|october|november|december)(s?)\b"#,
                          with: "\u{1}$1$2", caseInsensitive: false)
        t = capitalizeMarked(t)

        if style == .formal { t = formatEmail(t) }

        t = capitalizeSentences(t)

        let lines = t.components(separatedBy: "\n")
        let isList = lines.contains { Regex.matches($0, #"^(?:\d+\. |- )"#) }
        let sentenceCount = Regex.matchCount(t, #"[.!?](?:\s|$)"#)

        switch style {
        case .formal, .standard:
            let endsWithSignature = Regex.matches(t, #",\n[^\n]{1,40}$"#)
            if endsWithSignature { break }
            if !isList || !(lines.last.map { Regex.matches($0, #"^(?:\d+\. |- )"#) } ?? false) {
                t = ensureTerminalPunctuation(t)
            }
        case .casual:
            // One-liners in chat read better without a period.
            if sentenceCount <= 1, !t.contains("\n"), t.hasSuffix("."), !t.hasSuffix("..") {
                t.removeLast()
            }
            if casualLowercase, let first = t.first, first.isUppercase {
                let firstWord = t.prefix { !$0.isWhitespace }
                // Don't lowercase "I" or names/acronyms written in caps.
                if firstWord != "I", !firstWord.hasPrefix("I'"), firstWord.dropFirst().allSatisfy({ !$0.isUppercase }) {
                    t = Tokens.lowercaseFirst(t)
                }
            }
        case .code:
            if sentenceCount <= 1, !t.contains("\n"), t.hasSuffix("."), !t.hasSuffix("..") {
                t.removeLast()
            }
        }
        return t
    }

    /// Capitalises the letter after each \u{1} marker and removes the marker.
    static func capitalizeMarked(_ text: String) -> String {
        guard text.contains("\u{1}") else { return text }
        var out = ""
        var cap = false
        for ch in text {
            if ch == "\u{1}" { cap = true; continue }
            if cap { out += String(ch).uppercased(); cap = false } else { out.append(ch) }
        }
        return out
    }

    static func capitalizeSentences(_ text: String) -> String {
        var out = ""
        var capNext = true
        var chars = Array(text)
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if capNext, ch.isLetter {
                out.append(contentsOf: String(ch).uppercased())
                capNext = false
            } else {
                out.append(ch)
                if ch.isLetter || ch.isNumber { capNext = false }
            }
            if ch == "\n" { capNext = true }
            if ch == "." || ch == "!" || ch == "?" {
                // Only after a real sentence end ("e.g." and "3.5" don't count).
                let next = i + 1 < chars.count ? chars[i + 1] : " "
                let prevWord = String(out.dropLast().reversed().prefix { $0.isLetter || $0 == "." }.reversed())
                let isAbbrev = ["e.g", "i.e", "etc", "vs", "mr", "mrs", "ms", "dr", "st", "a.m", "p.m"]
                    .contains(prevWord.lowercased())
                if next.isWhitespace && !isAbbrev { capNext = true }
            }
            i += 1
        }
        chars.removeAll()
        return out
    }

    static func ensureTerminalPunctuation(_ text: String) -> String {
        guard let last = text.last else { return text }
        if last.isLetter || last.isNumber || last == ")" || last == "\u{201D}" || last == "\"" || last == "'" {
            if last == "\u{201D}" || last == "\"" { return text }
            return text + "."
        }
        return text
    }

    static let greetingWords: Set<String> = ["hi", "hello", "hey", "dear", "hiya", "greetings", "morning", "afternoon", "evening"]
    /// Words that usually start the body right after "Hi <name>".
    static let bodyStarters: Set<String> = [
        "thanks", "thank", "i", "i'm", "i've", "i'd", "i'll", "just", "hope", "can", "could", "quick", "wanted", "following",
        "it", "it's", "we", "we're", "how", "sorry", "great", "this", "please", "so", "here", "attached", "apologies",
        "happy", "good", "per", "as", "following", "hoping", "let", "let's", "are", "is", "do", "did", "would", "my", "our",
    ]

    /// "hi ena thanks for the deck" -> "Hi Ena,\n\nthanks for the deck"
    static func splitGreeting(_ text: String) -> String {
        let tokens = Tokens.split(text)
        guard tokens.count >= 5 else { return text }
        var i = 0
        if Tokens.word(tokens[0]) == "good", tokens.count > 1, ["morning", "afternoon", "evening"].contains(Tokens.word(tokens[1])) {
            i = 1
        } else if !greetingWords.contains(Tokens.word(tokens[0])) || Tokens.word(tokens[0]) == "morning" {
            return text
        }
        // Greeting ends at the first comma/colon/!/. within the next 3 words...
        var end: Int? = nil
        for j in i..<min(tokens.count, i + 4) {
            if let ch = tokens[j].last, ",:!.".contains(ch) { end = j; break }
        }
        // ...or after one name-like word when the next word clearly starts the body.
        if end == nil {
            let isStarter = { (k: Int) in k < tokens.count && bodyStarters.contains(Tokens.word(tokens[k])) }
            if isStarter(i + 2), !isStarter(i + 1) {
                end = i + 1
            } else if isStarter(i + 3), !isStarter(i + 1), !isStarter(i + 2) {
                end = i + 2  // "Dear Professor Smith I'm writing..."
            } else if bodyStarters.contains(Tokens.word(tokens[i + 1])) {
                end = i
            }
        }
        guard let e = end, tokens.count - (e + 1) >= 3 else { return text }
        let greeting = tokens[0...e].map { Tokens.capitalizeFirst(Tokens.stripTrailingPunct($0)) }.joined(separator: " ")
        return greeting + ",\n\n" + Tokens.join(Array(tokens[(e + 1)...]))
    }

    static let signoffs = #"\s*\b((?:best regards|kind regards|warm regards|regards|best wishes|many thanks|thanks so much|thanks again|thank you|thanks|cheers|best|sincerely|warmly|talk soon|all the best)),?\s+([\p{L}][\p{L}'’.-]*(?:\s+[\p{L}][\p{L}'’.-]*)?)\.?\s*$"#

    /// "hi ena thanks for..." -> "Hi Ena,\n\nThanks for..." and a sign-off on its own lines.
    static func formatEmail(_ text: String) -> String {
        var t = text
        if !t.contains("\n") { t = splitGreeting(t) }
        if let re = try? NSRegularExpression(pattern: signoffs, options: [.caseInsensitive]),
           let m = re.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)),
           let whole = Range(m.range, in: t), let s = Range(m.range(at: 1), in: t), let n = Range(m.range(at: 2), in: t) {
            let body = String(t[..<whole.lowerBound])
            let bodyWords = body.split(separator: " ").count
            let signoff = Tokens.capitalizeFirst(String(t[s]).lowercased())
            let name = String(t[n]).split(separator: " ").map { Tokens.capitalizeFirst(String($0)) }.joined(separator: " ")
            let b = body.trimmingCharacters(in: .whitespacesAndNewlines)
            // Only when the sign-off follows a finished sentence: "...the deck. Thanks, Sarah"
            if bodyWords >= 4, let end = b.last, end == "." || end == "!" || end == "?" {
                t = b + "\n\n" + signoff + ",\n" + name
            }
        }
        return t
    }
}

extension Regex {
    static func matchCount(_ text: String, _ pattern: String) -> Int {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return 0 }
        return re.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text))
    }
}
