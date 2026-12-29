import SwiftUI

/// Az első lépés: a naptár alján ez a sáv, a naptárban pedig maga a mozgatható
/// időpont látszik. Koppintással, húzással vagy a nyilakkal kerül a helyére.
struct PlacePanel: View {
    @Environment(AppModel.self) private var model
    var next: (Draft) -> Void
    @State private var busy = false
    @State private var question: Question?

    var body: some View {
        if let d = model.placing, let c = model.config, let book = model.book {
            VStack(spacing: 12) {
                top(d, c)
                if d.isBreak { pause(d) } else { service(d, c) }
                time(d)
                if !d.isBreak { HStack(spacing: 14) { Text("Hossz").foregroundStyle(Theme.fg2).frame(maxWidth: .infinity, alignment: .leading); length(d).frame(width: 214) } }
                if let w = d.warning(book) {
                    Label(w, systemImage: "exclamationmark.triangle.fill").font(.text(15)).foregroundStyle(d.isBlocked(book) ? Theme.red : Theme.warn)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack(spacing: 10) {
                    if !d.isNew, !d.isBreak { Button("Adatok") { next(d) }.buttonStyle(MainButton(kind: .plain)).frame(width: 116).disabled(busy) }
                    Button(busy ? "Mentés…" : action(d)) { go(d) }.buttonStyle(MainButton()).disabled(busy || d.isBlocked(book))
                }
            }
            .font(.text(17))
            .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 10)
            .background {
                UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24).fill(Theme.card)
                    .shadow(color: .black.opacity(0.13), radius: 18, y: -3).ignoresSafeArea(edges: .bottom)
            }
            .animation(.snappy(duration: 0.22), value: d.isBreak)
            .sensoryFeedback(.selection, trigger: d.start)
            .asking($question)
        }
    }

    private func action(_ d: Draft) -> String {
        if d.isNew { return d.isBreak ? "Szünet mentése" : "Tovább" }
        return d.isMoved ? "Áthelyezés mentése" : "Mentés"
    }
    /// Új vendégnél az adatok jönnek, meglévőnél innen menthető az áthelyezés.
    private func go(_ d: Draft) {
        if d.isNew, !d.isBreak { return next(d) }
        guard d.isMoved, !d.isBreak else { return save(d) }
        let who = model.config?.barber(d.barber)?.name ?? ""
        question = Question(title: "Áthelyezed?", message: "\(d.name) új időpontja: \(d.day.long()) \(Clock.text(d.start ?? 0)), \(who).",
            answers: d.email.trimmed.isEmpty ? [.init(label: "Áthelyezem") { save(d, mail: false) }]
                : [.init(label: "Igen, és kapjon e-mailt") { save(d, mail: true) }, .init(label: "Igen, e-mail nélkül") { save(d, mail: false) }])
    }
    private func leave(_ d: Draft) {
        func drop() { withAnimation(.smooth(duration: 0.28)) { model.placing = nil } }
        guard d.isNew, !d.isBreak, !(d.name + d.phone + d.email + d.note).trimmed.isEmpty else { return drop() }
        question = Question(title: "Elveted a foglalást?", message: "Amit eddig beírtál, elveszik.", answers: [.init(label: "Elvetem", role: .destructive) { drop() }])
    }

    private func top(_ d: Draft, _ c: Config) -> some View {
        HStack(spacing: 12) {
            if d.isNew {
                Picker("Mit veszel fel?", selection: Binding(get: { d.isBreak }, set: { v in model.changePlacing { $0.set(isBreak: v, c) } })) {
                    Text("Vendég").tag(false); Text("Szünet").tag(true)
                }
                .pickerStyle(.segmented)
            } else {
                Text(d.original?.title ?? "").font(.head(21)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            }
            Button { leave(d) } label: {
                Image(systemName: "xmark").font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.fg2).frame(width: 44, height: 44).background(Theme.card2, in: .circle)
            }
            .accessibilityLabel("Mégse")
        }
    }

    private func service(_ d: Draft, _ c: Config) -> some View {
        HStack(spacing: 8) {
            Menu {
                Picker("Szolgáltatás", selection: Binding(get: { d.serviceId }, set: { v in model.changePlacing { $0.choose(service: v, c) } })) {
                    ForEach(c.services) { s in Text("\(s.name) · \(Clock.length(c.length(s.id, barber: d.barber, beard: false)))").tag(s.id) }
                }
            } label: { pill(c.service(d.serviceId)?.name ?? d.original?.serviceName ?? "Szolgáltatás", "chevron.up.chevron.down") }
            if c.service(d.serviceId)?.skipBeard == false {
                Button { model.changePlacing { $0.set(beard: !d.beard, c) } } label: {
                    HStack(spacing: 6) { Image(systemName: d.beard ? "checkmark" : "plus").font(.system(size: 13, weight: .bold)).contentTransition(.symbolEffect(.replace)); Text("Szakáll") }
                        .padding(.horizontal, 15).frame(height: 46)
                        .foregroundStyle(d.beard ? Theme.bg : Theme.fg).background(d.beard ? Theme.fg : Theme.card2, in: .rect(cornerRadius: 13))
                }
                .accessibilityAddTraits(d.beard ? .isSelected : [])
            }
        }
        .buttonStyle(.plain)
    }

    private func pause(_ d: Draft) -> some View {
        HStack(spacing: 8) {
            length(d)
            if d.isNew {
                Menu {
                    Picker("Ismétlés", selection: Binding(get: { d.repeats }, set: { model.placing?.repeats = $0 })) { ForEach(Repeat.allCases) { Text($0.label).tag($0) } }
                } label: { pill(d.repeats == .once ? "Egyszer" : "Ismétlődik", "repeat") }
            }
        }
        .buttonStyle(.plain)
    }
    private func length(_ d: Draft) -> some View {
        HStack(spacing: 0) {
            small("minus", "Rövidebb") { model.resizePlacing(to: d.duration - 15) }.disabled(d.duration <= 15)
            Text(Clock.length(d.duration)).monospacedDigit().contentTransition(.numericText(value: Double(d.duration)))
                .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity).animation(.snappy(duration: 0.2), value: d.duration)
            small("plus", "Hosszabb") { model.resizePlacing(to: d.duration + 15) }
        }
        .buttonStyle(.plain).buttonRepeatBehavior(.enabled)
        .background(Theme.card2, in: .rect(cornerRadius: 13))
    }
    private func pill(_ text: String, _ icon: String) -> some View {
        HStack(spacing: 8) {
            Text(text).lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            Image(systemName: icon).font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.fg2)
        }
        .foregroundStyle(Theme.fg).padding(.horizontal, 15).frame(maxWidth: .infinity).frame(height: 46).background(Theme.card2, in: .rect(cornerRadius: 13)).contentShape(.rect)
    }
    private func small(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 15, weight: .bold)).frame(width: 46, height: 46).contentShape(.rect) }.accessibilityLabel(label)
    }

    private func time(_ d: Draft) -> some View {
        let s = d.start ?? 0
        return HStack {
            arrow("chevron.left", "Korábbi időpont", false)
            VStack(spacing: 0) {
                Text("\(Clock.text(s))–\(Clock.text(s + d.duration))").font(.head(29)).monospacedDigit().contentTransition(.numericText(value: Double(s)))
                Text("\(d.day.long().capitalizedFirst) \(model.config?.barber(d.barber)?.name ?? "")").font(.text(15)).foregroundStyle(Theme.fg2)
            }
            .lineLimit(1).minimumScaleFactor(0.75).frame(maxWidth: .infinity)
            .animation(.snappy(duration: 0.2), value: s)
            .accessibilityElement(children: .combine)
            arrow("chevron.right", "Későbbi időpont", true)
        }
    }
    private func arrow(_ icon: String, _ label: String, _ forward: Bool) -> some View {
        Button { model.stepPlacing(forward: forward) } label: {
            Image(systemName: icon).font(.system(size: 18, weight: .bold)).frame(width: 54, height: 54).background(Theme.card2, in: .circle).contentShape(.circle)
        }
        .buttonStyle(.plain).buttonRepeatBehavior(.enabled).accessibilityLabel(label)
    }

    private func save(_ d: Draft, mail: Bool? = nil) {
        busy = true
        Task { defer { busy = false }; await model.attempt { try await model.commit(d, mail: mail) } }
    }
}
