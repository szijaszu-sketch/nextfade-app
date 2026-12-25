import SwiftUI

/// Mi nyíljon meg a naptár fölött.
enum CalendarSheet: Identifiable {
    case booking(Booking), edit(Draft), month, day, hours(String)
    var id: String {
        switch self {
        case .booking(let b): "b" + b.id
        case .edit(let d): "e" + d.clientRef
        case .month: "month"
        case .day: "day"
        case .hours(let b): "h" + b
        }
    }
}

struct CalendarView: View {
    @Environment(AppModel.self) private var model
    @State private var sheet: CalendarSheet?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if !model.online {
                    Text("Nincs internet, az utolsó letöltött adatokat látod")
                        .font(.text(14)).frame(maxWidth: .infinity).padding(.vertical, 8).background(Theme.warn.opacity(0.18))
                }
                if let b = model.unsynced.first { notice(b) }
                if let d = Watcher.expires, Expiry.isNear(d) {
                    Text("Az app eddig működik: \(Expiry.text(d)). Csatlakoztasd a géphez, és telepítsd újra.")
                        .font(.text(14)).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 8).background(Theme.warn.opacity(0.18))
                }
                header
                WeekStrip()
                filter
                DayPager(sheet: $sheet)
            }
            .background(Theme.bg)
            .toolbar(.hidden, for: .navigationBar)
            .toolbar(model.placing == nil ? .automatic : .hidden, for: .tabBar)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if model.placing != nil { PlacePanel { sheet = .edit($0) }.transition(.move(edge: .bottom)) }
            }
            .animation(.smooth(duration: 0.32), value: model.placing == nil)
        }
        .sheet(item: $sheet) { s in
            Group {
                switch s {
                case .booking(let b): BookingView(booking: b)
                case .edit(let d): EditView(draft: d)
                case .month: MonthView()
                case .day: DayMenu(sheet: $sheet).toasting()
                case .hours(let b): HoursView(day: model.day, barber: b).toasting()
                }
            }
            .environment(model)
        }
        .onChange(of: sheet?.id) { _, s in model.covered = s != nil }
        .onChange(of: model.placing?.id) { _, p in if p != nil { sheet = nil } }
        .onChange(of: model.day) { _, d in if let p = model.placing, p.day != d { model.changePlacing { $0.day = d } } }
        .onChange(of: model.prefs.filter) { _, f in
            if f != "all", let p = model.placing, p.barber != f, let c = model.config { model.changePlacing { $0.set(barber: f, c) } }
        }
    }

    /// A Reservio többszöri küldésre sem vette át: ott kézzel kell lezárni az időt.
    private func notice(_ b: Booking) -> some View {
        Button { model.show(b.day); sheet = .booking(b) } label: {
            HStack(spacing: 11) {
                Image(systemName: "exclamationmark.arrow.triangle.2.circlepath").font(.system(size: 18, weight: .semibold))
                VStack(alignment: .leading, spacing: 1) {
                    Text("A Reservio nem vette át: \(b.name)").font(.text(15, bold: true))
                    Text("\(b.day.short) \(b.time), \(b.barberName). Zárold le ott is ezt az időt.").font(.text(14))
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(.white).padding(.horizontal, 16).padding(.vertical, 10).background(Theme.clash).contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Button { sheet = .month } label: {
                HStack(spacing: 6) {
                    Text(model.day.title).font(.head(25)).contentTransition(.numericText())
                    Image(systemName: "chevron.down").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.fg2)
                }
                .lineLimit(1).minimumScaleFactor(0.7)
            }
            .accessibilityHint("Ugrás másik napra")
            Spacer(minLength: 4)
            if model.day != .today {
                Button("Ma") { model.day = .today }
                    .font(.text(16, bold: true)).padding(.horizontal, 14).frame(height: 38)
                    .overlay(Capsule().stroke(Theme.line)).transition(.scale(scale: 0.8).combined(with: .opacity))
            }
            if model.placing == nil { Button { sheet = .day } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44) }.accessibilityLabel("A nap beállításai") }
            if model.placing == nil {
                Button { model.startPlacing() } label: {
                    Image(systemName: "plus").font(.system(size: 19, weight: .bold)).foregroundStyle(Theme.bg)
                        .frame(width: 44, height: 44).background(Theme.fg, in: .circle)
                }
                .accessibilityLabel("Új foglalás").transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .font(.system(size: 19, weight: .semibold))
        .padding(.leading, 18).padding(.trailing, 14).padding(.vertical, 6)
        .animation(.smooth(duration: 0.3), value: model.day)
    }

    private var filter: some View {
        @Bindable var model = model
        return VStack(spacing: 8) {
            Picker("Kinek a naptára", selection: $model.prefs.filter) {
                Text("Mind").tag("all")
                ForEach(model.barbers) { Text($0.name).tag($0.id) }
            }
            .pickerStyle(.segmented)
            if model.placing == nil { Text(summary).font(.text(14)).foregroundStyle(Theme.fg2).frame(maxWidth: .infinity, alignment: .leading) }
        }
        .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 8)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
    }

    private var summary: String {
        guard let book = model.book, book.isLoaded(model.day) else { return "Betöltés…" }
        let l = book.bookings(model.day).filter { model.shown.contains($0.barber) && $0.isLive && $0.isGuest }
        return l.isEmpty ? "Nincs foglalás" : "\(l.count) vendég"
    }
}

/// A hét napjai telítettséggel; oldalra húzva a szomszéd hét jön.
struct WeekStrip: View {
    @Environment(AppModel.self) private var model
    @State private var from: CGFloat = 0

    var body: some View {
        let monday = model.day.monday
        HStack(spacing: 4) {
            ForEach(0..<7, id: \.self) { i in cell(monday.adding(i)) }
        }
        .padding(.horizontal, 12)
        .id(monday)
        .transition(.asymmetric(insertion: .offset(x: from).combined(with: .opacity), removal: .opacity))
        .animation(.smooth(duration: 0.32), value: monday)
        .contentShape(.rect)
        .simultaneousGesture(DragGesture(minimumDistance: 28).onEnded { g in
            guard abs(g.translation.width) > 44, abs(g.translation.width) > abs(g.translation.height) else { return }
            let n = g.translation.width < 0 ? 7 : -7
            from = n > 0 ? 90 : -90
            withAnimation(.smooth(duration: 0.32)) { model.day = model.day.adding(n) }
        })
    }

    private func cell(_ d: Day) -> some View {
        let load = model.book?.load(d, barbers: model.shown) ?? nil
        let on = d == model.day, today = d == .today
        return Button { model.day = d } label: {
            VStack(spacing: 3) {
                Text(HU.daysShort[d.weekday]).font(.text(13)).foregroundStyle(on ? Theme.bg.opacity(0.75) : Theme.fg2)
                Text("\(d.parts.day)").font(.head(20)).foregroundStyle(on ? Theme.bg : today ? Theme.red : Theme.fg)
                Capsule().fill((on ? Theme.bg : Theme.fg).opacity(0.18)).frame(width: 24, height: 3)
                    .overlay(alignment: .leading) { Capsule().fill(on ? Theme.bg : Theme.fg).frame(width: 24 * (load ?? 0), height: 3) }
                    .opacity(load == nil ? 0 : 1)
            }
            .frame(maxWidth: .infinity, minHeight: 62)
            .background(on ? Theme.fg : .clear, in: .rect(cornerRadius: 14))
            .opacity(load == nil && !on ? 0.5 : 1)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(d.long()).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Napok egymás mellett, ujjal lapozhatók.
struct DayPager: View {
    @Environment(AppModel.self) private var model
    @Binding var sheet: CalendarSheet?
    @State private var center = Day.today
    @State private var current: Day? = Day.today

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach((-200...200).map { center.adding($0) }, id: \.self) { d in
                    DayPage(day: d, sheet: $sheet).containerRelativeFrame(.horizontal)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $current)
        .scrollIndicators(.hidden)
        .onAppear { if current != model.day { center = model.day; current = model.day } }
        .onChange(of: current) { _, d in if let d, d != model.day { model.day = d } }
        .onChange(of: model.day) { old, d in
            guard d != current else { return }
            if abs(center.distance(to: d)) > 180 { center = d }
            if abs(old.distance(to: d)) == 1 { withAnimation(.smooth(duration: 0.34)) { current = d } } else { current = d }
        }
        .task(id: model.day) { try? await model.ensure(model.day) }
        .sensoryFeedback(.selection, trigger: model.day)
    }
}
