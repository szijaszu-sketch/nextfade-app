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
                if let w = d.warning(book) {
                    Label(w, systemImage: "exclamationmark.triangle.fill").font(.text(15)).foregroundStyle(blocked(d, book) ? Theme.red : Theme.warn)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Button(busy ? "Mentés…" : !d.isBreak ? "Tovább" : d.isNew ? "Szünet mentése" : "Mentés") { d.isBreak ? save(d) : next(d) }
                    .buttonStyle(MainButton()).disabled(busy || blocked(d, book))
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

    /// Foglalt helyre a szerver sem enged menteni. Ismétlődő szünetnél a foglalt nap kimarad.
    private func blocked(_ d: Draft, _ book: ScheduleBook) -> Bool {
        guard d.repeats == .once, let s = d.start else { return false }
        return book.clash(d.day, barber: d.barber, start: s, length: d.duration, ignoring: d.original?.id) != nil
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
            Button { withAnimation(.smooth(duration: 0.28)) { model.placing = nil } } label: {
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
            HStack(spacing: 0) {
                small("minus", "Rövidebb") { model.changePlacing { $0.set(duration: d.duration - 15) } }.disabled(d.duration <= 15)
                Text(Clock.length(d.duration)).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity)
                small("plus", "Hosszabb") { model.changePlacing { $0.set(duration: d.duration + 15) } }
            }
            .background(Theme.card2, in: .rect(cornerRadius: 13))
            if d.isNew {
                Menu {
                    Picker("Ismétlés", selection: Binding(get: { d.repeats }, set: { model.placing?.repeats = $0 })) { ForEach(Repeat.allCases) { Text($0.label).tag($0) } }
                } label: { pill(d.repeats == .once ? "Egyszer" : "Ismétlődik", "repeat") }
            }
        }
        .buttonStyle(.plain)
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

    private func save(_ d: Draft) {
        busy = true
        Task { defer { busy = false }; await model.attempt { try await model.commit(d) } }
    }
}
