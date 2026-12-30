import SwiftUI

/// Sheet opened from the location card on the Home screen.
struct ProfilePickerView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                AppTheme.background.ignoresSafeArea()

                if model.subscriptions.isEmpty {
                    emptyState
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 18) {
                            ForEach(model.subscriptions) { subscription in
                                let profiles = model.profiles(for: subscription.id)
                                if !profiles.isEmpty {
                                    VStack(alignment: .leading, spacing: 10) {
                                        HStack(spacing: 8) {
                                            Text(subscription.title)
                                                .font(.subheadline.weight(.bold))
                                                .foregroundStyle(.white)
                                                .lineLimit(1)
                                            Spacer()
                                            Text("\(profiles.count)")
                                                .font(.caption2.weight(.bold).monospacedDigit())
                                                .foregroundStyle(AppTheme.secondaryText)
                                        }

                                        ForEach(profiles.groupedByBadge) { group in
                                            VStack(alignment: .leading, spacing: 6) {
                                                Text(group.style.sectionTitle.uppercased())
                                                    .font(.caption2.weight(.bold))
                                                    .tracking(1.1)
                                                    .foregroundStyle(AppTheme.tint(for: group.style).opacity(0.9))
                                                    .padding(.top, 2)

                                                ForEach(group.profiles) { profile in
                                                    LocationRow(
                                                        profile: profile,
                                                        isActive: model.isActive(
                                                            subscriptionID: subscription.id,
                                                            profileID: profile.id
                                                        ),
                                                        latency: model.latency(
                                                            subscriptionID: subscription.id,
                                                            profileID: profile.id
                                                        ),
                                                        isPinging: model.isPinging(
                                                            subscriptionID: subscription.id,
                                                            profileID: profile.id
                                                        ),
                                                        isSwitching: model.switchingProfileKey == AppModel.latencyKey(
                                                            subscriptionID: subscription.id,
                                                            profileID: profile.id
                                                        ),
                                                        onSelect: {
                                                            dismiss()
                                                            Task {
                                                                await model.selectProfile(
                                                                    subscriptionID: subscription.id,
                                                                    profileID: profile.id
                                                                )
                                                            }
                                                        },
                                                        onPingURL: {
                                                            Task {
                                                                await model.pingURL(
                                                                    subscriptionID: subscription.id,
                                                                    profileID: profile.id
                                                                )
                                                            }
                                                        },
                                                        onPingTCP: {
                                                            Task {
                                                                await model.pingTCP(
                                                                    subscriptionID: subscription.id,
                                                                    profileID: profile.id
                                                                )
                                                            }
                                                        }
                                                    )
                                                }
                                            }
                                        }
                                    }
                                    .appCard(padding: 14, cornerRadius: 22)
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    }
                    .scrollIndicators(.hidden)
                }
            }
            .navigationTitle("Выбор локации")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") { dismiss() }
                        .foregroundStyle(AppTheme.accent)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "globe.desk")
                .font(.system(size: 42, weight: .medium))
                .foregroundStyle(AppTheme.accent)
            Text("Нет локаций")
                .font(.headline.weight(.semibold))
                .foregroundStyle(.white)
            Text("Добавьте подписку в формате JSON-массива Xray-конфигураций во вкладке «Локации».")
                .font(.footnote)
                .foregroundStyle(AppTheme.secondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button("Перейти к подпискам") {
                dismiss()
                model.selectedTab = .locations
            }
            .buttonStyle(SoftCapsuleButtonStyle(tint: AppTheme.accent, isSelected: true))
        }
        .padding(.bottom, 40)
    }
}
