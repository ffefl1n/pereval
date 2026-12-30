import SwiftUI
import UIKit

/// "Новая подписка" sheet recreated from ffpp: name + URL fields, paste from
/// clipboard action, info footer and an Add button.
struct AddSubscriptionView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var titleText = ""
    @State private var urlText = ""
    @State private var errorText: String?
    @FocusState private var isFocused: Bool

    private var canSubmit: Bool {
        !urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !model.isAddingSubscription
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Название (необязательно)", text: $titleText)
                        .textInputAutocapitalization(.sentences)

                    TextField("URL (https://...)", text: $urlText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .submitLabel(.done)
                        .focused($isFocused)
                        .onSubmit { submit() }

                    Button {
                        if let pasted = UIPasteboard.general.string {
                            urlText = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
                        }
                    } label: {
                        Label("Вставить из буфера", systemImage: "doc.on.clipboard")
                    }
                    .disabled(UIPasteboard.general.hasStrings == false)
                } header: {
                    Text("Параметры подписки")
                } footer: {
                    Text("Запрос будет отправлен с заголовком Happ. Каждый элемент JSON-массива сохраняется как отдельный узел Xray.")
                }

                if let errorText {
                    Section {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(AppTheme.red)
                            Text(errorText)
                                .font(.caption)
                                .foregroundStyle(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                    }
                }

                Section {
                    Button(action: submit) {
                        HStack {
                            Spacer()
                            if model.isAddingSubscription {
                                ProgressView()
                                    .controlSize(.small)
                                Text("Добавление…")
                            } else {
                                Text("Добавить")
                            }
                            Spacer()
                        }
                    }
                    .disabled(!canSubmit)
                }
            }
            .navigationTitle("Новая подписка")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Отмена") {
                        dismiss()
                    }
                    .disabled(model.isAddingSubscription)
                }
            }
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                isFocused = true
            }
        }
    }

    private func submit() {
        guard canSubmit else { return }
        isFocused = false
        errorText = nil
        let title = titleText
        Task {
            if let error = await model.addSubscription(urlString: urlText, title: title) {
                errorText = error
            } else {
                dismiss()
            }
        }
    }
}
