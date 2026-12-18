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

/// One small circle near the bottom of the screen with a live waveform inside: the bars move
/// with your voice while you talk, and roll gently while Whisper works. Notices get a short
/// caption above it.
struct OverlayView: View {
    @ObservedObject var model: OverlayModel

    var body: some View {
        VStack(spacing: 8) {
            Spacer(minLength: 0)
            if case .notice(let text, _, let warning) = model.phase {
                NoticeCaption(text: text, warning: warning)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
            Bubble(model: model)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, 18)
        .scaleEffect(model.visible ? 1 : 0.6, anchor: .bottom)
        .opacity(model.visible ? 1 : 0)
        .animation(.spring(response: 0.3, dampingFraction: 0.75), value: model.visible)
        .animation(.easeInOut(duration: 0.25), value: model.phase)
        .environment(\.colorScheme, .dark)
    }
}

private struct Bubble: View {
    @ObservedObject var model: OverlayModel
    static let size: CGFloat = 44

    var body: some View {
        ZStack {
            Circle()
                .fill(fill)
                .overlay(Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 1))
                .shadow(color: shadowColor.opacity(0.45), radius: 9, y: 2)
                .shadow(color: .black.opacity(0.35), radius: 5, y: 3)
            core
        }
        .frame(width: Bubble.size, height: Bubble.size)
    }

    private var fill: AnyShapeStyle {
        switch model.phase {
        case .listening, .transcribing: return AnyShapeStyle(Brand.gradient)
        default: return AnyShapeStyle(Brand.inkDeep.opacity(0.92))
        }
    }

    @ViewBuilder private var core: some View {
        switch model.phase {
        case .listening:
            VoiceBars(model: model, thinking: false)
        case .transcribing:
            VoiceBars(model: model, thinking: true)
        case .notice(_, let symbol, let warning):
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(warning ? Color.orange : Brand.rose)
        case .done, .hidden:
            EmptyView()
        }
    }

    private var shadowColor: Color {
        switch model.phase {
        case .listening: return Brand.rose
        case .transcribing: return Brand.violet
        case .notice(_, _, let warning): return warning ? .orange : .black
        default: return .clear
        }
    }
}

/// Five white bars. Listening: their height follows your voice. Thinking: a soft rolling wave.
private struct VoiceBars: View {
    @ObservedObject var model: OverlayModel
    let thinking: Bool
    static let shape: [CGFloat] = [0.45, 0.75, 1.0, 0.75, 0.45]

    var body: some View {
        TimelineView(.animation) { timeline in
            bars(at: timeline.date.timeIntervalSinceReferenceDate)
        }
    }

    private func bars(at t: Double) -> some View {
        let level: CGFloat = model.currentLevel
        return HStack(spacing: 3) {
            ForEach(0..<5, id: \.self) { i in
                Capsule()
                    .fill(Color.white)
                    .frame(width: 3.5, height: height(for: i, t: t, level: level))
            }
        }
        .frame(height: 24)
    }

    private func height(for i: Int, t: Double, level: CGFloat) -> CGFloat {
        let maxH: CGFloat = 22
        let minH: CGFloat = 4
        if thinking {
            let wave = 0.5 + 0.5 * sin(t * 6 - Double(i) * 0.9)
            return minH + (maxH * 0.6 - minH) * CGFloat(wave)
        }
        // A little independent wobble per bar so it looks alive even at a steady volume.
        let wobble: CGFloat = 0.82 + 0.18 * CGFloat(sin(t * 9 + Double(i) * 1.7))
        let idle: CGFloat = 0.18 + 0.06 * CGFloat(sin(t * 3 + Double(i)))
        let amount: CGFloat = max(idle, min(1, level * 1.6) * VoiceBars.shape[i] * wobble)
        return minH + (maxH - minH) * amount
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

    /// The text is in: just get out of the way.
    func showDone(words: Int, sent: Bool) {
        hide()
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
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 140),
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
