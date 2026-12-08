import SwiftUI

struct LoginScreen: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openURL) private var openURL
    @State private var manual = false
    @State private var token = ""
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Image(systemName: "waveform.path").font(.system(size: 48, weight: .light)).padding(.top, 30)
                    Text("Твоя музыка.\nВ твоём стиле.").font(.system(size: 36, weight: .bold, design: .rounded))
                    Text("Войди через страницу Яндекса. VOLNA не запрашивает твой пароль.").font(.body).foregroundStyle(.secondary)
                    if let code = model.deviceCode {
                        VStack(spacing: 16) {
                            Text("Код для входа").font(.subheadline).foregroundStyle(.secondary)
                            Text(code.userCode).font(.system(size: 30, weight: .bold, design: .monospaced)).textSelection(.enabled).accessibilityIdentifier("device-code")
                            Button("Скопировать код") { UIPasteboard.general.string = code.userCode }
                            Button("Открыть Яндекс") { openURL(code.verificationURL) }.buttonStyle(.borderedProminent).tint(.white).foregroundStyle(.black)
                            Text("Подтверди вход в браузере и вернись сюда. Мы ждём подтверждения.").font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                            ProgressView()
                        }.frame(maxWidth: .infinity).padding(25).glassSurface(radius: 25)
                    } else {
                        Button { model.beginLogin() } label: {
                            HStack { Spacer(); if model.loginBusy { ProgressView().tint(.black) }; Text("Войти через Яндекс").font(.headline); Spacer() }.padding(18).foregroundStyle(.black).background(.white, in: Capsule())
                        }.disabled(model.loginBusy)
                    }
                    if let error = model.loginError { Text(error).font(.subheadline).foregroundStyle(.secondary) }
                    DisclosureGroup("Войти со своим OAuth-токеном", isExpanded: $manual) {
                        VStack(alignment: .leading, spacing: 14) {
                            Text("Если у тебя уже есть личный токен Яндекс Музыки, вставь его здесь. Он хранится в Keychain этого iPhone.").font(.caption).foregroundStyle(.secondary)
                            SecureField("OAuth-токен", text: $token).textContentType(.password).textInputAutocapitalization(.never).autocorrectionDisabled().padding(15).background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
                            Button("Войти с токеном") { let entered = token; token = ""; Task { await model.login(token: entered) } }.disabled(token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.loginBusy)
                        }.padding(.top, 15)
                    }.font(.subheadline)
                    Text("У VOLNA нет платной подписки. Доступность музыки и текстов определяется Яндексом для твоего аккаунта.").font(.caption).foregroundStyle(.secondary)
                }.padding(26)
            }.navigationTitle("Вход").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Закрыть") { model.cancelLogin(); model.loginPresented = false } } }
                .onDisappear { token = "" }
        }.background(.black)
    }
}

struct SettingsScreen: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var confirmLogout = false
    var body: some View {
        NavigationStack {
            List {
                Section("Аккаунт") {
                    if let account = model.account?.account {
                        Label(account.displayName ?? account.login ?? "Яндекс", systemImage: "person.crop.circle")
                        Text("UID: \(account.uid.value)").font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text(model.isDemo ? "Демонстрационный режим" : "Вход не выполнен").foregroundStyle(.secondary)
                        Button("Войти через Яндекс") { dismiss(); Task { try? await Task.sleep(nanoseconds: 350_000_000); model.loginPresented = true } }
                    }
                }
                Section("Интерфейс") {
                    Label("Liquid Glass", systemImage: "circle.lefthalf.filled")
                    Text("Системное стекло на iOS 26, полупрозрачные материалы на iOS 17–18. Анимации учитывают настройку «Уменьшение движения».").font(.caption).foregroundStyle(.secondary)
                }
                Section("Музыка и тексты") {
                    Text("Лучшее доступное MP3/AAC качество выбирается автоматически. Если источник предоставляет только фрагмент, он обозначается в плеере.").font(.subheadline).foregroundStyle(.secondary)
                    Text("Караоке использует временные метки источника. Свой файл LRC можно открыть в меню текста песни.").font(.subheadline).foregroundStyle(.secondary)
                }
                Section("VOLNA \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.2.0")") {
                    Text("Без собственной подписки и рекламы").font(.subheadline)
                    Link("Yandex Music API · MarshalX", destination: URL(string: "https://github.com/MarshalX/yandex-music-api")!)
                    Text("Независимый клиент. Не является официальным приложением Яндекса.").font(.caption).foregroundStyle(.secondary)
                    if model.account == nil, !model.isDemo { Button("Открыть демо") { model.enterDemo(); dismiss() } }
                }
                if model.account != nil || model.isDemo {
                    Section { Button(model.isDemo ? "Выйти из демо" : "Выйти из аккаунта", role: .destructive) { confirmLogout = true } }
                }
            }.navigationTitle("Настройки").toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Готово") { dismiss() } } }
                .confirmationDialog("Выйти? Воспроизведение остановится.", isPresented: $confirmLogout, titleVisibility: .visible) {
                    Button("Выйти", role: .destructive) { model.signOut(); dismiss() }
                }
        }
    }
}
