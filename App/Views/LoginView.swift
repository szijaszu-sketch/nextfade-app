import SwiftUI

struct LoginView: View {
    @Environment(AppModel.self) private var model
    @State private var user = ""
    @State private var password = ""
    @State private var error: String?
    @State private var busy = false
    @FocusState private var focus: Field?
    private enum Field { case user, password }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Brand().padding(.top, 70)
                Text("Időpontok kezelése").foregroundStyle(Theme.fg2).padding(.bottom, 24)
                TextField("Felhasználónév", text: $user)
                    .textContentType(.username).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .submitLabel(.next).focused($focus, equals: .user).onSubmit { focus = .password }
                    .modifier(FieldBox())
                SecureField("Jelszó", text: $password)
                    .textContentType(.password).submitLabel(.go).focused($focus, equals: .password).onSubmit(go)
                    .modifier(FieldBox())
                if let error {
                    Text(error).foregroundStyle(Theme.red).frame(maxWidth: .infinity, alignment: .leading)
                }
                Button(busy ? "Egy pillanat…" : "Belépés", action: go)
                    .buttonStyle(MainButton()).disabled(busy || user.trimmed.isEmpty || password.isEmpty).padding(.top, 6)
            }
            .font(.text(17)).padding(.horizontal, 24).frame(maxWidth: 460).frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize).scrollDismissesKeyboard(.interactively)
        .sensoryFeedback(.error, trigger: error) { _, e in e != nil }
    }

    private func go() {
        guard !busy, !user.trimmed.isEmpty, !password.isEmpty else { return }
        busy = true; error = nil
        Task {
            defer { busy = false }
            do { try await model.login(user.trimmed, password) } catch { self.error = error.localizedDescription }
        }
    }
}

struct FieldBox: ViewModifier {
    func body(content: Content) -> some View {
        content.padding(.horizontal, 16).frame(minHeight: 54)
            .background(Theme.card2, in: .rect(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.line))
    }
}

/// Első indításkor: kié a telefon?
struct WhoView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Kié ez a telefon?").font(.head(26)).padding(.top, 28)
            Text("Ehhez igazítjuk a naptárat és az értesítéseket. Később átállíthatod.").foregroundStyle(Theme.fg2).padding(.bottom, 8)
            ForEach(model.barbers) { b in Button(b.name) { pick(b.id) }.buttonStyle(MainButton(kind: .plain)) }
            Button("Közös, mindkettőnké") { pick("both") }.buttonStyle(MainButton(kind: .plain))
            Spacer(minLength: 0)
        }
        .font(.text(17)).padding(.horizontal, 22)
        .presentationDetents([.height(350), .large]).presentationBackground(Theme.card)
        .onDisappear { if model.prefs.me == nil { model.prefs.me = "both" } }
    }
    private func pick(_ id: String) {
        model.prefs.me = id
        model.prefs.filter = id == "both" ? "all" : id
        dismiss()
    }
}
