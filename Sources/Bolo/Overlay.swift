import AppKit
import SwiftUI

/// What the floating indicator shows.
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

/// One small circle near the bottom of the screen. It pulses with your voice while you talk,
/// spins while Whisper works, and ticks when the text is in. Notices get a short caption above it.
struct OverlayView: View {
    @ObservedObject var model: OverlayModel

    var body: some View {
        VStack(spacing: 10) {
            Spacer(minLength: 0)
            if case .notice(let text, _, let warning) = model.phase {
                NoticeCaption(text: text, warning: warning)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
            Bubble(model: model)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, 16)
        .scaleEffect(model.visible ? 1 : 0.6, anchor: .bottom)
        .opacity(model.visible ? 1 : 0)
        .animation(.spring(response: 0.3, dampingFraction: 0.72), value: model.visible)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: model.phase)
        .environment(\.colorScheme, .dark)
    }
}

private struct Bubble: View {
    @ObservedObject var model: OverlayModel
    static let size: CGFloat = 46

    var body: some View {
        ZStack {
            if case .listening = model.phase {
                PulseRings(model: model)
            }
            Circle()
                .fill(Brand.inkDeep.opacity(0.92))
                .overlay(Circle().strokeBorder(AngularGradient(gradient: Brand.wave, center: .center), lineWidth: 1.2).opacity(0.7))
                .shadow(color: glow.opacity(0.55), radius: 10)
                .shadow(color: .black.opacity(0.4), radius: 6, y: 3)
                .frame(width: Bubble.size, height: Bubble.size)
            core
        }
        .frame(width: 120, height: 120)
    }

    @ViewBuilder private var core: some View {
        switch model.phase {
        case .listening:
            ListeningCore(model: model)
        case .transcribing:
            ProcessingCore()
        case .done(_, let sent):
            Image(systemName: sent ? "paperplane.fill" : "checkmark")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(Circle().fill(Color.green.gradient))
                .transition(.scale.combined(with: .opacity))
        case .notice(_, let symbol, let warning):
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(warning ? Color.orange : Brand.accent)
        case .hidden:
            EmptyView()
        }
    }

    private var glow: Color {
        switch model.phase {
        case .listening: return Brand.rose
        case .transcribing: return Brand.violet
        case .done: return .green
        case .notice(_, _, let warning): return warning ? .orange : Brand.rose
        case .hidden: return .clear
        }
    }
}

/// Rings that ripple outwards; louder speech makes them bigger and brighter.
private struct PulseRings: View {
    @ObservedObject var model: OverlayModel

    var body: some View {
        TimelineView(.animation) { timeline in
            rings(at: timeline.date.timeIntervalSinceReferenceDate, level: model.currentLevel)
        }
    }

    private func rings(at t: Double, level: CGFloat) -> some View {
        let gradient = AngularGradient(gradient: Brand.wave, center: .center, angle: .radians(t * 1.2))
        let halo: CGFloat = 1 + level * 0.55
        return ZStack {
            Circle()
                .fill(Brand.rose.opacity(0.18 + Double(level) * 0.35))
                .frame(width: Bubble.size, height: Bubble.size)
                .scaleEffect(halo)
                .blur(radius: 8)
            ForEach(0..<3, id: \.self) { i in
                ring(index: i, t: t, level: level, gradient: gradient)
            }
        }
    }

    private func ring(index: Int, t: Double, level: CGFloat, gradient: AngularGradient) -> some View {
        let p: Double = (t * 0.85 + Double(index) / 3).truncatingRemainder(dividingBy: 1)
        let reach: CGFloat = 0.25 + level * 0.95
        let scale: CGFloat = 1 + CGFloat(p) * reach
        let opacity: Double = (1 - p) * (0.2 + Double(level) * 0.8)
        return Circle()
            .stroke(gradient, lineWidth: 2)
            .frame(width: Bubble.size, height: Bubble.size)
            .scaleEffect(scale)
            .opacity(opacity)
    }
}

/// The gradient mic in the middle, swelling slightly with your voice.
private struct ListeningCore: View {
    @ObservedObject var model: OverlayModel

    var body: some View {
        TimelineView(.animation) { timeline in
            core(at: timeline.date.timeIntervalSinceReferenceDate, level: model.currentLevel)
        }
    }

    private func core(at t: Double, level: CGFloat) -> some View {
        let fill = AngularGradient(gradient: Brand.wave, center: .center, angle: .radians(t * 1.6))
        let scale: CGFloat = 1 + level * 0.22
        return ZStack {
            Circle().fill(fill).frame(width: 32, height: 32).scaleEffect(scale)
            Image(systemName: "mic.fill")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
        }
    }
}

/// A spinning gradient arc around a soft wave while Whisper works.
private struct ProcessingCore: View {
    var body: some View {
        TimelineView(.animation) { timeline in
            spinner(angle: .radians(timeline.date.timeIntervalSinceReferenceDate * 5))
        }
    }

    private func spinner(angle: Angle) -> some View {
        let style = StrokeStyle(lineWidth: 2.5, lineCap: .round)
        let gradient = AngularGradient(gradient: Brand.wave, center: .center)
        return ZStack {
            Circle().trim(from: 0, to: 0.3).stroke(gradient, style: style).rotationEffect(angle)
                .frame(width: 36, height: 36)
            Image(systemName: "waveform")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))
        }
    }
}

private struct NoticeCaption: View {
    let text: String
    let warning: Bool

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .medium, design: .rounded))
            .foregroundStyle(.white.opacity(0.92))
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Capsule().fill(Brand.inkDeep.opacity(0.9)))
            .overlay(Capsule().strokeBorder((warning ? Color.orange : Color.white).opacity(0.18), lineWidth: 1))
            .padding(.bottom, -28)  // sit just above the circle, inside the ripple area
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
        hide(after: 0.8)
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
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 190),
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
