import SwiftUI
import UIKit

enum EvaAppearance: String {
    case light, dark
    static let storageKey = "eva.appearance"
    var colorScheme: ColorScheme { self == .dark ? .dark : .light }
}

enum EvaPreferences {
    static let store: UserDefaults = {
        #if DEBUG
        if ProcessInfo.processInfo.environment["IOL_UI_TESTING"] == "1",
           let store = UserDefaults(suiteName: "demo.brujula.eva.ui-tests") {
            if ProcessInfo.processInfo.arguments.contains("--reset-eva-test-preferences") {
                store.removePersistentDomain(forName: "demo.brujula.eva.ui-tests")
            }
            return store
        }
        #endif
        return .standard
    }()
}

enum Palette {
    static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((hex >> 16) & 255) / 255,
                           green: CGFloat((hex >> 8) & 255) / 255,
                           blue: CGFloat(hex & 255) / 255, alpha: 1)
        })
    }

    static let canvas = adaptive(0xF7F7FB, 0x0B0624)
    static let paper = adaptive(0xFFFFFF, 0x140D3A)
    static let mist = adaptive(0xF9F8FF, 0x1B134A)
    static let lavender = adaptive(0xEEEBFF, 0x22185C)
    static let ink = adaptive(0x13084E, 0xF5F4FF)
    static let muted = adaptive(0x636780, 0xA19BC4)
    static let line = adaptive(0xE6E8F2, 0x2C2066)
    static let strongLine = adaptive(0xC9C3F5, 0x612BFF)
    static let accent = adaptive(0x612BFF, 0x7C4DFF)
    static let violet = accent
    static let bracket = adaptive(0x612BFF, 0x00E599)
    static let positive = adaptive(0x007A52, 0x00E599)
    static let positiveSurface = adaptive(0xE6FBF3, 0x102C3C)
    static let danger = adaptive(0xC81540, 0xFF4D6D)
    static let dangerSurface = adaptive(0xFFE4E6, 0x36132F)
    static let warning = adaptive(0xA95A00, 0xFACC15)
    static let warningSurface = adaptive(0xFEF3C7, 0x322C37)
    static let tabSurface = paper
    static let inactive = muted
    static let mint = Color(red: 0, green: 229 / 255, blue: 153 / 255)
    static let navy = Color(red: 19 / 255, green: 8 / 255, blue: 78 / 255)
    static let header = LinearGradient(
        colors: [adaptive(0x612BFF, 0x1E105E), adaptive(0x5724F3, 0x3A19A6), adaptive(0x4F1EE6, 0x160B42)],
        startPoint: .topLeading, endPoint: .bottomTrailing)
}

enum EvaTone {
    case accent, positive, warning, danger, neutral
    var color: Color {
        switch self {
        case .accent: Palette.accent
        case .positive: Palette.positive
        case .warning: Palette.warning
        case .danger: Palette.danger
        case .neutral: Palette.muted
        }
    }
    var surface: Color {
        switch self {
        case .accent: Palette.lavender
        case .positive: Palette.positiveSurface
        case .warning: Palette.warningSurface
        case .danger: Palette.dangerSurface
        case .neutral: Palette.mist
        }
    }
}

struct EvaEyebrow: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased())
            .font(.system(.caption2, design: .monospaced, weight: .semibold))
            .tracking(0.8).foregroundStyle(Palette.muted)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct EvaBadge: View {
    let text: String
    var tone = EvaTone.accent
    var icon: String? = nil
    var body: some View {
        HStack(spacing: 5) {
            if let icon { Image(systemName: icon) }
            Text(text.uppercased())
        }
        .font(.system(.caption2, design: .monospaced, weight: .semibold))
        .foregroundStyle(tone.color)
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(tone.surface, in: Capsule())
        .overlay { Capsule().stroke(tone.color.opacity(0.25), lineWidth: 1) }
        .accessibilityElement(children: .combine)
    }
}

struct EvaCard<Content: View>: View {
    let title: String
    var subtitle: String? = nil
    var icon: String? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                if let icon {
                    Image(systemName: icon).foregroundStyle(Palette.accent)
                        .font(.system(.subheadline, weight: .semibold))
                }
                VStack(alignment: .leading, spacing: 3) {
                    if let subtitle { EvaEyebrow(subtitle) }
                    Text(title).font(.headline).foregroundStyle(Palette.ink)
                        .accessibilityAddTraits(.isHeader)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 15).padding(.vertical, 13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.mist)
            Rectangle().fill(Palette.line).frame(height: 1).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 14) { content }
                .frame(maxWidth: .infinity, alignment: .leading).padding(15)
        }
        .background(Palette.paper, in: RoundedRectangle(cornerRadius: 16))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .panel(radius: 16)
    }
}

struct EvaCornerBrackets: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 1, y: 15))
        path.addLine(to: CGPoint(x: 1, y: 6))
        path.addQuadCurve(to: CGPoint(x: 6, y: 1), control: CGPoint(x: 1, y: 1))
        path.addLine(to: CGPoint(x: 15, y: 1))
        path.move(to: CGPoint(x: rect.maxX - 15, y: 1))
        path.addLine(to: CGPoint(x: rect.maxX - 6, y: 1))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - 1, y: 6), control: CGPoint(x: rect.maxX - 1, y: 1))
        path.addLine(to: CGPoint(x: rect.maxX - 1, y: 15))
        return path
    }
}

struct EvaPanelModifier: ViewModifier {
    let fill: Color
    let radius: CGFloat
    let shadow: Bool
    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: radius).fill(fill)
                    .shadow(color: shadow ? Palette.navy.opacity(0.07) : .clear, radius: 12, y: 5)
            }
            .overlay { RoundedRectangle(cornerRadius: radius).stroke(Palette.line, lineWidth: 1) }
            .overlay { EvaCornerBrackets().stroke(Palette.bracket.opacity(0.65), lineWidth: 1.5).allowsHitTesting(false).accessibilityHidden(true) }
    }
}

struct EvaButtonStyle: ButtonStyle {
    enum Variant { case primary, secondary, danger }
    var variant = Variant.primary
    var expand = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let tint = variant == .danger ? Palette.danger : Palette.accent
        configuration.label
            .font(.system(.subheadline, weight: .semibold))
            .foregroundStyle(!enabled ? Palette.muted : variant == .secondary ? tint : Color.white)
            .padding(.horizontal, 15).padding(.vertical, 12)
            .frame(maxWidth: expand ? .infinity : nil, minHeight: 46)
            .background(!enabled ? Palette.mist : variant == .secondary ? Palette.lavender : tint,
                        in: RoundedRectangle(cornerRadius: 11))
            .overlay { RoundedRectangle(cornerRadius: 11).stroke(!enabled ? Palette.line : tint.opacity(0.25), lineWidth: 1) }
            .opacity(configuration.isPressed && enabled ? 0.8 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

struct EvaTextFieldStyle: TextFieldStyle {
    func _body(configuration: TextField<_Label>) -> some View {
        configuration
            .font(.system(.subheadline, design: .monospaced))
            .foregroundStyle(Palette.ink).tint(Palette.accent)
            .padding(.horizontal, 13).padding(.vertical, 13)
            .frame(minHeight: 48)
            .background(Palette.paper, in: RoundedRectangle(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).stroke(Palette.strongLine.opacity(0.7), lineWidth: 1) }
    }
}

struct EvaCheckboxStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: configuration.isOn ? "checkmark.square.fill" : "square")
                    .font(.system(size: 23, weight: .medium))
                    .foregroundStyle(configuration.isOn ? Palette.positive : Palette.accent)
                configuration.label.font(.subheadline).foregroundStyle(Palette.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }.padding(13).frame(minHeight: 48)
                .background(configuration.isOn ? Palette.positiveSurface : Palette.lavender,
                            in: RoundedRectangle(cornerRadius: 11))
                .overlay { RoundedRectangle(cornerRadius: 11).stroke(configuration.isOn ? Palette.positive.opacity(0.5) : Palette.strongLine, lineWidth: 1) }
        }.buttonStyle(.plain)
            .accessibilityValue(configuration.isOn ? "Activado" : "Desactivado")
            .accessibilityAddTraits(configuration.isOn ? .isSelected : [])
    }
}

struct EvaGrid: View {
    var body: some View {
        Canvas { context, size in
            var lines = Path()
            for y in stride(from: 0.0, through: size.height, by: 24) {
                lines.move(to: CGPoint(x: 0, y: y)); lines.addLine(to: CGPoint(x: size.width, y: y))
            }
            for x in stride(from: 0.0, through: size.width, by: 40) {
                lines.move(to: CGPoint(x: x, y: 0)); lines.addLine(to: CGPoint(x: x, y: size.height))
            }
            context.stroke(lines, with: .color(Palette.line), lineWidth: 0.6)
        }.accessibilityHidden(true).allowsHitTesting(false)
    }
}

struct EvaTestEnvironment: ViewModifier {
    func body(content: Content) -> some View {
        #if DEBUG
        if ProcessInfo.processInfo.environment["IOL_UI_TEST_LARGE_TYPE"] == "1" {
            content.dynamicTypeSize(.accessibility3)
        } else { content }
        #else
        content
        #endif
    }
}

struct EvaGroupBoxStyle: GroupBoxStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            configuration.label.font(.headline).padding(14)
                .frame(maxWidth: .infinity, alignment: .leading).background(Palette.mist)
            Rectangle().fill(Palette.line).frame(height: 1)
            configuration.content.padding(14)
        }.clipShape(RoundedRectangle(cornerRadius: 16)).panel()
    }
}

struct EvaOperationSteps: View {
    let current: Int
    private let labels = ["Definir", "Revisar", "Confirmar"]
    var body: some View {
        HStack(spacing: 6) {
            ForEach(labels.indices, id: \.self) { index in
                VStack(spacing: 6) {
                    Image(systemName: current > index ? "checkmark.circle.fill" : "\(index + 1).circle")
                        .font(.system(size: 20, weight: .medium))
                    Text(labels[index]).font(.system(.caption2, design: .monospaced, weight: .semibold))
                        .lineLimit(1).minimumScaleFactor(0.85)
                }
                .foregroundStyle(current > index ? Palette.positive : current == index ? Palette.accent : Palette.muted)
                .frame(maxWidth: .infinity).padding(.vertical, 10)
                .background(current == index ? Palette.lavender : Palette.mist, in: RoundedRectangle(cornerRadius: 9))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(labels[index] + (current > index ? ", completado" : current == index ? ", actual" : ", pendiente"))
            }
        }
    }
}
