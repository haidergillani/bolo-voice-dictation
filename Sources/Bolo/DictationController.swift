import AppKit
import ApplicationServices
import Combine
import BoloCore
import BoloSpeech

/// Hold the key → record (and transcribe as you go) → clean up → type it where your cursor is.
///
/// You can start the next dictation while the last one is still being finished; they're typed in order.
@MainActor
final class DictationController: ObservableObject {
    enum Phase: Equatable { case idle, recording, processing }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var lastError: String?

    let settings = AppSettings.shared
    let vocabulary = VocabularyStore.shared
    let history = History.shared
    let transcriber = Transcriber(modelsFolder: AppPaths.models)
    let overlay = OverlayPanel()

    private let hotkey = HotkeyMonitor()
    private let recorder = AudioRecorder()
    private let watcher = CorrectionWatcher()
    private var cancellables: Set<AnyCancellable> = []
    /// Set while you're holding the key.
    private var recording: Recording?
    /// The last dictation to finish recording; the next one waits for it.
    private var lastJob: Task<Void, Never>?
    private var unfinishedJobs = 0
    private let startSound = NSSound(named: NSSound.Name("Tink"))
    private let stopSound = NSSound(named: NSSound.Name("Pop"))

    private struct Recording {
        let id = UUID()
        let started = Date()
        let session: SpeechSession
        let context: Task<AppContext, Never>
        var feeding: Task<Void, Never>?
    }

    /// Called when you press the talk key but Bolo can't dictate yet, to show why.
    var onNeedsAttention: (() -> Void)?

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
        }

        settings.$hotkey.dropFirst().sink { [weak self] key in
            self?.hotkey.hotkey = key
            self?.objectWillChange.send()
        }.store(in: &cancellables)
        settings.$language.dropFirst().removeDuplicates().sink { [weak self] language in
            self?.transcriber.use(language: language)
        }.store(in: &cancellables)

        FocusReader.limitWaiting()
        if Permissions.microphone == .authorized { recorder.prepare() }
        transcriber.use(language: settings.language)
        DispatchQueue.global(qos: .utility).async {
            RomanUrdu.warmUp()
            AppPaths.removeUnusedModels()
        }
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
        guard recording == nil else { return }
        guard Permissions.microphone == .authorized else {
            Permissions.requestMicrophone { [weak self] granted in if granted { self?.recorder.prepare() } }
            onNeedsAttention?()
            return
        }
        if !transcriber.isReady {
            switch transcriber.state {
            case .loading: break  // seconds away: record now, and it's typed as soon as it's ready
            case .failed: transcriber.retry(); onNeedsAttention?(); return
            default: onNeedsAttention?(); return
            }
        }

        // The microphone first: everything else can happen while you're already talking.
        let session = SpeechSession(transcriber: transcriber)
        let app = NSWorkspace.shared.frontmostApplication
        let context = Task.detached(priority: .userInitiated) { app.map(FocusReader.context(of:)) ?? AppContext() }
        var new = Recording(session: session, context: context)
        let id = new.id
        recorder.start { [weak self] error in
            guard let self, self.recording?.id == id else { return }
            self.lastError = error.localizedDescription
            self.cancelRecording()
        }
        overlay.showListening()
        if settings.playSounds { startSound?.stop(); startSound?.play() }
        transcriber.wake()

        new.feeding = Task { [weak self] in
            // Give the key press itself some room before touching other apps.
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard !Task.isCancelled else { return }
            self?.watcher.flush()
            TextInserter.prepare()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 400_000_000)
                guard !Task.isCancelled, let self else { return }
                session.feed(self.recorder.samples(since: session.position))
            }
        }
        recording = new
        updatePhase()
    }

    private func cancelRecording() {
        guard let current = recording else { return }
        current.feeding?.cancel()
        current.session.cancel()
        recorder.cancel()
        recording = nil
        updatePhase()
        updateOverlay()
    }

    private func finishRecording() {
        guard let current = recording else { return }
        guard Date().timeIntervalSince(current.started) >= minimumHold else { return cancelRecording() }
        current.feeding?.cancel()
        recording = nil
        if settings.playSounds { stopSound?.stop(); stopSound?.play() }

        let previous = lastJob
        unfinishedJobs += 1
        updatePhase()
        updateOverlay()
        let audio = recorder.finish()
        lastJob = Task { [weak self] in
            let samples = await audio.value
            let result: Result<SpeechSession.Result, Error>
            do { result = .success(try await current.session.finish(samples)) } catch { result = .failure(error) }
            await previous?.value
            await self?.deliver(result, from: current, seconds: Double(samples.count) / AudioRecorder.sampleRate)
            guard let self else { return }
            self.unfinishedJobs -= 1
            self.updatePhase()
            self.updateOverlay()
        }
    }

    private func updatePhase() {
        let now: Phase = recording != nil ? .recording : unfinishedJobs > 0 ? .processing : .idle
        if now != phase { phase = now }
    }

    /// While you talk the waveform is yours; otherwise it shows Bolo thinking, then fades away.
    private func updateOverlay() {
        if recording != nil { return }
        if unfinishedJobs > 0 { overlay.showTranscribing() } else { overlay.hide() }
    }

    // MARK: - Typing

    private func deliver(_ result: Result<SpeechSession.Result, Error>, from recording: Recording, seconds: Double) async {
        let said: SpeechSession.Result
        switch result {
        case .success(let value): said = value
        case .failure(let error):
            lastError = error.localizedDescription
            return
        }
        guard !said.text.isEmpty else { return }
        // Whisper sometimes "hears" a stock phrase in a cough or a click.
        if !said.isEnglish, seconds < 3, DictationPipeline.isLikelyHallucination(said.text) { return }

        let vocab = vocabulary.vocabulary
        let context = await recording.context.value
        let style = StyleResolver.resolve(context, overrides: settings.styleOverrides)
        var options = settings.pipelineOptions
        options.romanUrdu = said.hasUrdu
        let pipeline = DictationPipeline(vocabulary: vocab, options: options)
        var output = pipeline.process(said.text, style: style)

        if settings.polishWithAppleIntelligence, !said.hasUrdu,
           let polished = await Polisher.polish(output.text, style: style, vocabulary: vocab) {
            output.text = pipeline.finishPolished(polished, style: style)
        }

        if output.text.isEmpty {
            if output.pressEnter { TextInserter.pressReturn() }
            return
        }
        history.add(output.text, app: context.appName, style: style)

        // If this took very long (the model was still loading) and you've moved on to another app,
        // don't surprise you there: it's in History.
        let waited = Date().timeIntervalSince(recording.started) - seconds
        if waited > 10, NSWorkspace.shared.frontmostApplication?.bundleIdentifier != context.bundleID { return }

        TextInserter.insert(spacedForInsertion(output.text), pressEnter: output.pressEnter)
        if settings.learnFromEdits, !output.pressEnter { watcher.watch(inserted: output.text) }
    }

    /// Add a space when continuing right after a word in the same field.
    private func spacedForInsertion(_ text: String) -> String {
        guard text.first.map({ $0.isLetter || $0.isNumber }) == true,
              let before = FocusReader.characterBeforeCursor(),
              !before.isWhitespace, !"(\u{201C}\"".contains(before) else { return text }
        return " " + text
    }

    func pasteLast() {
        guard let last = history.entries.first else { return }
        TextInserter.insert(last.text, pressEnter: false)
    }
}
