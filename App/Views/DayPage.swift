import SwiftUI
import UIKit

/// Hosszan nyomva megragadás: a rendszer saját mozdulata, ezért nem akad össze
/// a görgetéssel és a lapozással.
struct HoldDrag: UIGestureRecognizerRepresentable {
    var enabled = true
    var began: (CGPoint) -> Void
    var moved: (CGPoint) -> Void
    var ended: (Bool) -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let g = UILongPressGestureRecognizer()
        g.minimumPressDuration = 0.32
        g.allowableMovement = 10
        return g
    }
    func updateUIGestureRecognizer(_ g: UILongPressGestureRecognizer, context: Context) { g.isEnabled = enabled }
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

/// A mentett kártya mozgása: emelkedés, majd rugalmas leérkezés.
private struct Landing: ViewModifier {
    var on: Bool
    @Environment(\.accessibilityReduceMotion) private var calm

    func body(content: Content) -> some View {
        content
            .shadow(color: .black.opacity(on ? 0.3 : 0), radius: on ? 14 : 0, y: on ? 8 : 0)
            .scaleEffect(on && !calm ? 1.05 : 1)
            .animation(on ? .smooth(duration: 0.2) : .spring(duration: 0.45, bounce: 0.4), value: on)
            .zIndex(on ? 1 : 0)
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
    @State private var pull: Pull?
    @GestureState private var touching = false

    /// A felvétel alatt álló időpont húzása.
    private struct Pull {
        var grip: CGFloat; var point: CGPoint
        /// Az alsó fogónál megfogva a hosszát állítja: az induló hossz és az ujj induló helye.
        var stretch: (length: Int, y: CGFloat)?
    }
    /// A fogó ennyivel lóg a felvétel alatt álló időpont alá.
    private let tail: CGFloat = 24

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

    /// A felvétel alatt álló időpont, ha erre a napra esik.
    private var block: Draft? {
        guard let p = model.placing, p.day == day, p.start != nil, model.shown.contains(p.barber) else { return nil }
        return p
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
                        .coordinateSpace(.named("grid"))
                        .onTapGesture { tap($0, width) }
                        .gesture(HoldDrag(enabled: model.placing == nil, began: { lift($0, width) }, moved: { move($0, width) }, ended: { drop($0) }))
                        .padding(.vertical, 12)
                }
                .scrollPosition($position)
                .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, v in offset = v }
                .onAppear { viewport = geo.size.height; columnWidth = width; settle() }
                .onChange(of: width) { _, v in columnWidth = v }
                .onChange(of: geo.size.height) { _, h in viewport = h; reveal() }
                .refreshable { await model.reload() }
            }
        }
        .onChange(of: book?.isLoaded(day)) { _, ok in if ok == true { settle() } }
        .onChange(of: block?.start) { reveal() }
        .onChange(of: block?.duration) { reveal() }
        .onChange(of: touching) { _, on in if !on { release() } }        // megszakított húzásnál nincs onEnded
        .task(id: drag == nil && pull == nil) { await autoScroll() }
        .sensoryFeedback(.impact(weight: .medium), trigger: lifts)
        .sensoryFeedback(.selection, trigger: drag?.start)
        .sensoryFeedback(.selection, trigger: block?.duration)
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
            lines
            if day == .today { nowLine }        // a kártyák mögött, hogy ne húzza át a nevet
            ForEach(Array(model.shown.enumerated()), id: \.element) { i, id in
                column(id, w).offset(x: gutter + CGFloat(i) * w)
            }
            if let p = block, let s = p.start, let i = model.shown.firstIndex(of: p.barber) {
                placed(p, w).offset(x: gutter + CGFloat(i) * w, y: y(s)).transition(.scale(scale: 0.9).combined(with: .opacity))
            }
            if let d = drag, let i = model.shown.firstIndex(of: d.barber) { ghost(d, w).offset(x: gutter + CGFloat(i) * w, y: y(d.start)) }
        }
    }

    /// Óra-, félóra- és negyedóra-vonalak. Felvétel közben a negyedek felirata is látszik.
    private var lines: some View {
        let f = frameRange, fine = model.placing != nil || quarter > 24
        return ZStack(alignment: .topLeading) {
            Canvas { g, size in
                for m in stride(from: f.lowerBound, through: f.upperBound, by: 15) {
                    let at: CGFloat = y(m) + 8
                    let part = m % 60
                    let from: CGFloat = part == 0 ? gutter - 4 : gutter
                    let color: Color = part == 0 ? Theme.hour : (part == 30 ? Theme.half : Theme.quarter)
                    var p = Path()
                    p.move(to: CGPoint(x: from, y: at))
                    p.addLine(to: CGPoint(x: size.width, y: at))
                    g.stroke(p, with: .color(color), lineWidth: 1)
                }
            }
            .frame(height: y(f.upperBound) + 16).offset(y: -8)
            ForEach(labels(f, fine), id: \.self) { m in hourLabel(m) }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    private func labels(_ f: Range<Int>, _ fine: Bool) -> [Int] {
        let step = fine ? 15 : 30
        return Array(stride(from: f.lowerBound, through: f.upperBound, by: step))
    }
    private func hourLabel(_ m: Int) -> some View {
        let whole = m % 60 == 0
        let text: String = whole ? "\(m / 60):00" : ":\(m % 60)"
        let font: Font = whole ? .text(13, bold: true) : .text(11)
        let color: Color = whole ? Theme.fg : Theme.fg2
        return Text(text).font(font).foregroundStyle(color).monospacedDigit()
            .frame(width: gutter - 8, height: 16, alignment: .trailing)
            .offset(y: y(m) - 8)
    }

    /// A naptárban húzható, felvétel alatt álló időpont.
    private func placed(_ p: Draft, _ w: CGFloat) -> some View {
        let s = p.start ?? 0, h = max(quarter, CGFloat(p.duration) / 15 * quarter) - 2
        let hit = book?.clash(day, barber: p.barber, start: s, length: p.duration, ignoring: p.original?.id) != nil
        let pulled = pull != nil
        return placedLabel(p, height: h, hit: hit)
            .frame(width: w - 6, height: h, alignment: h > 40 ? .topLeading : .leading)
            .background(hit ? Theme.clash : Theme.fg, in: .rect(cornerRadius: 10))
            .overlay(alignment: .bottomTrailing) { grabber.offset(x: -12, y: 9) }
            .shadow(color: .black.opacity(pulled ? 0.38 : 0.22), radius: pulled ? 18 : 9, y: pulled ? 10 : 4)
            .scaleEffect(pulled ? 1.025 : 1)
            .animation(.snappy(duration: 0.18), value: s)
            .animation(.snappy(duration: 0.18), value: p.duration)
            .animation(.snappy(duration: 0.18), value: p.barber)
            .animation(.spring(duration: 0.3, bounce: 0.3), value: pulled)
            .padding(.bottom, tail)
            .contentShape(.rect)
            .highPriorityGesture(pulling(s, h, w))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("A választott időpont: \(Clock.text(s))–\(Clock.text(s + p.duration))")
        .accessibilityAdjustableAction { model.stepPlacing(forward: $0 == .increment) }
    }
    private func placedLabel(_ p: Draft, height h: CGFloat, hit: Bool) -> some View {
        let s = p.start ?? 0
        let who: String = hit ? "Itt foglalt" : p.isBreak ? "Szünet" : p.name.trimmed.isEmpty ? "Új vendég" : p.name
        return VStack(alignment: .leading, spacing: 1) {
            Text(Clock.text(s) + "–" + Clock.text(s + p.duration)).font(.text(15, bold: true)).monospacedDigit()
            if h > 40 { Text(who).font(.text(14)).opacity(0.8) }
        }
        .lineLimit(1).minimumScaleFactor(0.75).foregroundStyle(.white)
        .padding(.horizontal, 10).padding(.vertical, h > 40 ? 6 : 0)
    }
    private var grabber: some View {
        Capsule().fill(Theme.fg).frame(width: 46, height: 18)
            .overlay { VStack(spacing: 3) { Capsule().frame(width: 18, height: 1.5); Capsule().frame(width: 18, height: 1.5) }.foregroundStyle(.white) }
            .overlay { Capsule().strokeBorder(.white, lineWidth: 2) }
    }
    private func pulling(_ s: Int, _ h: CGFloat, _ w: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .named("grid"))
            .onChanged { g in
                if pull == nil {
                    let grip = g.startLocation.y - y(s), length = model.placing?.duration ?? 15
                    pull = Pull(grip: grip, point: g.location, stretch: grip > h - min(20, h * 0.4) ? (length, g.startLocation.y) : nil)
                }
                pull?.point = g.location
                follow(w)
            }
            .onEnded { _ in release() }
            .updating($touching) { _, on, _ in on = true }
    }
    private func release() {
        guard pull != nil else { return }
        pull = nil; lastDrag = Date()
        model.changePlacing { _ in }
        reveal()
    }
    private func follow(_ w: CGFloat) {
        guard let u = pull, let p = model.placing else { return }
        if let from = u.stretch { return model.resizePlacing(to: from.length + Int(((u.point.y - from.y) / quarter).rounded()) * 15, telling: false) }
        let m = frameRange.lowerBound + Int(((u.point.y - u.grip) / quarter).rounded()) * 15
        let to = min(max(m, frameRange.lowerBound), max(frameRange.lowerBound, frameRange.upperBound - p.duration))
        if to != p.start { model.placing?.start = to }
        if let i = columnIndex(u.point, w), model.shown[i] != p.barber, let c = model.config { model.placing?.set(barber: model.shown[i], c) }
    }
    /// Ha a választott időpont kilógna a képből, odagörget.
    private func reveal() {
        guard pull == nil, let p = block, let s = p.start else { return }
        let top = y(s), bottom = y(s + p.duration) + 24
        guard top < offset + 6 || bottom > offset + viewport - 6 else { return }
        withAnimation(.smooth(duration: 0.35)) { position.scrollTo(y: max(0, top - viewport * 0.3)) }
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
                    .modifier(Landing(on: model.landed == p.booking.id))
                    .offset(x: CGFloat(p.lane) * lane, y: y(p.booking.start))
                    .opacity(drag?.booking.id == p.booking.id || model.placing?.original?.id == p.booking.id ? 0.3 : 1)
                    .accessibilityAction { open(p.booking) }
            }
        }
    }
    private func items(_ id: String) -> [Placed] {
        ScheduleBook.layout((book?.bookings(day) ?? []).filter { $0.barber == id && $0.duration < 1000 && ($0.status != .cancelled || (model.prefs.showCancelled && !$0.isExtra)) })
    }
    private func height(_ b: Booking) -> CGFloat { max(quarter, CGFloat(b.duration) / 15 * quarter) - 2 }

    private var nowLine: some View {
        TimelineView(.everyMinute) { _ in
            let m = Clock.now()
            if frameRange.contains(m) {
                HStack(spacing: 4) {
                    Text(Clock.text(m)).font(.text(11, bold: true)).monospacedDigit().foregroundStyle(.white)
                        .padding(.horizontal, 4).padding(.vertical, 1).background(Theme.clash, in: .rect(cornerRadius: 5))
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
        .background(hit ? Theme.clash : Theme.fg, in: .rect(cornerRadius: 9))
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
        guard Date().timeIntervalSince(lastDrag) > 0.35, let i = columnIndex(p, w) else { return }
        let m = minute(p.y)
        if let q = model.placing {
            if q.day == day, q.barber == model.shown[i], let s = q.start, m >= s, m < s + q.duration { return }
            return model.changePlacing { d in d.start = m; if let c = model.config { d.set(barber: model.shown[i], c) } }
        }
        if let b = hit(p, w) { return open(b) }
        if let r = book?.blockedRanges(day).first(where: { $0.contains(m) }) { return askUnblock(r) }
        model.startPlacing(barber: model.shown[i], at: m)
    }
    private func askUnblock(_ r: Range<Int>) {
        question = Question(title: "Feloldod a zárolást?", message: "\(Clock.text(r.lowerBound))–\(Clock.text(r.upperBound)) újra foglalható lesz.", answers: [
            .init(label: "Feloldom") { Task { if await model.attempt({ try await model.api.unblock(day, r) }) { await model.resync() } } },
        ])
    }

    // MARK: Áthelyezés

    private func lift(_ p: CGPoint, _ w: CGFloat) {
        guard drag == nil, model.placing == nil, let b = hit(p, w) else { return }
        lastDrag = Date()
        if b.locked {
            model.say(b.isExtra ? "A ráhagyás a foglalással együtt mozog. Koppints rá, ha a hosszát írnád át." : "Ez a Reservióból jött, ott lehet áthelyezni.")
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
            let wanted = Int(((p.y - y(d.start)) / quarter).rounded()) * 15
            d.length = book?.longest(day, barber: d.barber, start: d.start, wanted: wanted, ignoring: d.booking.id) ?? max(15, wanted)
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
        while drag != nil || pull != nil, !Task.isCancelled {
            if let point = drag?.point ?? pull?.point {
                let v = point.y + 12 - offset
                let push: CGFloat = v < 60 ? (v - 60) / 8 : v > viewport - 60 ? (v - viewport + 60) / 8 : 0
                let limit = max(0, y(frameRange.upperBound) + 24 - viewport)
                let to = min(max(0, offset + push), limit)
                if push != 0, abs(to - offset) > 0.1 {
                    let moved = CGPoint(x: point.x, y: point.y + to - offset)
                    position.scrollTo(y: to)
                    if drag != nil { move(moved, columnWidth) } else { pull?.point = moved; follow(columnWidth) }
                }
            }
            try? await Task.sleep(for: .milliseconds(16))
        }
    }

    /// Megnyitáskor: ma a jelen időhöz, máskor az első vendéghez görget.
    private func settle() {
        guard !placedOnce, book?.isLoaded(day) == true else { return }
        placedOnce = true
        if let s = block?.start { return position.scrollTo(y: max(0, y(s) - viewport * 0.3)) }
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
