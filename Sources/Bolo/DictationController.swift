import AppKit
import ApplicationServices
import Combine
import BoloCore

/// Hold the key → record → Whisper → clean up → type it where your cursor is.
@MainActor
final class DictationController: ObservableObject {
    enum Phase: Equatable { case idle, recording, processing }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var lastError: String?

    let settings = AppSettings.shared
    let vocabulary = VocabularyStore.shared
    let history = History.shared
    let transcriber = Transcriber()
    let overlay = OverlayPanel()

    private let hotkey = HotkeyMonitor()
    private let recorder = AudioRecorder()
    private let watcher = CorrectionWatcher()
    private var context = AppContext()
    private var recordingStarted = Date()
    private var cancellables: Set<AnyCancellable> = []
    private var job: Task<Void, Never>?

    /// Taps shorter than this are treated as accidental.
    private let minimumHold: TimeInterval = 0.25

    var hotkeyActive: Bool { hotkey.isRunning }
    /// True when a normal (non-modifier) talk key can't be blocked from typing, for lack of Accessibility.
    var hotkeyNeedsAccessibility: Bool { !settings.hotkey.isModifierOnly && hotkey.isRunning && !hotkey.canBlock }

    func start() {
        hotkey.hotkey = settings.hotkey
        hotkey.onPress = { [weak self] in self?.beginRecording() }
        hotkey.onRelease = { [weak self] in self?.finishRecording() }
        hotkey.onCancel = { [weak self] in self?.cancelRecording() }
        startHotkey()

        recorder.onLevel = { [weak self] level in self?.overlay.model.push(level: level) }
        watcher.onLearn = { [weak self] corrections in
            self?.vocabulary.learn(corrections)
            let names = corrections.map(\.to).joined(separator: ", ")
            self?.overlay.notice("Learned “\(names)”", symbol: "sparkles")
        }

        settings.$hotkey.dropFirst().sink { [weak self] key in
            self?.hotkey.hotkey = key
            self?.objectWillChange.send()
        }.store(in: &cancellables)
        settings.$model.dropFirst().removeDuplicates().sink { [weak self] model in
            self?.transcriber.load(model: model)
        }.store(in: &cancellables)

        transcriber.load(model: settings.model)
    }

    /// The key listener can only start once Accessibility (or Input Monitoring) is granted; retried from Settings.
    @discardableResult
    func startHotkey() -> Bool {
        let ok = hotkey.start()
        objectWillChange.send()
        return ok
    }

    /// Called periodically from Settings: start the key listener once permitted, and upgrade it
    /// to one that can swallow normal keys once Accessibility is granted.
    func refreshHotkey() {
        let input = Permissions.inputMonitoring, access = Permissions.accessibility
        defer { hadInputMonitoring = input; hadAccessibility = access }
        if !hotkey.isRunning {
            if input || access { startHotkey() }
        } else if (input && !hadInputMonitoring) || (access && !hadAccessibility) || (!hotkey.canBlock && access) {
            // A permission was just granted: a listener made before that may see nothing.
            hotkey.restart()
            objectWillChange.send()
        }
    }
    private var hadInputMonitoring = Permissions.inputMonitoring
    private var hadAccessibility = Permissions.accessibility

    /// While you record a new talk key in Settings, don't start dictating.
    func pauseHotkey(_ paused: Bool) {
        hotkey.isPaused = paused
    }

    // MARK: - Recording

    private func beginRecording() {
        guard phase == .idle else { return }
        guard Permissions.microphone == .authorized else {
            Permissions.requestMicrophone { _ in }
            overlay.notice("Bolo needs microphone access", symbol: "mic.slash", warning: true)
            return
        }
        watcher.flush()
        context = FocusReader.currentContext()
        do {
            try recorder.start()
        } catch {
            overlay.notice(error.localizedDescription, symbol: "mic.slash", warning: true)
            return
        }
        recordingStarted = Date()
        phase = .recording
        overlay.showListening()
        if settings.playSounds { NSSound(named: NSSound.Name("Tink"))?.play() }
    }

    private func cancelRecording() {
        guard phase == .recording else { return }
        _ = recorder.stop()
        phase = .idle
        overlay.hide()
    }

    private func finishRecording() {
        guard phase == .recording else { return }
        let samples = recorder.stop()
        let held = Date().timeIntervalSince(recordingStarted)
        guard held >= minimumHold else {
            phase = .idle
            overlay.hide()
            return
        }
        if settings.playSounds { NSSound(named: NSSound.Name("Pop"))?.play() }
        guard !AudioRecorder.isSilent(samples) else {
            phase = .idle
            overlay.notice("Didn't catch that", symbol: "ear.trianglebadge.exclamationmark")
            return
        }
        phase = .processing
        overlay.showTranscribing()
        let context = self.context
        job = Task { [weak self] in
            await self?.process(samples: samples, context: context)
        }
    }

    // MARK: - Processing

    private func process(samples: [Float], context: AppContext) async {
        defer { phase = .idle }
        if !transcriber.isReady {
            overlay.notice("Loading speech model…", symbol: "arrow.down.circle", seconds: 60)
            await transcriber.waitUntilReady()
            guard transcriber.isReady else {
                overlay.notice("Speech model isn't ready. Open Bolo Settings.", symbol: "exclamationmark.triangle", warning: true)
                return
            }
            overlay.showTranscribing()
        }

        let vocab = vocabulary.vocabulary
        let raw: String
        let romanUrdu: Bool
        do {
            (raw, romanUrdu) = try await transcribeChoosingLanguage(samples, vocabularyPrompt: vocab.whisperPrompt())
        } catch {
            lastError = error.localizedDescription
            overlay.notice("Transcription failed", symbol: "exclamationmark.triangle", warning: true)
            return
        }

        guard !DictationPipeline.isLikelyHallucination(raw) || samples.count > Int(AudioRecorder.sampleRate * 3) else {
            overlay.notice("Didn't catch that", symbol: "ear.trianglebadge.exclamationmark")
            return
        }

        let style = StyleResolver.resolve(context, overrides: settings.styleOverrides)
        var options = settings.pipelineOptions
        options.romanUrdu = romanUrdu
        let pipeline = DictationPipeline(vocabulary: vocab, options: options)
        var result = pipeline.process(raw, style: style)

        if settings.polishWithAppleIntelligence, !romanUrdu,
           let polished = await Polisher.polish(result.text, style: style, vocabulary: vocab) {
            result.text = pipeline.finishPolished(polished, style: style)
        }

        guard !result.text.isEmpty || result.pressEnter else {
            overlay.notice("Didn't catch that", symbol: "ear.trianglebadge.exclamationmark")
            return
        }

        let words = result.text.split(whereSeparator: \.isWhitespace).count
        overlay.showDone(words: words, sent: result.pressEnter)
        // If you switched apps while Bolo was thinking, still type into what's focused now.
        if result.text.isEmpty {
            TextInserter.pressReturn()
        } else {
            TextInserter.insert(spacedForInsertion(result.text), pressEnter: result.pressEnter)
            history.add(result.text, app: context.appName, style: style)
            if settings.learnFromEdits, !result.pressEnter { watcher.watch(inserted: result.text) }
        }
    }

    /// Transcribe in the right language, and say whether the result should become Roman Urdu.
    ///
    /// Urdu is transcribed as Hindi (Devanagari), which spells out every vowel and so converts to
    /// Roman Urdu far more reliably than Urdu script, where short vowels aren't written. The
    /// Urdu prompt is written in mixed Devanagari and English, which nudges Whisper to keep
    /// English words you mix in ("meeting", "call") in English letters.
    private func transcribeChoosingLanguage(_ samples: [Float], vocabularyPrompt: String?) async throws -> (String, Bool) {
        let urduPrompt = ["हाँ, मैं kal office में meeting के बाद call करूँगा, please email भेज देना।", vocabularyPrompt]
            .compactMap { $0 }.joined(separator: " ")
        func english() async throws -> Transcriber.Transcript {
            try await transcriber.transcribeScored(samples, prompt: vocabularyPrompt, language: "en")
        }
        func urdu() async throws -> Transcriber.Transcript {
            try await transcriber.transcribeScored(samples, prompt: urduPrompt, language: "hi")
        }

        switch settings.language {
        case "en+ur":
            if let guess = await transcriber.detectLanguage(samples) {
                if guess.language == "en", guess.confidence >= 0.85 { return (try await english().text, false) }
                if RomanUrdu.isUrduLike(language: guess.language), guess.confidence >= 0.5 {
                    return (try await urdu().text, true)
                }
            } else if !transcriber.isMultilingual {
                return (try await english().text, false)
            }
            // Not sure (often a mix of both): transcribe both ways and keep the one Whisper is surer of.
            let en = try await english()
            let ur = try await urdu()
            return ur.confidence > en.confidence ? (ur.text, true) : (en.text, false)
        case "ur-roman":
            return (try await urdu().text, true)
        case "auto":
            return (try await transcriber.transcribe(samples, prompt: vocabularyPrompt, language: nil), false)
        default:
            return (try await transcriber.transcribe(samples, prompt: vocabularyPrompt, language: settings.language), false)
        }
    }

    /// Add a space when continuing right after a word in the same field.
    private func spacedForInsertion(_ text: String) -> String {
        guard let element = FocusReader.focusedElement(),
              let value = FocusReader.value(of: element),
              let rangeValue: AXValue = FocusReader.attribute(element, kAXSelectedTextRangeAttribute) else { return text }
        var range = CFRange()
        guard AXValueGetValue(rangeValue, .cfRange, &range), range.location > 0 else { return text }
        let ns = value as NSString
        guard range.location <= ns.length else { return text }
        let before = ns.substring(with: NSRange(location: range.location - 1, length: 1))
        if let ch = before.first, !ch.isWhitespace, ch != "(", ch != "\u{201C}", ch != "\"",
           text.first.map({ $0.isLetter || $0.isNumber }) == true {
            return " " + text
        }
        return text
    }

    func pasteLast() {
        guard let last = history.entries.first else { return }
        TextInserter.insert(last.text, pressEnter: false)
    }
}
