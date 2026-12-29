import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct APIError: LocalizedError {
    var message: String
    /// HTTP-állapotkód; 0 = nincs kapcsolat.
    var code: Int
    var errorDescription: String? { message }
    var isOffline: Bool { code == 0 }
    var needsLogin: Bool { code == 401 || code == 419 }
}

/// Beszélgetés a nextfade.hu szerverével. A belépést hosszú életű, eszközönkénti
/// süti tartja (a rendszer tárolja), íráshoz ellenőrző kód is kell.
final class API: @unchecked Sendable {
    private let base: URL
    private let session: URLSession
    private let lock = NSLock()
    private var token = ""

    init(base: URL = URL(string: "https://www.nextfade.hu")!, configuration: URLSessionConfiguration = .default) {
        self.base = base
        configuration.timeoutIntervalForRequest = 20
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        session = URLSession(configuration: configuration)
    }

    private var csrf: String {
        get { lock.withLock { token } }
        set { lock.withLock { token = newValue } }
    }

    private struct Failure: Decodable { var message: String? }
    private struct Nothing: Decodable {}

    @discardableResult
    func raw(_ path: String, method: String = "GET", body: [String: Any]? = nil, timeout: TimeInterval = 20) async throws -> Data {
        guard let url = URL(string: base.absoluteString + "/api" + path) else { throw APIError(message: "Hibás kérés.", code: 400) }
        var r = URLRequest(url: url, timeoutInterval: timeout)
        // A tárhely csak GET-et és POST-ot enged át biztosan.
        r.httpMethod = method == "GET" ? "GET" : "POST"
        if method == "PATCH" || method == "DELETE" { r.setValue(method, forHTTPHeaderField: "X-HTTP-Method-Override") }
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        if method != "GET" {
            // A mentett adatokkal indult app is írhat rögtön: a kódot előbb elkéri.
            if csrf.isEmpty, path != "/login" { _ = try await resume() }
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.setValue(csrf, forHTTPHeaderField: "X-CSRF-Token")
            r.httpBody = try JSONSerialization.data(withJSONObject: body ?? [:])
        }
        let data: Data, response: URLResponse
        do { (data, response) = try await session.data(for: r) }
        catch is CancellationError { throw CancellationError() }
        catch let e as URLError where e.code == .cancelled { throw CancellationError() }
        catch { throw APIError(message: "Nincs kapcsolat. Nézd meg az internetet, és próbáld újra.", code: 0) }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 500
        guard (200..<300).contains(code) else {
            let m = (try? JSONDecoder().decode(Failure.self, from: data))?.message
            throw APIError(message: m ?? "A szerver most nem válaszol. Próbáld újra.", code: code)
        }
        return data
    }

    func get<T: Decodable>(_ path: String, as: T.Type = T.self) async throws -> T { try Self.decode(await raw(path)) }
    func send<T: Decodable>(_ path: String, _ method: String = "POST", _ body: [String: Any] = [:], timeout: TimeInterval = 20, as: T.Type = T.self) async throws -> T {
        try Self.decode(await raw(path, method: method, body: body, timeout: timeout))
    }
    static func decode<T: Decodable>(_ d: Data) throws -> T {
        do { return try JSONDecoder().decode(T.self, from: d) }
        catch { throw APIError(message: "Hibás válasz érkezett a szervertől.", code: 500) }
    }
    static func escape(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.~")) ?? ""
    }

    // MARK: Belépés

    private struct Session: Decodable { var admin: Bool?; var csrf: String? }
    /// Be vagyunk-e lépve?
    func resume() async throws -> Bool {
        let s: Session = try await get("/session")
        csrf = s.csrf ?? ""
        return s.admin == true
    }
    func login(user: String, password: String, device: String) async throws {
        let s: Session = try await send("/login", "POST", ["user": user, "pass": password, "device": device])
        csrf = s.csrf ?? ""
    }
    func logout() async throws { try await raw("/logout", method: "POST"); csrf = "" }
    func changePassword(old: String, new: String) async throws { try await raw("/password", method: "POST", body: ["old": old, "new": new]) }

    // MARK: Naptár

    func configData() async throws -> Data { try await raw("/config") }
    func monthData(_ month: String) async throws -> Data {
        let first = Day(month + "-01"), next = first.adding(32), last = Day(next.month + "-01").adding(-1)
        return try await raw("/bookings?from=\(first.key)&to=\(last.key)", timeout: 30)
    }
    private struct Changes: Decodable { var now: Int }
    func version() async throws -> Int { let c: Changes = try await get("/changes?since=0"); return c.now }

    private struct One: Decodable { var booking: Booking }
    private struct Many: Decodable { var bookings: [Booking] }
    func create(_ body: [String: Any]) async throws -> Booking { let o: One = try await send("/bookings", "POST", body); return o.booking }
    func update(_ id: String, _ patch: [String: Any]) async throws -> Booking { let o: One = try await send("/bookings/" + Self.escape(id), "PATCH", patch); return o.booking }
    func delete(_ id: String) async throws { try await raw("/bookings/" + Self.escape(id), method: "DELETE") }
    func restore(_ id: String) async throws -> Booking { let o: One = try await send("/bookings/" + Self.escape(id) + "/restore"); return o.booking }
    private struct Maybe: Decodable { var booking: Booking? }
    /// Ráhagyás egy Reservio-foglalás után; 0 perc = nincs.
    func setExtra(_ id: String, minutes: Int) async throws -> Booking? {
        let m: Maybe = try await send("/bookings/" + Self.escape(id) + "/extra", "POST", ["minutes": minutes]); return m.booking
    }
    func search(_ q: String) async throws -> [Booking] { let m: Many = try await get("/search?q=" + Self.escape(q)); return m.bookings }

    func setClosed(_ d: Day, _ on: Bool) async throws { try await raw("/blocks", method: "POST", body: [on ? "add" : "remove": ["dates": [d.key]]]) }
    func unblock(_ d: Day, _ r: Range<Int>) async throws {
        let times = stride(from: r.lowerBound, to: r.upperBound, by: 15).map(Clock.text)
        try await raw("/blocks", method: "POST", body: ["remove": ["slots": [d.key: times]]])
    }
    /// A heti beosztás, és hogy egy nap munkaideje miből áll össze.
    func shifts(_ d: Day = .today) async throws -> ShiftData { try await get("/shifts?from=\(d.key)&to=\(d.key)") }
    func saveShift(_ barber: String, _ change: [String: Any]) async throws -> ShiftData {
        try await send("/shifts", "POST", change.merging(["barber": barber]) { a, _ in a })
    }

    // MARK: Egyéb

    struct Feed: Decodable, Sendable {
        var events: [FeedEvent]
        /// Foglalások, amelyeket a Reservio többszöri küldésre sem vett át.
        var unseen: [Booking]?
    }
    func feed() async throws -> Feed { try await get("/feed") }
    private struct Rules: Decodable { var rules: [ExtraRule] }
    func rules() async throws -> [ExtraRule] { let r: Rules = try await get("/extend"); return r.rules }
    func setRule(_ r: ExtraRule, minutes: Int) async throws -> [ExtraRule] {
        let x: Rules = try await send("/extend", "POST", ["barber": r.barber, "service": r.service, "minutes": minutes]); return x.rules
    }
    private struct Devices: Decodable { var devices: [AdminDevice] }
    func devices() async throws -> [AdminDevice] { let d: Devices = try await get("/devices"); return d.devices }
    func removeDevice(_ id: Int) async throws -> [AdminDevice] { let d: Devices = try await send("/devices/\(id)", "DELETE"); return d.devices }
    func syncStatus() async throws -> SyncStatus { try await get("/gcal") }
    private struct Synced: Decodable { var status: SyncStatus }
    func syncNow() async throws -> SyncStatus { let s: Synced = try await send("/gcal", "POST", [:], timeout: 60); return s.status }
}
