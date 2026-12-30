import SwiftUI

extension BannerStyle {
    var tint: Color {
        switch self {
        case .info: return AppTheme.accent
        case .success: return AppTheme.green
        case .warning: return AppTheme.amber
        case .error: return AppTheme.red
        }
    }

    var iconName: String {
        switch self {
        case .info: return "info.circle.fill"
        case .success: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .error: return "xmark.octagon.fill"
        }
    }
}

/// Transient toast banner shown over the tab view.
struct BannerView: View {
    let message: BannerMessage
    let onDismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: message.style.iconName)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(message.style.tint)
                .padding(.top, 1)

            Text(message.text)
                .font(.footnote.weight(.medium))
                .foregroundStyle(.white)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 4)

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white.opacity(0.65))
                    .padding(4)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Закрыть уведомление")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(AppTheme.bannerFill)
        )
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(message.style.tint.opacity(0.16))
                .padding(1)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(message.style.tint.opacity(0.45), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
        .padding(.horizontal, 12)
    }
}

/// Persistent strip shown when the App Group container is unavailable.
struct ErrorStrip: View {
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(AppTheme.amber)
            Text(text)
                .font(.caption.weight(.medium))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.red.opacity(0.24))
        .overlay(alignment: .bottom) {
            Rectangle().fill(AppTheme.red.opacity(0.45)).frame(height: 1)
        }
    }
}
