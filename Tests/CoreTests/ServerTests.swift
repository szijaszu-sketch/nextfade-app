#if os(Linux)
import XCTest
@testable import NextFadeCore

/// Az app szerverkapcsolata az igazi PHP-kóddal, HELYI próba-adatbázison.
/// Csak akkor fut, ha az NF_URL meg van adva, és az a saját gépre mutat.
final class ServerTests: XCTestCase {
    func testWholeFlow() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let u = env["NF_URL"], u.hasPrefix("http://127.0.0.1:") else { throw XCTSkip("nincs helyi próbaszerver") }
        let api = API(base: URL(string: u)!)
        let before = try await api.resume(); XCTAssertFalse(before)
        do { try await api.login(user: "teszt", password: "rossz", device: "t"); XCTFail() } catch let e as APIError { XCTAssertEqual(e.code, 401); XCTAssertFalse(e.message.isEmpty) }
        try await api.login(user: "teszt", password: env["NF_PASS"] ?? "", device: "Swift teszt")
        let inside = try await api.resume(); XCTAssertTrue(inside)

        let config: Config = try API.decode(try await api.configData())
        XCTAssertFalse(config.services.isEmpty)
        var day = Day.today.adding(30); while day.isWeekend { day = day.adding(1) }
        func load() async throws -> ScheduleBook {
            let p: MonthPayload = try API.decode(try await api.monthData(day.month))
            return ScheduleBook(config: config, months: [day.month: MonthData(p)])
        }
        var book = try await load()
        var d = Draft(day: day, barber: "krisztian", config: config)
        d.name = "Swift Őrs"; d.phone = "+36 00 111 2233"
        let free = book.freeStarts(day, barber: d.barber, length: d.duration); XCTAssertGreaterThan(free.count, 3)
        d.start = free[0]
        let made = try await api.create(d.payload()), again = try await api.create(d.payload())
        XCTAssertEqual(made.id, again.id, "kétszer elküldve is egy foglalás"); XCTAssertEqual(made.start, free[0]); XCTAssertEqual(made.duration, d.duration); XCTAssertEqual(made.price, d.price)
        book = try await load(); XCTAssertNotNil(book.clash(day, barber: d.barber, start: free[0], length: 15))
        var other = Draft(day: day, barber: "krisztian", start: free[0], config: config); other.name = "Ütköző"
        do { _ = try await api.create(other.payload()); XCTFail("ütközött volna") } catch let e as APIError { XCTAssertEqual(e.code, 409) }
        let to = book.freeStarts(day, barber: d.barber, length: d.duration, ignoring: made.id).last!
        let moved = try await api.update(made.id, ["date": day.key, "barber": d.barber, "time": Clock.text(to), "duration": d.duration, "notifyGuest": false]); XCTAssertEqual(moved.start, to)
        let done = try await api.update(made.id, ["status": "noshow", "notifyGuest": false]); XCTAssertEqual(done.status, .noshow)
        let found = try await api.search("Swift Őrs"); XCTAssertTrue(found.contains { $0.id == made.id })
        try await api.delete(made.id); let back = try await api.restore(made.id); XCTAssertEqual(back.id, made.id); try await api.delete(made.id)
        var pause = Draft(day: day, barber: "lilla", isBreak: true, config: config); pause.start = book.freeStarts(day, barber: "lilla", length: 30).last
        let br = try await api.create(pause.payload(on: day)); XCTAssertTrue(br.isBreak); try await api.delete(br.id)
        try await api.setClosed(day, true); book = try await load(); XCTAssertTrue(book.isClosed(day))
        try await api.setClosed(day, false); book = try await load(); XCTAssertFalse(book.isClosed(day))
        // műszak: hozzáadódik, és törlés után minden a régi
        let old = book.hours(day, "krisztian")
        let set = try await api.saveShift("krisztian", ["date": day.key, "open": "07:00", "close": "21:30"]); XCTAssertEqual(set.days[day.key]?["krisztian"]?.own, ["07:00", "21:30"])
        book = try await load(); XCTAssertEqual(book.hours(day, "krisztian"), 420..<1290)
        XCTAssertGreaterThanOrEqual(book.longest(day, barber: "krisztian", start: 420, wanted: 60), 60)
        _ = try await api.saveShift("krisztian", ["date": day.key, "reset": true]); book = try await load(); XCTAssertEqual(book.hours(day, "krisztian"), old)
        let shown = try await api.shifts(day); XCTAssertEqual(shown.week["lilla"]?.count, 7)
        let rules = try await api.rules()
        if let r = rules.first { let set = try await api.setRule(r, minutes: r.stepped(true)); XCTAssertEqual(set.first { $0.id == r.id }?.minutes, r.stepped(true)); _ = try await api.setRule(r, minutes: r.minutes) }
        do { _ = try await api.setExtra("RV-nincs", minutes: 15); XCTFail() } catch let e as APIError { XCTAssertEqual(e.code, 404) }
        _ = try await api.feed(); _ = try await api.syncStatus()
        let devices = try await api.devices(); XCTAssertEqual(devices.filter(\.current).count, 1)
        let v = try await api.version(); XCTAssertGreaterThan(v, 0)
        try await api.logout(); let after = try await api.resume(); XCTAssertFalse(after)
    }
}
#endif
