import AppKit
import SwiftUI

// MARK: - Color Palette (Reverse: 1999 — Cinematic Dark Film-Noir & Editorial Gallery)

public enum R1999Palette {
    // Deep Obsidian Charcoal & Smoked Surfaces
    public static let obsidianVoid    = Color(hex: 0x09090D)
    public static let obsidianBase    = Color(hex: 0x0E0D13)
    public static let obsidianSurface = Color(hex: 0x16151D)
    public static let obsidianRaised  = Color(hex: 0x1E1D27)

    // Smoked Translucent Glass Fills
    public static let glassDark       = Color(hex: 0x100F15).opacity(0.76)
    public static let glassElevated   = Color(hex: 0x171620).opacity(0.82)
    public static let glassInset      = Color(hex: 0x0B0A0F).opacity(0.58)
    public static let glassSidebar    = Color(hex: 0x0C0B10).opacity(0.84)

    // Signature Reverse: 1999 Vermilion-Rust Accent (Official Key CTA & Focal Highlights)
    public static let vermilionBright = Color(hex: 0xE35D3E)
    public static let vermilion       = Color(hex: 0xD14C2E)
    public static let vermilionDeep   = Color(hex: 0x9F331C)

    // Metallic Champagne Brass Gold (Editorial Hairlines, Numerals, Accents)
    public static let goldBright      = Color(hex: 0xF0D49B)
    public static let champagneGold   = Color(hex: 0xDEB973)
    public static let brassMuted      = Color(hex: 0xB49257)
    public static let brassDeep       = Color(hex: 0x7A6136)
    public static let brassHairline   = Color(hex: 0xDEB973).opacity(0.28)
    public static let brassBorderHot  = Color(hex: 0xEBC986).opacity(0.58)

    // Chalk Ivory Typography
    public static let ivoryPrimary    = Color(hex: 0xF5F0E6)
    public static let ivorySecondary  = Color(hex: 0xB9B1A5)
    public static let ivoryMuted      = Color(hex: 0x817B72)

    // Semantic Status Accents (Tuned for Dark Film-Noir Contrast)
    public static let statusSuccess   = Color(hex: 0x5CC492)
    public static let statusWarning   = Color(hex: 0xE6AD55)
    public static let statusDanger    = Color(hex: 0xE6645C)
    public static let statusInfo      = Color(hex: 0x6BB5D6)

    // Console Terminal
    public static let consoleBg       = Color(hex: 0x08080C).opacity(0.88)
    public static let consoleText     = Color(hex: 0xEAE4D8)
    public static let consoleMuted    = Color(hex: 0x7F7A72)

    // Gradients
    public static let vermilionCTAGradient = LinearGradient(
        colors: [Color(hex: 0xDF5839), Color(hex: 0xBD3F24)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    public static let champagneGoldGradient = LinearGradient(
        colors: [Color(hex: 0xEED093), Color(hex: 0xC69D55)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    public static let glassTopSheen = LinearGradient(
        colors: [Color.white.opacity(0.11), Color.white.opacity(0.02), Color.clear],
        startPoint: .top,
        endPoint: .bottom
    )
}

public extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

// MARK: - Typography

public enum R1999Font {
    private static let hasSongtiSC: Bool = {
        NSFont(name: "Songti SC", size: 16) != nil
    }()

    /// Editorial serif display title (Songti SC / New York serif fallback)
    public static func display(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        if hasSongtiSC {
            let psName: String
            switch weight {
            case .bold, .heavy, .black:
                psName = "STSongti-SC-Bold"
            case .light, .thin, .ultraLight:
                psName = "STSongti-SC-Light"
            default:
                psName = "STSongti-SC-Regular"
            }
            if NSFont(name: psName, size: size) != nil {
                return .custom(psName, size: size)
            }
        }
        return .system(size: size, weight: weight, design: .serif)
    }

    /// Crisp Latin serif for "1999", Roman numerals & editorial timestamps
    public static func chronometer(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }

    /// Tracked uppercase archival eyebrow
    public static func eyebrow(_ size: CGFloat = 10) -> Font {
        .system(size: size, weight: .semibold, design: .default)
    }

    /// Clean PingFang SC / SF Pro UI body
    public static func body(_ size: CGFloat = 13, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .default)
    }

    /// SF Mono technical readouts
    public static func mono(_ size: CGFloat = 11.5, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

// MARK: - Editorial Ornaments & Film Registration Marks

public struct DiamondOrnament: Shape {
    public init() {}
    public func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
        path.closeSubpath()
        return path
    }
}

public struct OrnamentalDivider: View {
    public var color: Color = R1999Palette.champagneGold.opacity(0.32)
    public var showCenterDiamond: Bool = true

    public init(color: Color = R1999Palette.champagneGold.opacity(0.32), showCenterDiamond: Bool = true) {
        self.color = color
        self.showCenterDiamond = showCenterDiamond
    }

    public var body: some View {
        HStack(spacing: 8) {
            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [color.opacity(0.08), color],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(height: 0.8)

            if showCenterDiamond {
                DiamondOrnament()
                    .fill(color.opacity(0.95))
                    .frame(width: 6, height: 6)
            }

            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [color, color.opacity(0.08)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(height: 0.8)
        }
    }
}

public struct CornerBracketsOverlay: View {
    public var color: Color
    public var length: CGFloat = 9
    public var inset: CGFloat = 5

    public init(color: Color, length: CGFloat = 9, inset: CGFloat = 5) {
        self.color = color
        self.length = length
        self.inset = inset
    }

    public var body: some View {
        GeometryReader { geo in
            Path { p in
                let w = geo.size.width
                let h = geo.size.height
                let i = inset
                let l = length

                p.move(to: CGPoint(x: i, y: i + l))
                p.addLine(to: CGPoint(x: i, y: i))
                p.addLine(to: CGPoint(x: i + l, y: i))

                p.move(to: CGPoint(x: w - i - l, y: i))
                p.addLine(to: CGPoint(x: w - i, y: i))
                p.addLine(to: CGPoint(x: w - i, y: i + l))

                p.move(to: CGPoint(x: i, y: h - i - l))
                p.addLine(to: CGPoint(x: i, y: h - i))
                p.addLine(to: CGPoint(x: i + l, y: h - i))

                p.move(to: CGPoint(x: w - i - l, y: h - i))
                p.addLine(to: CGPoint(x: w - i, y: h - i))
                p.addLine(to: CGPoint(x: w - i, y: h - i - l))
            }
            .stroke(color, lineWidth: 0.9)
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Smoked Translucent Glass Card (Dark Film-Noir Gallery Container)

public struct SmokedGlassCard<Content: View>: View {
    public let eyebrow: String?
    public let title: String?
    public let subtitle: String?
    public let padding: CGFloat
    public let accentBorder: Bool
    public let content: Content

    public init(
        eyebrow: String? = nil,
        title: String? = nil,
        subtitle: String? = nil,
        padding: CGFloat = 18,
        accentBorder: Bool = false,
        @ViewBuilder content: () -> Content
    ) {
        self.eyebrow = eyebrow
        self.title = title
        self.subtitle = subtitle
        self.padding = padding
        self.accentBorder = accentBorder
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if eyebrow != nil || title != nil {
                VStack(alignment: .leading, spacing: 3) {
                    if let eyebrow {
                        HStack(spacing: 6) {
                            DiamondOrnament()
                                .fill(R1999Palette.vermilionBright)
                                .frame(width: 5, height: 5)
                            Text(eyebrow.uppercased())
                                .font(R1999Font.eyebrow(9.5))
                                .tracking(2.0)
                                .foregroundStyle(R1999Palette.champagneGold)
                        }
                    }
                    if let title {
                        Text(title)
                            .font(R1999Font.display(17.5, weight: .bold))
                            .foregroundStyle(R1999Palette.ivoryPrimary)
                    }
                    if let subtitle {
                        Text(subtitle)
                            .font(R1999Font.body(12))
                            .foregroundStyle(R1999Palette.ivorySecondary)
                    }
                }
            }

            content
        }
        .padding(padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(.ultraThinMaterial)
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(R1999Palette.glassDark)
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(R1999Palette.glassTopSheen)
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: accentBorder
                            ? [R1999Palette.goldBright.opacity(0.65), R1999Palette.brassMuted.opacity(0.28)]
                            : [R1999Palette.champagneGold.opacity(0.34), Color.white.opacity(0.08)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
        )
        .overlay(
            CornerBracketsOverlay(
                color: R1999Palette.champagneGold.opacity(accentBorder ? 0.55 : 0.28),
                length: 8,
                inset: 5
            )
        )
        .shadow(color: Color.black.opacity(0.45), radius: 18, x: 0, y: 8)
    }
}

// MARK: - Fallback Vector Emblem

public struct BrassSuitcaseEmblem: View {
    public var size: CGFloat = 44

    public init(size: CGFloat = 44) {
        self.size = size
    }

    public var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(hex: 0x221E28), Color(hex: 0x0C0B10)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                        .strokeBorder(R1999Palette.champagneGoldGradient, lineWidth: max(1.2, size * 0.032))
                )

            Circle()
                .strokeBorder(R1999Palette.champagneGold.opacity(0.6), lineWidth: max(0.8, size * 0.02))
                .padding(size * 0.14)

            Text("1999")
                .font(R1999Font.chronometer(size * 0.27, weight: .bold))
                .tracking(0.6)
                .foregroundStyle(R1999Palette.goldBright)
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.45), radius: 6, x: 0, y: 3)
    }
}

// MARK: - Chronometer Step Badge (Roman Numerals I / II / III / IV)

public enum ChronometerStepState: Equatable {
    case pending
    case active
    case completed
    case warning
}

public struct ChronometerBadge: View {
    public let roman: String
    public let state: ChronometerStepState
    public var size: CGFloat = 36

    public init(roman: String, state: ChronometerStepState, size: CGFloat = 36) {
        self.roman = roman
        self.state = state
        self.size = size
    }

    public var body: some View {
        ZStack {
            Circle()
                .strokeBorder(outerRingColor, lineWidth: state == .active ? 1.8 : 1.0)
                .frame(width: size, height: size)

            Circle()
                .fill(fillColor)
                .frame(width: size - 6, height: size - 6)

            if state == .completed {
                Image(systemName: "checkmark")
                    .font(.system(size: size * 0.36, weight: .bold))
                    .foregroundStyle(R1999Palette.obsidianVoid)
            } else {
                Text(roman)
                    .font(R1999Font.chronometer(size * 0.38, weight: .bold))
                    .foregroundStyle(textColor)
            }
        }
        .frame(width: size, height: size)
        .shadow(color: state == .active ? R1999Palette.vermilion.opacity(0.45) : .clear, radius: 8)
    }

    private var outerRingColor: Color {
        switch state {
        case .pending:   return R1999Palette.brassMuted.opacity(0.4)
        case .active:    return R1999Palette.vermilionBright
        case .completed: return R1999Palette.statusSuccess.opacity(0.9)
        case .warning:   return R1999Palette.statusWarning
        }
    }

    private var fillColor: Color {
        switch state {
        case .pending:   return R1999Palette.obsidianSurface
        case .active:    return R1999Palette.vermilion
        case .completed: return R1999Palette.statusSuccess
        case .warning:   return R1999Palette.statusWarning.opacity(0.18)
        }
    }

    private var textColor: Color {
        switch state {
        case .pending:   return R1999Palette.ivorySecondary
        case .active:    return R1999Palette.ivoryPrimary
        case .completed: return R1999Palette.obsidianVoid
        case .warning:   return R1999Palette.statusWarning
        }
    }
}

// MARK: - Status Pill Badge (Tuned for Dark Smoked Glass)

public enum StatusTone: Equatable {
    case success
    case warning
    case danger
    case info
    case neutral
    case gold
    case vermilion
}

public struct StatusPill: View {
    public let text: String
    public let tone: StatusTone
    public var icon: String?

    public init(_ text: String, tone: StatusTone = .neutral, icon: String? = nil) {
        self.text = text
        self.tone = tone
        self.icon = icon
    }

    public var body: some View {
        HStack(spacing: 5) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .semibold))
            } else {
                Circle()
                    .fill(foregroundColor)
                    .frame(width: 6, height: 6)
            }

            Text(text)
                .font(R1999Font.body(11.5, weight: .medium))
                .lineLimit(1)
        }
        .foregroundStyle(foregroundColor)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(
            Capsule(style: .continuous)
                .fill(backgroundColor)
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(borderColor, lineWidth: 0.9)
        )
    }

    private var foregroundColor: Color {
        switch tone {
        case .success:   return R1999Palette.statusSuccess
        case .warning:   return R1999Palette.statusWarning
        case .danger:    return R1999Palette.statusDanger
        case .info:      return R1999Palette.statusInfo
        case .neutral:   return R1999Palette.ivorySecondary
        case .gold:      return R1999Palette.goldBright
        case .vermilion: return Color(hex: 0xFFB5A3)
        }
    }

    private var backgroundColor: Color {
        switch tone {
        case .success:   return R1999Palette.statusSuccess.opacity(0.14)
        case .warning:   return R1999Palette.statusWarning.opacity(0.15)
        case .danger:    return R1999Palette.statusDanger.opacity(0.16)
        case .info:      return R1999Palette.statusInfo.opacity(0.15)
        case .neutral:   return Color.white.opacity(0.07)
        case .gold:      return R1999Palette.champagneGold.opacity(0.16)
        case .vermilion: return R1999Palette.vermilion.opacity(0.24)
        }
    }

    private var borderColor: Color {
        switch tone {
        case .success:   return R1999Palette.statusSuccess.opacity(0.40)
        case .warning:   return R1999Palette.statusWarning.opacity(0.42)
        case .danger:    return R1999Palette.statusDanger.opacity(0.45)
        case .info:      return R1999Palette.statusInfo.opacity(0.40)
        case .neutral:   return Color.white.opacity(0.14)
        case .gold:      return R1999Palette.champagneGold.opacity(0.48)
        case .vermilion: return R1999Palette.vermilionBright.opacity(0.55)
        }
    }
}

// MARK: - Bespoke Button Styles (Official Launcher Polish)

/// Signature Reverse: 1999 Vermilion-Rust Hero CTA button
public struct VermilionPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    public var large: Bool

    public init(large: Bool = false) {
        self.large = large
    }

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(R1999Font.body(large ? 14.5 : 13, weight: .semibold))
            .foregroundStyle(R1999Palette.ivoryPrimary)
            .padding(.horizontal, large ? 22 : 16)
            .padding(.vertical, large ? 11 : 8.5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(R1999Palette.vermilionCTAGradient)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [R1999Palette.goldBright.opacity(0.75), R1999Palette.vermilionBright.opacity(0.5)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.1
                    )
            )
            .shadow(
                color: isEnabled ? R1999Palette.vermilion.opacity(configuration.isPressed ? 0.25 : 0.45) : .clear,
                radius: large ? 14 : 8,
                x: 0,
                y: 4
            )
            .opacity(isEnabled ? (configuration.isPressed ? 0.90 : 1.0) : 0.38)
            .scaleEffect(configuration.isPressed ? 0.985 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Brushed Champagne-Gold secondary primary button
public struct ChampagneGoldButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(R1999Font.body(13, weight: .semibold))
            .foregroundStyle(R1999Palette.obsidianVoid)
            .padding(.horizontal, 16)
            .padding(.vertical, 8.5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(R1999Palette.champagneGoldGradient)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(R1999Palette.goldBright.opacity(0.85), lineWidth: 1)
            )
            .opacity(isEnabled ? (configuration.isPressed ? 0.88 : 1.0) : 0.38)
            .scaleEffect(configuration.isPressed ? 0.985 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Smoked Glass secondary button with subtle champagne hairline
public struct SmokedGlassButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(R1999Font.body(12.5, weight: .medium))
            .foregroundStyle(R1999Palette.ivoryPrimary)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.white.opacity(configuration.isPressed ? 0.14 : 0.08))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(R1999Palette.champagneGold.opacity(0.42), lineWidth: 0.95)
            )
            .opacity(isEnabled ? 1.0 : 0.38)
            .scaleEffect(configuration.isPressed ? 0.985 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Crimson destructive button for Trash cleanup
public struct CrimsonDestructiveButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(R1999Font.body(12.5, weight: .semibold))
            .foregroundStyle(R1999Palette.ivoryPrimary)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(hex: 0xA8322E))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(R1999Palette.statusDanger.opacity(0.75), lineWidth: 1)
            )
            .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1.0) : 0.35)
            .scaleEffect(configuration.isPressed ? 0.985 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: - Custom Dark Film-Noir Segmented Control (Replaces Default macOS Gray Picker)

public struct NoirSegmentedPicker<Option: Hashable & Identifiable>: View {
    public let options: [Option]
    @Binding public var selection: Option
    public let label: (Option) -> String

    public init(
        options: [Option],
        selection: Binding<Option>,
        label: @escaping (Option) -> String
    ) {
        self.options = options
        self._selection = selection
        self.label = label
    }

    public var body: some View {
        HStack(spacing: 4) {
            ForEach(options) { option in
                let isSelected = (selection == option)
                Button {
                    withAnimation(.easeOut(duration: 0.16)) {
                        selection = option
                    }
                } label: {
                    Text(label(option))
                        .font(R1999Font.body(12.5, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? R1999Palette.obsidianVoid : R1999Palette.ivorySecondary)
                        .lineLimit(1)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .frame(maxWidth: .infinity)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isSelected ? AnyShapeStyle(R1999Palette.champagneGoldGradient) : AnyShapeStyle(Color.clear))
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(R1999Palette.glassInset)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(R1999Palette.brassHairline, lineWidth: 0.9)
        )
    }
}

// MARK: - Editorial Page Header

public struct NoirPageHeader<Trailing: View>: View {
    public let eyebrow: String
    public let title: String
    public let subtitle: String
    public let trailing: Trailing

    public init(
        eyebrow: String,
        title: String,
        subtitle: String,
        @ViewBuilder trailing: () -> Trailing = { EmptyView() }
    ) {
        self.eyebrow = eyebrow
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .bottom, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 7) {
                        Rectangle()
                            .fill(R1999Palette.vermilionBright)
                            .frame(width: 14, height: 2)
                        Text(eyebrow.uppercased())
                            .font(R1999Font.eyebrow(10))
                            .tracking(2.2)
                            .foregroundStyle(R1999Palette.champagneGold)
                    }

                    Text(title)
                        .font(R1999Font.display(26, weight: .bold))
                        .foregroundStyle(R1999Palette.ivoryPrimary)

                    Text(subtitle)
                        .font(R1999Font.body(12.5))
                        .foregroundStyle(R1999Palette.ivorySecondary)
                }

                Spacer(minLength: 12)

                trailing
            }

            OrnamentalDivider()
        }
    }
}

// MARK: - Technical Key-Value Row

public struct TechnicalReadoutRow: View {
    public let label: String
    public let value: String
    public var isMonospace: Bool = true
    public var accentColor: Color = R1999Palette.ivoryPrimary

    public init(label: String, value: String, isMonospace: Bool = true, accentColor: Color = R1999Palette.ivoryPrimary) {
        self.label = label
        self.value = value
        self.isMonospace = isMonospace
        self.accentColor = accentColor
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(R1999Font.body(12, weight: .medium))
                .foregroundStyle(R1999Palette.ivorySecondary)
                .frame(minWidth: 118, alignment: .leading)

            Spacer(minLength: 8)

            Text(value)
                .font(isMonospace ? R1999Font.mono(11.5, weight: .medium) : R1999Font.body(12.5, weight: .medium))
                .foregroundStyle(accentColor)
                .textSelection(.enabled)
                .multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 3)
    }
}

// MARK: - Archival Dark Console Log Box

public struct ArchivalConsoleView: View {
    public let text: String
    public var placeholder: String = "等待输出..."
    public var minHeight: CGFloat = 130
    public var maxHeight: CGFloat = 230

    public init(text: String, placeholder: String = "等待输出...", minHeight: CGFloat = 130, maxHeight: CGFloat = 230) {
        self.text = text
        self.placeholder = placeholder
        self.minHeight = minHeight
        self.maxHeight = maxHeight
    }

    public var body: some View {
        ScrollViewReader { proxy in
            ScrollView([.vertical, .horizontal]) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(text.isEmpty ? placeholder : text)
                        .font(R1999Font.mono(11.5))
                        .foregroundStyle(text.isEmpty ? R1999Palette.consoleMuted : R1999Palette.consoleText)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)

                    Color.clear
                        .frame(height: 1)
                        .id("console-bottom")
                }
            }
            .onChange(of: text) { _, _ in
                withAnimation(.easeOut(duration: 0.15)) {
                    proxy.scrollTo("console-bottom", anchor: .bottom)
                }
            }
        }
        .frame(minHeight: minHeight, maxHeight: maxHeight)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(R1999Palette.consoleBg)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(R1999Palette.brassHairline, lineWidth: 1)
        )
    }
}
