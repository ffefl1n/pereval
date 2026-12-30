import SwiftUI

struct AddSubscriptionView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var urlText = ""
    @State private var errorText: String?
    @FocusState private var isFocused: Bool

    private var canSubmit: Bool {
        !urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !model.isAddingSubscription
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppTheme.background.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("URL подписки")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(AppTheme.secondaryText)

                            HStack(spacing: 8) {
                                Image(systemName: "link")
                                    .foregroundStyle(AppTheme.accent)
                                TextField("https://example.com/subscription.json", text: $urlText)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .keyboardType(.URL)
                                    .submitLabel(.done)
                                    .focused($isFocused)
                                    .foregroundStyle(.white)
                                    .onSubmit { submit() }

                                if !urlText.isEmpty {
                                    Button {
                                        urlText = ""
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .foregroundStyle(AppTheme.tertiaryText)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Очистить поле")
                                }
                            }
                            .padding(13)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(Color.white.opacity(0.07))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(AppTheme.cardStroke, lineWidth: 1)
                            )
                        }

                        Text("Приложение загрузит JSON-массив готовых конфигураций Xray (формат Happ / v2rayN JSON Subscription) с User-Agent Happ/1.0. Каждый элемент массива сохраняется отдельным файлом; ссылки vless:// не используются.")
                            .font(.caption)
                            .foregroundStyle(AppTheme.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)

                        if let errorText {
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(AppTheme.red)
                                Text(errorText)
                                    .font(.caption)
                                    .foregroundStyle(.white)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                            }
                            .padding(12)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(AppTheme.red.opacity(0.14))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(AppTheme.red.opacity(0.35), lineWidth: 1)
                            )
                        }

                        Button(action: submit) {
                            HStack(spacing: 8) {
                                if model.isAddingSubscription {
                                    ProgressView()
                                        .tint(.white)
                                } else {
                                    Image(systemName: "plus.circle.fill")
                                }
                                Text(model.isAddingSubscription ? "Загрузка подписки…" : "Добавить подписку")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                            .foregroundStyle(.white)
                            .background(
                                LinearGradient(
                                    colors: [AppTheme.accent, AppTheme.accentDeep],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                ),
                                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                            )
                            .opacity(canSubmit ? 1 : 0.45)
                        }
                        .buttonStyle(.plain)
                        .disabled(!canSubmit)
                    }
                    .padding(16)
                }
                .scrollIndicators(.hidden)
            }
            .navigationTitle("Новая подписка")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Отмена") {
                        dismiss()
                    }
                    .foregroundStyle(AppTheme.accent)
                    .disabled(model.isAddingSubscription)
                }
            }
        }
        .preferredColorScheme(.dark)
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
        Task {
            if let error = await model.addSubscription(urlString: urlText) {
                errorText = error
            } else {
                dismiss()
            }
        }
    }
}
