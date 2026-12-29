#if DEBUG
import Foundation

/// Próbaszerver kitalált adatokkal, csak a fejlesztői változatban: a tesztek és a
/// képernyőképek ezzel futnak, az éles rendszerhez nem nyúlnak.
final class DemoServer: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) private static var bookings: [[String: Any]] = []
    nonisolated(unsafe) private static var closed: Set<String> = []
    nonisolated(unsafe) private static var version = 1
    nonisolated(unsafe) private static var signedIn = true
    private static let lock = NSLock()

    static func api() -> API {
        let args = ProcessInfo.processInfo.arguments
        Now.fixed = Day("2026-12-08").date.addingTimeInterval(-8400)       // kedd, 9:40
        UserDefaults.standard.removePersistentDomain(forName: Bundle.main.bundleIdentifier ?? "")
        Cache.clear()
        signedIn = !args.contains("-login")
        var p = Prefs()
        if !args.contains("-login") { p.me = "both" }
        p.save()
        seed()
        let c = URLSessionConfiguration.ephemeral
        c.protocolClasses = [DemoServer.self]
        return API(base: URL(string: "https://demo.invalid")!, configuration: c)
    }

    private static let services: [(id: String, name: String, price: Int, lilla: Int, krisztian: Int, skip: Bool)] = [
        ("haircut", "Hajvágás", 5000, 45, 30, false), ("skinfade", "Skin fade", 6000, 60, 45, false), ("beard", "Szakállvágás", 3000, 30, 30, true),
    ]
    private static func seed() {
        bookings = []
        let names = ["Minta Áron", "Próba Bence", "Teszt Csaba", "Példa Dávid", "Minta Ervin", "Próba Ferenc", "Teszt Gergő", "Példa Hunor", "Minta Őrs", "Próba Zsombor"]
        var n = 0
        for offset in -7...20 {
            let d = Day.today.adding(offset)
            if d.weekday == 0 && offset != 0 { continue }
            for (who, times) in [("lilla", [540, 600, 690, 840, 930]), ("krisztian", [570, 615, 780, 870, 990])] {
                for (i, t) in times.enumerated() where offset == 0 || (n + i) % 3 != 0 {
                    let s = services[(n + i) % 3]
                    add(["date": d.key, "time": Clock.text(t), "barber": who, "serviceId": s.id, "duration": who == "lilla" ? s.lilla : s.krisztian, "price": s.price,
                         "name": names[n % names.count], "phone": "+36 00 000 00\(Clock.two(n % names.count))", "email": n % 2 == 0 ? "vendeg\(n % names.count)@example.com" : "",
                         "note": n % 7 == 0 ? "Oldalt rövidebbre" : "", "id": n % 4 == 0 ? "RV-\(n)" : "NF-\(n)", "source": n % 4 == 0 ? "reservio" : "online", "locked": n % 4 == 0])
                    if n % 8 == 0 { extra("\(n)", 15) }
                    n += 1
                }
                add(["date": d.key, "time": "12:30", "barber": who, "serviceId": "break", "duration": 30, "name": "Szünet", "price": 0])
            }
        }
    }
    @discardableResult private static func add(_ v: [String: Any]) -> [String: Any] {
        var b: [String: Any] = ["id": "NF-DEMO\(bookings.count + 1)", "beard": false, "phone": "", "email": "", "note": "", "status": "confirmed", "source": "admin", "locked": false]
        b.merge(v) { _, x in x }
        let who = b["barber"] as? String ?? "", s = services.first { $0.id == b["serviceId"] as? String }
        b["barberName"] = who == "lilla" ? "Lilla" : "Krisztián"
        b["serviceName"] = s?.name ?? "Szünet"
        bookings.append(b); version += 1
        return b
    }

    @discardableResult private static func extra(_ rid: String, _ minutes: Int) -> [String: Any]? {
        guard let b = bookings.first(where: { $0["id"] as? String == "RV-" + rid }) else { return nil }
        let was = bookings.contains { $0["id"] as? String == "RX-" + rid }
        bookings.removeAll { $0["id"] as? String == "RX-" + rid }
        guard minutes > 0 || was else { return nil }
        let end = Clock.minutes(b["time"] as! String) + (b["duration"] as! Int)
        return add(["id": "RX-" + rid, "date": b["date"]!, "time": Clock.text(end), "duration": max(5, minutes), "barber": b["barber"]!, "serviceId": "extra",
                    "name": "Ráhagyás", "price": 0, "source": "reservio", "locked": true, "status": minutes > 0 ? "confirmed" : "cancelled"])
    }
    nonisolated(unsafe) private static var rule = 45

    // Műszakok: a „Reservio" itt mindig 9–18, vasárnap zárva
    private static let people = ["lilla", "krisztian"]
    nonisolated(unsafe) private static var weekly: [String: [Int: [String]]] = [:]
    nonisolated(unsafe) private static var only: [String: [String]] = [:]
    private static func base(_ d: Day) -> Any { d.weekday == 0 && d != .today ? NSNull() : ["09:00", "18:00"] }
    private static func own(_ d: Day, _ who: String) -> [String]? { only[d.key + who] ?? weekly[who]?[d.weekday] }
    private static func schedule(_ from: String, _ to: String) -> [String: Any] {
        var out: [String: Any] = [:], d = Day(from)
        while d.key <= to {
            var l: [String: Any] = [:]
            for w in people {
                guard let o = Shifts.range(own(d, w)) else { continue }
                let b = Shifts.range(base(d) as? [String]) ?? o
                l[w] = ["closed": false, "open": Clock.text(min(o.lowerBound, b.lowerBound)), "close": Clock.text(max(o.upperBound, b.upperBound))]
            }
            if !l.isEmpty { out[d.key] = l }
            d = d.adding(1)
        }
        return out
    }

    // MARK: URLProtocol
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for r: URLRequest) -> URLRequest { r }
    override func stopLoading() {}
    override func startLoading() {
        let (code, json) = Self.lock.withLock { Self.answer(request, Self.body(request)) }
        let data = (try? JSONSerialization.data(withJSONObject: json)) ?? Data()
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    private static func body(_ r: URLRequest) -> [String: Any] {
        var d = r.httpBody ?? Data()
        if let s = r.httpBodyStream {
            s.open(); defer { s.close() }
            var buf = [UInt8](repeating: 0, count: 4096)
            while true { let n = s.read(&buf, maxLength: buf.count); if n <= 0 { break }; d.append(buf, count: n) }
        }
        return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] ?? [:]
    }
    private static func answer(_ r: URLRequest, _ body: [String: Any]) -> (Int, Any) {
        let url = URLComponents(url: r.url!, resolvingAgainstBaseURL: false)!
        let parts = url.path.split(separator: "/").map(String.init)
        let method = r.value(forHTTPHeaderField: "X-HTTP-Method-Override") ?? r.httpMethod ?? "GET"
        func q(_ n: String) -> String { url.queryItems?.first { $0.name == n }?.value ?? "" }
        switch (parts.dropFirst().first ?? "", method) {
        case ("session", _): return (200, ["admin": signedIn, "csrf": "demo", "user": "demo"])
        case ("login", _):
            guard body["pass"] as? String == "demo" else { return (401, ["message": "Hibás felhasználónév vagy jelszó."]) }
            signedIn = true; return (200, ["ok": true, "csrf": "demo"])
        case ("logout", _): signedIn = false; return (200, ["ok": true])
        case ("config", _):
            return (200, ["services": services.map { ["id": $0.id, "name": $0.name, "price": $0.price, "durations": ["lilla": $0.lilla, "krisztian": $0.krisztian], "skipBeard": $0.skip] as [String: Any] },
                          "barbers": [["id": "lilla", "name": "Lilla", "slotStep": 15], ["id": "krisztian", "name": "Krisztián", "slotStep": 15]],
                          "beard": ["price": 500, "duration": 30], "openingHours": Array(repeating: [9, 18], count: 7)] as [String: Any])
        case ("changes", _): return (200, ["changed": true, "now": version])
        case ("bookings", "GET"):
            let l = bookings.filter { let d = $0["date"] as! String; return d >= q("from") && d <= q("to") }
            return (200, ["bookings": l, "blocked": ["dates": Array(closed), "slots": [String: Any]()] as [String: Any], "schedule": schedule(q("from"), q("to")), "version": version] as [String: Any])
        case ("bookings", "POST") where parts.count == 2: return (201, ["booking": add(body)])
        case ("bookings", "POST") where parts.last == "extra":
            let x = extra(String(parts[2].dropFirst(3)), body["minutes"] as? Int ?? 0)
            return (200, ["booking": x ?? NSNull()] as [String: Any])
        case ("extend", _):
            if let m = body["minutes"] as? Int { rule = m }
            return (200, ["rules": [["barber": "lilla", "barberName": "Lilla", "service": "Hajvágás", "minutes": rule] as [String: Any]]])
        case ("bookings", "PATCH"):
            guard let i = bookings.firstIndex(where: { $0["id"] as? String == parts[2] }) else { return (404, ["message": "Nincs ilyen foglalás."]) }
            bookings[i].merge(body) { _, x in x }
            bookings[i]["barberName"] = bookings[i]["barber"] as? String == "lilla" ? "Lilla" : "Krisztián"
            version += 1; return (200, ["booking": bookings[i]])
        case ("bookings", "DELETE"): bookings.removeAll { $0["id"] as? String == parts[2] }; version += 1; return (200, [String: Any]())
        case ("shifts", _):
            if method == "POST", let who = body["barber"] as? String {
                let h = (body["open"] as? String).flatMap { o in (body["close"] as? String).map { [o, $0] } }
                let day = (body["date"] as? String).map { Day($0) }
                if let d = day, body["weekly"] as? Bool != true { only[d.key + who] = h } else if let i = day?.weekday ?? body["dow"] as? Int { weekly[who, default: [:]][i] = h }
                version += 1
            }
            let d = Day((body["date"] as? String) ?? (q("from").isEmpty ? Day.today.key : q("from")))
            return (200, ["week": Dictionary(uniqueKeysWithValues: people.map { w in (w, (0..<7).map { weekly[w]?[$0] as Any? ?? NSNull() }) }),
                          "days": [d.key: Dictionary(uniqueKeysWithValues: people.map { w in (w, ["base": base(d), "own": own(d, w) as Any? ?? NSNull(), "only": only[d.key + w] != nil] as [String: Any]) })]] as [String: Any])
        case ("blocks", _):
            for d in (body["add"] as? [String: Any])?["dates"] as? [String] ?? [] { closed.insert(d) }
            for d in (body["remove"] as? [String: Any])?["dates"] as? [String] ?? [] { closed.remove(d) }
            version += 1; return (200, ["ok": true])
        case ("search", _):
            let t = q("q").lowercased()
            return (200, ["bookings": bookings.filter { ($0["name"] as! String).lowercased().contains(t) || Phone.digits($0["phone"] as! String).contains(t) }])
        case ("feed", _):
            let f = ISO8601DateFormatter()
            return (200, ["events": bookings.filter { !["break", "extra"].contains($0["serviceId"] as? String) }.suffix(9).enumerated().map { i, b in
                ["kind": i == 3 ? "cancelled" : "new", "at": f.string(from: Now.date.addingTimeInterval(Double(-i) * 9000 - 600)), "booking": b] as [String: Any] }])
        case ("devices", _): return (200, ["devices": [["id": 1, "label": "iPhone · Next Fade app", "lastSeen": "", "current": true] as [String: Any]]])
        case ("gcal", "GET"): return (200, ["connected": true])
        case ("gcal", _): return (200, ["status": ["connected": true]])
        default: return (404, ["message": "Ilyen nincs a próbaszerveren."])
        }
    }
}
#endif
