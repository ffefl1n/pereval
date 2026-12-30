import SwiftUI

/// One location row with badge, transport summary, latency and ping actions.
struct LocationRow: View {
    let profile: ProfileMeta
    let isActive: Bool
    let latency: PingOutcome?
    let isPinging: Bool
    let isSwitching: Bool
    let onSelect: () -> Void
    let onPingURL: () -> Void
    let onPingTCP: () -> Void

    private var rowFill: Color {
        isActive ? AppTheme.accent.opacity(0.14) : Color.white.opacity(0.045)
    }

    private var rowStroke: Color {
        isActive ? AppTheme.accent.opacity(0.55) : Color.white.opacity(0.07)
    }

    var body: some View {
        HStack(alignment: .center, spacing: 6) {
            Button(action: onSelect) {
                HStack(alignment: .top, spacing: 11) {
                    ZStack {
                        Circle()
                            .fill(isActive ? AppTheme.accent : Color.white.opacity(0.10))
                            .frame(width: 32, height: 32)
                        Image(systemName: isActive ? "checkmark" : "globe.europe.africa.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(isActive ? Color.white : Color.white.opacity(0.72))
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        Text(profile.remarks)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)

                        HStack(spacing: 6) {
                            if let description = profile.serverDescription, !description.isEmpty {
                                ProfileBadgeView(description: description, style: profile.badgeStyle)
                            }
                            if let summary = profile.transportSummary {
                                Text(summary)
                                    .font(.caption2.weight(.semibold).monospaced())
                                    .foregroundStyle(AppTheme.secondaryText)
                                    .lineLimit(1)
                            }
                            if profile.hasBalancers {
                                Image(systemName: "arrow.triangle.branch")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(AppTheme.purple)
                                    .accessibilityLabel("Есть балансировщик")
                            }
                        }

                        if let latency {
                            LatencyBadge(outcome: latency)
                        }
                    }

                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isSwitching || isPinging)
            .opacity(isSwitching ? 0.6 : 1)

            if isSwitching || isPinging {
                ProgressView()
                    .controlSize(.small)
                    .tint(AppTheme.accent)
                    .frame(width: 30, height: 30)
            } else {
                Menu {
                    Button(action: onPingURL) {
                        Label("URL ping через Xray", systemImage: "bolt.fill")
                    }
                    Button(action: onPingTCP) {
                        Label("TCP ping (прямое соединение)", systemImage: "network")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(AppTheme.secondaryText)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(Color.white.opacity(0.06)))
                }
                .accessibilityLabel("Проверка задержки")
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(rowFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(rowStroke, lineWidth: 1)
        )
    }
}
