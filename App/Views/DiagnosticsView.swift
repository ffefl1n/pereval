import SwiftUI
import UIKit

struct DiagnosticsView: View {
    @Environment(AppModel.self) private var model

    @State private var section: Section = .config
    @State private var logFilter: LogFilter = .all

    enum Section: String, CaseIterable, Identifiable {
        case config = "Конфигурация"
        case logs = "Логи ядра"

        var id: String { rawValue }
    }

    enum LogFilter: String, CaseIterable, Identifiable {
        case all = "Все"
        case main = "main"
        case backup = "backup"
        case wl = "wl"

        var id: String { rawValue }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppTheme.background.ignoresSafeArea()

                VStack(spacing: 12) {
                    statusCard
                        .padding(.horizontal, 16)

                    Picker("Раздел диагностики", selection: $section) {
                        ForEach(Section.allCases) { item in
                            Text(item.rawValue).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16)

                    if section == .config {
                        configPanel
                    } else {
                        logsPanel
                    }
                }
                .padding(.top, 8)
            }
            .navigationTitle("Диагностика")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .task {
                await model.refreshDiagnostics()
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(500))
                    guard !Task.isCancelled else { break }
                    await model.refreshLog()
                }
            }
        }
    }

    // MARK: - Status card

    private var statusCard: some View {
        LazyVGrid(
            columns: [
                GridItem(.flexible(), spacing: 10, alignment: .leading),
                GridItem(.flexible(), spacing: 10, alignment: .leading)
            ],
            spacing: 12
        ) {
            metric(
                "Xray-core",
                xrayStateText,
                tint: model.stats.xrayRunning ? AppTheme.green : AppTheme.secondaryText
            )
            metric("Версия Xray", model.xrayVersion.isEmpty ? "загрузка…" : model.xrayVersion)
            metric("Активный профиль", activeProfileText, lines: 2)
            metric(
                "Балансировщики",
                balancerText,
                tint: (model.runtimePreview?.balancerTags.isEmpty == false) ? AppTheme.purple : .white,
                lines: 2
            )
            metric("Observatory", observatoryText)
            metric("Runtime JSON", runtimeSizeText)
            metric("Расход ↓ / ↑", trafficText, lines: 2)
            metric("Лог ядра", DisplayFormat.bytes(model.logSizeBytes))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .appCard(padding: 14, cornerRadius: 20)
    }

    private var xrayStateText: String {
        if model.stats.xrayRunning { return "работает" }
        if model.vpnStatus == .connected || model.vpnStatus == .connecting { return "запускается…" }
        return "остановлен"
    }

    private var activeProfileText: String {
        guard let profile = model.activeProfile else { return "не выбран" }
        return profile.remarks
    }

    private var balancerText: String {
        guard let preview = model.runtimePreview else {
            return model.isBuildingPreview ? "сборка…" : "—"
        }
        if preview.balancerTags.isEmpty { return "нет" }
        return preview.balancerTags.joined(separator: ", ")
    }

    private var observatoryText: String {
        guard let preview = model.runtimePreview else { return "—" }
        return preview.hasObservatory ? "включён" : "нет"
    }

    private var runtimeSizeText: String {
        guard let preview = model.runtimePreview else { return "—" }
        return DisplayFormat.bytes(Int64(preview.compactBytes))
    }

    private var trafficText: String {
        "↓ \(DisplayFormat.bytes(model.stats.downloadBytes))   ↑ \(DisplayFormat.bytes(model.stats.uploadBytes))"
    }

    private func metric(_ title: String, _ value: String, tint: Color = .white, lines: Int = 1) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title.uppercased())
                .font(.system(size: 9, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(AppTheme.tertiaryText)
                .lineLimit(1)
            Text(value)
                .font(.system(.caption, design: .rounded).weight(.semibold))
                .foregroundStyle(tint)
                .lineLimit(lines)
                .minimumScaleFactor(0.72)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: lines > 1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Runtime config panel

    private var configPanel: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                if let preview = model.runtimePreview {
                    Text("outbounds: \(preview.outboundCount)")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(AppTheme.secondaryText)
                    if !preview.geoReferences.isEmpty {
                        Text("· geo: \(preview.geoReferences.joined(separator: ", "))")
                            .font(.caption2)
                            .foregroundStyle(AppTheme.tertiaryText)
                            .lineLimit(1)
                    }
                } else {
                    Text("Итоговый JSON для Xray-core")
                        .font(.caption2)
                        .foregroundStyle(AppTheme.secondaryText)
                }

                Spacer(minLength: 4)

                Button {
                    Task { await model.refreshDiagnostics() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(SoftCapsuleButtonStyle(tint: AppTheme.accent))
                .disabled(model.isBuildingPreview)
                .accessibilityLabel("Пересобрать конфигурацию")

                Button {
                    copyRuntimeJSON()
                } label: {
                    Label("Копировать", systemImage: "doc.on.doc")
                }
                .buttonStyle(SoftCapsuleButtonStyle(tint: AppTheme.accent))
                .disabled(model.runtimePreview == nil)
            }
            .padding(.horizontal, 16)

            if let error = model.runtimePreviewError {
                placeholder(
                    "Не удалось собрать runtime-конфигурацию: \(error)",
                    icon: "exclamationmark.triangle.fill",
                    tint: AppTheme.red
                )
            } else if let preview = model.runtimePreview {
                if !preview.warnings.isEmpty {
                    warningsView(preview.warnings)
                        .padding(.horizontal, 16)
                }

                ScrollView {
                    Text(preview.prettyJSON)
                        .font(.system(size: 11, weight: .regular, design: .monospaced))
                        .foregroundStyle(Color.white.opacity(0.86))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                }
                .scrollIndicators(.hidden)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(AppTheme.terminalFill)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(AppTheme.cardStroke, lineWidth: 1)
                )
                .padding(.horizontal, 16)
            } else if model.isBuildingPreview {
                ProgressView("Сборка runtime-конфигурации…")
                    .font(.footnote)
                    .tint(AppTheme.accent)
                    .foregroundStyle(AppTheme.secondaryText)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                placeholder(
                    "Выберите локацию, чтобы увидеть итоговый JSON, который получает Xray-core.",
                    icon: "curlybraces",
                    tint: AppTheme.secondaryText
                )
            }
        }
    }

    private func warningsView(_ warnings: [String]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(warnings.enumerated()), id: \.offset) { _, warning in
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption2)
                        .foregroundStyle(AppTheme.amber)
                        .padding(.top, 2)
                    Text(warning)
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.9))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(AppTheme.amber.opacity(0.12))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(AppTheme.amber.opacity(0.32), lineWidth: 1)
        )
    }

    // MARK: - Logs panel

    private var logsPanel: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(LogFilter.allCases) { filter in
                            Button {
                                logFilter = filter
                            } label: {
                                Text(filterTitle(filter))
                            }
                            .buttonStyle(
                                SoftCapsuleButtonStyle(
                                    tint: AppTheme.accent,
                                    isSelected: logFilter == filter
                                )
                            )
                        }
                    }
                    .padding(.vertical, 2)
                }

                Spacer(minLength: 4)

                Button {
                    copyLog()
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .buttonStyle(SoftCapsuleButtonStyle(tint: AppTheme.accent))
                .disabled(model.coreLog.isEmpty)
                .accessibilityLabel("Копировать лог")
            }
            .padding(.horizontal, 16)

            HStack(spacing: 6) {
                Circle()
                    .fill(AppTheme.green)
                    .frame(width: 6, height: 6)
                    .opacity(model.vpnStatus == .connected ? 1 : 0.35)
                Text("core.log · \(DisplayFormat.bytes(model.logSizeBytes)) · обновление 2 раза/с")
                    .font(.caption2)
                    .foregroundStyle(AppTheme.secondaryText)
                Spacer(minLength: 4)
                if logFilter != .all {
                    Text("фильтр: \(logFilter.rawValue)")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(AppTheme.accent)
                }
            }
            .padding(.horizontal, 16)

            if filteredLog.isEmpty {
                placeholder(logEmptyText, icon: "terminal", tint: AppTheme.accent)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        Text(filteredLog)
                            .font(.system(size: 11, weight: .regular, design: .monospaced))
                            .foregroundStyle(Color.white.opacity(0.86))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .id("log-bottom")
                    }
                    .scrollIndicators(.hidden)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(AppTheme.terminalFill)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(AppTheme.cardStroke, lineWidth: 1)
                    )
                    .padding(.horizontal, 16)
                    .onChange(of: model.coreLog) { _, _ in
                        proxy.scrollTo("log-bottom", anchor: .bottom)
                    }
                    .onChange(of: logFilter) { _, _ in
                        proxy.scrollTo("log-bottom", anchor: .bottom)
                    }
                }
            }
        }
    }

    private func filterTitle(_ filter: LogFilter) -> String {
        switch filter {
        case .all: return "Все"
        case .main: return "main"
        case .backup: return "backup"
        case .wl: return "wl"
        }
    }

    private var logEmptyText: String {
        if logFilter != .all && !model.coreLog.isEmpty {
            return "В логе нет строк с «\(logFilter.rawValue)». Переключите фильтр на «Все» или перезапустите VPN, чтобы проверить балансировщики main / backup / wl."
        }
        if model.vpnStatus == .connected {
            return "Лог пока пуст. Xray-core пишет только предупреждения и ошибки (loglevel = warning, access = none)."
        }
        return "Лог пуст. Запустите VPN: предупреждения Xray-core и сообщения HevSocks5Tunnel появятся здесь в реальном времени."
    }

    // MARK: - Shared helpers

    private func placeholder(_ text: String, icon: String, tint: Color) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 34, weight: .medium))
                .foregroundStyle(tint)
            Text(text)
                .font(.footnote)
                .foregroundStyle(AppTheme.secondaryText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 32)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, 24)
    }

    private var filteredLog: String {
        let text = model.coreLog
        guard logFilter != .all else {
            return text.trimmingCharacters(in: .newlines)
        }
        let needle = logFilter.rawValue.lowercased()
        let lines = text.components(separatedBy: .newlines).filter { line in
            !line.isEmpty && line.lowercased().contains(needle)
        }
        return lines.joined(separator: "\n")
    }

    private func copyRuntimeJSON() {
        guard let preview = model.runtimePreview else { return }
        UIPasteboard.general.string = preview.prettyJSON
        model.showBanner("Итоговый JSON скопирован в буфер обмена", style: .success)
    }

    private func copyLog() {
        UIPasteboard.general.string = model.coreLog
        model.showBanner("Лог ядра скопирован в буфер обмена", style: .success)
    }
}
