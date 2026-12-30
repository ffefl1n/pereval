import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model

        TabView(selection: $model.selectedTab) {
            DashboardView()
                .tabItem {
                    Label("Главная", systemImage: "shield.lefthalf.filled")
                }
                .tag(AppTab.home)

            ServerListView()
                .tabItem {
                    Label("Серверы", systemImage: "server.rack")
                }
                .tag(AppTab.servers)

            SubscriptionView()
                .tabItem {
                    Label("Подписки", systemImage: "antenna.radiowaves.left.and.right")
                }
                .tag(AppTab.subscriptions)

            SettingsView()
                .tabItem {
                    Label("Настройки", systemImage: "gearshape")
                }
                .tag(AppTab.settings)
        }
        .tint(AppTheme.accent)
        .overlay(alignment: .top) {
            if let banner = model.banner {
                BannerView(message: banner) {
                    model.dismissBanner()
                }
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.86), value: model.banner)
        .safeAreaInset(edge: .top, spacing: 0) {
            if let appGroupError = model.appGroupError {
                ErrorStrip(text: appGroupError)
            }
        }
        .task {
            await model.bootstrap()
        }
    }
}
