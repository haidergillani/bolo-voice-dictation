import Foundation

/// Turns Urdu/Hindi speech that Whisper wrote in Devanagari or Urdu (Nastaliq) script into
/// Roman Urdu, the way people type it in chats: "आप कैसे हैं" → "ap kaise hain".
///
/// Bolo has Whisper write Urdu in Urdu script: on real recordings that is both more accurate and
/// about twice as fast as Devanagari. Urdu script leaves short vowels out, so `UrduScript` reads it
/// with a large word list. Devanagari, which Whisper sometimes switches to, is handled by rules.
public enum RomanUrdu {
    /// True if the text has any Devanagari or Arabic-script letters to convert.
    public static func needsRomanizing(_ text: String) -> Bool {
        text.unicodeScalars.contains { isDevanagari($0) || isArabicScript($0) }
    }

    /// Loads the word lists ahead of time so the first dictation isn't slowed down by it.
    public static func warmUp() { _ = UrduScript.romanize(["سلام"]) }

    public static func romanize(_ text: String) -> String {
        enum Piece { case urdu(String), other(String) }
        var pieces: [Piece] = []
        var word: [Unicode.Scalar] = []
        var wordIsArabic = false

        func add(_ s: String) {
            if case .other(let last)? = pieces.last { pieces[pieces.count - 1] = .other(last + s) } else { pieces.append(.other(s)) }
        }
        func flush() {
            guard !word.isEmpty else { return }
            if wordIsArabic {
                pieces.append(.urdu(String(String.UnicodeScalarView(word))))
            } else {
                add(Devanagari.romanize(word))
            }
            word.removeAll()
        }

        for s in text.unicodeScalars {
            if let p = punctuation[s] {
                flush()
                add(p)
            } else if isDevanagari(s) || isArabicScript(s) || s == "\u{200C}" || s == "\u{200D}" {
                let arabic = isArabicScript(s)
                if !word.isEmpty, (s != "\u{200C}" && s != "\u{200D}"), arabic != wordIsArabic { flush() }
                if word.isEmpty { wordIsArabic = arabic }
                word.append(s)
            } else {
                flush()
                add(String(Character(s)))
            }
        }
        flush()

        // Urdu words are converted a phrase at a time: some can only be read from their neighbours.
        var out = ""
        var i = 0
        while i < pieces.count {
            switch pieces[i] {
            case .other(let s):
                out += s
                i += 1
            case .urdu(let first):
                var phrase = [first]
                i += 1
                while i + 1 < pieces.count, case .other(let gap) = pieces[i], !gap.isEmpty, gap.allSatisfy({ $0 == " " }),
                      case .urdu(let next) = pieces[i + 1] {
                    phrase.append(next)
                    i += 2
                }
                let startsClause = out.last(where: { !$0.isWhitespace }).map { !$0.isLetter && !$0.isNumber } ?? true
                var question = false
                if i < pieces.count, case .other(let after) = pieces[i] { question = after.hasPrefix("?") }
                out += UrduScript.romanize(phrase, startsClause: startsClause, isQuestion: question).joined(separator: " ")
            }
        }
        return out
    }

    static func isDevanagari(_ s: Unicode.Scalar) -> Bool { (0x0900...0x097F).contains(s.value) }
    static func isArabicScript(_ s: Unicode.Scalar) -> Bool {
        (0x0600...0x06FF).contains(s.value) || (0x0750...0x077F).contains(s.value) || (0xFB50...0xFDFF).contains(s.value)
            || (0xFE70...0xFEFF).contains(s.value)
    }

    static let punctuation: [Unicode.Scalar: String] = {
        var p: [Unicode.Scalar: String] = [
            "\u{0964}": ".", "\u{0965}": ".", "\u{06D4}": ".", "\u{060C}": ",", "\u{061F}": "?", "\u{061B}": ";",
            "\u{066A}": "%", "\u{066B}": ".", "\u{066C}": ",",
        ]
        for i in 0..<10 {
            let digit = String(i)
            p[Unicode.Scalar(0x0966 + UInt32(i))!] = digit  // Devanagari
            p[Unicode.Scalar(0x06F0 + UInt32(i))!] = digit  // Urdu/Persian
            p[Unicode.Scalar(0x0660 + UInt32(i))!] = digit  // Arabic
        }
        return p
    }()
}

// MARK: - Devanagari

enum Devanagari {
    /// Common words, spelled the way they're usually typed in Roman Urdu.
    static let words: [String: String] = [
        "आप": "ap", "तुम": "tum", "तू": "tu", "हम": "hum", "मैं": "main", "मै": "main", "मेरा": "mera", "मेरी": "meri",
        "मेरे": "mere", "तेरा": "tera", "तेरी": "teri", "तेरे": "tere", "हमारा": "hamara", "हमारी": "hamari",
        "हमारे": "hamare", "तुम्हारा": "tumhara", "तुम्हारी": "tumhari", "तुम्हारे": "tumhare", "आपका": "apka",
        "आपकी": "apki", "आपके": "apke", "आपको": "apko", "आपसे": "apse", "मुझे": "mujhe", "मुझसे": "mujhse",
        "तुम्हें": "tumhein", "तुमको": "tumko", "हमें": "humein", "उन्हें": "unhein", "इन्हें": "inhein",
        "मैंने": "maine", "हमने": "humne", "तुमने": "tumne", "आपने": "apne", "उसने": "usne", "उन्होंने": "unhon ne",
        "यह": "ye", "ये": "ye", "वह": "woh", "वो": "wo", "वे": "woh", "है": "hai", "हैं": "hain", "हूँ": "hoon",
        "हूं": "hoon", "हो": "ho", "था": "tha", "थी": "thi", "थे": "the", "थीं": "thin", "में": "mein", "मे": "mein",
        "नहीं": "nahi", "नही": "nahi", "ना": "na", "न": "na", "क्या": "kya", "क्यों": "kyun", "क्यूँ": "kyun",
        "क्यूं": "kyun", "कैसे": "kaise", "कैसा": "kaisa", "कैसी": "kaisi", "कहाँ": "kahan", "कहां": "kahan",
        "यहाँ": "yahan", "यहां": "yahan", "वहाँ": "wahan", "वहां": "wahan", "कब": "kab", "कौन": "kon", "किसको": "kisko",
        "और": "aur", "भी": "bhi", "तो": "to", "ही": "hi", "कि": "ke", "की": "ki", "का": "ka", "के": "ke", "को": "ko",
        "से": "se", "पर": "par", "पे": "pe", "लेकिन": "lekin", "मगर": "magar", "अगर": "agar", "जब": "jab", "तब": "tab",
        "अच्छा": "acha", "अच्छी": "achi", "अच्छे": "ache", "ठीक": "theek", "हाँ": "haan", "हां": "haan", "जी": "ji",
        "शुक्रिया": "shukriya", "धन्यवाद": "shukriya", "बहुत": "bohat", "बहोत": "bohat", "कुछ": "kuch", "सब": "sab",
        "अभी": "abhi", "कभी": "kabhi", "सभी": "sabhi", "आज": "aaj", "कल": "kal", "परसों": "parson", "यार": "yaar",
        "भाई": "bhai", "बहन": "behan", "अल्लाह": "Allah", "इंशाल्लाह": "inshallah", "इंशाअल्लाह": "inshallah",
        "माशाल्लाह": "mashallah", "माशाअल्लाह": "mashallah", "सुभानअल्लाह": "subhanallah", "अलहम्दुलिल्लाह": "alhamdulillah",
        "ख़ुदा": "khuda", "खुदा": "khuda", "सलाम": "salam", "अस्सलामु": "assalam", "अलैकुम": "alaikum",
        "वालेकुम": "walaikum", "ज़रूर": "zaroor", "जरूर": "zaroor", "ज़रूरत": "zaroorat", "शायद": "shayad",
        "वक़्त": "waqt", "वक्त": "waqt", "सिर्फ़": "sirf", "सिर्फ": "sirf", "फिर": "phir", "बस": "bas", "चलो": "chalo",
        "रहा": "raha", "रही": "rahi", "रहे": "rahe", "गया": "gaya", "गई": "gayi", "गए": "gaye", "गये": "gaye",
        "किया": "kiya", "दिया": "diya", "लिया": "liya", "कर": "kar", "करो": "karo", "करें": "karen", "करना": "karna",
        "होगा": "hoga", "होगी": "hogi", "होंगे": "honge", "सकता": "sakta", "सकती": "sakti", "सकते": "sakte",
        "वाला": "wala", "वाली": "wali", "वाले": "wale", "इसलिए": "isliye", "लिए": "liye", "लिये": "liye",
        "क्योंकि": "kyunke", "मतलब": "matlab", "यानी": "yani", "बिल्कुल": "bilkul", "ज़्यादा": "zyada",
        "ज्यादा": "zyada", "थोड़ा": "thora", "थोड़ी": "thori", "दोस्त": "dost", "घर": "ghar", "काम": "kaam",
        "बात": "baat", "बातें": "baatein", "पता": "pata", "चाहिए": "chahiye", "प्लीज़": "please", "प्लीज": "please",
        "ओके": "okay", "सॉरी": "sorry", "थैंक": "thank", "यू": "you", "प्रेस": "press", "एंटर": "enter",
        "मैसेज": "message", "ईमेल": "email", "फ़ोन": "phone", "फोन": "phone", "मीटिंग": "meeting",
    ]

    enum Kind { case consonant, vowelSign, independentVowel }

    static let consonants: [Unicode.Scalar: String] = [
        "क": "k", "ख": "kh", "ग": "g", "घ": "gh", "ङ": "n", "च": "ch", "छ": "chh", "ज": "j", "झ": "jh", "ञ": "n",
        "ट": "t", "ठ": "th", "ड": "d", "ढ": "dh", "ण": "n", "त": "t", "थ": "th", "द": "d", "ध": "dh", "न": "n",
        "ऩ": "n", "प": "p", "फ": "ph", "ब": "b", "भ": "bh", "म": "m", "य": "y", "र": "r", "ऱ": "r", "ल": "l",
        "ळ": "l", "ऴ": "l", "व": "w", "श": "sh", "ष": "sh", "स": "s", "ह": "h",
        // Precomposed nukta letters (Urdu sounds).
        "\u{0958}": "q", "\u{0959}": "kh", "\u{095A}": "gh", "\u{095B}": "z", "\u{095C}": "r", "\u{095D}": "rh",
        "\u{095E}": "f", "\u{095F}": "y",
    ]

    /// A consonant followed by the nukta sign.
    static let nukta: [String: String] = ["k": "q", "kh": "kh", "g": "gh", "j": "z", "d": "r", "dh": "rh", "ph": "f"]

    static let vowelSigns: [Unicode.Scalar: String] = [
        "ा": "aa", "ि": "i", "ी": "ee", "ु": "u", "ू": "oo", "ृ": "ri", "ॅ": "e", "ॆ": "e", "े": "e", "ै": "ai",
        "ॉ": "o", "ॊ": "o", "ो": "o", "ौ": "au",
    ]

    static let independentVowels: [Unicode.Scalar: String] = [
        "अ": "a", "आ": "aa", "इ": "i", "ई": "ee", "उ": "u", "ऊ": "oo", "ऋ": "ri", "ऍ": "e", "ऎ": "e", "ए": "e",
        "ऐ": "ai", "ऑ": "o", "ऒ": "o", "ओ": "o", "औ": "au",
    ]

    struct Syllable {
        var consonants: [String] = []
        var vowel: String? = nil         // nil = inherent "a"
        var independent = false
        var halant = false               // ended with a virama: no vowel at all
        var schwaDeleted = false
        var nasal = false
        var visarga = false

        var hasVowel: Bool { vowel != nil || (!halant && !schwaDeleted) }
    }

    static func romanize(_ scalars: [Unicode.Scalar]) -> String {
        let key = String(String.UnicodeScalarView(scalars.filter { $0 != "\u{200C}" && $0 != "\u{200D}" }))
        if let known = words[key] { return known }
        // Try the word with nukta folded in, e.g. "ज़रूर" written with a separate nukta sign.
        if let known = words[key.precomposedStringWithCanonicalMapping] { return known }

        var syllables: [Syllable] = []
        var joining = false  // previous consonant had a virama: this consonant joins its cluster

        for s in scalars {
            if let c = consonants[s] {
                if joining, !syllables.isEmpty {
                    syllables[syllables.count - 1].consonants.append(c)
                    syllables[syllables.count - 1].halant = false
                } else {
                    syllables.append(Syllable(consonants: [c]))
                }
                joining = false
            } else if s == "\u{093C}" {  // nukta
                if var last = syllables.last, let base = last.consonants.last {
                    last.consonants[last.consonants.count - 1] = nukta[base] ?? base
                    syllables[syllables.count - 1] = last
                }
            } else if let v = vowelSigns[s] {
                if syllables.isEmpty { syllables.append(Syllable()) }
                syllables[syllables.count - 1].vowel = v
                joining = false
            } else if let v = independentVowels[s] {
                syllables.append(Syllable(vowel: v, independent: true))
                joining = false
            } else if s == "\u{094D}" {  // virama
                if !syllables.isEmpty { syllables[syllables.count - 1].halant = true }
                joining = true
            } else if s == "\u{0902}" || s == "\u{0901}" {  // anusvara, chandrabindu
                if !syllables.isEmpty { syllables[syllables.count - 1].nasal = true }
            } else if s == "\u{0903}" {  // visarga
                if !syllables.isEmpty { syllables[syllables.count - 1].visarga = true }
            } else if s == "\u{0950}" {  // om
                syllables.append(Syllable(vowel: "om", independent: true))
            }
            // Anything else (avagraha, stray marks) is dropped.
        }
        guard !syllables.isEmpty else { return "" }

        deleteSchwas(&syllables)
        return render(syllables)
    }

    /// Hindi/Urdu drop the inherent "a" at the end of a word and between two pronounced
    /// syllables: करना is "karna", not "karana".
    static func deleteSchwas(_ s: inout [Syllable]) {
        let n = s.count
        if n > 1, s[n - 1].vowel == nil, !s[n - 1].halant, !s[n - 1].nasal, !s[n - 1].consonants.isEmpty {
            s[n - 1].schwaDeleted = true
        }
        guard n >= 3 else { return }
        for i in stride(from: n - 2, through: 1, by: -1) {
            guard s[i].vowel == nil, !s[i].halant, !s[i].schwaDeleted, !s[i].nasal, !s[i].visarga,
                  s[i].consonants.count == 1 else { continue }
            if s[i - 1].hasVowel, s[i + 1].hasVowel, !s[i + 1].consonants.isEmpty {
                s[i].schwaDeleted = true
            }
        }
    }

    static func render(_ s: [Syllable]) -> String {
        let pronounced = s.filter { $0.vowel != nil || ($0.hasVowel && !$0.consonants.isEmpty) }.count
        var out = ""
        for (i, syl) in s.enumerated() {
            var cluster = syl.consonants.joined()
            cluster = cluster.replacingOccurrences(of: "chchh", with: "chh").replacingOccurrences(of: "chch", with: "ch")
            out += cluster

            let isLast = i == s.count - 1
            let followedByConsonant = !isLast && !s[i + 1].consonants.isEmpty
            let openEnd = isLast || s[(i + 1)...].allSatisfy { $0.consonants.isEmpty && $0.vowel == nil }

            var v: String
            if let vowel = syl.vowel {
                v = vowel
                // Two vowels in a row: "लिए" → "liye", "गए" → "gaye".
                if syl.independent, i > 0, s[i - 1].hasVowel, ["e", "ee", "i"].contains(vowel) {
                    v = "y" + (vowel == "ee" ? "i" : vowel)
                }
            } else if syl.hasVowel {
                v = "a"
            } else {
                v = ""
            }

            // Long vowels: written short at the end of a word and in longer words, the usual Roman Urdu
            // spelling ("tha", "khana", "kitab", "bhi"); kept long in short closed words ("kaam", "theek").
            switch v {
            case "aa":
                if openEnd && !syl.nasal { v = "a" }
                else if pronounced > 1 && !(syl.independent && i == 0) { v = "a" }
            case "ee", "yee":
                if openEnd { v = v == "ee" ? "i" : "yi" }
            case "oo":
                if openEnd { v = "u" }
            default:
                break
            }
            out += v

            if syl.nasal {
                let next = followedByConsonant ? s[i + 1].consonants.first ?? "" : ""
                out += ["p", "ph", "b", "bh", "m"].contains(next) ? "m" : "n"
            }
            if syl.visarga { out += "h" }
        }
        return out
    }
}
