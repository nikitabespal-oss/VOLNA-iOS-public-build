import SwiftUI
import NetworkExtension

@main
struct ProxyIPApp: App {
    @StateObject private var controller = ProxyController()
    var body: some Scene {
        WindowGroup { HomeView(model: controller).preferredColorScheme(.dark) }
    }
}

private enum Tone {
    static let ink = Color(red: 0.045, green: 0.050, blue: 0.052)
    static let panel = Color(red: 0.092, green: 0.100, blue: 0.102)
    static let lime = Color(red: 0.79, green: 0.97, blue: 0.34)
    static let line = Color.white.opacity(0.13)
}

private struct HomeView: View {
    @ObservedObject var model: ProxyController
    @State private var draft: SettingsForm?
    @Environment(\.dynamicTypeSize) private var typeSize
    private var isConnected: Bool { model.status == .connected }
    private var isTransition: Bool { [.connecting, .reasserting, .disconnecting].contains(model.status) }
    private var address: String {
        guard let config = model.endpoint else { return "Адрес не настроен" }
        return (config.host.contains(":") ? "[\(config.host)]" : config.host) + ":\(config.port)"
    }
    private func edit() {
        do { draft = try model.settingsForm() }
        catch { model.report(.storage) }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Label("ЛИЧНЫЙ ПРОКСИ", systemImage: "point.3.connected.trianglepath.dotted")
                        .font(.caption.weight(.bold)).tracking(1.3).foregroundStyle(Tone.lime)
                    Spacer()
                    Text("HTTP").font(.caption.monospaced().weight(.medium)).foregroundStyle(.secondary)
                }.padding(.top, 14)
                Text("Proxy IP").font(.system(.largeTitle, design: .rounded, weight: .black))
                    .accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        Text("СОЕДИНЕНИЕ").font(.caption.monospaced().bold()).tracking(1.1).foregroundStyle(.secondary)
                        Spacer()
                        if isTransition { ProgressView().tint(Tone.lime) }
                        else {
                            Circle().fill(isConnected ? Tone.lime : .secondary.opacity(0.65))
                                .frame(width: 11, height: 11).accessibilityHidden(true)
                        }
                    }
                    Text(model.statusTitle)
                        .font(.system(.title, design: .rounded, weight: .bold)).accessibilityLabel("Подключение: \(model.statusTitle)")
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Image(systemName: "server.rack").accessibilityHidden(true)
                        Text(address).font(.subheadline.monospaced()).lineLimit(3).truncationMode(.middle)
                    }.foregroundStyle(.secondary)
                    Button {
                        if model.endpoint == nil { edit() }
                        else { Task { await model.toggleConnection() } }
                    } label: {
                        Label(model.endpoint == nil ? "Настроить прокси" : (model.isActive ? "Отключить" : "Подключить"),
                              systemImage: model.isActive ? "stop.fill" : "power")
                            .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 15)
                    }.buttonStyle(.plain)
                        .background(model.isActive ? Color.white.opacity(0.11) : Tone.lime, in: RoundedRectangle(cornerRadius: 16))
                        .foregroundStyle(model.isActive ? Color.white : Tone.ink)
                        .disabled(!model.ready || model.connecting || model.status == .disconnecting)
                }.panel()
                Button {
                    if !model.hasLink { edit() } else { Task { await model.rotate() } }
                } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.title2.weight(.medium)).foregroundStyle(Tone.lime)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(model.rotating ? "Отправляем запрос…" : "Сменить IP").font(.headline)
                            Text(model.hasLink ? "Вручную, по ссылке провайдера" : "Добавить ссылку провайдера")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        if model.rotating { ProgressView().tint(Tone.lime) }
                        else { Image(systemName: "arrow.up.right").font(.callout.weight(.semibold)).foregroundStyle(.secondary) }
                    }.frame(maxWidth: .infinity, alignment: .leading).panel()
                }
                .buttonStyle(.plain)
                .disabled(!model.ready || model.rotating || (!model.hasLink && model.isActive))
                if let notice = model.notice {
                    Label(notice.text, systemImage: notice.failed ? "exclamationmark.circle" : "info.circle")
                        .font(.subheadline)
                        .foregroundStyle(notice.failed ? Color.orange : Color.secondary)
                        .accessibilityElement(children: .combine)
                }
                Button(action: edit) {
                    Label("Настройки прокси", systemImage: "slider.horizontal.3")
                        .font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.plain)
                .disabled(model.isActive || model.connecting || !model.ready || model.rotating)
                if model.isActive {
                    Text("Чтобы редактировать настройки, отключите прокси.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Divider()
                Text("HTTP-прокси не шифрует соединение до сервера. Для сайтов используйте HTTPS.")
                    .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, typeSize.isAccessibilitySize ? 16 : 22)
            .padding(.bottom, 30)
            .frame(maxWidth: 560, alignment: .leading).frame(maxWidth: .infinity)
        }
        .background(Tone.ink.ignoresSafeArea())
        .tint(Tone.lime)
        .onReceive(NotificationCenter.default.publisher(for: .NEVPNStatusDidChange)) { _ in
            model.refreshStatus()
        }
        .task { if !model.ready { await model.bootstrap() } }
        .sheet(item: $draft) { draft in
            SettingsView(initial: draft) { value in try model.save(value) }
                .presentationDragIndicator(.visible)
        }
    }
}

private extension View {
    func panel() -> some View {
        padding(20)
            .background(Tone.panel, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Tone.line, lineWidth: 1)
                    .allowsHitTesting(false)
            }
    }
}

private struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var value: SettingsForm
    @State private var errorText: String?
    @State private var cleared = false
    private let original: SettingsForm
    let save: (SettingsForm) throws -> Void
    init(initial: SettingsForm, save: @escaping (SettingsForm) throws -> Void) {
        _value = State(initialValue: initial)
        original = initial
        self.save = save
    }
    private func clearAuthIfHostChanges() {
        guard !cleared, !original.username.isEmpty, !original.host.isEmpty,
              value.host != original.host || value.port != original.port else { return }
        value.username = ""
        value.password = ""
        cleared = true
    }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Адрес сервера", text: $value.host)
                        .keyboardType(.URL).textContentType(.none)
                        .accessibilityHint("IP-адрес или имя хоста без порта")
                    TextField("Порт", text: $value.port).keyboardType(.numberPad)
                } header: { Text("HTTP-прокси") } footer: {
                    Text("Адрес и порт указаны в кабинете вашего провайдера.")
                }
                Section {
                    TextField("Логин", text: $value.username)
                        .textContentType(.username).privacySensitive()
                    SecureField("Пароль", text: $value.password)
                        .textContentType(.password).privacySensitive()
                } header: { Text("Авторизация · необязательно") } footer: {
                    Text(cleared ? "Вы изменили сервер. Для нового адреса введите логин и пароль заново." :
                            "Если авторизация по IP, оставьте оба поля пустыми. По обычному HTTP логин и пароль передаются прокси без шифрования.")
                }
                Section {
                    SecureField("HTTPS-ссылка для смены IP", text: $value.rotation)
                        .textContentType(.none).keyboardType(.URL).privacySensitive()
                        .accessibilityLabel("Секретная HTTPS-ссылка для смены IP")
                } header: { Text("Смена IP · необязательно") } footer: {
                    Text("Вставьте персональную ссылку целиком. Она хранится в связке ключей iPhone. Запрос отправляется только по кнопке.")
                }
                if let errorText {
                    Section {
                        Label(errorText, systemImage: "exclamationmark.circle").foregroundStyle(.orange)
                    }
                }
            }
            .scrollContentBackground(.hidden).background(Tone.ink)
            .scrollDismissesKeyboard(.interactively)
            .textInputAutocapitalization(.never).autocorrectionDisabled(true)
            .onChange(of: value.host) { _, _ in clearAuthIfHostChanges() }
            .onChange(of: value.port) { _, _ in clearAuthIfHostChanges() }
            .navigationTitle("Настройки")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Сохранить") {
                        do { try save(value); dismiss() }
                        catch { errorText = (error as? LocalizedError)?.errorDescription ?? "Не удалось сохранить настройки." }
                    }.fontWeight(.semibold)
                }
            }
        }.tint(Tone.lime)
    }
}
