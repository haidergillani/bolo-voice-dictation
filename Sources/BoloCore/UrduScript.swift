import Foundation
import UrduWords

/// Reads Urdu script as Roman Urdu: "میں کل آفس میں تھا" → "main kal office mein tha".
///
/// In order: phrases written as separate words ("ای میل" → "email"), words that need their neighbours
/// to be read ("میں" is main or mein), everyday words in the spelling people text, a 32,000-word list
/// from native speakers, English words written in Urdu letters, then letter-by-letter rules.
enum UrduScript {
    static func romanize(_ phrase: [String], startsClause: Bool = true, isQuestion: Bool = false) -> [String] {
        let words = phrase.map(normalize)
        var out: [String] = []
        var i = 0
        while i < words.count {
            if let (length, text) = joined(words, at: i) {
                out.append(text)
                i += length
                continue
            }
            let previous = i > 0 ? words[i - 1] : nil
            let next = i + 1 < words.count ? words[i + 1] : nil
            let word = words[i]
            let isFirst = i == 0 && startsClause
            if let reading = fromNeighbours(word, previous: previous, next: next, isFirst: isFirst,
                                            isQuestion: isQuestion, isNearEnd: i + 2 >= words.count) {
                out.append(reading)
            } else {
                out.append(single(word))
            }
            i += 1
        }
        return out.filter { !$0.isEmpty }
    }

    /// One way of writing each letter, without vowel marks. Same as `norm` in scripts/make_urdu_words.py.
    static func normalize(_ word: String) -> String {
        var out = String.UnicodeScalarView()
        for s in word.unicodeScalars {
            switch s.value {
            case 0x064B...0x0652, 0x0670, 0x0654, 0x0610...0x061A, 0x200C...0x200F: continue
            case 0x064A, 0x0649: out.append("\u{06CC}")          // ي ى → ی
            case 0x0643: out.append("\u{06A9}")                  // ك → ک
            case 0x0647, 0x06C2, 0x0629, 0x06C3: out.append("\u{06C1}")  // ه ۂ ة ۃ → ہ
            case 0x0623, 0x0625: out.append("\u{0627}")          // أ إ → ا
            default: out.append(s)
            }
        }
        return String(out)
    }

    // MARK: Phrases

    private static let phrases: [String: String] = [
        "ای میل": "email", "ای میلز": "emails", "لیپ ٹاپ": "laptop", "ویب سائٹ": "website", "وائی فائی": "wifi",
        "واٹس ایپ": "WhatsApp", "یو ٹیوب": "YouTube", "فیس بک": "Facebook", "پاس ورڈ": "password",
        "ڈیڈ لائن": "deadline", "سافٹ ویئر": "software", "ہارڈ ویئر": "hardware", "آن لائن": "online",
        "ڈاؤن لوڈ": "download", "اپ لوڈ": "upload", "اپ ڈیٹ": "update", "سکرین شاٹ": "screenshot",
        "اسکرین شاٹ": "screenshot", "نیٹ ورک": "network", "فیڈ بیک": "feedback", "بیک اپ": "backup",
        "فالو اپ": "follow up", "گڈ مارننگ": "good morning", "گڈ نائٹ": "good night", "تھینک یو": "thank you",
        "ان شاء اللہ": "inshallah", "ان شااللہ": "inshallah", "انشاء اللہ": "inshallah", "ما شاء اللہ": "mashallah",
        "ماشاء اللہ": "mashallah", "الحمد للہ": "alhamdulillah", "سبحان اللہ": "subhanallah",
        "السلام علیکم": "assalam o alaikum", "وعلیکم السلام": "walaikum assalam", "و علیکم السلام": "walaikum assalam",
        "خدا حافظ": "khuda hafiz", "اللہ حافظ": "Allah hafiz", "میں نے": "maine", "کیوں کہ": "kyunke",
        "اس لیے": "is liye", "اس لئے": "is liye", "تھائی لینڈ": "Thailand", "ہوم ورک": "homework",
    ]

    private static func joined(_ words: [String], at i: Int) -> (Int, String)? {
        for length in [3, 2] where i + length <= words.count {
            if let text = phrases[words[i..<(i + length)].joined(separator: " ")] { return (length, text) }
        }
        return nil
    }

    // MARK: Same letters, different words

    /// Words after which "میں" is "I", not "in".
    private static let beforeI: Set<String> = [
        "اور", "لیکن", "مگر", "کہ", "اگر", "جب", "تو", "پھر", "کیونکہ", "آج", "کل", "ابھی", "اب", "کبھی", "شاید", "جی",
        "ہاں", "نہیں", "اچھا", "یار", "ویسے", "بس", "لیے", "لئے", "یا", "چونکہ", "جہاں", "کیا", "سوری", "تاکہ", "بھائی",
        "ہیلو", "پرسوں", "حالانکہ", "ورنہ", "اصل", "کیوں", "جو", "یہ", "وہ",
    ]
    /// Words after "اس" that make it "is" (this) rather than "us" (him, her, that).
    private static let personal: Set<String> = ["نے", "کو", "کا", "کی", "کے", "سے"]
    private static let afterThis: Set<String> = ["بعد", "علاوہ", "بارے", "ساتھ", "باوجود", "مطابق", "طرح"]
    private static let beforeWhat: Set<String> = [
        "یہ", "وہ", "آپ", "تم", "اب", "پھر", "تو", "ہم", "مجھے", "نام", "مطلب", "حال", "اور", "کہ", "آج", "کل", "بھائی",
        "یار", "پتا", "پتہ", "لیکن", "نہیں", "ہے", "ہیں", "سب", "تمہیں", "انہیں",
    ]
    private static let afterWhat: Set<String> = [
        "کر", "کرنا", "کروں", "کریں", "کرو", "کرتے", "کرتا", "کرتی", "کرنے", "ہوا", "ہو", "ہوگا", "ہوتا", "ہوں", "بات", "چیز",
        "آپ", "تم", "کہا", "کہہ", "مطلب", "حال", "چاہیے", "یہ", "وہ", "ہم", "کوئی", "پتا", "پتہ", "بتاؤں", "چل", "کہتے", "کیا",
        "سوچ", "مسئلہ", "پلان", "ٹائم",
    ]

    private static func fromNeighbours(_ word: String, previous: String?, next: String?, isFirst: Bool,
                                       isQuestion: Bool, isNearEnd: Bool) -> String? {
        switch word {
        case "میں":
            if isFirst || next == "نے" || next == "خود" { return "main" }
            if let previous, beforeI.contains(previous) { return "main" }
            return "mein"
        case "اس":
            return next.map(personal.contains) == true ? "us" : "is"
        case "ان":
            return next.map(personal.contains) == true ? "un" : "in"
        case "اسے":
            return "usay"
        case "کیا":
            if isFirst { return "kya" }
            if let next, afterWhat.contains(next) { return "kya" }
            if let previous, beforeWhat.contains(previous) { return "kya" }
            if isQuestion, isNearEnd, next == "ہے" { return "kya" }
            return "kiya"
        default:
            return nil
        }
    }

    // MARK: Single words

    /// Everyday words, spelled the way they're usually typed.
    static let everyday: [String: String] = [
        "آپ": "ap", "تم": "tum", "تو": "tu", "ہم": "hum", "میرا": "mera", "میری": "meri", "میرے": "mere",
        "تیرا": "tera", "تیری": "teri", "تیرے": "tere", "ہمارا": "hamara", "ہماری": "hamari", "ہمارے": "hamare",
        "تمہارا": "tumhara", "تمہاری": "tumhari", "تمہارے": "tumhare", "آپکا": "apka", "آپکی": "apki",
        "آپکے": "apke", "مجھے": "mujhe", "مجھ": "mujh", "تمہیں": "tumhein", "ہمیں": "humein", "انہیں": "unhein",
        "یہ": "ye", "وہ": "woh", "ہے": "hai", "ہیں": "hain", "ہوں": "hoon", "ہو": "ho", "تھا": "tha", "تھی": "thi",
        "تھے": "the", "نہیں": "nahi", "نا": "na", "نہ": "na", "کیوں": "kyun", "کیسے": "kaise", "کیسا": "kaisa",
        "کیسی": "kaisi", "کہاں": "kahan", "یہاں": "yahan", "وہاں": "wahan", "کب": "kab", "کون": "kon", "اور": "aur",
        "بھی": "bhi", "ہی": "hi", "کہ": "ke", "کی": "ki", "کا": "ka", "کے": "ke", "کو": "ko", "سے": "se",
        "پر": "par", "لیکن": "lekin", "مگر": "magar", "اگر": "agar", "جب": "jab", "تب": "tab", "اچھا": "acha",
        "اچھی": "achi", "اچھے": "ache", "ٹھیک": "theek", "ہاں": "haan", "جی": "ji", "شکریہ": "shukriya",
        "بہت": "bohat", "کچھ": "kuch", "سب": "sab", "ابھی": "abhi", "کبھی": "kabhi", "آج": "aaj", "کل": "kal",
        "یار": "yaar", "بھائی": "bhai", "بہن": "behan", "اللہ": "Allah", "انشاءاللہ": "inshallah",
        "ماشاءاللہ": "mashallah", "خدا": "khuda", "سلام": "salam", "ضرور": "zaroor", "ضرورت": "zaroorat",
        "شاید": "shayad", "وقت": "waqt", "صرف": "sirf", "پھر": "phir", "بس": "bas", "چلو": "chalo", "رہا": "raha",
        "رہی": "rahi", "رہے": "rahe", "گیا": "gaya", "گئی": "gayi", "گئے": "gaye", "دیا": "diya", "لیا": "liya",
        "کر": "kar", "کرو": "karo", "کریں": "karen", "کرنا": "karna", "ہوگا": "hoga", "ہوگی": "hogi",
        "سکتا": "sakta", "سکتی": "sakti", "سکتے": "sakte", "والا": "wala", "والی": "wali", "والے": "wale",
        "لئے": "liye", "لیے": "liye", "کیونکہ": "kyunke", "مطلب": "matlab", "یعنی": "yani", "بالکل": "bilkul",
        "زیادہ": "zyada", "تھوڑا": "thora", "دوست": "dost", "گھر": "ghar", "کام": "kaam", "بات": "baat",
        "پتا": "pata", "پتہ": "pata", "چاہیے": "chahiye", "میٹنگ": "meeting", "کوئی": "koi", "تمھیں": "tumhein",
        "تمھارا": "tumhara", "تمھاری": "tumhari", "انھیں": "unhein", "انھوں": "unhon", "انہوں": "unhon",
        "آپکو": "apko", "اپنا": "apna", "اپنی": "apni", "اپنے": "apne", "ہوا": "hua", "ہوئی": "hui", "ہوئے": "hue",
        "ہوتا": "hota", "ہوتی": "hoti", "ہوتے": "hote", "جاؤ": "jao", "آؤ": "ao", "بتاؤ": "batao", "لاؤ": "lao",
        "کھاؤ": "khao", "دکھاؤ": "dikhao", "بناؤ": "banao", "جائے": "jaye", "جائیں": "jayen", "آئے": "aye",
        "آئیں": "ayen", "آیا": "aya", "آئی": "ayi", "چائے": "chai", "چاہتا": "chahta", "چاہتی": "chahti",
        "چاہتے": "chahte", "دیکھو": "dekho", "سنو": "suno", "پہلے": "pehle", "پہلا": "pehla", "پہلی": "pehli",
        "بعد": "baad", "ساتھ": "sath", "سارا": "sara", "سارے": "sare", "بڑا": "bara", "بڑی": "bari", "بڑے": "bare",
        "چھوٹا": "chota", "چھوٹی": "choti", "چھوٹے": "chote", "تھوڑی": "thori", "تھوڑے": "thore", "گاڑی": "gari",
        "لڑکا": "larka", "لڑکی": "larki", "پڑھ": "parh", "پڑھنا": "parhna", "چھوڑ": "chor", "چھوڑو": "choro",
        "تک": "tak", "والوں": "walon", "ہمیشہ": "hamesha", "دوبارہ": "dobara", "شکر": "shukr", "معاف": "maaf",
        "معافی": "maafi", "مہربانی": "meherbani", "براہ": "barah", "شہر": "shehar", "کیوںکہ": "kyunke",
        "تاکہ": "takay", "بلکہ": "balke", "حالانکہ": "halanke", "چونکہ": "chunke", "جبکہ": "jabke",
        "اگرچہ": "agarche", "کہو": "kaho", "کہا": "kaha", "کہنا": "kehna", "کہتا": "kehta", "کہتی": "kehti",
        "کہتے": "kehte", "رہنا": "rehna", "رہتا": "rehta", "رہتی": "rehti", "رہتے": "rehte", "پوچھ": "pooch",
        "پوچھا": "poocha", "پوچھنا": "poochna", "سمجھ": "samajh", "سمجھا": "samjha", "وغیرہ": "waghera",
        "خود": "khud", "جلدی": "jaldi", "دیر": "der", "اندر": "andar", "باہر": "bahar", "اوپر": "upar",
        "نیچے": "neeche", "سامنے": "samne", "پیچھے": "peeche", "جس": "jis", "جن": "jin", "کس": "kis", "کن": "kin",
        "کسی": "kisi", "ادھر": "idhar", "کدھر": "kidhar", "جدھر": "jidhar", "کتنا": "kitna", "کتنی": "kitni",
        "کتنے": "kitne", "اتنا": "itna", "اتنی": "itni", "اتنے": "itne", "جتنا": "jitna", "ایسا": "aisa",
        "ایسی": "aisi", "ایسے": "aise", "ویسے": "waise", "جیسے": "jaise", "جیسا": "jaisa", "جیسی": "jaisi",
        "ایک": "ek", "دو": "do", "تین": "teen", "چار": "chaar", "پانچ": "paanch", "چھ": "che", "سات": "saat",
        "آٹھ": "aath", "نو": "no", "دس": "das", "لاکھ": "lakh", "کروڑ": "crore", "ہزار": "hazar", "سو": "so",
        "و": "o", "یا": "ya", "پاکستان": "Pakistan", "کراچی": "Karachi", "لاہور": "Lahore", "اسلام": "Islam",
        "اردو": "Urdu", "انگلش": "English", "انگریزی": "angrezi", "محمد": "Muhammad", "بھیج": "bhej",
        "بھیجو": "bhejo", "دفتر": "daftar", "دوں": "doon", "کروں": "karoon", "لوں": "loon", "جاؤں": "jaoon",
        "گا": "ga", "گی": "gi", "گے": "ge", "دے": "de", "لے": "le", "لو": "lo", "دیں": "dein", "لیں": "lein",
        "اسی": "isi", "انہی": "inhi", "سی": "si", "طرح": "tarah", "ہیلو": "hello", "پلیز": "please", "اوکے": "okay",
        "سوری": "sorry", "فون": "phone", "فائل": "file", "سائٹ": "site", "سینٹر": "center", "ویڈیو": "video",
        "شیڈول": "schedule", "رپورٹ": "report", "ٹائم": "time", "نمبر": "number", "میسج": "message", "ایپ": "app",
        "ویب": "web", "چیک": "check", "لنک": "link", "سر": "sir", "میڈم": "madam", "بینک": "bank", "ٹیم": "team",
        "ڈاکٹر": "doctor", "ریٹ": "rate", "سیو": "save", "لیٹ": "late", "فری": "free", "ہاف": "half", "پلان": "plan",
        "بیٹا": "beta", "بیٹی": "beti",
    ]

    static func single(_ word: String) -> String {
        if let known = known(word) { return known }
        // Endings: "کتابوں" → kitab + on, "میٹنگز" → meeting + s.
        for (ending, roman) in [("یوں", "iyon"), ("وں", "on"), ("یں", "ein")] where word.hasSuffix(ending) && word.count > ending.count + 1 {
            let stem = String(word.dropLast(ending.count))
            if let base = known(ending == "یوں" ? stem + "ی" : stem) {
                return (ending == "یوں" && base.hasSuffix("i") ? String(base.dropLast()) : base) + roman
            }
        }
        if let english = english(word) { return english }
        if word.hasSuffix("ز"), word.count > 3 {
            let stem = String(word.dropLast())
            if let base = known(stem) ?? english(stem) { return base + "s" }
        }
        return spellOut(word)
    }

    private static func known(_ word: String) -> String? {
        if let e = everyday[word] { return e }
        guard let listed = list[word] else { return nil }
        return listed.hasSuffix("avo") || listed.hasSuffix("awo") ? listed.dropLast(3) + "ao" : listed
    }

    private static let list: [String: String] = {
        var d = [String: String](minimumCapacity: 34_000)
        eachPair(UrduWords.urdu) { d[$0] = $1 }
        return d
    }()

    private static func eachPair(_ data: StaticString, _ body: (String, String) -> Void) {
        let bytes = UnsafeBufferPointer(start: data.utf8Start, count: data.utf8CodeUnitCount)
        for line in bytes.split(separator: 0x0A) {
            guard let space = line.lastIndex(of: 0x20) else { continue }
            body(String(decoding: line[line.startIndex..<space], as: UTF8.self),
                 String(decoding: line[line.index(after: space)...], as: UTF8.self))
        }
    }

    // MARK: English words in Urdu letters

    private struct Candidate { let spelling: [Unicode.Scalar]; let word: String; let rank: Int }

    /// English words by their consonants, since that's what survives being written in Urdu.
    private static let englishByKey: [String: [Candidate]] = {
        var d: [String: [Candidate]] = [:]
        var rank = 0
        eachPair(UrduWords.english) { spelling, word in
            d[key(spelling), default: []].append(Candidate(spelling: Array(spelling.unicodeScalars), word: word, rank: rank))
            rank += 1
        }
        return d
    }()

    private static let vowels = Set("اآویےئؤءعہھ".unicodeScalars)
    private static let sameSound: [Unicode.Scalar: Unicode.Scalar] = [
        "ص": "س", "ث": "س", "ط": "ٹ", "ت": "ٹ", "د": "ڈ", "ق": "ک", "ذ": "ز", "ژ": "ش", "ں": "ن",
    ]

    private static func key(_ word: String) -> String {
        var out = String.UnicodeScalarView()
        if let first = word.unicodeScalars.first, vowels.contains(first), first != "و" { out.append("A") }
        var last: Unicode.Scalar?
        for s in word.unicodeScalars {
            let c = sameSound[s] ?? s
            if c != last, !vowels.contains(c) { out.append(c) }
            last = c
        }
        return String(out)
    }

    /// The English word this spells, if it's a close match: "پریزنٹیشن" → "presentation".
    static func english(_ word: String) -> String? {
        let k = key(word)
        // ٹ and ڈ are how Urdu writes English t and d. Without them, only trust longer words.
        let looksEnglish = word.contains("ٹ") || word.contains("ڈ")
        guard k.count >= (looksEnglish ? 2 : 3), let candidates = englishByKey[k] else { return nil }
        let letters = Array(word.unicodeScalars)
        let limit = looksEnglish ? max(1, letters.count / 3) : 1
        var best: (score: Double, word: String)?
        for c in candidates {
            let distance = editDistance(letters, c.spelling)
            guard distance <= limit else { continue }
            let score = Double(distance) + 0.35 * log10(Double(c.rank + 10))
            if score < (best?.score ?? .infinity) { best = (score, c.word) }
        }
        return best?.word
    }

    private static func editDistance(_ a: [Unicode.Scalar], _ b: [Unicode.Scalar]) -> Int {
        var row = Array(0...b.count)
        for (i, x) in a.enumerated() {
            var diagonal = row[0]
            row[0] = i + 1
            for (j, y) in b.enumerated() {
                let above = row[j + 1]
                row[j + 1] = min(above + 1, row[j] + 1, diagonal + (x == y ? 0 : 1))
                diagonal = above
            }
        }
        return row[b.count]
    }

    // MARK: Letter by letter

    private static let letters: [Unicode.Scalar: String] = [
        "ب": "b", "پ": "p", "ت": "t", "ٹ": "t", "ث": "s", "ج": "j", "چ": "ch", "ح": "h", "خ": "kh", "د": "d",
        "ڈ": "d", "ذ": "z", "ر": "r", "ڑ": "r", "ز": "z", "ژ": "zh", "س": "s", "ش": "sh", "ص": "s", "ض": "z",
        "ط": "t", "ظ": "z", "غ": "gh", "ف": "f", "ق": "q", "ک": "k", "گ": "g", "ل": "l", "م": "m", "ن": "n",
        "ں": "n", "ھ": "h",
    ]

    private static func spellOut(_ word: String) -> String {
        let scalars = Array(word.unicodeScalars)
        var parts: [(text: String, vowel: Bool)] = []
        for (i, s) in scalars.enumerated() {
            let first = i == 0, last = i == scalars.count - 1
            switch s {
            case "ا": parts.append(("a", true))
            case "آ": parts.append(("aa", true))
            case "ع": if first { parts.append(("a", true)) }
            case "و": parts.append(first ? ("w", false) : ("o", true))
            case "ؤ": parts.append(("o", true))
            case "ی": parts.append(first ? ("y", false) : (last ? "i" : "e", true))
            case "ے": parts.append(("e", true))
            case "ئ": parts.append(("y", false))
            case "ہ": parts.append(last && !first ? ("a", true) : ("h", false))
            case "ھ":  // breathy: joins the letter before it
                if let p = parts.last, !p.vowel { parts[parts.count - 1].text += "h" }
            case "ء": break
            default: parts.append((letters[s] ?? String(Character(s)), false))
            }
        }
        // Short vowels aren't written. Put an "a" where consonants would otherwise pile up.
        var out = ""
        var run = 0
        for (i, p) in parts.enumerated() {
            if p.vowel { run = 0 } else {
                run += 1
                let nextIsConsonant = i + 1 < parts.count && !parts[i + 1].vowel
                if run == 1 && i == 0 && nextIsConsonant || run == 2 && nextIsConsonant {
                    out += p.text + "a"
                    run = 0
                    continue
                }
            }
            out += p.text
        }
        return out
    }
}
