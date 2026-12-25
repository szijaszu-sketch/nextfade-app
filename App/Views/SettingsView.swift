import SwiftUI
import UserNotifications

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var devices: [AdminDevice] = []
    @State private var sync: SyncStatus?
    @State private var syncing = false
    @State private var question: Question?

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                Section("Kié ez a telefon?") {
                    Picker("Kié ez a telefon?", selection: Binding(get: { model.prefs.me ?? "both" }, set: { model.prefs.me = $0; model.prefs.filter = $0 == "both" ? "all" : $0 })) {
                        ForEach(model.barbers) { Text($0.name).tag($0.id) }
                        Text("Közös").tag("both")
                    }
                    .pickerStyle(.segmented).labelsHidden()
                }
                .listRowBackground(Theme.card)
                Section {
                    Toggle("Szóljon új foglalásnál", isOn: Binding(get: { model.prefs.notify }, set: { setNotify($0) })).tint(Theme.ok)
                    if model.prefs.notify { Button("Próba küldése") { Task { await Watcher.post(title: "Next Fade", body: "Működik az értesítés.", id: "test") } } }
                } header: { Text("Értesítések") } footer: {
                    Text("Az iPhone magának osztja be, mikor nézhet rá az app a foglalásokra, ezért az értesítés késhet. Az appot megnyitva mindig a friss állapotot látod.").font(.text(14))
                }
                .listRowBackground(Theme.card)
                Section("Megjelenés") {
                    Picker("Téma", selection: $model.prefs.theme) { ForEach(Prefs.Look.allCases, id: \.self) { Text($0.label).tag($0) } }
                }
                .listRowBackground(Theme.card)
                Section {
                    LabeledContent("Állapot") { Text(sync == nil ? "Betöltés…" : sync?.problem == nil ? "Rendben" : "Hiba").foregroundStyle(sync?.problem == nil ? Theme.fg2 : Theme.red) }
                    if let p = sync?.problem { Text(p).font(.text(15)).foregroundStyle(Theme.red) }
                    Button(syncing ? "Szinkronizálás…" : "Szinkronizálás most") { syncNow() }.disabled(syncing)
                } header: { Text("Reservio és Google-naptár") }
                .listRowBackground(Theme.card)
                Section {
                    ForEach(devices) { d in
                        HStack {
                            Text(d.label)
                            Spacer()
                            if d.current { Text("Ez a telefon").foregroundStyle(Theme.fg2) } else { Button("Kiléptetés") { kick(d) }.foregroundStyle(Theme.red).buttonStyle(.borderless) }
                        }
                    }
                } header: { Text("Belépett eszközök") }
                .listRowBackground(Theme.card)
                Section {
                    NavigationLink("Jelszó megváltoztatása") { PasswordView() }
                    Button("Webes admin megnyitása") { openURL(URL(string: "https://www.nextfade.hu/app/")!) }
                    Button("Kilépés", role: .destructive) { question = Question(title: "Kilépsz?", message: "Ezen a telefonon újra be kell majd lépni.", answers: [.init(label: "Kilépek", role: .destructive) { Task { await model.logout() } }]) }.foregroundStyle(Theme.red)
                } footer: { Text("Next Fade \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")").font(.text(14)) }
                .listRowBackground(Theme.card)
            }
            .pageStyle().foregroundStyle(Theme.fg)
            .navigationTitle("Beállítások")
            .task { devices = (try? await model.api.devices()) ?? []; sync = try? await model.api.syncStatus() }
            .asking($question)
        }
    }
    private func setNotify(_ on: Bool) {
        guard on else { model.prefs.notify = false; return }
        Task {
            if await Watcher.enable() { model.prefs.notify = true; Watcher.schedule() }
            else { question = Question(title: "Az értesítés le van tiltva", message: "Az iPhone Beállítások appjában kapcsolhatod be.", answers: [.init(label: "Megnyitás") { openURL(URL(string: UIApplication.openSettingsURLString)!) }]) }
        }
    }
    private func syncNow() {
        syncing = true
        Task { defer { syncing = false }; if await model.attempt({ sync = try await model.api.syncNow() }) { await model.resync(); if sync?.problem == nil { model.say("Friss minden foglalás") } } }
    }
    private func kick(_ d: AdminDevice) {
        question = Question(title: "Kilépteted?", message: "\(d.label): azon az eszközön újra be kell majd lépni.", answers: [
            .init(label: "Kiléptetem", role: .destructive) { Task { await model.attempt { devices = try await model.api.removeDevice(d.id) } } },
        ])
    }
}

struct PasswordView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var old = ""
    @State private var new = ""
    @State private var again = ""
    @State private var busy = false
    var body: some View {
        Form {
            Section {
                SecureField("Mostani jelszó", text: $old).textContentType(.password)
                SecureField("Új jelszó", text: $new).textContentType(.newPassword)
                SecureField("Új jelszó még egyszer", text: $again).textContentType(.newPassword)
            } footer: {
                Text(!again.isEmpty && new != again ? "A két új jelszó nem egyezik." : "Legalább 8 karakter. Ez közös jelszó, a kollégádnak is add meg.").font(.text(14))
            }
            .listRowBackground(Theme.card)
            Button(busy ? "Mentés…" : "Mentés") {
                busy = true
                Task { defer { busy = false }; if await model.attempt({ try await model.api.changePassword(old: old, new: new) }) { model.say("Jelszó megváltoztatva"); dismiss() } }
            }
            .buttonStyle(MainButton()).disabled(busy || old.isEmpty || new.count < 8 || new != again).listRowBackground(Color.clear).listRowInsets(EdgeInsets())
        }
        .pageStyle().navigationTitle("Jelszó").navigationBarTitleDisplayMode(.inline)
    }
}
