import NetworkExtension
import SwiftUI
import UIKit

/// Main screen recreated from the ffpp design: animated status line, large round
/// power button, selected server card (or a prompt to pick one) and the device/HWID card.
struct DashboardView: View {
    @Environment(AppModel.self) private var model
    @State private var isPulsing = false

    private var isBusy: Bool {
        switch model.vpnStatus {
        case .connecting, .disconnecting, .reasserting:
            return true
        default:
            return false
        }
    }

    private var statusColor: Color {
        switch model.vpnStatus {
        case .connected:
            return .green
        case .connecting, .reasserting:
            return .orange
        case .disconnecting:
            return .gray
        case .disconnected, .invalid:
            return .blue
        @unknown default:
            return .red
        }
    }

    private var statusText: String {
        switch model.vpnStatus {
        case .connected:
            return "Подключено"
        case .connecting, .reasserting:
            return "Подключение..."
        case .disconnecting:
            return "Отключение..."
        case .disconnected, .invalid:
            return "Отключено"
        @unknown default:
            return "Неизвестно"
        }
    }

    private var buttonCaption: String {
        switch model.vpnStatus {
        case .connected, .connecting, .reasserting:
            return "ВКЛ"
        default:
            return "ВЫКЛ"
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppTheme.background.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 20) {
                        statusSection
                        connectButton

                        if let errorMessage = model.tunnelError ?? model.vpnError {
                            errorCard(errorMessage)
                        }

                        serverCard
                        bottomCard
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 32)
                }
                .scrollIndicators(.hidden)
            }
            .navigationTitle("Pereval")
            .navigationBarTitleDisplayMode(.large)
            .onAppear {
                updatePulse(isBusy)
            }
            .onChange(of: isBusy) { _, busy in
                updatePulse(busy)
            }
        }
    }

    // MARK: - Status

    private var statusSection: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 8, height: 8)
                    .opacity(isBusy ? (isPulsing ? 1.0 : 0.4) : 1.0)

                Text(statusText)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
            }

            if model.vpnStatus == .connected {
                Text(DisplayFormat.duration(model.elapsedSeconds))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.top, 4)
    }

    // MARK: - Power button

    private var connectButton: some View {
        Button {
            Task { await model.toggleConnection() }
        } label: {
            ZStack {
                if isBusy {
                    Circle()
                        .stroke(statusColor.opacity(0.35), lineWidth: 2)
                        .frame(width: 188, height: 188)
                        .scaleEffect(isPulsing ? 1.08 : 0.96)
                        .opacity(isPulsing ? 0.0 : 0.85)
                } else {
                    Circle()
                        .fill(statusColor.opacity(0.18))
                        .frame(width: 196, height: 196)
                }

                Circle()
                    .fill(statusColor)
                    .frame(width: 160, height: 160)
                    .shadow(color: statusColor.opacity(0.35), radius: 18, y: 8)

                VStack(spacing: 6) {
                    Image(systemName: "power")
                        .font(.system(size: 44, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)

                    Text(buttonCaption)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white.opacity(0.88))
                }
            }
            .frame(width: 210, height: 210)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(model.vpnStatus == .disconnecting || model.switchingProfileKey != nil)
        .accessibilityLabel(buttonCaption)
        .accessibilityHint(
            model.vpnStatus == .connected
                ? "Нажмите, чтобы отключить VPN"
                : "Нажмите, чтобы подключить VPN"
        )
    }

    private func updatePulse(_ busy: Bool) {
        if busy {
            isPulsing = false
            withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) {
                isPulsing = true
            }
        } else {
            withAnimation(.easeInOut(duration: 0.25)) {
                isPulsing = false
            }
        }
    }

    // MARK: - Error

    private func errorCard(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(AppTheme.red)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 3) {
                Text("Ошибка сборки конфигурации узла")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .appCard(padding: 14)
    }

    // MARK: - Selected server

    @ViewBuilder
    private var serverCard: some View {
        if let subscription = model.activeSubscription, let profile = model.activeProfile {
            Button {
                model.selectedTab = .servers
            } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(profile.remarks)
                            .font(.headline)
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)

                        HStack(spacing: 6) {
                            if let description = profile.serverDescription, !description.isEmpty {
                                ProfileBadgeView(description: description, style: profile.badgeStyle)
                            }
                            if let summary = profile.transportSummary {
                                Text(summary)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            if profile.hasBalancers {
                                Image(systemName: "arrow.triangle.branch")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(AppTheme.purple)
                            }
                        }

                        HStack(spacing: 5) {
                            Image(systemName: "antenna.radiowaves.left.and.right")
                                .font(.caption2.weight(.semibold))
                            Text(subscription.title)
                                .font(.caption)
                                .lineLimit(1)
                        }
                        .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 8)

                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .appCard(padding: 16)
            }
            .buttonStyle(.plain)
        } else {
            Button {
                model.selectedTab = .subscriptions
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "server.rack")
                        .font(.title3)
                        .foregroundStyle(.secondary)

                    Text("Выберите сервер для подключения")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)

                    Spacer(minLength: 8)

                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .appCard(padding: 16)
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Device / HWID card

    private var bottomCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                model.selectedTab = .subscriptions
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "plus.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.blue)
                    Text("Добавьте подписку или узел")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)

            Divider()

            HStack(spacing: 8) {
                Image(systemName: "iphone")
                    .font(.footnote)
                    .foregroundStyle(.blue)
                Text("Устройство:")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(UIDevice.current.name)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }

            HStack(spacing: 8) {
                Image(systemName: "lock.shield")
                    .font(.footnote)
                    .foregroundStyle(.green)
                Text("Happ HWID:")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(model.deviceHWID)
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
                Button {
                    UIPasteboard.general.string = model.deviceHWID
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    model.showBanner("HWID скопирован в буфер обмена", style: .success)
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Скопировать HWID")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .appCard(padding: 16)
    }
}
