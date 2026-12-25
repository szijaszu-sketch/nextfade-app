import Foundation

/// Szünet ismétlése.
enum Repeat: String, CaseIterable, Identifiable, Sendable {
    case once, week1, week2, week4, weekly4, weekly8
    var id: String { rawValue }
    var label: String {
        switch self {
        case .once: "Csak ezen a napon"
        case .week1: "Minden munkanapon, 1 hétig"
        case .week2: "Minden munkanapon, 2 hétig"
        case .week4: "Minden munkanapon, 4 hétig"
        case .weekly4: "Hetente, 4 héten át"
        case .weekly8: "Hetente, 8 héten át"
        }
    }
    func days(from d: Day) -> [Day] {
        func work(_ n: Int) -> [Day] {
            var out: [Day] = [], k = d
            while out.count < n { if !k.isWeekend { out.append(k) }; k = k.adding(1) }
            return out
        }
        switch self {
        case .once: return [d]
        case .week1: return work(5)
        case .week2: return work(10)
        case .week4: return work(20)
        case .weekly4: return (0..<4).map { d.adding($0 * 7) }
        case .weekly8: return (0..<8).map { d.adding($0 * 7) }
        }
    }
}

/// Szerkesztés alatt álló foglalás vagy szünet.
struct Draft: Sendable, Identifiable, Equatable {
    var id: String { clientRef }
    let original: Booking?
    var name = "", phone = "", email = "", note = ""
    var serviceId: String
    var beard = false
    var day: Day
    var barber: String
    var start: Int?
    var duration = 30
    var price = 0
    var repeats = Repeat.once
    private(set) var autoLength = true
    private(set) var autoPrice = true
    /// Ugyanaz a mentés kétszer elküldve is egyetlen foglalás marad.
    let clientRef: String = "ios" + UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(24)

    var isNew: Bool { original == nil }
    var isBreak: Bool { serviceId == "break" }

    init(day: Day, barber: String, start: Int? = nil, isBreak: Bool = false, config: Config) {
        original = nil
        self.day = day; self.barber = barber; self.start = start
        serviceId = isBreak ? "break" : config.services.first?.id ?? "haircut"
        if isBreak { name = "Szünet" }
        recalc(config)
    }
    init(_ b: Booking, config: Config) {
        original = b
        name = b.name; phone = b.phone; email = b.email; note = b.note
        serviceId = b.serviceId; beard = b.beard; day = b.day; barber = b.barber
        start = b.start; duration = b.duration; price = b.price
        autoLength = !b.isBreak && b.duration == config.length(b.serviceId, barber: b.barber, beard: b.beard)
        autoPrice = !b.isBreak && b.price == config.price(b.serviceId, beard: b.beard)
    }

    /// Szolgáltatás, borbély vagy szakáll váltásakor: hossz és ár az ártáblából,
    /// kivéve amit kézzel átírtak.
    mutating func recalc(_ c: Config) {
        guard !isBreak else { price = 0; beard = false; return }
        if c.service(serviceId)?.skipBeard ?? true { beard = false }
        if autoLength { duration = c.length(serviceId, barber: barber, beard: beard) }
        if autoPrice { price = c.price(serviceId, beard: beard) }
    }
    mutating func choose(service id: String, _ c: Config) { serviceId = id; autoLength = true; autoPrice = true; recalc(c) }
    mutating func set(beard on: Bool, _ c: Config) { beard = on; autoLength = true; autoPrice = true; recalc(c) }
    mutating func set(barber id: String, _ c: Config) { barber = id; recalc(c) }
    mutating func set(duration m: Int) { duration = min(720, max(15, m)); autoLength = false }
    mutating func set(price p: Int) { price = max(0, p); autoPrice = false }
    mutating func set(isBreak on: Bool, _ c: Config) {
        guard on != isBreak else { return }
        autoLength = true; autoPrice = true
        if on { serviceId = "break"; name = "Szünet"; duration = 30 } else { serviceId = c.services.first?.id ?? "haircut"; name = "" }
        recalc(c)
    }

    var isMoved: Bool {
        guard let o = original else { return false }
        return o.date != day.key || o.start != start || o.barber != barber
    }
    /// Mi hiányzik a mentéshez?
    var problem: String? {
        if !isBreak && name.trimmed.count < 2 { return "Írd be a vendég nevét." }
        if start == nil { return "Válassz kezdési időpontot." }
        return nil
    }
    /// Foglalt helyre és lezárt napra a szerver sem enged menteni. Ismétlődő szünetnél az ilyen nap kimarad.
    func isBlocked(_ s: ScheduleBook) -> Bool {
        guard repeats == .once, let start else { return false }
        return s.isClosed(day) || s.clash(day, barber: barber, start: start, length: duration, ignoring: original?.id) != nil
    }
    /// Figyelmeztetés; hogy menthető-e, azt az isBlocked mondja meg.
    func warning(_ s: ScheduleBook, today: Day = .today, now: Int = Clock.now()) -> String? {
        guard let start else { return nil }
        if let c = s.clash(day, barber: barber, start: start, length: duration, ignoring: original?.id) { return "Ekkor már foglalt: \(c.time) \(c.name)" }
        if s.isClosed(day) { return "Ez a nap le van zárva. Előbb nyisd meg." }
        guard let h = s.hours(day, barber), start >= h.lowerBound, start + duration <= h.upperBound else { return "Munkaidőn kívül van. Így is felveheted." }
        if day < today || (day == today && start < now) { return "Ez az időpont már elmúlt. Így is felveheted." }
        return nil
    }
    func payload(on d: Day? = nil) -> [String: Any] {
        var p: [String: Any] = [
            "date": (d ?? day).key, "time": Clock.text(start ?? 0), "barber": barber, "serviceId": serviceId, "beard": beard,
            "duration": duration, "price": price, "name": name.trimmed, "phone": phone.trimmed, "email": email.trimmed, "note": note.trimmed,
        ]
        if isNew { p["clientRef"] = d == nil ? clientRef : clientRef + d!.key.replacingOccurrences(of: "-", with: "") }
        return p
    }
}
