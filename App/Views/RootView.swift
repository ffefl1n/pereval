import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model

        TabView(selection: $model.selectedTab) {
            HomeView()
                .tabItem {
                    Label("Главная", systemImage: "shield.lefthalf.filled")
                }
                .tag(AppTab.home)

            LocationsView()
                .tabItem {
                    Label("Локации", systemImage: "list.bullet.rectangle.portrait")
                }
                .tag(AppTab.locations)

            DiagnosticsView()
                .tabItem {
                    Label("Диагностика", systemImage: "waveform.path.ecg.rectangle")
                }
                .tag(AppTab.diagnostics)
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
        .preferredColorScheme(.dark)
        .task {
            await model.bootstrap()
        }
    }
}
