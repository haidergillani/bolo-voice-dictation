import AppKit
import SwiftUI

/// What the floating pill shows.
final class OverlayModel: ObservableObject {
    enum Phase: Equatable {
        case hidden
        case listening(since: Date)
        case transcribing
        case done(words: Int, sent: Bool)
        case notice(text: String, symbol: String, warning: Bool)
    }

    @Published var phase: Phase = .hidden
    @Published var visible = false

    static let historyLength = 48
    /// Recent loudness, oldest first, 0...1. Read every frame by the waveform.
    private(set) var history = [CGFloat](repeating: 0, count: OverlayModel.historyLength)
    private var smoothed: CGFloat = 0

    func push(level: Float) {
        let target = CGFloat(level)
        // Fast attack, slower release: the wave jumps with your voice and eases down.
        let k: CGFloat = target > smoothed ? 0.6 : 0.18
        smoothed += (target - smoothed) * k
        history.removeFirst()
        history.append(smoothed)
    }

    func resetLevels() {
        smoothed = 0
        history = [CGFloat](repeating: 0, count: OverlayModel.historyLength)
    }

    var currentLevel: CGFloat { history.last ?? 0 }
}

// MARK: - Views

struct OverlayView: View {
    @ObservedObject var model: OverlayModel

    var body: some View {
        VStack {
            Spacer(minLength: 0)
            pill
                .scaleEffect(model.visible ? 1 : 0.86, anchor: .bottom)
                .opacity(model.visible ? 1 : 0)
                .offset(y: model.visible ? 0 : 8)
                .animation(.spring(response: 0.32, dampingFraction: 0.78), value: model.visible)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, 14)
        .environment(\.colorScheme, .dark)
    }

    private var pill: some View {
        HStack(spacing: 12) {
            content
        }
        .padding(.leading, 12)
        .padding(.trailing, 16)
        .frame(height: 44)
        .background(PillBackground(glow: glowColor, glowStrength: glowStrength))
        .fixedSize()
        .animation(.spring(response: 0.35, dampingFraction: 0.82), value: model.phase)
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .listening(let since):
            ListeningOrb(model: model)
            LiveWaveform(model: model)
                .frame(width: 168, height: 26)
            ElapsedTime(since: since)
        case .transcribing:
            ProcessingOrb()
            ThinkingWave()
                .frame(width: 112, height: 22)
            Text("Transcribing")
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.9))
        case .done(let words, let sent):
            Image(systemName: sent ? "paperplane.fill" : "checkmark")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(Circle().fill(Color.green.gradient))
                .transition(.scale.combined(with: .opacity))
            Text(sent ? "Sent" : "Inserted")
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
            Text("\(words) word\(words == 1 ? "" : "s")")
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.55))
        case .notice(let text, let symbol, let warning):
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(warning ? Color.orange : Brand.accent)
                .frame(width: 26, height: 26)
                .background(Circle().fill(Color.white.opacity(0.08)))
            Text(text)
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.92))
                .lineLimit(1)
        case .hidden:
            EmptyView()
        }
    }

    private var glowColor: Color {
        switch model.phase {
        case .listening: return Brand.accent
        case .transcribing: return Brand.violet
        case .done: return .green
        case .notice(_, _, let warning): return warning ? .orange : Brand.accent
        case .hidden: return .clear
        }
    }

    private var glowStrength: Double {
        if case .listening = model.phase { return 0.55 }
        return 0.3
    }
}

private struct PillBackground: View {
    let glow: Color
    let glowStrength: Double

    var body: some View {
        ZStack {
            Capsule(style: .continuous)
                .fill(Brand.inkDeep.opacity(0.94))
            Capsule(style: .continuous)
                .fill(LinearGradient(colors: [.white.opacity(0.10), .clear], startPoint: .top, endPoint: .center))
            Capsule(style: .continuous)
                .strokeBorder(
                    LinearGradient(colors: [glow.opacity(0.75), .white.opacity(0.12), glow.opacity(0.45)],
                                   startPoint: .leading, endPoint: .trailing),
                    lineWidth: 1
                )
        }
        .shadow(color: glow.opacity(glowStrength), radius: 14, x: 0, y: 2)
        .shadow(color: .black.opacity(0.45), radius: 10, x: 0, y: 6)
    }
}

/// A gradient orb that swells with your voice.
private struct ListeningOrb: View {
    @ObservedObject var model: OverlayModel

    var body: some View {
        TimelineView(.animation) { timeline in
            orb(at: timeline.date.timeIntervalSinceReferenceDate, level: model.currentLevel)
        }
    }

    // Kept as separate, explicitly typed steps so the compiler checks it quickly.
    private func orb(at t: Double, level: CGFloat) -> some View {
        let breathe = CGFloat(0.5 + 0.5 * sin(t * 3))
        let haloScale: CGFloat = 1 + level * 0.55 + breathe * 0.06
        let coreScale: CGFloat = 1 + level * 0.25
        let spin = Angle.radians(t * 1.6)
        let fill = AngularGradient(gradient: Brand.wave, center: .center, angle: spin)
        return ZStack {
            Circle()
                .fill(Brand.accent.opacity(0.35))
                .frame(width: 26, height: 26)
                .scaleEffect(haloScale)
                .blur(radius: 4)
            Circle()
                .fill(fill)
                .frame(width: 18, height: 18)
                .scaleEffect(coreScale)
            Image(systemName: "mic.fill")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.white)
        }
        .frame(width: 28, height: 28)
    }
}

private struct ProcessingOrb: View {
    var body: some View {
        TimelineView(.animation) { timeline in
            spinner(angle: .radians(timeline.date.timeIntervalSinceReferenceDate * 5))
        }
    }

    private func spinner(angle: Angle) -> some View {
        let style = StrokeStyle(lineWidth: 2.5, lineCap: .round)
        let gradient = AngularGradient(gradient: Brand.wave, center: .center)
        return ZStack {
            Circle().stroke(Color.white.opacity(0.12), lineWidth: 2.5)
            Circle().trim(from: 0, to: 0.3).stroke(gradient, style: style).rotationEffect(angle)
        }
        .frame(width: 20, height: 20)
        .frame(width: 28, height: 28)
    }
}

/// Mirrored bars: the newest sound is in the middle and ripples outwards.
private struct LiveWaveform: View {
    @ObservedObject var model: OverlayModel
    let bars = 27

    var body: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                let history = model.history
                let barWidth: CGFloat = 3
                let gap = (size.width - CGFloat(bars) * barWidth) / CGFloat(bars - 1)
                let center = bars / 2
                for i in 0..<bars {
                    let d = abs(i - center)
                    let sample = history[max(0, history.count - 1 - d * 2)]
                    // Louder in the middle, gentle idle shimmer so it never looks frozen.
                    let envelope = 1 - CGFloat(d) / CGFloat(center + 3)
                    let idle: CGFloat = 0.10 + 0.05 * CGFloat(sin(t * 4.2 + Double(i) * 0.55))
                    let level: CGFloat = min(1, max(idle, sample * 1.25) * envelope + 0.04)
                    let h: CGFloat = max(barWidth, size.height * level)
                    let x = CGFloat(i) * (barWidth + gap)
                    let rect = CGRect(x: x, y: (size.height - h) / 2, width: barWidth, height: h)
                    ctx.fill(Path(roundedRect: rect, cornerRadius: barWidth / 2),
                             with: .linearGradient(Brand.wave, startPoint: CGPoint(x: 0, y: 0),
                                                   endPoint: CGPoint(x: size.width, y: 0)))
                }
            }
        }
    }
}

/// A travelling wave while Whisper works.
private struct ThinkingWave: View {
    let bars = 18

    var body: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                let barWidth: CGFloat = 3
                let gap = (size.width - CGFloat(bars) * barWidth) / CGFloat(bars - 1)
                for i in 0..<bars {
                    let phase = t * 6 - Double(i) * 0.45
                    let v: Double = 0.5 + 0.5 * sin(phase)
                    let h: CGFloat = max(barWidth, size.height * (0.18 + 0.55 * CGFloat(v * v)))
                    let x = CGFloat(i) * (barWidth + gap)
                    let rect = CGRect(x: x, y: (size.height - h) / 2, width: barWidth, height: h)
                    ctx.opacity = 0.45 + 0.55 * v
                    ctx.fill(Path(roundedRect: rect, cornerRadius: barWidth / 2),
                             with: .linearGradient(Brand.wave, startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)))
                }
            }
        }
    }
}

private struct ElapsedTime: View {
    let since: Date

    var body: some View {
        TimelineView(.periodic(from: since, by: 1)) { timeline in
            let s = max(0, Int(timeline.date.timeIntervalSince(since)))
            Text(String(format: "%d:%02d", s / 60, s % 60))
                .font(.system(size: 12, weight: .medium, design: .rounded).monospacedDigit())
                .foregroundStyle(.white.opacity(0.6))
                .frame(minWidth: 30, alignment: .trailing)
        }
    }
}

// MARK: - Panel

/// A click-through panel near the bottom of the screen that never steals focus.
final class OverlayPanel {
    let model = OverlayModel()
    private var panel: NSPanel?
    private var hideWork: DispatchWorkItem?
    private var orderOutWork: DispatchWorkItem?

    func showListening() {
        model.resetLevels()
        present(.listening(since: Date()))
    }

    func showTranscribing() { present(.transcribing) }

    func showDone(words: Int, sent: Bool) {
        present(.done(words: words, sent: sent))
        hide(after: 1.1)
    }

    func notice(_ text: String, symbol: String = "info.circle", warning: Bool = false, seconds: Double = 2.4) {
        present(.notice(text: text, symbol: symbol, warning: warning))
        hide(after: seconds)
    }

    func hide() {
        hideWork?.cancel()
        model.visible = false
        let work = DispatchWorkItem { [weak self] in
            self?.panel?.orderOut(nil)
            self?.model.phase = .hidden
        }
        orderOutWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    private func hide(after seconds: Double) {
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.hide() }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func present(_ phase: OverlayModel.Phase) {
        hideWork?.cancel()
        orderOutWork?.cancel()
        let wasVisible = model.visible
        model.phase = phase
        let panel = self.panel ?? makePanel()
        self.panel = panel
        if !wasVisible { position(panel) }
        panel.orderFrontRegardless()
        if !wasVisible {
            // Let the panel appear first so the pop-in animation runs.
            DispatchQueue.main.async { self.model.visible = true }
        }
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 110),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        let host = NSHostingView(rootView: OverlayView(model: model))
        host.frame = panel.contentRect(forFrameRect: panel.frame)
        panel.contentView = host
        return panel
    }

    private func position(_ panel: NSPanel) {
        // The screen with the mouse is almost always the one you're typing on.
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        guard let frame = screen?.visibleFrame else { return }
        let size = panel.frame.size
        panel.setFrameOrigin(NSPoint(x: frame.midX - size.width / 2, y: frame.minY + 8))
    }
}
