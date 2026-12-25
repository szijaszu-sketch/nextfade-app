import SwiftUI

/// Új foglalás vagy szünet, és a meglévők módosítása.
struct EditView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var draft: Draft
    /// Mentés után a friss foglalás, törlés után nil.
    var done: ((Booking?) -> Void)?
    @State private var other = false
    @State private var error: String?
    @State private var busy = false
    @State private var question: Question?
    @State private var guests: [Booking] = []
    @FocusState private var nameFocused: Bool

    init(draft: Draft, done: ((Booking?) -> Void)? = nil) {
        _draft = State(initialValue: draft)
        _other = State(initialValue: draft.start != nil)
        self.done = done
    }

    var body: some View {
        NavigationStack {
            if let config = model.config, let book = model.book {
                Form {
                    if draft.isNew {
                        Picker("Mit veszel fel?", selection: Binding(get: { draft.isBreak }, set: { draft.set(isBreak: $0, config) })) {
                            Text("Vendég").tag(false); Text("Szünet").tag(true)
                        }
                        .pickerStyle(.segmented).listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                    }
                    if !draft.isBreak { guest; service(config) }
                    time(config, book)
                    if draft.isBreak {
                        if draft.isNew { Section { Picker("Ismétlés", selection: $draft.repeats) { ForEach(Repeat.allCases) { Text($0.label).tag($0) } } }.listRowBackground(Theme.card2) }
                    } else { extras }
                    if !draft.isNew {
                        Section { Button("Törlés", role: .destructive) { askDelete() }.foregroundStyle(Theme.red) }.listRowBackground(Theme.card2)
                    }
                }
                .font(.text(17)).scrollContentBackground(.hidden).background(Theme.card)
                .scrollDismissesKeyboard(.interactively)
                .navigationTitle(draft.isNew ? "Új foglalás" : draft.isBreak ? "Szünet" : "Módosítás").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { CloseButton { dismiss() } } }
                .safeAreaInset(edge: .bottom) { footer }
                .task(id: draft.day) { await model.ensure(month: draft.day.month) }
                .task(id: draft.name) { await suggest() }
            }
        }
        .presentationBackground(Theme.card)
        .interactiveDismissDisabled(busy)
        .asking($question)
        .sensoryFeedback(.error, trigger: error) { _, e in e != nil }
        .sensoryFeedback(.selection, trigger: draft.start)
    }

    private var guest: some View {
        Section {
            TextField("Vendég neve", text: $draft.name)
                .textInputAutocapitalization(.words).autocorrectionDisabled().focused($nameFocused).submitLabel(.next)
            ForEach(guests) { g in
                Button {
                    draft.name = g.name; draft.phone = g.phone
                    if draft.email.isEmpty { draft.email = g.email }
                    guests = []; nameFocused = false
                } label: {
                    HStack { Image(systemName: "person.fill").foregroundStyle(Theme.fg2); Text(g.name); Spacer(); Text(g.phone).foregroundStyle(Theme.fg2) }
                }
            }
            TextField("Telefon, ha megvan", text: $draft.phone).keyboardType(.phonePad)
        }
        .listRowBackground(Theme.card2)
    }

    private func service(_ c: Config) -> some View {
        Section {
            Picker("Szolgáltatás", selection: Binding(get: { draft.serviceId }, set: { draft.choose(service: $0, c) })) {
                ForEach(c.services) { Text($0.name).tag($0.id) }
                if c.service(draft.serviceId) == nil { Text(draft.original?.serviceName ?? "Egyéb").tag(draft.serviceId) }
            }
            if c.service(draft.serviceId)?.skipBeard == false {
                Toggle(isOn: Binding(get: { draft.beard }, set: { draft.set(beard: $0, c) })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Szakállvágás is")
                        Text("+\(Money.text(c.beard.price)), +\(c.beard.duration) perc").font(.text(14)).foregroundStyle(Theme.fg2)
                    }
                }
                .tint(Theme.ok)
            }
        }
        .listRowBackground(Theme.card2)
    }

    private func time(_ c: Config, _ book: ScheduleBook) -> some View {
        let free = book.freeStarts(draft.day, barber: draft.barber, length: draft.duration, ignoring: draft.original?.id)
        return Section {
            Picker("Kihez", selection: Binding(get: { draft.barber }, set: { draft.set(barber: $0, c) })) { ForEach(c.barbers) { Text($0.name).tag($0.id) } }
                .pickerStyle(.segmented)
            DatePicker("Nap", selection: Binding(get: { draft.day.date }, set: { draft.day = Day(date: $0) }), displayedComponents: .date)
                .environment(\.locale, Locale(identifier: "hu_HU")).environment(\.calendar, HU.calendar).environment(\.timeZone, HU.zone)
            Stepper(value: Binding(get: { draft.duration }, set: { draft.set(duration: $0) }), in: 15...720, step: 15) {
                LabeledContent("Időtartam", value: Clock.length(draft.duration))
            }
            VStack(alignment: .leading, spacing: 10) {
                Text(freeTitle(free, book, c)).foregroundStyle(Theme.fg2)
                ScrollViewReader { proxy in
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            ForEach(free, id: \.self) { m in
                                Chip(text: Clock.text(m), on: m == draft.start) { draft.start = m; other = false }.id(m)
                            }
                            Chip(text: "Más időpont", on: other && !free.contains(draft.start ?? -1)) { other = true; if draft.start == nil { draft.start = free.first ?? 540 } }
                        }
                    }
                    .scrollIndicators(.hidden)
                    .onAppear { if let s = draft.start { proxy.scrollTo(s, anchor: .center) } }
                }
                if let w = draft.warning(book) { Label(w, systemImage: "exclamationmark.triangle.fill").font(.text(15)).foregroundStyle(Theme.warn) }
            }
            .padding(.vertical, 4)
            if other {
                Picker("Kezdés", selection: $draft.start) {
                    ForEach(Array(stride(from: 360, through: 1425, by: 15)), id: \.self) { Text(Clock.text($0)).tag(Optional($0)) }
                    if let s = draft.start, s % 15 != 0 || !(360...1425).contains(s) { Text(Clock.text(s)).tag(Optional(s)) }
                }
            }
        }
        .listRowBackground(Theme.card2)
    }
    private func freeTitle(_ free: [Int], _ book: ScheduleBook, _ c: Config) -> String {
        if !free.isEmpty { return "Szabad kezdések" }
        if !book.isLoaded(draft.day) { return "Betöltés…" }
        if book.isClosed(draft.day) { return "Ez a nap le van zárva" }
        if book.hours(draft.day, draft.barber) == nil { return "\(c.barber(draft.barber)?.name ?? "") ezen a napon nem dolgozik" }
        return "Ekkora szabad idő már nincs ezen a napon"
    }

    private var extras: some View {
        Section {
            LabeledContent("Ár (Ft)") {
                TextField("0", value: Binding(get: { draft.price }, set: { if $0 != draft.price { draft.set(price: $0) } }), format: .number.grouping(.never))
                    .keyboardType(.numberPad).multilineTextAlignment(.trailing)
            }
            TextField("E-mail, ha megvan", text: $draft.email).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
            TextField("Megjegyzés", text: $draft.note, axis: .vertical).lineLimit(1...5)
        }
        .listRowBackground(Theme.card2)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let error { Text(error).font(.text(15)).foregroundStyle(Theme.red) }
            Button(busy ? "Mentés…" : draft.isNew ? (draft.isBreak ? "Szünet mentése" : "Foglalás mentése") : "Mentés") { trySave() }
                .buttonStyle(MainButton()).disabled(busy)
        }
        .padding(.horizontal, 20).padding(.vertical, 10).background(Theme.card)
    }

    // MARK: Mentés

    private func trySave() {
        error = draft.problem
        guard error == nil else { if draft.name.trimmed.count < 2, !draft.isBreak { nameFocused = true }; return }
        nameFocused = false
        guard draft.isMoved, !draft.isBreak, !draft.email.trimmed.isEmpty else { return save(mail: nil) }
        let who = model.config?.barber(draft.barber)?.name ?? ""
        question = Question(title: "Áthelyezed?", message: "\(draft.name) új időpontja: \(draft.day.long()) \(Clock.text(draft.start ?? 0)), \(who).", answers: [
            .init(label: "Igen, és kapjon e-mailt") { save(mail: true) },
            .init(label: "Igen, e-mail nélkül") { save(mail: false) },
        ])
    }
    private func save(mail: Bool?) {
        busy = true
        Task {
            defer { busy = false }
            do {
                if let o = draft.original {
                    var p = draft.payload()
                    if let mail { p["notifyGuest"] = mail }
                    let b = try await model.save(o.id, p)
                    model.say("Mentve"); done?(b)
                } else if draft.isBreak, draft.repeats != .once {
                    model.say(try await model.createBreaks(draft))
                } else {
                    try await model.create(draft.payload())
                    model.say("Felvéve: \(draft.day.long()) \(Clock.text(draft.start ?? 0))")
                }
                if model.tab == .calendar { model.day = draft.day }
                dismiss()
            } catch is CancellationError {
            } catch { self.error = error.localizedDescription }
        }
    }
    private func askDelete() {
        guard let o = draft.original else { return }
        question = Question(title: o.isBreak ? "Törlöd a szünetet?" : "Törlöd a foglalást?", message: "\(o.title), \(o.day.long()) \(o.time)." + (o.isBreak ? "" : " A vendég nem kap levelet."), answers: [
            .init(label: "Törlöm", role: .destructive) { Task { if await model.attempt({ try await model.delete(o) }) { dismiss(); done?(nil) } } },
        ])
    }
    private func suggest() async {
        let q = draft.name.trimmed
        guard draft.isNew, !draft.isBreak, nameFocused, q.count > 2 else { guests = []; return }
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled, let l = try? await model.api.search(q), !Task.isCancelled else { return }
        var seen = Set<String>()
        guests = Array(l.filter { Phone.digits($0.phone).count > 6 && seen.insert(String(Phone.digits($0.phone).suffix(9))).inserted }.prefix(4))
        if guests.count == 1, guests[0].name == draft.name, guests[0].phone == draft.phone { guests = [] }
    }
}

struct Chip: View {
    var text: String
    var on: Bool
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(text).monospacedDigit().padding(.horizontal, 15).frame(height: 44)
                .foregroundStyle(on ? Theme.bg : Theme.fg)
                .background(on ? Theme.fg : Theme.card, in: .capsule).overlay(Capsule().stroke(on ? .clear : Theme.line))
        }
        .buttonStyle(.plain).animation(.snappy(duration: 0.2), value: on).accessibilityAddTraits(on ? .isSelected : [])
    }
}
