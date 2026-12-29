import Foundation

/// Egy letöltött hónap.
struct MonthData: Sendable {
    var bookings: [String: [Booking]]
    var closedDays: Set<String>
    var blockedSlots: [String: [Int]]
    var shifts: [String: [String: MonthPayload.Shift]]
    var version: Int

    init(_ p: MonthPayload) {
        bookings = Dictionary(grouping: p.bookings, by: \.date).mapValues { $0.sorted { $0.time < $1.time } }
        closedDays = Set(p.blocked.dates)
        blockedSlots = p.blocked.slots.mapValues { $0.map(Clock.minutes).sorted() }
        shifts = p.schedule
        version = p.version
    }
}

/// Ami egy időpont útjában áll.
struct Clash: Equatable { var time: String; var name: String }

/// Egymás mellé rendezett, átfedő tételek.
struct Placed: Identifiable { var booking: Booking; var lane: Int; var lanes: Int; var id: String { booking.id } }

/// A naptár adatai és a szabályok. Itt csak előrejelzés: a döntés mindig a szerveré.
struct ScheduleBook: Sendable {
    var config: Config
    var months: [String: MonthData] = [:]

    func isLoaded(_ d: Day) -> Bool { months[d.month] != nil }
    func bookings(_ d: Day) -> [Booking] { months[d.month]?.bookings[d.key] ?? [] }
    func isClosed(_ d: Day) -> Bool { months[d.month]?.closedDays.contains(d.key) ?? false }

    /// Munkaidő percben, vagy nil, ha aznap nem dolgozik.
    func hours(_ d: Day, _ barber: String) -> Range<Int>? {
        if let s = months[d.month]?.shifts[d.key]?[barber] {
            if s.closed { return nil }
            if let o = s.open, let c = s.close {
                let from = Clock.minutes(o), to = Clock.minutes(c) == 0 ? 1440 : Clock.minutes(c)
                return from < to ? from..<to : nil
            }
        }
        guard config.openingHours.indices.contains(d.weekday), let h = config.openingHours[d.weekday], h.count == 2, h[0] < h[1] else { return nil }
        return Int(h[0] * 60)..<Int(h[1] * 60)
    }

    func clash(_ d: Day, barber: String, start: Int, length: Int, ignoring id: String? = nil) -> Clash? {
        let end = start + length
        if let b = bookings(d).first(where: { $0.barber == barber && $0.id != id && $0.isLive && $0.start < end && $0.end > start }) {
            return Clash(time: b.time, name: b.title)
        }
        if let s = months[d.month]?.blockedSlots[d.key]?.first(where: { $0 < end && $0 + 15 > start }) {
            return Clash(time: Clock.text(s), name: "zárolt idő")
        }
        return nil
    }

    func freeStarts(_ d: Day, barber: String, length: Int, ignoring id: String? = nil, today: Day = .today, now: Int = Clock.now()) -> [Int] {
        guard let h = hours(d, barber), !isClosed(d), d >= today else { return [] }
        let step = max(5, config.barber(barber)?.slotStep ?? 15)
        return stride(from: h.lowerBound, through: h.upperBound - length, by: step).filter {
            (d > today || $0 >= now) && clash(d, barber: barber, start: $0, length: length, ignoring: id) == nil
        }
    }

    /// Az első kezdés, ahová befér, adott perctől.
    func firstFree(_ d: Day, barber: String, length: Int, from: Int = 0, today: Day = .today, now: Int = Clock.now()) -> Int? {
        guard let h = hours(d, barber), !isClosed(d), d >= today else { return nil }
        let a = max(h.lowerBound, from, d == today ? now : 0)
        return stride(from: (a + 14) / 15 * 15, through: h.upperBound - length, by: 15).first { clash(d, barber: barber, start: $0, length: length) == nil }
    }
    /// Koppintás vagy húzás után: ha a hely foglalt, a legközelebbi, ahová befér.
    func fit(_ d: Day, barber: String, start: Int, length: Int, ignoring id: String? = nil) -> Int? {
        let m = min(max(0, start), 1440 - length)
        if clash(d, barber: barber, start: m, length: length, ignoring: id) == nil { return m }
        guard let h = hours(d, barber) else { return nil }
        return [-15, 15, -30, 30, -45, 45, -60, 60].map { m + $0 }.first {
            $0 >= h.lowerBound && $0 + length <= h.upperBound && clash(d, barber: barber, start: $0, length: length, ignoring: id) == nil
        }
    }
    /// A kívánt hossz, de legfeljebb a következő foglalásig.
    func longest(_ d: Day, barber: String, start: Int, wanted: Int, ignoring id: String? = nil) -> Int {
        var n = min(max(15, wanted), 1440 - start)
        while n > 15, clash(d, barber: barber, start: start, length: n, ignoring: id) != nil { n -= 15 }
        return n
    }
    /// A nyilak lépése: a következő negyedóra, a foglalt részeket átugorva.
    func step(_ d: Day, barber: String, start: Int, length: Int, forward: Bool, ignoring id: String? = nil) -> Int? {
        let first = forward ? (start / 15 + 1) * 15 : (start + 14) / 15 * 15 - 15
        return stride(from: first, through: forward ? 1440 - length : 0, by: forward ? 15 : -15).first {
            clash(d, barber: barber, start: $0, length: length, ignoring: id) == nil
        }
    }

    /// A foglaláshoz tartozó ráhagyás hossza percben (RV-… foglalás, RX-… ráhagyás).
    func extra(_ b: Booking) -> Int {
        guard let x = find("RX-" + b.id.dropFirst(3)), x.isLive else { return 0 }
        return x.duration
    }

    /// Mennyire telt a nap, 0…1.
    func load(_ d: Day, barbers: [String]) -> Double? {
        var total = 0, used = 0
        for b in barbers {
            guard !isClosed(d), let h = hours(d, b) else { continue }
            total += h.count
            used += bookings(d).filter { $0.barber == b && $0.isLive && $0.duration < 1000 }.reduce(0) { $0 + $1.duration }
        }
        return total == 0 ? nil : min(1, Double(used) / Double(total))
    }

    /// Mettől meddig rajzoljuk a napot, egész órákra kerekítve.
    func frame(_ d: Day, showCancelled: Bool) -> Range<Int> {
        var a = 540, z = 1080
        for b in config.barbers { if let h = hours(d, b.id) { a = min(a, h.lowerBound); z = max(z, h.upperBound) } }
        for e in bookings(d) where e.duration < 1000 && (e.isLive || showCancelled) { a = min(a, e.start); z = max(z, e.end) }
        return (a / 60 * 60)..<min(1440, (z + 59) / 60 * 60)
    }

    /// Átfedő tételek (pl. „nem jött el" helyére új vendég) egymás mellé kerülnek.
    static func layout(_ list: [Booking]) -> [Placed] {
        var out: [Placed] = [], group: [Placed] = [], end = -1
        func flush() {
            let n = (group.map(\.lane).max() ?? 0) + 1
            out += group.map { Placed(booking: $0.booking, lane: $0.lane, lanes: n) }
            group = []
        }
        for b in list.sorted(by: { ($0.start, -$0.end) < ($1.start, -$1.end) }) {
            if b.start >= end { flush() }
            let used = Set(group.filter { $0.booking.end > b.start }.map(\.lane))
            var lane = 0
            while used.contains(lane) { lane += 1 }
            group.append(Placed(booking: b, lane: lane, lanes: 1))
            end = max(end, b.end)
        }
        flush()
        return out
    }

    /// Szomszédos zárolt negyedórák összevonva.
    func blockedRanges(_ d: Day) -> [Range<Int>] {
        var out: [Range<Int>] = []
        for s in months[d.month]?.blockedSlots[d.key] ?? [] {
            if let l = out.last, l.upperBound == s { out[out.count - 1] = l.lowerBound..<(s + 15) } else { out.append(s..<(s + 15)) }
        }
        return out
    }

    mutating func remove(_ id: String) {
        for m in months.keys { for d in months[m]!.bookings.keys { months[m]!.bookings[d]!.removeAll { $0.id == id } } }
    }
    mutating func put(_ b: Booking) {
        remove(b.id)
        guard months[b.day.month] != nil else { return }
        months[b.day.month]!.bookings[b.date, default: []].append(b)
        months[b.day.month]!.bookings[b.date]!.sort { $0.time < $1.time }
    }
    func find(_ id: String) -> Booking? {
        for m in months.values { for l in m.bookings.values { if let b = l.first(where: { $0.id == id }) { return b } } }
        return nil
    }
}
