import NetworkExtension
import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @State private var showPicker = false

    var body: some View {
        NavigationStack {
            ZStack {
                AppTheme.background.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 18) {
                        header
                        connectSection
                        if let errorMessage = model.tunnelError ?? model.vpnError {
                            errorCard(errorMessage)
                        }
                        locationCard
                        speedCards
                        subscriptionCard
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 32)
                }
                .scrollIndicators(.hidden)
            }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showPicker) {
                ProfilePickerView()
                    .environment(model)
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Pereval")
                .font(.system(size: 32, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
            Text("Xray-core · Happ / v2rayN JSON Subscription")
                .font(.caption)
                .foregroundStyle(AppTheme.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Connect button & status

    private var connectSection: some View {
        VStack(spacing: 8) {
            ConnectButton(
                status: model.vpnStatus,
                elapsed: model.elapsedSeconds
            ) {
                Task { await model.toggleConnection() }
            }

            HStack(spacing: 8) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 8, height: 8)
                Text(model.statusTitle)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
            }

            Text(statusDetail)
                .font(.caption)
                .foregroundStyle(AppTheme.secondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 2)
    }

    private var statusColor: Color {
        switch model.vpnStatus {
        case .connected: return AppTheme.green
        case .connecting, .disconnecting, .reasserting: return AppTheme.amber
        default: return AppTheme.secondaryText
        }
    }

    private var statusDetail: String {
        switch model.vpnStatus {
        case .connected:
            if let profile = model.activeProfile {
                return "Трафик идёт через «\(profile.remarks)»"
            }
            return "VPN подключён"
        case .connecting:
            return "Xray-core запускается, применяются настройки TUN…"
        case .disconnecting:
            return "Останавливаем Xray-core и HevSocks5Tunnel…"
        case .reasserting:
            return "Система переподключает туннель…"
        case .disconnected, .invalid:
            if model.activeProfile == nil {
                return "Добавьте подписку и выберите локацию"
            }
            return "Нажмите на кнопку, чтобы включить VPN"
        @unknown default:
            return ""
        }
    }

    private func errorCard(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(AppTheme.red)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                Text("Ошибка запуска VPN")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                Text(message)
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(AppTheme.red.opacity(0.13))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(AppTheme.red.opacity(0.35), lineWidth: 1)
        )
    }

    // MARK: - Active location card

    private var locationCard: some View {
        Button {
            showPicker = true
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("Локация", systemImage: "mappin.and.ellipse")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.secondaryText)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(AppTheme.tertiaryText)
                }

                if let subscription = model.activeSubscription, let profile = model.activeProfile {
                    VStack(alignment: .leading, spacing: 9) {
                        Text(profile.remarks)
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.leading)

                        HStack(spacing: 6) {
                            if let description = profile.serverDescription, !description.isEmpty {
                                ProfileBadgeView(description: description, style: profile.badgeStyle)
                            }
                            if let summary = profile.transportSummary {
                                Text(summary)
                                    .font(.system(.caption2, design: .monospaced).weight(.semibold))
                                    .foregroundStyle(AppTheme.secondaryText)
                            }
                            if profile.hasBalancers {
                                Text("BALANCER")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(AppTheme.purple)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 4)
                                    .background(AppTheme.purple.opacity(0.14), in: Capsule(style: .continuous))
                            }
                        }

                        HStack(spacing: 6) {
                            Image(systemName: "antenna.radiowaves.left.and.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(AppTheme.secondaryText)
                            Text(subscription.title)
                                .font(.caption)
                                .foregroundStyle(AppTheme.secondaryText)
                                .lineLimit(1)
                        }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Локация не выбрана")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                        Text("Добавьте подписку во вкладке «Локации» и выберите сервер.")
                            .font(.caption)
                            .foregroundStyle(AppTheme.secondaryText)
                            .multilineTextAlignment(.leading)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .appCard(padding: 16)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Speeds

    private var speedCards: some View {
        HStack(spacing: 12) {
            SpeedCard(
                title: "Загрузка ↓",
                symbol: "arrow.down",
                tint: AppTheme.green,
                speed: DisplayFormat.rate(model.downloadSpeed),
                total: DisplayFormat.bytes(model.stats.downloadBytes)
            )
            SpeedCard(
                title: "Отдача ↑",
                symbol: "arrow.up",
                tint: AppTheme.accent,
                speed: DisplayFormat.rate(model.uploadSpeed),
                total: DisplayFormat.bytes(model.stats.uploadBytes)
            )
        }
    }

    // MARK: - Subscription / traffic card

    private var subscriptionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Подписка")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppTheme.secondaryText)
                    Text(model.activeSubscription?.title ?? "Нет активной подписки")
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 8)
                if let subscription = model.activeSubscription {
                    Button {
                        Task { await model.refreshSubscription(subscription) }
                    } label: {
                        Group {
                            if model.isUpdating(subscription) {
                                ProgressView()
                                    .controlSize(.small)
                                    .tint(AppTheme.accent)
                            } else {
                                Image(systemName: "arrow.clockwise")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(AppTheme.accent)
                            }
                        }
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(AppTheme.accent.opacity(0.12)))
                    }
                    .buttonStyle(.plain)
                    .disabled(model.isSubscriptionOperationRunning)
                    .accessibilityLabel("Обновить подписку")
                }
            }

            if let subscription = model.activeSubscription {
                if let info = subscription.userInfo {
                    userInfoView(info)
                } else {
                    Text("Сервер не передал заголовок subscription-userinfo — остаток трафика и срок действия неизвестны.")
                        .font(.caption)
                        .foregroundStyle(AppTheme.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 8) {
                    if let interval = subscription.updateIntervalHours {
                        Text("Автообновление: каждые \(interval) ч")
                            .font(.caption2)
                            .foregroundStyle(AppTheme.secondaryText)
                    }
                    Spacer(minLength: 4)
                    Text("Обновлено \(DisplayFormat.dateTime(subscription.updatedAt))")
                        .font(.caption2)
                        .foregroundStyle(AppTheme.tertiaryText)
                }
            } else {
                Text("После добавления подписки здесь появится остаток трафика и срок действия из subscription-userinfo.")
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .appCard(padding: 16)
    }

    @ViewBuilder
    private func userInfoView(_ info: SubscriptionUserInfo) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(DisplayFormat.trafficSummary(info))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
                Spacer(minLength: 8)
                if !info.isUnlimited {
                    Text("\(Int((info.usedFraction * 100).rounded()))%")
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(AppTheme.secondaryText)
                }
            }

            if !info.isUnlimited {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.white.opacity(0.10))
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [AppTheme.accent, AppTheme.purple],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(
                                width: proxy.size.width * CGFloat(min(1, max(0, info.usedFraction)))
                            )
                    }
                }
                .frame(height: 6)

                HStack {
                    Text("Использовано \(DisplayFormat.bytes(info.used))")
                    Spacer()
                    Text("Всего \(DisplayFormat.bytes(info.total))")
                }
                .font(.caption2)
                .foregroundStyle(AppTheme.tertiaryText)
            }

            let expiry = DisplayFormat.expirySummary(info)
            HStack(spacing: 6) {
                Image(systemName: "calendar")
                    .font(.caption2.weight(.semibold))
                Text(expiry.text)
                    .font(.caption)
                Spacer(minLength: 0)
            }
            .foregroundStyle(expiry.isUrgent ? AppTheme.amber : AppTheme.secondaryText)
        }
    }
}

private struct SpeedCard: View {
    let title: String
    let symbol: String
    let tint: Color
    let speed: String
    let total: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.secondaryText)
                Spacer(minLength: 0)
            }

            Text(speed)
                .font(.system(size: 21, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.65)

            Text("\(total) за сессию")
                .font(.caption2)
                .foregroundStyle(AppTheme.tertiaryText)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .appCard(padding: 14, cornerRadius: 20)
    }
}
