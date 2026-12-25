import SwiftUI
import UIKit

/// A weboldal színei és betűi.
enum Theme {
    static let bg = Color(light: 0xFFFFFF, dark: 0x07070A)
    static let bg2 = Color(light: 0xF4F4F6, dark: 0x0E0E13)
    static let card = Color(light: 0xFFFFFF, dark: 0x141419)
    static let card2 = Color(light: 0xF1F1F4, dark: 0x1C1C23)
    static let fg = Color(light: 0x0A0A0C, dark: 0xF6F6F8)
    static let fg2 = Color(light: 0x50505A, dark: 0xAEAEB9)
    static let line = Color(light: 0xDEDEE0, dark: 0x26262B)
    static let red = Color(light: 0xC4142B, dark: 0xFF1F3D)
    static let ok = Color(light: 0x0B7A53, dark: 0x2BC48A)
    static let warn = Color(light: 0x8A5A00, dark: 0xF2B53C)

    static func barber(_ id: String) -> Color {
        switch id {
        case "lilla": Color(light: 0x5B3FD6, dark: 0x8E72FF)
        case "krisztian": red
        default: Color(light: 0x5E6675, dark: 0x7C8494)
        }
    }

    @MainActor static func styleBars() {
        let title = UIFont(name: "Oswald-SemiBold", size: 20) ?? .boldSystemFont(ofSize: 20)
        let large = UIFont(name: "Oswald-SemiBold", size: 32) ?? .boldSystemFont(ofSize: 32)
        UINavigationBar.appearance().titleTextAttributes = [.font: title]
        UINavigationBar.appearance().largeTitleTextAttributes = [.font: large]
    }
}

extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }
}
extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

extension Font {
    /// Címek: Oswald, mint a weboldalon. A telefon betűméret-beállítását követi.
    static func head(_ size: CGFloat) -> Font { .custom("Oswald-SemiBold", size: size, relativeTo: .title2) }
    static func text(_ size: CGFloat, bold: Bool = false) -> Font { .custom(bold ? "SpaceGrotesk-Bold" : "SpaceGrotesk-Regular", size: size, relativeTo: .body) }
}

struct MainButton: ButtonStyle {
    enum Kind { case primary, plain, danger }
    var kind = Kind.primary
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.head(17)).textCase(.uppercase).kerning(0.6)
            .frame(maxWidth: .infinity, minHeight: 54)
            .foregroundStyle(kind == .primary ? Theme.bg : kind == .danger ? Theme.red : Theme.fg)
            .background(kind == .primary ? Theme.fg : Theme.card2, in: .rect(cornerRadius: 15))
            .opacity(enabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .animation(.spring(duration: 0.25, bounce: 0.35), value: configuration.isPressed)
    }
}

/// Megerősítő kérdés több válasszal.
struct Question: Identifiable {
    struct Answer: Identifiable {
        let id = UUID()
        var label: String
        var role: ButtonRole?
        var action: () -> Void
    }
    let id = UUID()
    var title: String
    var message: String
    var answers: [Answer]
}
extension View {
    func asking(_ q: Binding<Question?>) -> some View {
        alert(q.wrappedValue?.title ?? "", isPresented: Binding(get: { q.wrappedValue != nil }, set: { if !$0 { q.wrappedValue = nil } }), presenting: q.wrappedValue) { v in
            ForEach(v.answers) { a in Button(a.label, role: a.role, action: a.action) }
            Button("Mégse", role: .cancel) {}
        } message: { v in Text(v.message) }
    }
    /// Egységes kártyás lista a sötét háttéren.
    func pageStyle() -> some View {
        font(.text(17)).scrollContentBackground(.hidden).background(Theme.bg)
    }
}

struct Toast: Identifiable {
    let id = UUID()
    var text: String
    var actionLabel: String?
    var action: (() -> Void)?
}

struct ToastView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        ZStack {
            if let t = model.toast {
                HStack(spacing: 14) {
                    Text(t.text).font(.text(16)).frame(maxWidth: .infinity, alignment: .leading)
                    if let l = t.actionLabel {
                        Button(l) { model.toast = nil; t.action?() }.font(.text(16, bold: true)).frame(minHeight: 44)
                    }
                }
                .foregroundStyle(Theme.bg)
                .padding(.horizontal, 18).padding(.vertical, t.actionLabel == nil ? 14 : 5)
                .background(Theme.fg, in: .rect(cornerRadius: 16))
                .padding(.horizontal, 14).padding(.bottom, 66)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .id(t.id)
                .task {
                    try? await Task.sleep(for: .seconds(t.actionLabel == nil ? 3.2 : 7))
                    if !Task.isCancelled, model.toast?.id == t.id { model.toast = nil }
                }
            }
        }
        .animation(.spring(duration: 0.42, bounce: 0.2), value: model.toast?.id)
    }
}
