import NetworkExtension
import SwiftUI

/// Large animated connect/disconnect button.
/// Shows Отключено / Подключение… / Подключено (+ session timer) / Отключение…
struct ConnectButton: View {
    let status: NEVPNStatus
    let elapsed: TimeInterval
    let action: () -> Void

    @State private var isSpinning = false
    @State private var glow = false

    private var isConnected: Bool { status == .connected }
    private var isBusy: Bool {
        status == .connecting || status == .disconnecting || status == .reasserting
    }

    private var title: String {
        switch status {
        case .connected: return "Подключено"
        case .connecting: return "Подключение…"
        case .disconnecting: return "Отключение…"
        case .reasserting: return "Переподключение…"
        case .disconnected, .invalid: return "Отключено"
        @unknown default: return "Неизвестно"
        }
    }

    private var iconName: String {
        if isConnected { return "checkmark.shield.fill" }
        if isBusy { return "arrow.triangle.2.circlepath" }
        return "power"
    }

    private var accent: Color {
        isConnected ? AppTheme.green : AppTheme.accent
    }

    private var accentDeep: Color {
        isConnected
            ? Color(red: 0.08, green: 0.52, blue: 0.36)
            : Color(red: 0.20, green: 0.32, blue: 0.92)
    }

    var body: some View {
        Button(action: action) {
            ZStack {
                // Expanding halo behind the button.
                Circle()
                    .stroke(accent.opacity(0.35), lineWidth: 2)
                    .frame(width: 236, height: 236)
                    .scaleEffect(glow ? 1.06 : 0.94)
                    .opacity(glow ? 0.0 : 0.85)

                Circle()
                    .fill(
                        RadialGradient(
                            colors: [accent.opacity(0.30), accent.opacity(0.02)],
                            center: .center,
                            startRadius: 36,
                            endRadius: 126
                        )
                    )
                    .frame(width: 236, height: 236)

                if isBusy {
                    Circle()
                        .trim(from: 0.06, to: 0.32)
                        .stroke(accent, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .frame(width: 220, height: 220)
                        .rotationEffect(.degrees(isSpinning ? 360 : 0))
                        .animation(
                            .linear(duration: 0.9).repeatForever(autoreverses: false),
                            value: isSpinning
                        )
                } else {
                    Circle()
                        .stroke(accent.opacity(0.85), lineWidth: 3)
                        .frame(width: 220, height: 220)
                        .shadow(color: accent.opacity(0.55), radius: 12)
                }

                Circle()
                    .fill(
                        LinearGradient(
                            colors: [accent, accentDeep],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 184, height: 184)
                    .overlay(
                        Circle().strokeBorder(Color.white.opacity(0.20), lineWidth: 1)
                    )
                    .shadow(color: accent.opacity(0.40), radius: 24, y: 10)

                VStack(spacing: 6) {
                    Image(systemName: iconName)
                        .font(.system(size: 38, weight: .semibold))
                        .foregroundStyle(.white)
                        .rotationEffect(.degrees(isBusy ? (isSpinning ? 360 : 0) : 0))
                        .animation(
                            isBusy
                                ? .linear(duration: 0.9).repeatForever(autoreverses: false)
                                : .default,
                            value: isSpinning
                        )

                    Text(title)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .multilineTextAlignment(.center)

                    if isConnected {
                        Text(DisplayFormat.duration(elapsed))
                            .font(.system(.footnote, design: .monospaced).weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(.white.opacity(0.88))
                    } else if isBusy {
                        Text("подождите")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.white.opacity(0.75))
                    } else {
                        Text("нажмите для старта")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.white.opacity(0.75))
                    }
                }
                .padding(.horizontal, 14)
            }
            .frame(width: 250, height: 250)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(status == .disconnecting)
        .accessibilityLabel(title)
        .accessibilityHint(
            isConnected
                ? "Нажмите, чтобы отключить VPN"
                : (isBusy ? "Идёт подключение" : "Нажмите, чтобы подключить VPN")
        )
        .onAppear {
            withAnimation(.easeOut(duration: 1.8).repeatForever(autoreverses: false)) {
                glow = true
            }
            if isBusy {
                startSpin()
            }
        }
        .onChange(of: isBusy) { _, busy in
            if busy {
                startSpin()
            } else {
                isSpinning = false
            }
        }
    }

    private func startSpin() {
        isSpinning = false
        withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) {
            isSpinning = true
        }
    }
}
