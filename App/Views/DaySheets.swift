import SwiftUI

/// Ugrás napra: havi nézet, pötty jelzi, kinél van vendég.
struct MonthView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var first = Day(Day.today.month + "-01")

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                step("chevron.left", -1, "Előző hónap")
                Text("\(String(first.parts.year)). \(HU.months[first.parts.month - 1])").font(.head(23)).frame(maxWidth: .infinity).contentTransition(.numericText())
                step("chevron.right", 32, "Következő hónap")
            }
            let lead = first.monday.distance(to: first), count = first.distance(to: Day(first.adding(32).month + "-01"))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                ForEach([1, 2, 3, 4, 5, 6, 0], id: \.self) { Text(HU.daysShort[$0]).font(.text(13)).foregroundStyle(Theme.fg2) }
                ForEach(0..<(lead + count), id: \.self) { i in if i < lead { Color.clear.frame(height: 48) } else { cell(first.adding(i - lead)) } }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18).padding(.top, 24)
        .presentationDetents([.height(450)]).presentationBackground(Theme.card)
        .onAppear { first = Day(model.day.month + "-01") }
        .task(id: first) { await model.ensure(month: first.month) }
        .animation(.smooth(duration: 0.25), value: first)
        .sensoryFeedback(.selection, trigger: first)
    }
    private func step(_ icon: String, _ n: Int, _ label: String) -> some View {
        Button { first = Day(first.adding(n).month + "-01") } label: { Image(systemName: icon).font(.system(size: 17, weight: .bold)).frame(width: 48, height: 44) }.accessibilityLabel(label)
    }
    private func cell(_ d: Day) -> some View {
        let guests = model.book?.bookings(d).filter { $0.isLive && $0.isGuest } ?? []
        let open = model.book.map { b in !b.isClosed(d) && b.config.barbers.contains { b.hours(d, $0.id) != nil } } ?? true
        let on = d == model.day
        return Button { model.show(d); dismiss() } label: {
            VStack(spacing: 4) {
                Text("\(d.parts.day)").font(.text(17, bold: d == .today)).foregroundStyle(on ? Theme.bg : d == .today ? Theme.red : open ? Theme.fg : Theme.fg2.opacity(0.6))
                HStack(spacing: 3) { ForEach(model.barbers.filter { b in guests.contains { $0.barber == b.id } }) { Circle().fill(Theme.barber($0.id)).frame(width: 5, height: 5) } }.frame(height: 5)
            }
            .frame(maxWidth: .infinity).frame(height: 48).background(on ? Theme.fg : .clear, in: .rect(cornerRadius: 12)).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityLabel("\(d.long()), \(guests.count) foglalás")
    }
}

/// A nap beállításai: munkaidő, lezárás, szünet, nézet.
struct DayMenu: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Binding var sheet: CalendarSheet?
    @State private var question: Question?

    var body: some View {
        @Bindable var model = model
        let d = model.day, closed = model.book?.isClosed(d) == true
        NavigationStack {
            Form {
                Section {
                    ForEach(model.barbers) { b in
                        let h = closed ? nil : model.book?.hours(d, b.id)
                        LabeledContent(b.name) {
                            HStack(spacing: 12) {
                                Text(h.map { "\(Clock.text($0.lowerBound))–\(Clock.text($0.upperBound))" } ?? "nem dolgozik")
                                if model.config?.isManaged(b.id) == false { Button("Módosítás") { sheet = .hours(b.id) }.foregroundStyle(Theme.fg) }
                            }
                        }
                    }
                } footer: {
                    if model.barbers.contains(where: { model.config?.isManaged($0.id) == true }) { Text("A munkaidőt a Reservióban állítsd, ide pár percen belül átjön.").font(.text(14)) }
                }
                .listRowBackground(Theme.card2)
                Section {
                    Toggle(isOn: Binding(get: { closed }, set: { setClosed($0) })) {
                        VStack(alignment: .leading, spacing: 2) { Text("Zárva ezen a napon"); Text("Az oldalunkon senki nem tud rá foglalni").font(.text(14)).foregroundStyle(Theme.fg2) }
                    }
                    Button { addBreak() } label: { Label("Szünet felvétele", systemImage: "cup.and.saucer.fill") }
                }
                .tint(Theme.ok).foregroundStyle(Theme.fg).listRowBackground(Theme.card2)
                Section("Nézet") {
                    Toggle("Lemondott időpontok mutatása", isOn: $model.prefs.showCancelled).tint(Theme.ok)
                    Picker("A naptár nagysága", selection: $model.prefs.zoom) { Text("Tömör").tag(0); Text("Közepes").tag(1); Text("Nagy").tag(2) }
                }
                .listRowBackground(Theme.card2)
            }
            .font(.text(17)).scrollContentBackground(.hidden).background(Theme.card)
            .navigationTitle(d.title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { CloseButton { dismiss() } } }
        }
        .presentationDetents([.medium, .large]).presentationBackground(Theme.card)
        .asking($question)
    }
    private func setClosed(_ on: Bool) {
        let d = model.day, n = model.book?.bookings(d).filter { $0.isLive && $0.isGuest }.count ?? 0
        guard on, n > 0 else { Task { await model.setClosed(d, on) }; return }
        question = Question(title: "Lezárod a napot?", message: "\(n) foglalás már van erre a napra. Ezek megmaradnak, csak új nem jöhet az oldalunkról.", answers: [
            .init(label: "Lezárom") { Task { await model.setClosed(d, true) } },
        ])
    }
    private func addBreak() {
        guard let c = model.config else { return }
        let me = model.prefs.me ?? "both"
        let who = model.prefs.filter != "all" ? model.prefs.filter : me != "both" ? me : c.barbers.first?.id ?? ""
        sheet = .edit(Draft(day: model.day, barber: who, isBreak: true, config: c))
    }
}

struct HoursView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let day: Day
    let barber: String
    @State private var from = 540
    @State private var to = 1080

    var body: some View {
        NavigationStack {
            Form {
                Section(day.title) {
                    Picker("Kezdés", selection: $from) { times }
                    Picker("Végzés", selection: $to) { times }
                }
                .listRowBackground(Theme.card2)
                Section {
                    Button("Mentés") { save(["closed": false, "open": Clock.text(from), "close": Clock.text(to)]) }.disabled(from >= to)
                    Button("Ezen a napon nem dolgozik") { save(["closed": true]) }
                    Button("Vissza az alap nyitvatartásra") { save(["reset": true]) }
                }
                .foregroundStyle(Theme.fg).listRowBackground(Theme.card2)
            }
            .font(.text(17)).scrollContentBackground(.hidden).background(Theme.card)
            .navigationTitle("\(model.config?.barber(barber)?.name ?? "") munkaideje").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { CloseButton { dismiss() } } }
        }
        .presentationDetents([.medium]).presentationBackground(Theme.card)
        .onAppear { if let h = model.book?.hours(day, barber) { from = h.lowerBound; to = h.upperBound } }
    }
    private var times: some View { ForEach(Array(stride(from: 0, through: 1440, by: 15)), id: \.self) { Text(Clock.text($0)).tag($0) } }
    private func save(_ change: [String: Any]) {
        Task { if await model.attempt({ try await model.api.setHours(day, barber: barber, change) }) { await model.resync(); model.say("Munkaidő mentve"); dismiss() } }
    }
}
