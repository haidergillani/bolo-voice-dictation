import AppKit
import ApplicationServices
import Combine
import MurmurCore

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

    func start() {
        hotkey.choice = settings.hotkey
        hotkey.onPress = { [weak self] in self?.beginRecording() }
        hotkey.onRelease = { [weak self] in self?.finishRecording() }
        hotkey.onCancel = { [weak self] in self?.cancelRecording() }
        startHotkey()

        recorder.onLevel = { [weak self] level in self?.overlay.model.push(level: level) }
        watcher.onLearn = { [weak self] corrections in
            self?.vocabulary.learn(corrections)
            let names = corrections.map(\.to).joined(separator: ", ")
            self?.overlay.flash("Learned \(names)")
        }

        settings.$hotkey.dropFirst().sink { [weak self] choice in self?.hotkey.choice = choice }.store(in: &cancellables)
        settings.$model.dropFirst().removeDuplicates().sink { [weak self] model in
            self?.transcriber.load(model: model)
        }.store(in: &cancellables)

        transcriber.load(model: settings.model)
    }

    /// The event tap can only start once Input Monitoring is granted; retried from the menu and onboarding.
    @discardableResult
    func startHotkey() -> Bool {
        let ok = hotkey.start()
        objectWillChange.send()
        return ok
    }

    // MARK: - Recording

    private func beginRecording() {
        guard phase == .idle else { return }
        guard Permissions.microphone == .authorized else {
            Permissions.requestMicrophone { _ in }
            overlay.flash("Murmur needs microphone access")
            return
        }
        watcher.flush()
        context = FocusReader.currentContext()
        do {
            try recorder.start()
        } catch {
            overlay.flash(error.localizedDescription)
            return
        }
        recordingStarted = Date()
        phase = .recording
        overlay.show(.listening)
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
            overlay.flash("Didn't catch that")
            return
        }
        phase = .processing
        overlay.show(.thinking)
        let context = self.context
        job = Task { [weak self] in
            await self?.process(samples: samples, context: context)
        }
    }

    // MARK: - Processing

    private func process(samples: [Float], context: AppContext) async {
        defer { phase = .idle }
        if !transcriber.isReady {
            overlay.show(.message("Loading speech model…"))
            await transcriber.waitUntilReady()
            guard transcriber.isReady else {
                overlay.flash("Speech model isn't ready: see Settings")
                return
            }
            overlay.show(.thinking)
        }

        let vocab = vocabulary.vocabulary
        let language = settings.language == "auto" ? nil : settings.language
        let raw: String
        do {
            raw = try await transcriber.transcribe(samples, prompt: vocab.whisperPrompt(), language: language)
        } catch {
            lastError = error.localizedDescription
            overlay.flash("Transcription failed")
            return
        }

        guard !DictationPipeline.isLikelyHallucination(raw) || samples.count > Int(AudioRecorder.sampleRate * 3) else {
            overlay.flash("Didn't catch that")
            return
        }

        let style = StyleResolver.resolve(context, overrides: settings.styleOverrides)
        let pipeline = DictationPipeline(vocabulary: vocab, options: settings.pipelineOptions)
        var result = pipeline.process(raw, style: style)

        if settings.polishWithAppleIntelligence,
           let polished = await Polisher.polish(result.text, style: style, vocabulary: vocab) {
            result.text = pipeline.finishPolished(polished, style: style)
        }

        guard !result.text.isEmpty || result.pressEnter else {
            overlay.flash("Didn't catch that")
            return
        }

        overlay.hide()
        // If you switched apps while Murmur was thinking, still type into what's focused now.
        if result.text.isEmpty {
            TextInserter.pressReturn()
        } else {
            TextInserter.insert(spacedForInsertion(result.text), pressEnter: result.pressEnter)
            history.add(result.text, app: context.appName, style: style)
            if settings.learnFromEdits, !result.pressEnter { watcher.watch(inserted: result.text) }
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
