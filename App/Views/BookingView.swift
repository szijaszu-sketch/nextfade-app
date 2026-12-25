import SwiftUI

/// Egy foglalás adatlapja.
struct BookingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State var booking: Booking
    @State private var history = ""
    @State private var missed = 0
    @State private var question: Question?
    @State private var editing: Draft?
    @State private var busy = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if booking.isBreak { lockedBreak } else { head; contact; attendance; extra; details; origin }
                }
                .padding(.horizontal, 20).padding(.top, 6).padding(.bottom, 24)
                .animation(.smooth(duration: 0.3), value: booking)
            }
            .font(.text(17)).background(Theme.card)
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { CloseButton { dismiss() } } }
            .safeAreaInset(edge: .bottom) { if !booking.locked { footer } }
        }
        .presentationDetents(booking.isExtra ? [.height(330), .large] : booking.isBreak ? [.height(260)] : [.medium, .large])
        .presentationBackground(Theme.card)
        .overlay(alignment: .bottom) { ToastView() }
        .asking($question)
        .sheet(item: $editing) { d in EditView(draft: d) { b in if let b { booking = b } else { dismiss() } } }
        .sensoryFeedback(.success, trigger: booking.status)
        .task { await model.ensure(month: booking.day.month); await loadHistory() }
    }

    private var title: String {
        if booking.isExtra { return "Ráhagyás" }
        if booking.isBreak { return "Nem foglalható" }
        return booking.source == "reservio" ? "Reservio-foglalás" : booking.source == "google" ? "Google-naptár" : "Foglalás"
    }
    private var when: String { "\(booking.day.long().capitalizedFirst) \(Clock.text(booking.start))–\(Clock.text(booking.end))" }

    private var lockedBreak: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(when).font(.text(18, bold: true))
            if booking.isExtra {
                Text("Ennyi perccel tovább foglalt a hely \(booking.barberName) naptárában a Reservio-foglalás után. A foglalással együtt mozog.").foregroundStyle(Theme.fg2)
                ExtraChips(booking: booking).padding(.top, 6)
                Text("Az alapértéket a Beállításokban írhatod át.").font(.text(14)).foregroundStyle(Theme.fg2)
            } else {
                Text("Ez a szünet a Reservio-beosztásból jön. Ott tudod módosítani.").foregroundStyle(Theme.fg2)
            }
        }
    }

    private var head: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(booking.name).font(.head(32)).fixedSize(horizontal: false, vertical: true)
            Text(when)
            HStack(spacing: 6) {
                if booking.status != .confirmed { Text(booking.status.label).foregroundStyle(booking.status == .done ? Theme.ok : Theme.red) }
                if !history.isEmpty { Text(history) }
                if missed > 0 { Text("· \(missed)× nem jött el").foregroundStyle(Theme.red) }
            }
            .font(.text(15)).foregroundStyle(Theme.fg2).frame(minHeight: 20)
        }
    }

    @ViewBuilder private var contact: some View {
        let tel = Phone.dialable(booking.phone)
        if tel.count > 5 || !booking.email.isEmpty {
            HStack(spacing: 10) {
                if tel.count > 5 {
                    link("Hívás", "phone.fill", "tel:" + tel)
                    link("Üzenet", "message.fill", "sms:" + tel)
                }
                if !booking.email.isEmpty { link("E-mail", "envelope.fill", "mailto:" + booking.email) }
            }
        }
    }
    private func link(_ label: String, _ icon: String, _ url: String) -> some View {
        Button { if let u = URL(string: url) { openURL(u) } } label: { Tile(label: label, icon: icon) }.buttonStyle(.plain)
    }

    @ViewBuilder private var attendance: some View {
        if !booking.locked, booking.status != .cancelled, booking.hasStarted() || booking.status != .confirmed {
            HStack(spacing: 10) {
                Button { set(booking.status == .done ? .confirmed : .done) } label: { Tile(label: "Kész", icon: "checkmark", on: booking.status == .done) }
                Button { set(booking.status == .noshow ? .confirmed : .noshow) } label: { Tile(label: "Nem jött el", icon: "person.slash.fill", on: booking.status == .noshow) }
            }
            .buttonStyle(.plain).disabled(busy)
        }
    }

    @ViewBuilder private var extra: some View {
        if booking.isReservio, booking.isLive, booking.day >= .today {
            VStack(alignment: .leading, spacing: 9) {
                Text("Ráhagyás utána, percben").font(.text(15)).foregroundStyle(Theme.fg2)
                ExtraChips(booking: booking)
            }
        }
    }

    private var details: some View {
        VStack(spacing: 0) {
            row("Szolgáltatás", booking.serviceText)
            row("Kihez", booking.barberName)
            row("Időtartam", Clock.length(booking.duration))
            if booking.price > 0 { row("Ár", Money.text(booking.price)) }
            if !booking.phone.isEmpty { row("Telefon", booking.phone) }
            if !booking.email.isEmpty { row("E-mail", booking.email) }
            if !booking.note.isEmpty { row("Megjegyzés", booking.note) }
        }
    }
    private func row(_ k: String, _ v: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(k).foregroundStyle(Theme.fg2)
            Spacer(minLength: 0)
            Text(v).multilineTextAlignment(.trailing).textSelection(.enabled)
        }
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
        .accessibilityElement(children: .combine)
    }

    private var origin: some View {
        Text(booking.locked ? "Ezt a Reservióban lehet áthelyezni vagy lemondani, a változás magától átjön."
             : (booking.source == "online" ? "A weboldalon foglalta" : "Kézzel felvéve") + " · " + booking.id)
            .font(.text(14)).foregroundStyle(Theme.fg2)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if booking.isLive {
                Button("Lemondás") { askCancel() }.buttonStyle(MainButton(kind: .danger))
                Button("Módosítás") { if let c = model.config { editing = Draft(booking, config: c) } }.buttonStyle(MainButton())
            } else {
                Button("Törlés") { askDelete() }.buttonStyle(MainButton(kind: .danger))
                Button("Visszaállítás") { set(.confirmed) }.buttonStyle(MainButton())
            }
        }
        .disabled(busy).padding(.horizontal, 20).padding(.vertical, 10).background(Theme.card)
    }

    // MARK: Műveletek

    private func set(_ s: Booking.Status, mail: Bool = true, undoable: Bool = true) {
        let old = booking.status
        busy = true
        Task {
            defer { busy = false }
            await model.attempt {
                booking = try await model.save(booking.id, ["status": s.rawValue, "notifyGuest": mail])
                model.say(s == .confirmed ? "Visszaállítva" : s.label, undo: undoable && s != .confirmed ? { set(old, mail: false, undoable: false) } : nil)
            }
        }
    }
    private func askCancel() {
        let text = "\(booking.name), \(booking.day.long()) \(booking.time). Az időpont felszabadul."
        question = Question(title: "Lemondod az időpontot?", message: text,
            answers: booking.email.isEmpty || booking.hasStarted() ? [.init(label: "Lemondom", role: .destructive) { set(.cancelled, mail: false) }]
                : [.init(label: "Lemondom, és kapjon e-mailt", role: .destructive) { set(.cancelled) },
                   .init(label: "Lemondom, e-mail nélkül", role: .destructive) { set(.cancelled, mail: false) }])
    }
    private func askDelete() {
        question = Question(title: "Törlöd a foglalást?", message: "\(booking.name), \(booking.day.long()) \(booking.time). A vendég nem kap levelet.", answers: [
            .init(label: "Törlöm", role: .destructive) { Task { if await model.attempt({ try await model.delete(booking) }) { dismiss() } } },
        ])
    }

    /// Visszajáró vendég? A telefonszáma alapján, az összes eddigi foglalásból.
    private func loadHistory() async {
        let d = Phone.digits(booking.phone)
        guard booking.isGuest, d.count > 6, let all = try? await model.api.search(String(d.suffix(9))) else { return }
        let mine = all.filter { $0.id != booking.id && Phone.same($0.phone, booking.phone) }
        let past = mine.filter { $0.isLive && ($0.date, $0.time) < (booking.date, booking.time) }.sorted { ($0.date, $0.time) > ($1.date, $1.time) }
        missed = mine.filter { $0.status == .noshow }.count
        if let last = past.first {
            history = "\(past.count + 1). alkalom, legutóbb \(last.day.shortWithYear(comparedTo: booking.day))"
        } else { history = "Első alkalom" }
    }
}

struct Tile: View {
    var label: String
    var icon: String
    var on = false
    var body: some View {
        VStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 18, weight: .semibold)).symbolEffect(.bounce, value: on)
            Text(label).font(.text(14)).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, minHeight: 62)
        .foregroundStyle(on ? Theme.bg : Theme.fg)
        .background(on ? Theme.fg : Theme.card2, in: .rect(cornerRadius: 14))
        .contentShape(.rect).accessibilityElement(children: .combine).accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct CloseButton: View {
    var action: () -> Void
    var body: some View {
        Button(action: action) { Image(systemName: "xmark").font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.fg2) }.accessibilityLabel("Bezárás")
    }
}
