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

/// Just a coloured waveform near the bottom of the screen: no background, no circle.
/// It follows your voice while you talk and rolls gently while Whisper works.
/// Notices (like "Didn't catch that") show as a short caption instead.
struct OverlayView: View {
    @ObservedObject var model: OverlayModel

    var body: some View {
        VStack {
            Spacer(minLength: 0)
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, 20)
        .opacity(model.visible ? 1 : 0)
        .scaleEffect(model.visible ? 1 : 0.85, anchor: .bottom)
        .animation(.easeOut(duration: 0.35), value: model.visible)
        .animation(.easeInOut(duration: 0.2), value: model.phase)
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .listening:
            Waveform(model: model, thinking: false)
        case .transcribing:
            Waveform(model: model, thinking: true)
        case .notice(let text, let symbol, let warning):
            NoticeCaption(text: text, symbol: symbol, warning: warning)
        case .done, .hidden:
            EmptyView()
        }
    }
}

/// Bars in the brand gradient. Listening: the middle bar is your voice right now and older
/// sound ripples out to the sides. Thinking: a soft wave rolls across.
private struct Waveform: View {
    @ObservedObject var model: OverlayModel
    let thinking: Bool
    static let bars = 13
    static let barWidth: CGFloat = 3.5
    static let gap: CGFloat = 3
    static let maxHeight: CGFloat = 30

    var body: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                draw(in: &ctx, size: size, t: t)
            }
        }
        .frame(width: CGFloat(Waveform.bars) * (Waveform.barWidth + Waveform.gap) - Waveform.gap,
               height: Waveform.maxHeight)
        // A faint shadow so it stays visible on white pages too.
        .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
    }

    private func draw(in ctx: inout GraphicsContext, size: CGSize, t: Double) {
        let history = model.history
        let center = Waveform.bars / 2
        let shading = GraphicsContext.Shading.linearGradient(
            Brand.wave, startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0))
        for i in 0..<Waveform.bars {
            let h = height(bar: i, center: center, history: history, t: t, size: size)
            let x = CGFloat(i) * (Waveform.barWidth + Waveform.gap)
            let rect = CGRect(x: x, y: (size.height - h) / 2, width: Waveform.barWidth, height: h)
            ctx.fill(Path(roundedRect: rect, cornerRadius: Waveform.barWidth / 2), with: shading)
        }
    }

    private func height(bar i: Int, center: Int, history: [CGFloat], t: Double, size: CGSize) -> CGFloat {
        let minH: CGFloat = Waveform.barWidth
        let d = abs(i - center)
        if thinking {
            let wave: Double = 0.5 + 0.5 * sin(t * 6 - Double(i) * 0.6)
            return minH + (size.height * 0.5 - minH) * CGFloat(wave)
        }
        let sample: CGFloat = history[max(0, history.count - 1 - d * 2)]
        let envelope: CGFloat = 1 - CGFloat(d) / CGFloat(center + 2)
        let idle: CGFloat = 0.08 + 0.04 * CGFloat(sin(t * 4 + Double(i) * 0.7))
        let amount: CGFloat = min(1, max(idle, sample * 1.5 * envelope))
        return minH + (size.height - minH) * amount
    }
}

private struct NoticeCaption: View {
    let text: String
    let symbol: String
    let warning: Bool

    var body: some View {
        Label(text, systemImage: symbol)
            .font(.system(size: 12, weight: .medium, design: .rounded))
            .foregroundStyle(.white.opacity(0.92))
            .lineLimit(2)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Capsule().fill(Brand.inkDeep.opacity(0.88)))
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

    /// Errors and notes don't get a caption: the waveform just fades away, like after a success.
    func notice(_ text: String, symbol: String = "info.circle", warning: Bool = false, seconds: Double = 2.4) {
        hide()
    }

    func hide() {
        hideWork?.cancel()
        model.visible = false
        let work = DispatchWorkItem { [weak self] in
            self?.panel?.orderOut(nil)
            self?.model.phase = .hidden
        }
        orderOutWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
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
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 90),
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
