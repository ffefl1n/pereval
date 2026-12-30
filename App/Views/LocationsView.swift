import SwiftUI

struct LocationsView: View {
    @Environment(AppModel.self) private var model
    @State private var showAddSheet = false
    @State private var subscriptionToDelete: Subscription?

    var body: some View {
        NavigationStack {
            ZStack {
                AppTheme.background.ignoresSafeArea()

                ScrollView {
                    LazyVStack(spacing: 16) {
                        actionBar
                        if model.subscriptions.isEmpty {
                            emptyState
                        } else {
                            ForEach(model.subscriptions) { subscription in
                                subscriptionCard(subscription)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 32)
                }
                .scrollIndicators(.hidden)
            }
            .navigationTitle("Локации")
            .navigationBarTitleDisplayMode(.large)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showAddSheet = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                            .foregroundStyle(AppTheme.accent)
                    }
                    .accessibilityLabel("Добавить подписку")
                }
            }
            .sheet(isPresented: $showAddSheet) {
                AddSubscriptionView()
                    .environment(model)
            }
            .confirmationDialog(
                "Удалить подписку?",
                isPresented: deleteDialogBinding,
                titleVisibility: .visible,
                presenting: subscriptionToDelete
            ) { subscription in
                Button("Удалить «\(subscription.title)»", role: .destructive) {
                    subscriptionToDelete = nil
                    Task { await model.removeSubscription(subscription) }
                }
                Button("Отмена", role: .cancel) {
                    subscriptionToDelete = nil
                }
            } message: { _ in
                Text("Сохранённые локации этой подписки будут удалены. Действие нельзя отменить.")
            }
        }
    }

    private var deleteDialogBinding: Binding<Bool> {
        Binding(
            get: { subscriptionToDelete != nil },
            set: { isPresented in
                if !isPresented {
                    subscriptionToDelete = nil
                }
            }
        )
    }

    // MARK: - Top actions

    private var actionBar: some View {
        HStack(spacing: 10) {
            Button {
                Task { await model.pingAllURL() }
            } label: {
                HStack(spacing: 6) {
                    if model.isPingingAll {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(.white)
                    } else {
                        Image(systemName: "bolt.horizontal.fill")
                    }
                    Text("URL ping всех")
                }
            }
            .buttonStyle(SoftCapsuleButtonStyle(tint: AppTheme.accent))
            .disabled(model.isPingingAll || model.subscriptions.isEmpty)

            Button {
                Task { await model.refreshAllSubscriptions() }
            } label: {
                HStack(spacing: 6) {
                    if model.isRefreshingAll {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(.white)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                    Text("Обновить все")
                }
            }
            .buttonStyle(SoftCapsuleButtonStyle(tint: AppTheme.accent))
            .disabled(model.isSubscriptionOperationRunning || model.subscriptions.isEmpty)

            Spacer(minLength: 0)
        }
        .padding(.top, 2)
    }

    // MARK: - Empty state

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "tray.and.arrow.down.fill")
                .font(.system(size: 40, weight: .medium))
                .foregroundStyle(AppTheme.accent)
            Text("Подписок пока нет")
                .font(.headline.weight(.semibold))
                .foregroundStyle(.white)
            Text("Добавьте URL подписки в формате JSON-массива готовых конфигураций Xray (Happ / v2rayN JSON Subscription).")
                .font(.footnote)
                .foregroundStyle(AppTheme.secondaryText)
                .multilineTextAlignment(.center)
            Button {
                showAddSheet = true
            } label: {
                Label("Добавить подписку", systemImage: "plus")
            }
            .buttonStyle(SoftCapsuleButtonStyle(tint: AppTheme.accent, isSelected: true))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
        .padding(.horizontal, 18)
        .appCard(padding: 0)
    }

    // MARK: - Subscription card

    private func subscriptionCard(_ subscription: Subscription) -> some View {
        let profiles = model.profiles(for: subscription.id)

        return VStack(alignment: .leading, spacing: 12) {
            subscriptionHeader(subscription)

            if let info = subscription.userInfo {
                VStack(alignment: .leading, spacing: 4) {
                    Label(DisplayFormat.trafficSummary(info), systemImage: "internaldrive")
                        .foregroundStyle(AppTheme.secondaryText)

                    let expiry = DisplayFormat.expirySummary(info)
                    Label(expiry.text, systemImage: "calendar")
                        .foregroundStyle(expiry.isUrgent ? AppTheme.amber : AppTheme.secondaryText)
                }
                .font(.caption2.weight(.medium))
                .lineLimit(1)
            }

            if profiles.isEmpty {
                Text("В этой подписке нет валидных локаций с непустой секцией outbounds.")
                    .font(.caption)
                    .foregroundStyle(AppTheme.secondaryText)
            } else {
                ForEach(profiles.groupedByBadge) { group in
                    profileGroup(group, subscriptionID: subscription.id)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .appCard(padding: 14, cornerRadius: 22)
    }

    private func subscriptionHeader(_ subscription: Subscription) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(subscription.title)
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                Text(subscription.url.absoluteString)
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundStyle(AppTheme.tertiaryText)
                    .lineLimit(2)
                    .truncationMode(.middle)

                HStack(spacing: 6) {
                    Text("Обновлено \(DisplayFormat.dateTime(subscription.updatedAt))")
                    if subscription.skippedCount > 0 {
                        Text("· пропущено \(subscription.skippedCount)")
                    }
                    if let interval = subscription.updateIntervalHours {
                        Text("· каждые \(interval) ч")
                    }
                }
                .font(.caption2)
                .foregroundStyle(AppTheme.secondaryText)
            }

            Spacer(minLength: 4)

            if model.isUpdating(subscription) {
                ProgressView()
                    .controlSize(.small)
                    .tint(AppTheme.accent)
                    .frame(width: 34, height: 34)
            } else {
                Menu {
                    Button {
                        Task { await model.refreshSubscription(subscription) }
                    } label: {
                        Label("Обновить подписку", systemImage: "arrow.clockwise")
                    }

                    Button {
                        Task { await model.pingAllURL(subscriptionID: subscription.id) }
                    } label: {
                        Label("URL ping локаций подписки", systemImage: "bolt.horizontal.fill")
                    }

                    Divider()

                    Button(role: .destructive) {
                        subscriptionToDelete = subscription
                    } label: {
                        Label("Удалить подписку", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle.fill")
                        .font(.title3)
                        .foregroundStyle(AppTheme.secondaryText)
                        .frame(width: 34, height: 34)
                }
                .disabled(model.isSubscriptionOperationRunning || model.isPingingAll)
            }
        }
    }

    private func profileGroup(_ group: ProfileGroup, subscriptionID: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(group.style.sectionTitle.uppercased())
                    .font(.caption2.weight(.bold))
                    .tracking(1.1)
                    .foregroundStyle(AppTheme.tint(for: group.style).opacity(0.95))
                Text("\(group.profiles.count)")
                    .font(.caption2.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.tertiaryText)
                Spacer(minLength: 0)
            }
            .padding(.top, 2)

            ForEach(group.profiles) { profile in
                LocationRow(
                    profile: profile,
                    isActive: model.isActive(subscriptionID: subscriptionID, profileID: profile.id),
                    latency: model.latency(subscriptionID: subscriptionID, profileID: profile.id),
                    isPinging: model.isPinging(subscriptionID: subscriptionID, profileID: profile.id),
                    isSwitching: model.switchingProfileKey == AppModel.latencyKey(
                        subscriptionID: subscriptionID,
                        profileID: profile.id
                    ),
                    onSelect: {
                        Task {
                            await model.selectProfile(
                                subscriptionID: subscriptionID,
                                profileID: profile.id
                            )
                        }
                    },
                    onPingURL: {
                        Task {
                            await model.pingURL(
                                subscriptionID: subscriptionID,
                                profileID: profile.id
                            )
                        }
                    },
                    onPingTCP: {
                        Task {
                            await model.pingTCP(
                                subscriptionID: subscriptionID,
                                profileID: profile.id
                            )
                        }
                    }
                )
            }
        }
    }
}
