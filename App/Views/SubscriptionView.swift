import SwiftUI
import UIKit

/// Subscriptions screen recreated from ffpp: list of subscription cards with
/// traffic/expiry info, refresh button, swipe-to-delete and a "+" sheet.
struct SubscriptionView: View {
    @Environment(AppModel.self) private var model
    @State private var showAddSheet = false

    var body: some View {
        NavigationStack {
            ZStack {
                AppTheme.background.ignoresSafeArea()

                if model.subscriptions.isEmpty {
                    ContentUnavailableView {
                        Label("Нет подписок", systemImage: "antenna.radiowaves.left.and.right")
                    } description: {
                        Text("Нажмите «+», чтобы добавить ссылку подписки (поддерживаются стандартные https-ссылки с JSON-массивом конфигураций Xray).")
                    }
                } else {
                    List {
                        ForEach(model.subscriptions) { subscription in
                            subscriptionRow(subscription)
                                .listRowBackground(Color(uiColor: .secondarySystemBackground))
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    Button(role: .destructive) {
                                        Task { await model.removeSubscription(subscription) }
                                    } label: {
                                        Label("Удалить", systemImage: "trash")
                                    }
                                }
                        }
                    }
                    .listStyle(.insetGrouped)
                    .scrollContentBackground(.hidden)
                }
            }
            .navigationTitle("Подписки")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showAddSheet = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Добавить подписку")
                }
            }
            .sheet(isPresented: $showAddSheet) {
                AddSubscriptionView()
                    .environment(model)
            }
        }
    }

    private func subscriptionRow(_ subscription: Subscription) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(subscription.title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    Text(subscription.url.absoluteString)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer(minLength: 8)

                Button {
                    Task { await model.refreshSubscription(subscription) }
                } label: {
                    if model.isUpdating(subscription) {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppTheme.accent)
                    }
                }
                .buttonStyle(.borderless)
                .disabled(model.isSubscriptionOperationRunning)
                .accessibilityLabel("Обновить подписку")
            }

            if let info = subscription.userInfo {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: "internaldrive")
                            .foregroundStyle(.secondary)
                        Text(DisplayFormat.trafficSummary(info))
                            .foregroundStyle(AppTheme.secondaryText)
                    }

                    if !info.isUnlimited {
                        GeometryReader { proxy in
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(Color.primary.opacity(0.08))
                                Capsule()
                                    .fill(AppTheme.accent)
                                    .frame(
                                        width: proxy.size.width * CGFloat(min(1, max(0, info.usedFraction)))
                                    )
                            }
                        }
                        .frame(height: 4)
                    }

                    let expiry = DisplayFormat.expirySummary(info)
                    HStack(spacing: 6) {
                        Image(systemName: "calendar")
                        Text(expiry.text)
                    }
                    .foregroundStyle(expiry.isUrgent ? AppTheme.amber : AppTheme.secondaryText)
                }
                .font(.caption2)
            }

            HStack(spacing: 6) {
                Label("Узлов: \(subscription.profileCount)", systemImage: "server.rack")
                if subscription.skippedCount > 0 {
                    Text("· пропущено \(subscription.skippedCount)")
                }
                Spacer(minLength: 4)
                Text("Обновлено \(DisplayFormat.dateTime(subscription.updatedAt))")
            }
            .font(.caption2)
            .foregroundStyle(AppTheme.secondaryText)
        }
        .padding(.vertical, 6)
    }
}
