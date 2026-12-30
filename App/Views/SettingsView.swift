import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Settings screen recreated from ffpp: core info, HWID identity, backup
/// import/export, network parameters, diagnostics and GBox installation help.
struct SettingsView: View {
    @Environment(AppModel.self) private var model

    @State private var showingHWIDEditor = false
    @State private var customHWIDInput = ""
    @State private var showingImporter = false
    @State private var exportedFile: ExportedFile?

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Xray-core (VLESS + Reality)")
                } header: {
                    Text("Ядро туннеля")
                }

                Section {
                    Button {
                        UIPasteboard.general.string = model.deviceHWID
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                        model.showBanner("HWID скопирован в буфер обмена", style: .success)
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "lock.shield")
                                .foregroundStyle(.green)
                            Text("Аппаратный HWID")
                                .foregroundStyle(.primary)
                            Spacer(minLength: 8)
                            Text(model.deviceHWID)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Image(systemName: "doc.on.doc")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Button {
                        customHWIDInput = model.deviceHWID
                        showingHWIDEditor = true
                    } label: {
                        Label("Изменить HWID вручную", systemImage: "pencil")
                    }
                } header: {
                    Text("Идентификация Happ")
                } footer: {
                    Text("Этот постоянный HWID хранится в iOS Keychain и никогда не сбрасывается самостоятельно, что исключает ошибки привязки на серверах Happ.")
                }

                Section {
                    Button {
                        exportBackup()
                    } label: {
                        Label("Экспорт резервной копии (JSON)", systemImage: "square.and.arrow.up")
                    }

                    Button {
                        showingImporter = true
                    } label: {
                        Label("Импорт резервной копии", systemImage: "square.and.arrow.down")
                    }
                } header: {
                    Text("Сохранность данных")
                } footer: {
                    Text("Все подписки и серверы автоматически дублируются в защищенное хранилище и кэш. Вы также можете сделать ручной бэкап в файл.")
                }

                Section {
                    HStack {
                        Text("Обход локальной сети (Bypass LAN)")
                        Spacer(minLength: 8)
                        Text("Вкл")
                            .foregroundStyle(.secondary)
                    }

                    HStack {
                        Text("Удаленный DNS")
                        Spacer(minLength: 8)
                        Text(AppConfig.tunnelDNSServers.joined(separator: ", "))
                            .foregroundStyle(.secondary)
                    }

                    HStack {
                        Text("MTU туннеля")
                        Spacer(minLength: 8)
                        Text("\(AppConfig.tunnelMTU)")
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Параметры сети")
                }

                Section {
                    NavigationLink {
                        DiagnosticsView()
                    } label: {
                        Label("Диагностика Xray-core", systemImage: "waveform.path.ecg.rectangle")
                    }
                } header: {
                    Text("Диагностика")
                }

                Section {
                    NavigationLink {
                        GBoxHelpView()
                    } label: {
                        Label("Справка по установке через GBox", systemImage: "questionmark.circle")
                    }
                }

                Section {
                    HStack {
                        Text("Версия")
                        Spacer(minLength: 8)
                        Text(appVersion)
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("Ядро")
                        Spacer(minLength: 8)
                        Text("Xray-core")
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("О приложении")
                }
            }
            .navigationTitle("Настройки")
            .navigationBarTitleDisplayMode(.large)
            .alert("Ручной ввод HWID", isPresented: $showingHWIDEditor) {
                TextField("Введите UUID", text: $customHWIDInput)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Отмена", role: .cancel) { }
                Button("Сохранить") {
                    if let error = model.setDeviceHWID(customHWIDInput) {
                        model.showBanner(error, style: .error)
                    }
                }
            } message: {
                Text("Укажите желаемый HWID (формат UUID). Он будет сохранен в Keychain и использован как идентификатор устройства.")
            }
            .sheet(item: $exportedFile) { file in
                ShareSheet(items: [file.url])
            }
            .fileImporter(
                isPresented: $showingImporter,
                allowedContentTypes: [.json],
                allowsMultipleSelection: false
            ) { result in
                handleImport(result)
            }
        }
    }

    // MARK: - Backup

    private func exportBackup() {
        guard let data = model.makeBackupData() else {
            model.showBanner("Не удалось сформировать резервную копию", style: .error)
            return
        }

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd-HHmm"
        let fileName = "pereval-backup-\(formatter.string(from: Date())).json"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        do {
            try data.write(to: url, options: .atomic)
            exportedFile = ExportedFile(url: url)
        } catch {
            model.showBanner("Не удалось сохранить файл: \(error.localizedDescription)", style: .error)
        }
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            model.showBanner("Ошибка выбора файла: \(error.localizedDescription)", style: .error)
        case .success(let urls):
            guard let url = urls.first else { return }
            let accessed = url.startAccessingSecurityScopedResource()
            defer {
                if accessed {
                    url.stopAccessingSecurityScopedResource()
                }
            }
            do {
                let data = try Data(contentsOf: url)
                Task {
                    if let error = await model.importBackup(data: data) {
                        model.showBanner("Ошибка импорта: \(error)", style: .error)
                    }
                }
            } catch {
                model.showBanner("Ошибка импорта: \(error.localizedDescription)", style: .error)
            }
        }
    }
}

private struct ExportedFile: Identifiable {
    let id = UUID()
    let url: URL
}

private struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) { }
}

private struct GBoxHelpView: View {
    var body: some View {
        List {
            Section {
                Text("1. Импортируйте покупной `.p12` и `.mobileprovision` в GBox.")
                Text("2. Добавьте собранный `.ipa` приложения в GBox.")
                Text("3. В настройках подписи ОБЯЗАТЕЛЬНО включите:")
                Text("   • «Подписывать расширения / PlugIns» (Sign Extensions)")
                Text("4. Установите и подтвердите добавление VPN-профиля при первом запуске.")
            }
        }
        .navigationTitle("Справка по установке через GBox")
        .navigationBarTitleDisplayMode(.inline)
    }
}
