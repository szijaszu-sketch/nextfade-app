import SwiftUI
import UIKit

/// Hosszan nyomva megragadás: a rendszer saját mozdulata, ezért nem akad össze
/// a görgetéssel és a lapozással.
struct HoldDrag: UIGestureRecognizerRepresentable {
    var began: (CGPoint) -> Void
    var moved: (CGPoint) -> Void
    var ended: (Bool) -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let g = UILongPressGestureRecognizer()
        g.minimumPressDuration = 0.32
        g.allowableMovement = 10
        return g
    }
    func handleUIGestureRecognizerAction(_ g: UILongPressGestureRecognizer, context: Context) {
        let p = context.converter.localLocation
        switch g.state {
        case .began: began(p)
        case .changed: moved(p)
        case .ended: ended(true)
        case .cancelled, .failed: ended(false)
        default: break
        }
    }
}

struct DayPage: View {
    let day: Day
    @Binding var sheet: CalendarSheet?
    @Environment(AppModel.self) private var model
    @State private var drag: Drag?
    @State private var question: Question?
    @State private var position = ScrollPosition(edge: .top)
    @State private var offset: CGFloat = 0
    @State private var viewport: CGFloat = 600
    @State private var placedOnce = false
    @State private var lastDrag = Date.distantPast
    @State private var lifts = 0
    @State private var columnWidth: CGFloat = 150

    private struct Drag {
        var booking: Booking
        var point: CGPoint
        var grip: CGFloat          // az ujj távolsága a kártya tetejétől
        var resizing: Bool
        var barber: String
        var start: Int
        var length: Int
        var changed: Bool { barber != booking.barber || start != booking.start || length != booking.duration }
    }

    private let gutter: CGFloat = 48
    private var quarter: CGFloat { model.prefs.quarter }
    private var book: ScheduleBook? { model.book }
    private var frameRange: Range<Int> { book?.frame(day, showCancelled: model.prefs.showCancelled) ?? 540..<1080 }
    private func y(_ m: Int) -> CGFloat { CGFloat(m - frameRange.lowerBound) / 15 * quarter }
    private func minute(_ y: CGFloat) -> Int { frameRange.lowerBound + Int((y / quarter).rounded(.down)) * 15 }

    var body: some View {
        VStack(spacing: 0) {
            columnHeads
            if book?.isClosed(day) == true { closedBanner }
            GeometryReader { geo in
                let width = (geo.size.width - gutter - 10) / CGFloat(max(1, model.shown.count))
                ScrollView {
                    grid(width)
                        .frame(width: geo.size.width, height: y(frameRange.upperBound), alignment: .topLeading)
                        .contentShape(.rect)
                        .onTapGesture { tap($0, width) }
                        .gesture(HoldDrag(began: { lift($0, width) }, moved: { move($0, width) }, ended: { drop($0) }))
                        .padding(.vertical, 12)
                }
                .scrollPosition($position)
                .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, v in offset = v }
                .onAppear { viewport = geo.size.height; columnWidth = width; settle() }
                .onChange(of: width) { _, v in columnWidth = v }
                .onChange(of: geo.size.height) { _, h in viewport = h }
                .refreshable { await model.reload() }
            }
        }
        .onChange(of: book?.isLoaded(day)) { _, ok in if ok == true { settle() } }
        .task(id: drag == nil) { await autoScroll() }
        .sensoryFeedback(.impact(weight: .medium), trigger: lifts)
        .sensoryFeedback(.selection, trigger: drag?.start)
        .asking($question)
    }

    // MARK: Fejléc

    private var columnHeads: some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: gutter, height: 1)
            ForEach(model.shown, id: \.self) { id in
                let h = book?.isClosed(day) == true ? nil : book?.hours(day, id)
                HStack(spacing: 7) {
                    Circle().fill(Theme.barber(id)).frame(width: 9, height: 9)
                    Text(model.config?.barber(id)?.name ?? "").font(.text(15, bold: true))
                    Text(h.map { "\(Clock.brief($0.lowerBound))–\(Clock.brief($0.upperBound))" } ?? "nem dolgozik").font(.text(13)).foregroundStyle(Theme.fg2)
                }
                .lineLimit(1).minimumScaleFactor(0.75).frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.trailing, 10).padding(.vertical, 9)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
    }

    private var closedBanner: some View {
        HStack {
            Text("Ez a nap le van zárva, a weboldalon nem foglalható").font(.text(14)).foregroundStyle(Theme.fg2)
            Spacer()
            Button("Megnyitás") { Task { await model.setClosed(day, false) } }.font(.text(15, bold: true)).frame(minHeight: 44)
        }
        .padding(.horizontal, 16).background(Theme.card2)
    }

    // MARK: Rács

    @ViewBuilder private func grid(_ w: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(model.shown.enumerated()), id: \.element) { i, id in
                offHours(id, w).offset(x: gutter + CGFloat(i) * w)
            }
            ForEach(Array(stride(from: frameRange.lowerBound, through: frameRange.upperBound, by: 60)), id: \.self) { m in
                HStack(spacing: 8) {
                    Text("\(m / 60):00").font(.text(12)).foregroundStyle(Theme.fg2).monospacedDigit().frame(width: gutter - 8, alignment: .trailing)
                    Rectangle().fill(Theme.line).frame(height: 1)
                }
                .frame(height: 16).offset(y: y(m) - 8).accessibilityHidden(true)
            }
            ForEach(Array(model.shown.enumerated()), id: \.element) { i, id in
                column(id, w).offset(x: gutter + CGFloat(i) * w)
            }
            if day == .today { nowLine }
            if let d = drag, let i = model.shown.firstIndex(of: d.barber) { ghost(d, w).offset(x: gutter + CGFloat(i) * w, y: y(d.start)) }
        }
    }

    @ViewBuilder private func offHours(_ id: String, _ w: CGFloat) -> some View {
        let h = book?.isClosed(day) == true ? nil : book?.hours(day, id)
        let f = frameRange
        ZStack(alignment: .topLeading) {
            if let h {
                Theme.bg2.frame(width: w, height: max(0, y(h.lowerBound)))
                Theme.bg2.frame(width: w, height: max(0, y(f.upperBound) - y(h.upperBound))).offset(y: y(h.upperBound))
            } else { Theme.bg2.frame(width: w, height: y(f.upperBound)) }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder private func column(_ id: String, _ w: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(book?.blockedRanges(day) ?? [], id: \.lowerBound) { r in
                Text("Zárolt idő").font(.text(13)).foregroundStyle(Theme.fg2).padding(6)
                    .frame(width: w - 4, height: CGFloat(r.count) / 15 * quarter - 2, alignment: .topLeading)
                    .background(Theme.card2, in: .rect(cornerRadius: 8)).offset(y: y(r.lowerBound))
            }
            ForEach(items(id)) { p in
                let lane = (w - 3) / CGFloat(p.lanes)
                EventCard(booking: p.booking, height: height(p.booking))
                    .frame(width: lane - 3, height: height(p.booking))
                    .offset(x: CGFloat(p.lane) * lane, y: y(p.booking.start))
                    .opacity(drag?.booking.id == p.booking.id ? 0.3 : 1)
                    .accessibilityAction { open(p.booking) }
            }
        }
    }
    private func items(_ id: String) -> [Placed] {
        ScheduleBook.layout((book?.bookings(day) ?? []).filter { $0.barber == id && $0.duration < 1000 && (model.prefs.showCancelled || $0.status != .cancelled) })
    }
    private func height(_ b: Booking) -> CGFloat { max(quarter, CGFloat(b.duration) / 15 * quarter) - 2 }

    private var nowLine: some View {
        TimelineView(.everyMinute) { t in
            let m = Clock.now(t.date)
            if frameRange.contains(m) {
                HStack(spacing: 4) {
                    Text(Clock.text(m)).font(.text(11, bold: true)).monospacedDigit().foregroundStyle(.white)
                        .padding(.horizontal, 4).padding(.vertical, 1).background(Color(uiColor: UIColor(hex: 0xD6152F)), in: .rect(cornerRadius: 5))
                    Rectangle().fill(Theme.red).frame(height: 1.5)
                }
                .padding(.leading, 4).frame(height: 16).offset(y: y(m) - 8)
                .accessibilityHidden(true)
            }
        }
        .allowsHitTesting(false)
    }

    private func ghost(_ d: Drag, _ w: CGFloat) -> some View {
        let hit = clash(d) != nil
        return VStack(alignment: .leading, spacing: 1) {
            Text(d.booking.title).font(.text(15, bold: true)).lineLimit(1)
            Text("\(Clock.text(d.start))–\(Clock.text(d.start + d.length))").font(.text(14)).monospacedDigit()
        }
        .padding(.horizontal, 9).padding(.vertical, 5)
        .frame(width: w - 6, height: CGFloat(d.length) / 15 * quarter - 2, alignment: .topLeading)
        .foregroundStyle(hit ? .white : Theme.bg)
        .background(hit ? Color(uiColor: UIColor(hex: 0xD6152F)) : Theme.fg, in: .rect(cornerRadius: 9))
        .shadow(color: .black.opacity(0.4), radius: 14, y: 8)
        .animation(.snappy(duration: 0.16), value: d.start)
        .animation(.snappy(duration: 0.16), value: d.barber)
        .allowsHitTesting(false)
    }

    // MARK: Koppintás

    private func hit(_ p: CGPoint, _ w: CGFloat) -> Booking? {
        guard let i = columnIndex(p, w) else { return nil }
        let x = p.x - gutter - CGFloat(i) * w
        return items(model.shown[i]).first { q in
            let lane = (w - 3) / CGFloat(q.lanes), top = y(q.booking.start)
            return p.y >= top && p.y < top + height(q.booking) + 2 && x >= CGFloat(q.lane) * lane && x < CGFloat(q.lane + 1) * lane
        }?.booking
    }
    private func columnIndex(_ p: CGPoint, _ w: CGFloat) -> Int? {
        let i = Int(((p.x - gutter) / w).rounded(.down))
        return model.shown.indices.contains(i) ? i : nil
    }
    private func open(_ b: Booking) {
        guard let c = model.config else { return }
        sheet = b.isBreak && !b.locked && b.serviceId == "break" ? .edit(Draft(b, config: c)) : .booking(b)
    }
    private func tap(_ p: CGPoint, _ w: CGFloat) {
        guard Date().timeIntervalSince(lastDrag) > 0.35, let c = model.config, let i = columnIndex(p, w) else { return }
        if let b = hit(p, w) { return open(b) }
        let m = minute(p.y)
        if let r = book?.blockedRanges(day).first(where: { $0.contains(m) }) { return askUnblock(r) }
        sheet = .edit(Draft(day: day, barber: model.shown[i], start: m, config: c))
    }
    private func askUnblock(_ r: Range<Int>) {
        question = Question(title: "Feloldod a zárolást?", message: "\(Clock.text(r.lowerBound))–\(Clock.text(r.upperBound)) újra foglalható lesz.", answers: [
            .init(label: "Feloldom") { Task { if await model.attempt({ try await model.api.unblock(day, r) }) { await model.resync() } } },
        ])
    }

    // MARK: Áthelyezés

    private func lift(_ p: CGPoint, _ w: CGFloat) {
        guard drag == nil, let b = hit(p, w) else { return }
        lastDrag = Date()
        if b.locked {
            model.say(b.serviceId == "extra" ? "Az automatikus ráhagyás a Reservio-foglalással együtt mozog." : "Ez a Reservióból jött, ott lehet áthelyezni.")
            return
        }
        let h = height(b), grip = p.y - y(b.start)
        lifts += 1
        drag = Drag(booking: b, point: p, grip: grip, resizing: h > 36 && grip > h - 14, barber: b.barber, start: b.start, length: b.duration)
    }
    private func move(_ p: CGPoint, _ w: CGFloat) {
        guard var d = drag else { return }
        d.point = p
        if d.resizing {
            d.length = max(15, Int(((p.y - y(d.start)) / quarter).rounded()) * 15)
        } else {
            if let i = columnIndex(p, w) { d.barber = model.shown[i] }
            let m = frameRange.lowerBound + Int(((p.y - d.grip) / quarter).rounded()) * 15
            d.start = min(max(m, frameRange.lowerBound), max(frameRange.lowerBound, frameRange.upperBound - d.length))
        }
        drag = d
    }
    private func clash(_ d: Drag) -> Clash? { book?.clash(day, barber: d.barber, start: d.start, length: d.length, ignoring: d.booking.id) }

    private func drop(_ finished: Bool) {
        guard let d = drag else { return }
        lastDrag = Date()
        guard finished, d.changed else { drag = nil; return }
        if let c = clash(d) { drag = nil; model.say("Itt már foglalt: \(c.time) \(c.name)"); return }
        drag = nil
        var patch: [String: Any] = d.resizing ? ["duration": d.length] : ["date": day.key, "barber": d.barber, "time": Clock.text(d.start), "duration": d.length]
        func save(mail: Bool) {
            patch["notifyGuest"] = mail
            let p = patch
            Task { await model.attempt {
                try await model.save(d.booking.id, p)
                model.say(d.resizing ? "Új hossz: \(Clock.length(d.length))" : "Áthelyezve: \(day.long()) \(Clock.text(d.start))")
            } }
        }
        if d.resizing || d.booking.isBreak { return save(mail: false) }
        let who = model.config?.barber(d.barber)?.name ?? ""
        question = Question(title: "Áthelyezed?", message: "\(d.booking.name)\n\(d.booking.time) → \(Clock.text(d.start)), \(who)",
            answers: d.booking.email.isEmpty ? [.init(label: "Áthelyezem") { save(mail: false) }]
                : [.init(label: "Igen, és kapjon e-mailt") { save(mail: true) }, .init(label: "Igen, e-mail nélkül") { save(mail: false) }])
    }

    /// A képernyő széléhez húzva magától görget.
    private func autoScroll() async {
        while drag != nil, !Task.isCancelled {
            if let d = drag {
                let v = d.point.y + 12 - offset
                let push: CGFloat = v < 60 ? (v - 60) / 8 : v > viewport - 60 ? (v - viewport + 60) / 8 : 0
                let limit = max(0, y(frameRange.upperBound) + 24 - viewport)
                let to = min(max(0, offset + push), limit)
                if push != 0, abs(to - offset) > 0.1 {
                    let moved = to - offset
                    position.scrollTo(y: to)
                    move(CGPoint(x: d.point.x, y: d.point.y + moved), columnWidth)
                }
            }
            try? await Task.sleep(for: .milliseconds(16))
        }
    }

    /// Megnyitáskor: ma a jelen időhöz, máskor az első vendéghez görget.
    private func settle() {
        guard !placedOnce, book?.isLoaded(day) == true else { return }
        placedOnce = true
        let first = book?.bookings(day).first { $0.isLive && $0.isGuest && model.shown.contains($0.barber) }
        let now = Clock.now()
        let m = day == .today && now < frameRange.upperBound ? now - 60 : first.map { $0.start - 30 } ?? frameRange.lowerBound
        position.scrollTo(y: max(0, y(m)))
    }
}

struct EventCard: View {
    @Environment(AppModel.self) private var model
    let booking: Booking
    let height: CGFloat

    var body: some View {
        let b = booking, tint = Theme.barber(b.barber), oneLine = height < 38
        HStack(spacing: 0) {
            Rectangle().fill(b.isBreak ? Theme.fg2.opacity(0.5) : tint).frame(width: 4)
            Group {
                if oneLine {
                    HStack(spacing: 6) { name; time }
                } else {
                    VStack(alignment: .leading, spacing: 1) { name; time; if height > 74, !b.note.isEmpty { Text(b.note).font(.text(13)).foregroundStyle(Theme.fg2).lineLimit(2) } }
                }
            }
            .padding(.horizontal, 7).padding(.vertical, oneLine ? 0 : 5)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: oneLine ? .leading : .topLeading)
        }
        .background(b.isBreak ? Theme.card2 : Theme.card)
        .background(tint)
        .clipShape(.rect(cornerRadius: 9))
        .overlay { RoundedRectangle(cornerRadius: 9).stroke(b.isBreak ? Theme.line : tint.opacity(0.55)) }
        .overlay(alignment: .topTrailing) {
            if b.locked && b.isGuest { Image(systemName: "lock.fill").font(.system(size: 9)).foregroundStyle(Theme.fg2).padding(6) }
            else if b.status == .done { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.ok).padding(6) }
        }
        .opacity(b.isLive ? (b.isPast() ? 0.62 : 1) : 0.45)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(b.time), \(b.title), \(b.isBreak ? Clock.length(b.duration) : b.serviceText)")
        .accessibilityAddTraits(.isButton)
    }
    private var name: some View {
        Text(booking.title).font(.text(15, bold: true)).strikethrough(!booking.isLive).lineLimit(1)
    }
    private var time: some View {
        Text("\(Clock.text(booking.start)) · \(booking.isBreak ? Clock.length(booking.duration) : booking.serviceText)")
            .font(.text(13)).foregroundStyle(Theme.fg2).monospacedDigit().lineLimit(1)
    }
}
