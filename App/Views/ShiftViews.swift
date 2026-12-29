import SwiftUI

/// Kezdés és végzés egymás mellett.
private struct ShiftTimes: View {
    @Environment(AppModel.self) private var model
    let barber: String
    @Binding var from: Int
    @Binding var to: Int

    var body: some View {
        let step = max(15, model.config?.barber(barber)?.slotStep ?? 15)
        Picker("Kezdés", selection: $from) {
            ForEach(Array(stride(from: Shifts.limits.lowerBound, through: Shifts.limits.upperBound - 30, by: step)), id: \.self) { Text(Clock.text($0)).tag($0) }
        }
        Picker("Végzés", selection: $to) {
            ForEach(Array(stride(from: Shifts.limits.lowerBound + 30, through: Shifts.limits.upperBound, by: 15)), id: \.self) { Text(Clock.text($0)).tag($0) }
        }
    }
}

/// Egy nap műszakja, akár minden hétre.
struct ShiftEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let day: Day
    let barber: String
    @State private var data: ShiftData?
    @State private var failed: String?
    @State private var from = 600
    @State private var to = 1080
    @State private var every = false
    @State private var busy = false

    private var info: ShiftDay? { data?.days[day.key]?[barber] }
    private var weekly: Range<Int>? {
        guard let l = data?.week[barber], l.indices.contains(day.weekday) else { return nil }
        return Shifts.range(l[day.weekday])
    }
    private var chosen: Range<Int>? { from < to ? from..<to : nil }

    var body: some View {
        NavigationStack {
            Form {
                if let info {
                    Section {
                        ShiftTimes(barber: barber, from: $from, to: $to)
                        Picker("Mikorra szól?", selection: $every) {
                            Text("Csak aznap").tag(false)
                            Text("Minden \(HU.onDays[day.weekday])").tag(true)
                        }
                        .pickerStyle(.segmented).labelsHidden()
                    } header: { Text(day.title) }
                    .listRowBackground(Theme.card2)
                    Section {
                        LabeledContent("Reservio", value: Shifts.range(info.base).map(Shifts.text) ?? "zárva")
                        LabeledContent("Foglalható lesz", value: chosen == nil ? "–" : Shifts.total(base: Shifts.range(info.base), own: chosen).map(Shifts.text).joined(separator: "\n"))
                    } footer: { Text(note(info)).font(.text(14)) }
                    .listRowBackground(Theme.card2)
                    Section {
                        Button(busy ? "Mentés…" : "Műszak mentése") {
                            save(["open": Clock.text(from), "close": Clock.text(to), "weekly": every], every ? "Mentve, minden \(HU.onDays[day.weekday])" : "Műszak mentve")
                        }
                        .buttonStyle(MainButton()).disabled(busy || chosen == nil).listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                    }
                    if info.own != nil {
                        Section {
                            Button("Műszak törlése") {
                                save(every ? ["off": true, "weekly": true] : weekly != nil ? ["off": true] : ["reset": true], "Műszak törölve")
                            }
                            .foregroundStyle(Theme.red)
                            if info.only, let w = weekly { Button("Vissza a hetire, \(Shifts.text(w))") { save(["reset": true], "A heti műszak él") }.foregroundStyle(Theme.fg) }
                        }
                        .disabled(busy).listRowBackground(Theme.card2)
                    }
                } else if let failed {
                    Text(failed).foregroundStyle(Theme.red).listRowBackground(Theme.card2)
                } else {
                    HStack(spacing: 10) { ProgressView(); Text("Betöltés…").foregroundStyle(Theme.fg2) }.listRowBackground(Theme.card2)
                }
            }
            .font(.text(17)).monospacedDigit().scrollContentBackground(.hidden).background(Theme.card)
            .navigationTitle("\(model.config?.barber(barber)?.name ?? "") műszakja").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { CloseButton { dismiss() } } }
            .animation(.smooth(duration: 0.25), value: info)
        }
        .presentationDetents([.large]).presentationBackground(Theme.card)
        .task { await load() }
    }

    private func note(_ info: ShiftDay) -> String {
        guard let c = chosen else { return "A végzés legyen később, mint a kezdés." }
        if model.book?.isClosed(day) == true { return "Ez a nap le van zárva. A műszak akkor számít, ha megnyitod." }
        if let b = Shifts.range(info.base), b.lowerBound <= c.lowerBound, b.upperBound >= c.upperBound {
            return b == c ? "Ez az idő a Reservióban is nyitva van, a műszak nem változtat rajta." : "A Reservióban ennél több idő van nyitva, és az is foglalható marad. Szűkíteni ott tudod."
        }
        return "A Reservio ideje és a műszak együtt foglalható."
    }
    private func load() async {
        do {
            let d = try await model.api.shifts(day)
            if let i = d.days[day.key]?[barber], let h = Shifts.range(i.own) ?? Shifts.range(i.base) {
                let step = max(15, model.config?.barber(barber)?.slotStep ?? 15)
                from = min(max(h.lowerBound, Shifts.limits.lowerBound), Shifts.limits.upperBound - 30) / step * step
                to = min(max(h.upperBound, Shifts.limits.lowerBound + 30), Shifts.limits.upperBound) / 15 * 15
                every = i.own != nil && !i.only
            }
            data = d
        } catch is CancellationError {} catch { failed = error.localizedDescription }
    }
    private func save(_ change: [String: Any], _ done: String) {
        busy = true
        Task {
            defer { busy = false }
            if await model.attempt({ _ = try await model.api.saveShift(barber, change.merging(["date": day.key]) { a, _ in a }) }) {
                await model.resync(); model.say(done); dismiss()
            }
        }
    }
}

/// Heti beosztás: minden nap be- és kikapcsolható, a változás azonnal mentődik.
struct WeekShifts: View {
    @Environment(AppModel.self) private var model
    let barber: String
    @Binding var data: ShiftData
    @State private var busy = false
    @State private var last = 600..<1080

    var body: some View {
        Form {
            ForEach([1, 2, 3, 4, 5, 6, 0], id: \.self) { i in
                Section {
                    Toggle(isOn: Binding(get: { hours(i) != nil }, set: { save(i, $0 ? last : nil) })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(HU.days[i].capitalizedFirst)
                            if hours(i) == nil { Text("Csak a Reservio szerint").font(.text(14)).foregroundStyle(Theme.fg2) }
                        }
                    }
                    .tint(Theme.ok)
                    if let h = hours(i) {
                        ShiftTimes(barber: barber,
                                   from: Binding(get: { h.lowerBound }, set: { save(i, $0, h.upperBound) }),
                                   to: Binding(get: { h.upperBound }, set: { save(i, h.lowerBound, $0) }))
                    }
                } footer: {
                    if i == 0 { Text("Minden hétre érvényes, és a Reservio munkaidejéhez adódik hozzá.").font(.text(14)) }
                }
                .listRowBackground(Theme.card)
            }
        }
        .listSectionSpacing(10)
        .pageStyle(cards: true).foregroundStyle(Theme.fg).monospacedDigit().disabled(busy)
        .navigationTitle("\(model.config?.barber(barber)?.name ?? "") heti műszakja").navigationBarTitleDisplayMode(.inline)
        .animation(.smooth(duration: 0.28), value: data.week[barber]?.map { $0 ?? [] })
        .sensoryFeedback(.selection, trigger: data.week[barber]?.map { $0 ?? [] })
        .onAppear { if let h = [1, 2, 3, 4, 5, 6, 0].lazy.compactMap({ hours($0) }).first { last = h } }
    }
    private func hours(_ i: Int) -> Range<Int>? {
        guard let l = data.week[barber], l.indices.contains(i) else { return nil }
        return Shifts.range(l[i])
    }
    private func save(_ i: Int, _ a: Int, _ b: Int) {
        guard a < b else { return model.say("A végzés legyen később, mint a kezdés.") }
        save(i, a..<b)
    }
    private func save(_ i: Int, _ h: Range<Int>?) {
        guard !busy, h != hours(i) else { return }
        busy = true
        Task {
            defer { busy = false }
            let change: [String: Any] = h.map { ["dow": i, "open": Clock.text($0.lowerBound), "close": Clock.text($0.upperBound)] } ?? ["dow": i, "off": true]
            if await model.attempt({ data = try await model.api.saveShift(barber, change) }) {
                if let h { last = h }
                await model.resync()
            }
        }
    }
}
