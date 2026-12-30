import SwiftUI
import UIKit

struct ServerEntry: Identifiable {
    let subscription: Subscription
    let profile: ProfileMeta

    var id: String { "\(subscription.id)|\(profile.id)" }
}

/// Server browser recreated from ffpp: searchable list of all nodes from all
/// subscriptions with protocol badges, latency results and swipe actions.
struct ServerListView: View {
    @Environment(AppModel.self) private var model

    @State private var searchText = ""

    private var allEntries: [ServerEntry] {
        model.subscriptions.flatMap { subscription in
            model.profiles(for: subscription.id).map { profile in
                ServerEntry(subscription: subscription, profile: profile)
            }
        }
    }

    private var filteredEntries: [ServerEntry] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return allEntries }
        return allEntries.filter { entry in
            entry.profile.remarks.lowercased().contains(query)
                || entry.subscription.title.lowercased().contains(query)
                || (entry.profile.protocolName?.lowercased().contains(query) ?? false)
                || (entry.profile.network?.lowercased().contains(query) ?? false)
                || (entry.profile.serverDescription?.lowercased().contains(query) ?? false)
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppTheme.background.ignoresSafeArea()

                if allEntries.isEmpty {
                    ContentUnavailableView {
                        Label("Нет серверов", systemImage: "server.rack")
                    } description: {
                        Text("Добавьте подписку во вкладке «Подписки» для загрузки узлов VLESS или Hysteria.")
                    }
                } else if filteredEntries.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                } else {
                    List {
                        ForEach(filteredEntries) { entry in
                            ServerRowView(
                                entry: entry,
                                isActive: model.isActive(
                                    subscriptionID: entry.subscription.id,
                                    profileID: entry.profile.id
                                ),
                                isSwitching: model.switchingProfileKey == AppModel.latencyKey(
                                    subscriptionID: entry.subscription.id,
                                    profileID: entry.profile.id
                                ),
                                latency: model.latency(
                                    subscriptionID: entry.subscription.id,
                                    profileID: entry.profile.id
                                ),
                                isPinging: model.isPinging(
                                    subscriptionID: entry.subscription.id,
                                    profileID: entry.profile.id
                                ),
                                onSelect: {
                                    select(entry)
                                },
                                onPing: {
                                    ping(entry)
                                }
                            )
                            .listRowBackground(
                                isActive(entry)
                                    ? AppTheme.accent.opacity(0.12)
                                    : Color(uiColor: .secondarySystemBackground)
                            )
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button {
                                    ping(entry)
                                } label: {
                                    Label("Пинг", systemImage: "bolt.fill")
                                }
                                .tint(.orange)

                                Button {
                                    select(entry)
                                } label: {
                                    Label("Выбрать", systemImage: "checkmark")
                                }
                                .tint(.blue)
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                    .scrollContentBackground(.hidden)
                }
            }
            .navigationTitle("Серверы")
            .navigationBarTitleDisplayMode(.large)
            .searchable(
                text: $searchText,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "Поиск узла, страны..."
            )
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await model.pingAllURL() }
                    } label: {
                        if model.isPingingAll {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "bolt.badge.clock")
                        }
                    }
                    .disabled(model.isPingingAll || allEntries.isEmpty)
                    .accessibilityLabel("Проверить все узлы")
                }
            }
        }
    }

    private func isActive(_ entry: ServerEntry) -> Bool {
        model.isActive(subscriptionID: entry.subscription.id, profileID: entry.profile.id)
    }

    private func select(_ entry: ServerEntry) {
        Task {
            await model.selectProfile(
                subscriptionID: entry.subscription.id,
                profileID: entry.profile.id
            )
        }
    }

    private func ping(_ entry: ServerEntry) {
        Task {
            await model.pingURL(
                subscriptionID: entry.subscription.id,
                profileID: entry.profile.id
            )
        }
    }
}

/// One server row: node name, protocol badge, latency and a ping button.
struct ServerRowView: View {
    let entry: ServerEntry
    let isActive: Bool
    let isSwitching: Bool
    let latency: PingOutcome?
    let isPinging: Bool
    let onSelect: () -> Void
    let onPing: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Button(action: onSelect) {
                HStack(alignment: .center, spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(isActive ? AppTheme.accent : AppTheme.controlFill)
                            .frame(width: 36, height: 36)
                        Image(systemName: isActive ? "checkmark" : "globe")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(isActive ? Color.white : Color.secondary)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.profile.remarks)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        HStack(spacing: 6) {
                            if let summary = entry.profile.transportSummary {
                                protocolBadge(summary)
                            }
                            Text(entry.subscription.title)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }

                        if let description = entry.profile.serverDescription, !description.isEmpty {
                            Text(description)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isSwitching)
            .opacity(isSwitching ? 0.6 : 1)

            VStack(alignment: .trailing, spacing: 6) {
                if isSwitching || isPinging {
                    ProgressView()
                        .controlSize(.small)
                } else if let latency {
                    latencyBadge(latency)
                }

                Button(action: onPing) {
                    Image(systemName: "bolt.badge.clock")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(AppTheme.accent)
                        .frame(width: 28, height: 24)
                }
                .buttonStyle(.borderless)
                .disabled(isPinging)
                .accessibilityLabel("Проверить задержку")
            }
        }
        .padding(.vertical, 4)
    }

    private func protocolBadge(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.caption2.weight(.bold))
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .foregroundStyle(AppTheme.accent)
            .background(
                Capsule(style: .continuous)
                    .fill(AppTheme.accent.opacity(0.14))
            )
    }

    private func latencyBadge(_ outcome: PingOutcome) -> some View {
        let tint: Color = {
            guard outcome.isSuccess, let ms = outcome.milliseconds else { return AppTheme.red }
            if ms < 100 { return AppTheme.green }
            if ms < 250 { return AppTheme.accent }
            if ms < 500 { return AppTheme.amber }
            return AppTheme.red
        }()

        return Text(outcome.isSuccess ? "\(outcome.milliseconds ?? 0) мс" : "Ошибка")
            .font(.caption2.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(tint)
    }
}
