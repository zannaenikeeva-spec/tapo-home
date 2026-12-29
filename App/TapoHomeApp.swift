import SwiftUI
import WidgetKit
import UIKit

@main
struct TapoHomeApp: App {
    var body: some Scene {
        WindowGroup { ContentView() }
    }
}

@MainActor
final class HomeModel: ObservableObject {
    @Published var snapshot: HomeSnapshot? = SnapshotStore.load()
    @Published var error: String?
    @Published var loading = false
    @Published var hasCredentials = Credentials.load() != nil

    func refresh() async {
        guard let creds = Credentials.load() else { hasCredentials = false; return }
        hasCredentials = true
        loading = true
        defer { loading = false }
        do {
            let s = try await TapoCloud(creds: creds).snapshot(previous: snapshot)
            SnapshotStore.save(s)
            snapshot = s
            error = nil
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            self.error = error.localizedDescription
        }
    }

    func togglePlug() async {
        guard let creds = Credentials.load(), let current = snapshot?.plugOn else { return }
        do {
            try await TapoCloud(creds: creds).setPlug(on: !current)
            await refresh()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct ContentView: View {
    @StateObject private var model = HomeModel()
    @State private var showLogin = false
    @State private var showDiag = false
    @State private var plugIP = PlugAddress.ip
    @State private var camIP = CameraAddress.ip
    @State private var bgHex = BackgroundChoice.hex
    @State private var custom = BackgroundChoice.color

    var body: some View {
        ZStack {
            (bgHex == BackgroundChoice.autoValue ? Color(hex: UInt32(BackgroundChoice.defaultHex)) : Color(hex: UInt32(bgHex))).ignoresSafeArea()
            ScrollView {
                VStack(spacing: 14) {
                    if let s = model.snapshot {
                        dashboard(s)
                    } else if !model.hasCredentials {
                        VStack(spacing: 8) {
                            Image(systemName: "house.fill").font(.largeTitle).foregroundStyle(Theme.dim)
                            Text("Увійди в Tapo, щоб побачити дім").foregroundStyle(.white)
                        }.padding(.top, 80)
                    }
                    if let e = model.error {
                        Text(e).font(.footnote).foregroundStyle(TilePalette.bad.bg).multilineTextAlignment(.center)
                    }
                    Button(model.hasCredentials ? "Змінити акаунт" : "Увійти в Tapo") { showLogin = true }
                        .buttonStyle(.borderedProminent).tint(.white.opacity(0.18))
                    colorPicker
                    ipField
                    if model.hasCredentials {
                        Button("Діагностика") { showDiag = true }
                            .font(.footnote).foregroundStyle(Theme.dim)
                    }
                }
                .padding()
            }
            .refreshable { await model.refresh() }
        }
        .preferredColorScheme(.dark)
        .task { await model.refresh() }
        .sheet(isPresented: $showLogin) {
            LoginView { Task { await model.refresh() } }
        }
        .sheet(isPresented: $showDiag) { DiagnosticsView() }
    }

    private var ipField: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("IP розетки (домашній Wi-Fi)").font(.footnote).foregroundStyle(Theme.dim)
            TextField("192.168.1.11", text: $plugIP)
                .keyboardType(.numbersAndPunctuation)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .padding(10)
                .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                .foregroundStyle(.white)
                .onChange(of: plugIP) { _, v in PlugAddress.set(v) }
            Text("IP камери (щоб бачити, чи вона онлайн)").font(.footnote).foregroundStyle(Theme.dim)
                .padding(.top, 6)
            TextField("наприклад 192.168.1.12", text: $camIP)
                .keyboardType(.numbersAndPunctuation)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .padding(10)
                .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
                .foregroundStyle(.white)
                .onChange(of: camIP) { _, v in CameraAddress.set(v) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func pick(_ hex: Int) {
        BackgroundChoice.set(hex)
        bgHex = hex
        WidgetCenter.shared.reloadAllTimelines()
    }

    private var colorPicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Колір віджета").font(.footnote).foregroundStyle(Theme.dim)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(BackgroundChoice.presets) { p in
                        Button { pick(p.hex) } label: {
                            VStack(spacing: 4) {
                                Circle()
                                    .fill(p.hex == BackgroundChoice.autoValue
                                          ? AnyShapeStyle(LinearGradient(colors: [Color(hex: 0x5CB8FF), Color(hex: 0xFF7A59)], startPoint: .leading, endPoint: .trailing))
                                          : AnyShapeStyle(Color(hex: UInt32(p.hex))))
                                    .frame(width: 38, height: 38)
                                    .overlay(Circle().stroke(.white, lineWidth: bgHex == p.hex ? 3 : 1).opacity(bgHex == p.hex ? 1 : 0.35))
                                Text(p.name).font(.caption2).foregroundStyle(Theme.dim)
                            }
                        }.buttonStyle(.plain)
                    }
                    VStack(spacing: 4) {
                        ColorPicker("", selection: $custom, supportsOpacity: false)
                            .labelsHidden()
                            .onChange(of: custom) { _, c in pick(BackgroundChoice.hex(from: c)) }
                        Text("Свій").font(.caption2).foregroundStyle(Theme.dim)
                    }
                }
                .padding(.horizontal, 2).padding(.vertical, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 8)
    }

    @ViewBuilder
    private func dashboard(_ s: HomeSnapshot) -> some View {
        VStack(spacing: 10) {
            TempTile(s: s, scale: 1.7).frame(height: 190)
            Pill(p: s.cameraPalette, label: s.cameraName ?? "Камера", value: s.cameraText, scale: 1.3) {
                SymbolIcon(name: s.cameraOnline == false ? "video.slash.fill" : "video.fill", scale: 1.3)
            }.frame(height: 58)
            Pill(p: s.motionPalette, label: "Датчик руху", value: s.motionText, scale: 1.3) {
                SymbolIcon(name: "figure.walk.motion", scale: 1.3)
            }.frame(height: 58)
            Button { Task { await model.togglePlug() } } label: {
                Pill(p: s.plugPalette, label: s.plugName ?? "Розетка", value: s.plugText, scale: 1.3) {
                    LampIcon(on: s.plugIsOn, size: 34)
                }
            }
            .buttonStyle(.plain)
            .frame(height: 58)
            Pill(p: s.hubPalette, label: "Хаб", value: s.hubText, scale: 1.3) {
                SymbolIcon(name: "dot.radiowaves.left.and.right", scale: 1.3)
            }.frame(height: 58)
            Text("Оновлено \(s.updated.formatted(date: .omitted, time: .shortened)). Натисни на розетку, щоб перемкнути.")
                .font(.footnote).foregroundStyle(Theme.dim)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 8)
    }
}

struct LoginView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var email = ""
    @State private var password = ""
    @State private var region = "eu"
    var onSaved: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("Акаунт Tapo") {
                    TextField("Email", text: $email).textContentType(.username)
                        .keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField("Пароль", text: $password).textContentType(.password)
                }
                Section("Регіон сервера") {
                    Picker("Регіон", selection: $region) {
                        Text("Європа").tag("eu")
                        Text("США").tag("use")
                        Text("Глобальний").tag("")
                    }.pickerStyle(.segmented)
                }
                Section {
                    Text("Дані зберігаються в захищеному Keychain лише на цьому iPhone.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Вхід")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Скасувати") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Зберегти") {
                        Credentials(email: email, password: password, region: region).save()
                        onSaved(); dismiss()
                    }.disabled(email.isEmpty || password.isEmpty)
                }
            }
        }
    }
}

struct DiagnosticsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var text = "Завантаження…"

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(text)
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .navigationTitle("Діагностика")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Закрити") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Скопіювати") { UIPasteboard.general.string = text }
                }
            }
        }
        .task {
            if let creds = Credentials.load() {
                text = await TapoCloud(creds: creds).diagnostics()
            } else {
                text = "Немає облікових даних"
            }
        }
    }
}
