import SwiftUI

struct BookingRow: View {
    let booking: Booking
    var text: String
    var trailing: String
    var icon: String?
    var unread = false
    var body: some View {
        HStack(spacing: 13) {
            ZStack {
                Circle().fill(Theme.barber(booking.barber).opacity(0.2))
                if let icon { Image(systemName: icon).font(.system(size: 15, weight: .bold)) } else { Text(initials).font(.text(15, bold: true)) }
            }
            .frame(width: 42, height: 42)
            VStack(alignment: .leading, spacing: 2) {
                Text(booking.title).font(.text(17, bold: true)).lineLimit(1)
                Text(text).font(.text(14)).foregroundStyle(Theme.fg2).lineLimit(2)
            }
            Spacer(minLength: 6)
            if unread { Circle().fill(Theme.red).frame(width: 8, height: 8).accessibilityLabel("Új") }
            Text(trailing).font(.text(14)).monospacedDigit().multilineTextAlignment(.trailing).foregroundStyle(Theme.fg2)
        }
        .foregroundStyle(Theme.fg).padding(.vertical, 5).contentShape(.rect).accessibilityElement(children: .combine)
    }
    private var initials: String { booking.name.split(separator: " ").prefix(2).compactMap { $0.first.map(String.init) }.joined().uppercased() }
}

struct SearchView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var found: [Booking] = []
    @State private var searched = ""
    @State private var error: String?
    @State private var open: Booking?

    var body: some View {
        NavigationStack {
            List {
                section("Közelgő", found.filter { $0.day >= .today }.sorted { ($0.date, $0.time) < ($1.date, $1.time) })
                section("Korábbi", found.filter { $0.day < .today }.sorted { ($0.date, $0.time) > ($1.date, $1.time) })
            }
            .listStyle(.plain).pageStyle()
            .overlay { if found.isEmpty { empty } }
            .navigationTitle("Vendég keresése")
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Név vagy telefonszám")
            .autocorrectionDisabled()
            .task(id: query) { await run() }
            .sheet(item: $open, onDismiss: { Task { await run() } }) { BookingView(booking: $0) }
            .onChange(of: model.placing?.id) { _, p in if p != nil { open = nil } }
        }
    }
    @ViewBuilder private func section(_ title: String, _ l: [Booking]) -> some View {
        if !l.isEmpty {
            Section(title) {
                ForEach(l) { b in
                    Button { open = b } label: { BookingRow(booking: b, text: "\(b.serviceText) · \(b.barberName)", trailing: "\(b.day.shortWithYear())\n\(b.isLive ? b.time : b.status.label)") }
                }
            }
            .listRowBackground(Theme.bg).listRowSeparatorTint(Theme.line)
        }
    }
    private var empty: some View {
        Text(error ?? (searched.isEmpty ? "Írd be a nevet vagy a szám egy részét. Minden korábbi és jövőbeli foglalást megtalálsz." : "Nincs találat erre: „\(searched)”"))
            .font(.text(17)).foregroundStyle(Theme.fg2).multilineTextAlignment(.center).padding(40)
    }
    private func run() async {
        let q = query.trimmed
        guard q.count > 1 else { found = []; searched = ""; error = nil; return }
        try? await Task.sleep(for: .milliseconds(250))
        guard !Task.isCancelled else { return }
        do { let l = try await model.api.search(q); if !Task.isCancelled { found = l; searched = q; error = nil } }
        catch is CancellationError {}
        catch { model.note(error); found = []; self.error = error.localizedDescription }
    }
}

struct FeedView: View {
    @Environment(AppModel.self) private var model
    @State private var seen = ""
    @State private var open: Booking?

    var body: some View {
        NavigationStack {
            List {
                ForEach(groups) { g in
                    Section(g.day.long().capitalizedFirst) {
                        ForEach(g.events) { e in
                            Button { open = e.booking } label: {
                                BookingRow(booking: e.booking, text: "\(e.isNew ? "Foglalt" : "Lemondta"): \(e.booking.day.short) \(e.booking.time) · \(e.booking.barberName)",
                                           trailing: Clock.text(Clock.now(e.date)), icon: e.isNew ? "plus" : "xmark", unread: !seen.isEmpty && e.at > seen)
                            }
                        }
                    }
                    .listRowBackground(Theme.bg).listRowSeparatorTint(Theme.line)
                }
            }
            .listStyle(.plain).pageStyle()
            .overlay { if model.feed.isEmpty { Text("Itt jelennek meg az új foglalások és a lemondások.").font(.text(17)).foregroundStyle(Theme.fg2).multilineTextAlignment(.center).padding(40) } }
            .navigationTitle("Események")
            .refreshable { await model.loadFeed() }
            .onAppear { seen = model.seenAt; Task { await model.loadFeed(); model.markSeen() } }
            .sheet(item: $open) { BookingView(booking: $0) }
            .onChange(of: model.placing?.id) { _, p in if p != nil { open = nil } }
        }
    }
    private struct Group: Identifiable { var day: Day; var events: [FeedEvent]; var id: Day { day } }
    private var groups: [Group] {
        var out: [Group] = []
        for e in model.feed {
            let d = Day(date: e.date)
            if out.last?.day == d { out[out.count - 1].events.append(e) } else { out.append(Group(day: d, events: [e])) }
        }
        return out
    }
}
