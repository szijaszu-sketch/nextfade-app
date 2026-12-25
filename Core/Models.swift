import Foundation

struct Booking: Decodable, Identifiable, Hashable, Sendable {
    enum Status: String, Sendable { case confirmed, done, noshow, cancelled }

    var id: String
    var date: String
    var time: String
    var duration: Int
    var barber: String
    var barberName: String
    var serviceId: String
    var serviceName: String
    var beard: Bool
    var name: String
    var phone: String
    var email: String
    var note: String
    var price: Int
    var status: Status
    var source: String
    var locked: Bool

    enum CodingKeys: String, CodingKey {
        case id, date, time, duration, barber, barberName, serviceId, serviceName, beard, name, phone, email, note, price, status, source, locked
    }
    /// Elnéző olvasás: egy hiányos (pl. a Reservióból jött) sor miatt ne maradjon üres a naptár.
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        func s(_ k: CodingKeys) -> String { ((try? c.decodeIfPresent(String.self, forKey: k)) ?? nil) ?? "" }
        func n(_ k: CodingKeys) -> Int { ((try? c.decodeIfPresent(Int.self, forKey: k)) ?? nil) ?? 0 }
        func b(_ k: CodingKeys) -> Bool { ((try? c.decodeIfPresent(Bool.self, forKey: k)) ?? nil) ?? false }
        id = try c.decode(String.self, forKey: .id)
        date = try c.decode(String.self, forKey: .date)
        time = try c.decode(String.self, forKey: .time)
        duration = n(.duration); barber = s(.barber); barberName = s(.barberName)
        serviceId = s(.serviceId); serviceName = s(.serviceName); beard = b(.beard)
        name = s(.name); phone = s(.phone); email = s(.email); note = s(.note)
        price = n(.price); status = Status(rawValue: s(.status)) ?? .confirmed
        source = s(.source); locked = b(.locked)
    }

    var day: Day { Day(date) }
    var start: Int { Clock.minutes(time) }
    var end: Int { start + duration }
    /// A lemondott és a meg nem jelent vendég ideje újra kiadható.
    var isLive: Bool { status != .cancelled && status != .noshow }
    var isBreak: Bool { serviceId == "break" || serviceId == "extra" }
    var isGuest: Bool { !isBreak }
    /// Ráhagyás egy Reservio-foglalás után: a hossza itt is átírható.
    var isExtra: Bool { serviceId == "extra" }
    var isReservio: Bool { source == "reservio" }
    var title: String { serviceId == "extra" ? "Ráhagyás" : name }
    var serviceText: String { serviceName + (beard ? " + szakáll" : "") }
    func hasStarted(today: Day = .today, now: Int = Clock.now()) -> Bool { day < today || (day == today && start <= now) }
    func isPast(today: Day = .today, now: Int = Clock.now()) -> Bool { day < today || (day == today && end <= now) }
}

extension Booking.Status {
    var label: String {
        switch self {
        case .confirmed: "Várjuk"
        case .done: "Kész"
        case .noshow: "Nem jött el"
        case .cancelled: "Lemondva"
        }
    }
}

struct Service: Decodable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var price: Int
    var durations: [String: Int]
    var skipBeard: Bool
}

struct Barber: Decodable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var slotStep: Int
}

struct Config: Decodable, Sendable {
    struct Beard: Decodable, Sendable { var price: Int; var duration: Int }
    var services: [Service]
    var barbers: [Barber]
    var beard: Beard
    var openingHours: [[Double]?]
    var reservioManaged: [String]?

    func service(_ id: String) -> Service? { services.first { $0.id == id } }
    func barber(_ id: String) -> Barber? { barbers.first { $0.id == id } }
    func isManaged(_ id: String) -> Bool { reservioManaged?.contains(id) ?? false }

    func length(_ serviceId: String, barber: String, beard withBeard: Bool) -> Int {
        guard let s = service(serviceId) else { return 30 }
        return (s.durations[barber] ?? s.durations.values.max() ?? 30) + (withBeard ? beard.duration : 0)
    }
    func price(_ serviceId: String, beard withBeard: Bool) -> Int {
        (service(serviceId)?.price ?? 0) + (withBeard ? beard.price : 0)
    }
}

struct MonthPayload: Decodable, Sendable {
    struct Blocked: Decodable, Sendable { var dates: [String]; var slots: [String: [String]] }
    struct Shift: Decodable, Sendable { var closed: Bool; var open: String?; var close: String? }
    var bookings: [Booking]
    var blocked: Blocked
    var schedule: [String: [String: Shift]]
    var version: Int
}

struct FeedEvent: Decodable, Identifiable, Sendable {
    var kind: String
    var at: String
    var booking: Booking
    var id: String { at + kind + booking.id }
    var isNew: Bool { kind == "new" }
    var date: Date { ISO8601DateFormatter().date(from: at) ?? Date() }
}

/// Automatikus ráhagyás: a Reservióban foglalt vendégnek összesen ennyi perc jár (0 = nincs).
struct ExtraRule: Decodable, Identifiable, Hashable, Sendable {
    var barber: String
    var barberName: String
    var service: String
    var minutes: Int
    var id: String { barber + "|" + service }
    /// A következő választható érték: nincs, 45, 60 … 120 perc.
    func stepped(_ up: Bool) -> Int { up ? (minutes == 0 ? 45 : min(120, minutes + 15)) : (minutes > 45 ? minutes - 15 : 0) }
}

struct AdminDevice: Decodable, Identifiable, Sendable {
    var id: Int
    var label: String
    var lastSeen: String?
    var current: Bool
}

struct SyncStatus: Decodable, Sendable {
    struct Schedule: Decodable, Sendable { var lastError: String? }
    var connected: Bool
    var lastError: String?
    var lastOkAt: Double?
    var rsched: Schedule?
    var problem: String? {
        if !connected { return "A Google-naptár nincs csatlakoztatva, a Reservio-foglalások nem jönnek át." }
        return lastError ?? rsched?.lastError
    }
}
