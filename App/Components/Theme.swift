import SwiftUI
import UIKit

/// System-based palette matching the ffpp design language: grouped backgrounds,
/// secondary system cards and standard iOS semantic colors instead of a custom
/// dark gradient theme.
enum AppTheme {
    static let accent = Color.accentColor
    static let green = Color.green
    static let amber = Color.orange
    static let red = Color.red
    static let purple = Color.purple

    static let background = Color(uiColor: .systemGroupedBackground)
    static let groupedBackground = Color(uiColor: .systemGroupedBackground)
    static let cardFill = Color(uiColor: .secondarySystemBackground)
    static let tertiaryFill = Color(uiColor: .tertiarySystemBackground)
    static let cardStroke = Color.primary.opacity(0.08)
    static let secondaryText = Color.secondary
    static let tertiaryText = Color.secondary.opacity(0.65)
    static let bannerFill = Color(uiColor: .secondarySystemBackground)
    static let terminalFill = Color(uiColor: .secondarySystemBackground)
    static let controlFill = Color(uiColor: .tertiarySystemFill)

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
    /// Standard ffpp-style rounded card on a secondary system background.
    func appCard(
        padding: CGFloat = 16,
        cornerRadius: CGFloat = 20,
        fill: Color = AppTheme.cardFill
    ) -> some View {
        self
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(fill)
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
            .foregroundStyle(isSelected ? Color.white : tint)
            .background(
                Capsule(style: .continuous)
                    .fill(isSelected ? tint : tint.opacity(0.14))
            )
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}
