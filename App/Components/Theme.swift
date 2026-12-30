import SwiftUI

enum AppTheme {
    static let accent = Color(red: 0.28, green: 0.78, blue: 0.98)
    static let accentDeep = Color(red: 0.24, green: 0.36, blue: 0.96)
    static let green = Color(red: 0.30, green: 0.85, blue: 0.60)
    static let amber = Color(red: 1.00, green: 0.73, blue: 0.28)
    static let red = Color(red: 1.00, green: 0.40, blue: 0.42)
    static let purple = Color(red: 0.72, green: 0.55, blue: 0.98)

    static let backgroundTop = Color(red: 0.035, green: 0.055, blue: 0.10)
    static let backgroundMid = Color(red: 0.055, green: 0.085, blue: 0.16)
    static let backgroundBottom = Color(red: 0.025, green: 0.035, blue: 0.075)

    static let background = LinearGradient(
        colors: [backgroundTop, backgroundMid, backgroundBottom],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let cardFill = Color.white.opacity(0.065)
    static let cardStroke = Color.white.opacity(0.10)
    static let secondaryText = Color.white.opacity(0.60)
    static let tertiaryText = Color.white.opacity(0.38)
    static let bannerFill = Color(red: 0.09, green: 0.11, blue: 0.18)
    static let terminalFill = Color.black.opacity(0.38)

    static func tint(for style: ProfileBadgeStyle) -> Color {
        switch style {
        case .auto: return accent
        case .bypass: return green
        case .backup: return amber
        case .neutral: return purple
        }
    }
}

extension View {
    /// Dark translucent card used across all screens.
    func appCard(padding: CGFloat = 16, cornerRadius: CGFloat = 24) -> some View {
        self
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(AppTheme.cardFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(AppTheme.cardStroke, lineWidth: 1)
            )
    }
}

/// Small capsule button style used for secondary actions (URL ping, refresh, filters).
struct SoftCapsuleButtonStyle: ButtonStyle {
    var tint: Color = AppTheme.accent
    var isSelected: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .foregroundStyle(isSelected ? Color.white : Color.white.opacity(0.82))
            .background(
                Capsule(style: .continuous)
                    .fill(isSelected ? tint.opacity(0.85) : Color.white.opacity(0.08))
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(isSelected ? Color.clear : Color.white.opacity(0.12), lineWidth: 1)
            )
            .opacity(configuration.isPressed ? 0.65 : 1)
    }
}
