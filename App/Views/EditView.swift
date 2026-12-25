import SwiftUI

/// A második lépés: a vendég adatai. Meglévő foglalásnál és szünetnél minden adat itt módosítható.
struct EditView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var draft: Draft
    /// Mentés után a friss foglalás, törlés után nil.
    var done: ((Booking?) -> Void)?
    @State private var more: Bool
    @State private var error: String?
    @State private var busy = false
    @State private var question: Question?
    @State private var guests: [Booking] = []
    @FocusState private var nameFocused: Bool

    init(draft: Draft, done: ((Booking?) -> Void)? = nil) {
        _draft = State(initialValue: draft)
        _more = State(initialValue: !draft.isNew)
        self.done = done
    }

    var body: some View {
        NavigationStack {
            if let config = model.config, let book = model.book {
                form(config, book)
                    .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
                    .toolbar { bar }
                    .safeAreaInset(edge: .bottom) { footer(book) }
                    .task(id: draft.day) { await model.ensure(month: draft.day.month) }
                    .task(id: draft.name) { await suggest() }
                    .task { await focusName() }
            }
        }
        .presentationBackground(Theme.card)
        .interactiveDismissDisabled(busy)
        .asking($question)
        .sensoryFeedback(.error, trigger: error) { _, e in e != nil }
        .toasting()
        // Lehúzva a naptárba térsz vissza, és amit beírtál, megmarad.
        .onChange(of: draft) { _, d in if model.placing?.id == d.id { model.placing = d } }
    }

    private var title: String { draft.isNew ? "Új foglalás" : draft.isBreak ? "Szünet" : "Módosítás" }

    private func form(_ config: Config, _ book: ScheduleBook) -> some View {
        Form {
            if !draft.isBreak { guest }
            when(config, book)
            if !draft.isBreak { service(config) }
            if draft.isBreak { Section { length }.listRowBackground(Theme.card2) } else { extras }
            if !draft.isNew {
                Section { Button("Törlés", role: .destructive) { askDelete() }.foregroundStyle(Theme.red) }.listRowBackground(Theme.card2)
            }
        }
        .font(.text(17)).scrollContentBackground(.hidden).background(Theme.card)
        .scrollDismissesKeyboard(.interactively)
    }

    /// Felvételkor ez a második lépés: a vissza a naptárhoz visz, nem dobja el az adatokat.
    @ToolbarContentBuilder private var bar: some ToolbarContent {
        if draft.isNew, model.placing != nil {
            ToolbarItem(placement: .topBarLeading) {
                Button { dismiss() } label: { Image(systemName: "chevron.left").fontWeight(.semibold) }
                    .tint(Theme.fg).accessibilityLabel("Vissza a naptárhoz")
            }
        } else {
            ToolbarItem(placement: .topBarTrailing) { CloseButton { dismiss() } }
        }
    }
    private func focusName() async {
        guard draft.isNew, draft.name.isEmpty else { return }
        try? await Task.sleep(for: .milliseconds(450))
        nameFocused = true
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
                .foregroundStyle(Theme.fg)
            }
            TextField("Telefon, ha megvan", text: $draft.phone).keyboardType(.phonePad)
        }
        .listRowBackground(Theme.card2)
    }

    /// Az időpont a naptárban állítható, ott látszik, mi fér be.
    private func when(_ c: Config, _ book: ScheduleBook) -> some View {
        let s = draft.start ?? 0
        return Section {
            Button {
                if model.placing != nil { dismiss() } else { model.place(draft) }
            } label: {
                HStack(spacing: 12) {
                    Capsule().fill(draft.isBreak ? Theme.fg2 : Theme.barber(draft.barber)).frame(width: 4, height: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(Clock.text(s))–\(Clock.text(s + draft.duration))").font(.text(18, bold: true)).monospacedDigit()
                        Text("\(draft.day.long().capitalizedFirst) \(c.barber(draft.barber)?.name ?? "")").font(.text(15)).foregroundStyle(Theme.fg2)
                    }
                    Spacer(minLength: 4)
                    Label("Áthelyezés", systemImage: "calendar").labelStyle(.iconOnly).foregroundStyle(Theme.fg2)
                }
                .contentShape(.rect)
            }
            .foregroundStyle(Theme.fg).accessibilityHint("A naptárban másik időpontot választhatsz")
            if let w = draft.warning(book) { Label(w, systemImage: "exclamationmark.triangle.fill").font(.text(15)).foregroundStyle(Theme.warn) }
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
                    Text("Szakállvágás is, +\(Money.text(c.beard.price))")
                }
                .tint(Theme.ok)
            }
        }
        .listRowBackground(Theme.card2)
    }

    private var length: some View {
        Stepper(value: Binding(get: { draft.duration }, set: { draft.set(duration: $0) }), in: 15...720, step: 15) {
            LabeledContent("Időtartam", value: Clock.length(draft.duration))
        }
    }

    private var extras: some View {
        Section {
            DisclosureGroup("Hossz, ár, e-mail, megjegyzés", isExpanded: $more) {
                length
                LabeledContent("Ár (Ft)") {
                    TextField("0", value: Binding(get: { draft.price }, set: { if $0 != draft.price { draft.set(price: $0) } }), format: .number.grouping(.never))
                        .keyboardType(.numberPad).multilineTextAlignment(.trailing)
                }
                TextField("E-mail, ha megvan", text: $draft.email).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                TextField("Megjegyzés", text: $draft.note, axis: .vertical).lineLimit(1...5)
            }
            .tint(Theme.fg)
        }
        .listRowBackground(Theme.card2)
    }

    private func footer(_ book: ScheduleBook) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let error { Text(error).font(.text(15)).foregroundStyle(Theme.red).frame(maxWidth: .infinity, alignment: .leading) }
            Button(busy ? "Mentés…" : draft.isNew ? "Foglalás mentése" : "Mentés") { trySave() }
                .buttonStyle(MainButton()).disabled(busy || draft.isBlocked(book))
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
                let b = try await model.commit(draft, mail: mail)
                if draft.original != nil, let b { done?(b) }
                dismiss()
            } catch is CancellationError {
            } catch { self.error = error.localizedDescription }
        }
    }
    private func askDelete() {
        guard let o = draft.original else { return }
        question = Question(title: o.isBreak ? "Törlöd a szünetet?" : "Törlöd a foglalást?", message: "\(o.title), \(o.day.long()) \(o.time)." + (o.isBreak ? "" : " A vendég nem kap levelet."), answers: [
            .init(label: "Törlöm", role: .destructive) { Task { if await model.attempt({ try await model.delete(o) }) { model.placing = nil; dismiss(); done?(nil) } } },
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
            Text(text).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity).frame(height: 46)
                .foregroundStyle(on ? Theme.bg : Theme.fg).background(on ? Theme.fg : Theme.card2, in: .rect(cornerRadius: 13))
        }
        .buttonStyle(.plain).animation(.snappy(duration: 0.2), value: on).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Ráhagyás egy Reservio-foglalás után, percben.
struct ExtraChips: View {
    @Environment(AppModel.self) private var model
    let booking: Booking
    @State private var busy = false
    var body: some View {
        let now = model.book?.extra(booking) ?? 0
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
            ForEach(Set([0, 15, 30, 45, 60, now]).sorted(), id: \.self) { m in
                Chip(text: m == 0 ? "Nincs" : "+\(m)", on: m == now) {
                    guard m != now else { return }
                    busy = true
                    Task { defer { busy = false }; await model.setExtra(booking, m) }
                }
                .accessibilityLabel(m == 0 ? "Nincs ráhagyás" : "\(m) perc ráhagyás")
            }
        }
        .disabled(busy).sensoryFeedback(.selection, trigger: now)
    }
}
