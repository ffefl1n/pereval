import SwiftUI

/// Badge built from `meta.serverDescription` (e.g. «Auto», «БС», «Резерв»).
struct ProfileBadgeView: View {
    let description: String?
    let style: ProfileBadgeStyle

    var body: some View {
        if let text = description?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
            let tint = AppTheme.tint(for: style)
            Text(text)
                .font(.caption2.weight(.bold))
                .lineLimit(1)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .foregroundStyle(tint)
                .background(tint.opacity(0.16), in: Capsule(style: .continuous))
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(tint.opacity(0.38), lineWidth: 1)
                )
        }
    }
}

/// Small latency pill: "URL 123 мс" / "TCP 45 мс" / "Ошибка".
struct LatencyBadge: View {
    let outcome: PingOutcome

    private var tint: Color {
        guard outcome.isSuccess, let ms = outcome.milliseconds else { return AppTheme.red }
        if ms < 100 { return AppTheme.green }
        if ms < 250 { return AppTheme.accent }
        if ms < 500 { return AppTheme.amber }
        return AppTheme.red
    }

    private var text: String {
        guard outcome.isSuccess, let ms = outcome.milliseconds else { return "недоступно" }
        let prefix = outcome.kind == .url ? "URL" : "TCP"
        return "\(prefix) \(ms) мс"
    }

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: outcome.isSuccess ? "bolt.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 8, weight: .bold))
            Text(text)
                .font(.caption2.weight(.semibold))
                .monospacedDigit()
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(tint.opacity(0.13), in: Capsule(style: .continuous))
    }
}
