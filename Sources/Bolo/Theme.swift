import SwiftUI

/// Bolo's look, taken from the app icon: warm amber → coral → rose on deep ink.
enum Brand {
    static let amber = Color(red: 1.00, green: 0.72, blue: 0.25)   // #FFB840
    static let coral = Color(red: 1.00, green: 0.42, blue: 0.29)   // #FF6B4A
    static let rose  = Color(red: 1.00, green: 0.30, blue: 0.48)   // #FF4D7A
    static let ink   = Color(red: 0.11, green: 0.10, blue: 0.19)   // #1C1A30
    static let inkDeep = Color(red: 0.05, green: 0.045, blue: 0.09)

    /// Main accent for controls, icons and highlights.
    static let accent = coral
    static let gradient = LinearGradient(colors: [amber, coral, rose], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let inkGradient = LinearGradient(colors: [Color(red: 0.13, green: 0.11, blue: 0.21), inkDeep],
                                            startPoint: .topLeading, endPoint: .bottomTrailing)
    static let wave = Gradient(colors: [amber, coral, rose])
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

/// The app icon drawn in SwiftUI: a warm speech bubble with a sound wave, on ink.
struct BoloMark: View {
    var size: CGFloat = 28

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous).fill(Brand.inkGradient)
            Circle()
                .fill(Brand.coral.opacity(0.35))
                .frame(width: size * 0.7, height: size * 0.7)
                .blur(radius: size * 0.14)
            SpeechBubble()
                .fill(Brand.gradient)
                .frame(width: size * 0.66, height: size * 0.62)
                .offset(y: size * 0.02)
            HStack(spacing: size * 0.045) {
                ForEach(Array([0.34, 0.64, 1.0, 0.72, 0.44].enumerated()), id: \.offset) { _, h in
                    Capsule().fill(Brand.ink).frame(width: size * 0.052, height: size * 0.3 * h)
                }
            }
            .offset(y: -size * 0.035)
        }
        .frame(width: size, height: size)
    }
}

/// Rounded speech bubble with a tail at the bottom left (matches the app icon).
struct SpeechBubble: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let body = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height * 0.76)
        p.addRoundedRect(in: body, cornerSize: CGSize(width: body.height * 0.34, height: body.height * 0.34),
                         style: .continuous)
        p.move(to: CGPoint(x: rect.minX + rect.width * 0.14, y: body.maxY - rect.height * 0.08))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.10, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.42, y: body.maxY - 0.5))
        p.closeSubpath()
        return p
    }
}
