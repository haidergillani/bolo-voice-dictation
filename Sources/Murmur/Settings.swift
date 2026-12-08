import AppKit
import Combine
import Foundation
import MurmurCore

enum AppPaths {
    static var support: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("Murmur", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static var models: URL {
        let dir = support.appendingPathComponent("Models", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static var vocabulary: URL { support.appendingPathComponent("vocabulary.json") }
}

/// Which key you hold to talk.
enum HotkeyChoice: String, CaseIterable, Identifiable {
    case fn, rightOption, rightCommand, rightControl

    var id: String { rawValue }

    var label: String {
        switch self {
        case .fn: return "fn (Globe)"
        case .rightOption: return "Right Option"
        case .rightCommand: return "Right Command"
        case .rightControl: return "Right Control"
        }
    }

    /// Virtual key codes (Carbon kVK_*).
    var keyCode: Int64 {
        switch self {
        case .fn: return 63
        case .rightOption: return 61
        case .rightCommand: return 54
        case .rightControl: return 62
        }
    }
}

struct WhisperModelOption: Identifiable, Hashable {
    let id: String
    let name: String
    let detail: String

    static let all: [WhisperModelOption] = [
        WhisperModelOption(id: "openai_whisper-large-v3-v20240930_turbo_632MB", name: "Best (Large v3 Turbo)",
                           detail: "~630 MB. Most accurate. Recommended on Apple Silicon."),
        WhisperModelOption(id: "openai_whisper-small.en", name: "Balanced (Small, English)",
                           detail: "~480 MB. Good accuracy, lighter."),
        WhisperModelOption(id: "openai_whisper-base.en", name: "Fast (Base, English)",
                           detail: "~140 MB. Fastest, for older Macs."),
    ]
}

/// All the switches, saved in UserDefaults.
final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    private let d = UserDefaults.standard

    @Published var hotkey: HotkeyChoice { didSet { d.set(hotkey.rawValue, forKey: "hotkey") } }
    @Published var model: String { didSet { d.set(model, forKey: "model") } }
    /// "en", "auto", or another Whisper language code.
    @Published var language: String { didSet { d.set(language, forKey: "language") } }
    @Published var polishWithAppleIntelligence: Bool { didSet { d.set(polishWithAppleIntelligence, forKey: "polish") } }
    @Published var learnFromEdits: Bool { didSet { d.set(learnFromEdits, forKey: "learnFromEdits") } }
    @Published var casualLowercase: Bool { didSet { d.set(casualLowercase, forKey: "casualLowercase") } }
    @Published var sendPhraseIsEnter: Bool { didSet { d.set(sendPhraseIsEnter, forKey: "sendPhraseIsEnter") } }
    @Published var playSounds: Bool { didSet { d.set(playSounds, forKey: "playSounds") } }
    @Published var formatLists: Bool { didSet { d.set(formatLists, forKey: "formatLists") } }
    @Published var styleOverrides: [String: WritingStyle] {
        didSet {
            if let data = try? JSONEncoder().encode(styleOverrides) { d.set(data, forKey: "styleOverrides") }
        }
    }
    @Published var hasCompletedOnboarding: Bool { didSet { d.set(hasCompletedOnboarding, forKey: "onboarded") } }

    private init() {
        d.register(defaults: [
            "hotkey": HotkeyChoice.fn.rawValue,
            "model": WhisperModelOption.all[0].id,
            "language": "en",
            "polish": true,
            "learnFromEdits": true,
            "casualLowercase": false,
            "sendPhraseIsEnter": false,
            "playSounds": true,
            "formatLists": true,
            "onboarded": false,
        ])
        hotkey = HotkeyChoice(rawValue: d.string(forKey: "hotkey") ?? "") ?? .fn
        model = d.string(forKey: "model") ?? WhisperModelOption.all[0].id
        language = d.string(forKey: "language") ?? "en"
        polishWithAppleIntelligence = d.bool(forKey: "polish")
        learnFromEdits = d.bool(forKey: "learnFromEdits")
        casualLowercase = d.bool(forKey: "casualLowercase")
        sendPhraseIsEnter = d.bool(forKey: "sendPhraseIsEnter")
        playSounds = d.bool(forKey: "playSounds")
        formatLists = d.bool(forKey: "formatLists")
        hasCompletedOnboarding = d.bool(forKey: "onboarded")
        if let data = d.data(forKey: "styleOverrides"),
           let decoded = try? JSONDecoder().decode([String: WritingStyle].self, from: data) {
            styleOverrides = decoded
        } else {
            styleOverrides = [:]
        }
    }

    var pipelineOptions: DictationPipeline.Options {
        var o = DictationPipeline.Options()
        o.casualLowercase = casualLowercase
        o.sendPhraseIsEnter = sendPhraseIsEnter
        o.formatLists = formatLists
        return o
    }
}

/// Your names and terms, saved as JSON next to the models.
final class VocabularyStore: ObservableObject {
    static let shared = VocabularyStore()

    @Published private(set) var vocabulary: Vocabulary

    private init() {
        if let data = try? Data(contentsOf: AppPaths.vocabulary),
           let v = try? JSONDecoder().decode(Vocabulary.self, from: data) {
            vocabulary = v
        } else {
            vocabulary = Vocabulary()
        }
    }

    func add(_ term: String) { mutate { $0.add(term: term) } }
    func remove(_ term: String) { mutate { $0.remove(term: term) } }
    func learn(_ corrections: [Correction]) { mutate { v in corrections.forEach { v.learn($0) } } }
    func removeReplacement(_ heard: String) { mutate { $0.replacements[heard] = nil } }
    func addReplacement(heard: String, written: String) {
        let h = heard.trimmingCharacters(in: .whitespaces), w = written.trimmingCharacters(in: .whitespaces)
        guard !h.isEmpty, !w.isEmpty else { return }
        mutate { $0.replacements[h.lowercased()] = w }
    }

    private func mutate(_ change: (inout Vocabulary) -> Void) {
        var v = vocabulary
        change(&v)
        vocabulary = v
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(v) {
            try? data.write(to: AppPaths.vocabulary, options: .atomic)
        }
    }
}

/// The last few things you dictated. Kept in memory only, never written to disk.
final class History: ObservableObject {
    static let shared = History()

    struct Entry: Identifiable {
        let id = UUID()
        let date: Date
        let text: String
        let app: String?
        let style: WritingStyle
    }

    @Published private(set) var entries: [Entry] = []

    func add(_ text: String, app: String?, style: WritingStyle) {
        entries.insert(Entry(date: Date(), text: text, app: app, style: style), at: 0)
        if entries.count > 20 { entries.removeLast(entries.count - 20) }
    }

    func clear() { entries.removeAll() }
}
