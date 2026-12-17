import SwiftUI

/// Bolo's look, taken from the app icon: amber → pink → violet, with frosted glass.
enum Brand {
    static let amber  = Color(red: 1.00, green: 0.69, blue: 0.23)   // #FFB03B
    static let coral  = Color(red: 1.00, green: 0.38, blue: 0.28)   // #FF6248
    static let rose   = Color(red: 1.00, green: 0.25, blue: 0.51)   // #FF4081
    static let violet = Color(red: 0.49, green: 0.30, blue: 1.00)   // #7C4DFF
    static let ink    = Color(red: 0.10, green: 0.07, blue: 0.16)
    static let inkDeep = Color(red: 0.05, green: 0.04, blue: 0.09)

    /// Main accent for controls, icons and highlights.
    static let accent = rose
    /// The icon's background: warm in the top left, violet in the bottom right.
    static let gradient = LinearGradient(colors: [amber, coral, rose, violet],
                                         startPoint: .topLeading, endPoint: .bottomTrailing)
    /// Selected items (white text on top), so it stays in the higher-contrast pink → violet range.
    static let selection = LinearGradient(colors: [rose, violet], startPoint: .leading, endPoint: .trailing)
    static let wave = Gradient(colors: [amber, rose, violet])
}

/// A key drawn like a physical keycap.
struct KeyCap: View {
    let text: String
    var large = false

    var body: some View {
        Text(text)
            .font(.system(size: large ? 15 : 12, weight: .semibold, design: .rounded))
            .padding(.horizontal, large ? 12 : 8)
            .frame(minWidth: large ? 38 : 26, minHeight: large ? 32 : 22)
            .background(
                RoundedRectangle(cornerRadius: large ? 8 : 6, style: .continuous)
                    .fill(Color.primary.opacity(0.07))
                    .shadow(color: .black.opacity(0.18), radius: 0, x: 0, y: 1.5)
            )
            .overlay(
                RoundedRectangle(cornerRadius: large ? 8 : 6, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
            )
    }
}

struct KeyCaps: View {
    let hotkey: Hotkey
    var large = false

    var body: some View {
        HStack(spacing: 5) {
            ForEach(Array(hotkey.keycaps.enumerated()), id: \.offset) { _, cap in
                KeyCap(text: cap, large: large)
            }
        }
    }
}

/// A rounded panel used throughout Settings.
struct Card<Content: View>: View {
    var title: String? = nil
    var subtitle: String? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13, weight: .semibold))
                    if let subtitle {
                        Text(subtitle).font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                }
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }
}

/// One setting: label and explanation on the left, control on the right.
struct SettingRow<Control: View>: View {
    let title: String
    var detail: String? = nil
    @ViewBuilder var control: Control

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13))
                if let detail {
                    Text(detail).font(.system(size: 11.5)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            control
        }
    }
}

struct StatusDot: View {
    let ok: Bool
    var body: some View {
        Circle()
            .fill(ok ? Color.green : Color.orange)
            .frame(width: 7, height: 7)
            .shadow(color: (ok ? Color.green : Color.orange).opacity(0.6), radius: 3)
    }
}

/// Page title used at the top of each Settings section.
struct PageHeader: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 22, weight: .bold, design: .rounded))
            Text(subtitle).font(.system(size: 13)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The app icon drawn in SwiftUI: a frosted-glass disc with a sound wave, on the brand gradient.
struct BoloMark: View {
    var size: CGFloat = 28

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous).fill(Brand.gradient)
            GlassDisc(diameter: size * 0.6, bars: [0.35, 0.7, 1.0, 0.6, 0.3], barWidth: size * 0.05)
        }
        .frame(width: size, height: size)
    }
}

/// White sound-wave bars on a frosted circle, as in the icon.
struct GlassDisc: View {
    let diameter: CGFloat
    var bars: [Double] = [0.35, 0.7, 1.0, 0.6, 0.3]
    var barWidth: CGFloat

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.white.opacity(0.18))
                .background(Circle().fill(.ultraThinMaterial).opacity(0.5))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.7), lineWidth: max(0.75, diameter * 0.02)))
                .shadow(color: Color(red: 0.3, green: 0, blue: 0.25).opacity(0.25), radius: diameter * 0.08, y: diameter * 0.04)
            HStack(spacing: barWidth * 0.8) {
                ForEach(Array(bars.enumerated()), id: \.offset) { _, h in
                    Capsule().fill(.white).frame(width: barWidth, height: max(barWidth, diameter * 0.52 * CGFloat(h)))
                }
            }
        }
        .frame(width: diameter, height: diameter)
    }
}
