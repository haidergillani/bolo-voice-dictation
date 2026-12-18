import AppKit
import Combine
import Foundation
import BoloCore

enum AppPaths {
    static var support: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("Bolo", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static var models: URL {
        let dir = support.appendingPathComponent("Models", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static var vocabulary: URL { support.appendingPathComponent("vocabulary.json") }
    /// Every dictation, one JSON object per line. Lives outside the app, so updating or
    /// reinstalling Bolo keeps it.
    static var history: URL { support.appendingPathComponent("history.jsonl") }
}

struct WhisperModelOption: Identifiable, Hashable {
    let id: String
    let name: String
    let detail: String

    static let all: [WhisperModelOption] = [
        WhisperModelOption(id: "openai_whisper-large-v3-v20240930_turbo_632MB", name: "Best (Large v3 Turbo)",
                           detail: "~630 MB. Most accurate."),
        WhisperModelOption(id: "openai_whisper-small.en", name: "Balanced (Small, English)",
                           detail: "~480 MB. Good accuracy, lighter."),
        WhisperModelOption(id: "openai_whisper-base.en", name: "Fast (Base, English)",
                           detail: "~140 MB. Fastest, slightly less accurate."),
    ]
}

/// All the switches, saved in UserDefaults.
final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    private let d = UserDefaults.standard

    @Published var hotkey: Hotkey {
        didSet { if let data = try? JSONEncoder().encode(hotkey) { d.set(data, forKey: "hotkeyV2") } }
    }
    @Published var model: String { didSet { d.set(model, forKey: "model") } }
    /// "en", "en+ur" (English or Urdu, detected each time; Urdu is typed as Roman Urdu),
    /// "ur-roman", "auto", or another Whisper language code.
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
    @Published var showInDock: Bool { didSet { d.set(showInDock, forKey: "showInDock") } }

    private init() {
        d.register(defaults: [
            "model": WhisperModelOption.all[0].id,
            "language": "en+ur",
            "polish": true,
            "learnFromEdits": true,
            "casualLowercase": false,
            "sendPhraseIsEnter": false,
            "playSounds": true,
            "formatLists": true,
            "onboarded": false,
            "showInDock": true,
        ])
        if let data = d.data(forKey: "hotkeyV2"), let saved = try? JSONDecoder().decode(Hotkey.self, from: data) {
            hotkey = saved
        } else {
            hotkey = Hotkey.migrate(legacy: d.string(forKey: "hotkey") ?? "") ?? .fn
        }
        model = d.string(forKey: "model") ?? WhisperModelOption.all[0].id
        var savedLanguage = d.string(forKey: "language") ?? "en+ur"
        // Older versions defaulted to English only; switch once to English + Roman Urdu.
        if !d.bool(forKey: "languageV2"), savedLanguage == "en" {
            savedLanguage = "en+ur"
            d.set(savedLanguage, forKey: "language")
        }
        d.set(true, forKey: "languageV2")
        language = savedLanguage
        polishWithAppleIntelligence = d.bool(forKey: "polish")
        learnFromEdits = d.bool(forKey: "learnFromEdits")
        casualLowercase = d.bool(forKey: "casualLowercase")
        sendPhraseIsEnter = d.bool(forKey: "sendPhraseIsEnter")
        playSounds = d.bool(forKey: "playSounds")
        formatLists = d.bool(forKey: "formatLists")
        hasCompletedOnboarding = d.bool(forKey: "onboarded")
        showInDock = d.bool(forKey: "showInDock")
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

/// Everything you've dictated, saved on this Mac in Application Support › Bolo › history.jsonl.
/// It survives quitting, updating and reinstalling Bolo. Delete entries one by one or clear it all.
final class History: ObservableObject {
    static let shared = History()

    struct Entry: Identifiable, Codable, Equatable {
        var id = UUID()
        let date: Date
        let text: String
        let app: String?
        let style: WritingStyle
    }

    /// Newest first.
    @Published private(set) var entries: [Entry] = []

    private let file = AppPaths.history
    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }()
    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    private init() {
        guard let data = try? Data(contentsOf: file), let text = String(data: data, encoding: .utf8) else { return }
        var loaded: [Entry] = []
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            if let entry = try? decoder.decode(Entry.self, from: Data(line.utf8)) { loaded.append(entry) }
        }
        entries = loaded.reversed()
    }

    func add(_ text: String, app: String?, style: WritingStyle) {
        let entry = Entry(date: Date(), text: text, app: app, style: style)
        entries.insert(entry, at: 0)
        append(entry)
    }

    func delete(_ entry: Entry) {
        entries.removeAll { $0.id == entry.id }
        rewrite()
    }

    func clear() {
        entries.removeAll()
        try? FileManager.default.removeItem(at: file)
    }

    private func append(_ entry: Entry) {
        guard var line = try? encoder.encode(entry) else { return }
        line.append(0x0A)
        if let handle = try? FileHandle(forWritingTo: file) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: line)
        } else {
            try? line.write(to: file, options: .atomic)
        }
    }

    private func rewrite() {
        var data = Data()
        for entry in entries.reversed() {
            if let line = try? encoder.encode(entry) { data.append(line); data.append(0x0A) }
        }
        try? data.write(to: file, options: .atomic)
    }
}
