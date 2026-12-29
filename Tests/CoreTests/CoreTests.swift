import XCTest
#if canImport(NextFadeCore)
@testable import NextFadeCore
#else
@testable import NextFade
#endif

final class CoreTests: XCTestCase {
    static let configJSON = #"{"services":[{"id":"haircut","name":"Hajvágás","price":5000,"durations":{"lilla":45,"krisztian":30},"skipBeard":false},{"id":"beard","name":"Szakáll","price":3000,"durations":{"lilla":30,"krisztian":30},"skipBeard":true}],"barbers":[{"id":"lilla","name":"Lilla","slotStep":15,"minGap":0},{"id":"krisztian","name":"Krisztián","slotStep":30,"minGap":0}],"beard":{"price":500,"duration":30},"openingHours":[null,[9,18],[9,18],[9,18],[9,18],[9,18],[9,13.5]],"x":1}"#
    // 2026-12-14 hétfő
    let mon = Day("2026-12-14"), past = Day("2026-12-01")
    var c: Config { try! API.decode(Data(Self.configJSON.utf8)) }

    func booking(_ id: String, _ time: String, _ len: Int, _ barber: String = "lilla", status: String = "confirmed", date: String = "2026-12-14") -> String {
        #"{"id":"\#(id)","date":"\#(date)","time":"\#(time)","duration":\#(len),"barber":"\#(barber)","barberName":"X","serviceId":"haircut","serviceName":"Hajvágás","beard":false,"name":"\#(id)","phone":null,"email":"","note":null,"price":5000,"status":"\#(status)","source":"admin","locked":false}"#
    }
    func book(_ l: [String], blocked: String = #"{"dates":[],"slots":{}}"#, schedule: String = "{}") -> ScheduleBook {
        let p: MonthPayload = try! API.decode(Data(#"{"bookings":[\#(l.joined(separator: ","))],"blocked":\#(blocked),"schedule":\#(schedule),"version":7}"#.utf8))
        return ScheduleBook(config: c, months: ["2026-12": MonthData(p)])
    }

    func testDays() {
        XCTAssertEqual(mon.weekday, 1); XCTAssertEqual(mon.monday, mon); XCTAssertEqual(Day("2026-12-20").monday, mon)
        XCTAssertEqual(Day("2026-12-31").adding(1).key, "2027-01-01")
        XCTAssertEqual(Day("2026-03-28").adding(1).adding(1).key, "2026-03-30")      // óraátállítás
        XCTAssertEqual(Day("2026-10-24").distance(to: Day("2026-10-26")), 2)
        XCTAssertEqual(Day("2026-12-25").long(today: Day("2026-12-24")), "Holnap, péntek, dec. 25.")
        XCTAssertEqual(Day("2028-02-01").adding(32).month, "2028-03")
        for m in 1...12 { let f = Day(year: 2026, month: m, day: 1); XCTAssertEqual(f.adding(32).month, m == 12 ? "2027-01" : "2026-\(Clock.two(m + 1))") }
    }
    func testTexts() {
        XCTAssertEqual(Clock.text(570), "09:30"); XCTAssertEqual(Clock.minutes("24:00"), 1440); XCTAssertEqual(Clock.length(90), "1 óra 30 perc")
        XCTAssertEqual(Money.text(1234567), "1\u{A0}234\u{A0}567\u{A0}Ft"); XCTAssertEqual(Money.text(500), "500\u{A0}Ft")
        XCTAssertTrue(Phone.same("06 30 123 4567", "+36301234567")); XCTAssertFalse(Phone.same("", ""))
        XCTAssertEqual(API.escape("ő &+"), "%C5%91%20%26%2B")
    }
    func testHours() {
        let b = book([], schedule: #"{"2026-12-14":{"lilla":{"closed":false,"open":"10:00","close":"00:00"},"krisztian":{"closed":true,"open":null,"close":null}}}"#)
        XCTAssertEqual(b.hours(mon, "lilla"), 600..<1440); XCTAssertNil(b.hours(mon, "krisztian"))
        XCTAssertNil(b.hours(Day("2026-12-13"), "lilla")); XCTAssertEqual(b.hours(Day("2026-12-19"), "lilla"), 540..<810)
    }
    func testClash() {
        let b = book([booking("a", "10:00", 45), booking("x", "12:00", 60, status: "cancelled")], blocked: #"{"dates":[],"slots":{"2026-12-14":["15:00","15:15","16:00"]}}"#)
        XCTAssertNotNil(b.clash(mon, barber: "lilla", start: 630, length: 30))
        XCTAssertNil(b.clash(mon, barber: "lilla", start: 645, length: 30)); XCTAssertNil(b.clash(mon, barber: "lilla", start: 555, length: 45))
        XCTAssertNil(b.clash(mon, barber: "lilla", start: 600, length: 45, ignoring: "a")); XCTAssertNil(b.clash(mon, barber: "krisztian", start: 600, length: 45))
        XCTAssertNil(b.clash(mon, barber: "lilla", start: 720, length: 60)); XCTAssertNotNil(b.clash(mon, barber: "krisztian", start: 890, length: 15))
        XCTAssertEqual(b.blockedRanges(mon), [900..<930, 960..<975])
    }
    func testFreeStarts() {
        let b = book([booking("a", "10:00", 45), booking("k", "09:30", 30, "krisztian")])
        let l = b.freeStarts(mon, barber: "lilla", length: 45, today: past)
        XCTAssertEqual(l.prefix(3), [540, 555, 645]); XCTAssertEqual(l.last, 1035)
        XCTAssertEqual(b.freeStarts(mon, barber: "krisztian", length: 30, today: past).prefix(3), [540, 600, 630])
        XCTAssertEqual(b.freeStarts(mon, barber: "lilla", length: 45, today: mon, now: 1000), [1005, 1020, 1035])
        XCTAssertTrue(b.freeStarts(mon, barber: "lilla", length: 45, today: mon.adding(1)).isEmpty)
        XCTAssertTrue(book([], blocked: #"{"dates":["2026-12-14"],"slots":{}}"#).freeStarts(mon, barber: "lilla", length: 45, today: past).isEmpty)
    }
    func testLayout() {
        let b = book([booking("a", "10:00", 60, status: "noshow"), booking("b", "10:00", 30), booking("c", "10:30", 30), booking("d", "11:00", 30)])
        let p = Dictionary(uniqueKeysWithValues: ScheduleBook.layout(b.bookings(mon)).map { ($0.id, [$0.lane, $0.lanes]) })
        XCTAssertEqual(p, ["a": [0, 2], "b": [1, 2], "c": [1, 2], "d": [0, 1]])
    }
    func testPutMoveRemove() {
        var b = book([booking("a", "10:00", 45), booking("b", "09:00", 30)])
        var x = b.find("a")!; x.date = "2026-12-15"; b.put(x)
        XCTAssertEqual(b.bookings(mon).map(\.id), ["b"]); XCTAssertEqual(b.bookings(mon.adding(1)).map(\.id), ["a"])
        b.remove("a"); XCTAssertNil(b.find("a"))
        XCTAssertEqual(b.load(mon, barbers: ["lilla"])!, 30.0 / 540, accuracy: 0.0001); XCTAssertNil(b.load(Day("2026-12-13"), barbers: ["lilla"]))
    }
    func testDraft() {
        var d = Draft(day: mon, barber: "lilla", config: c)
        XCTAssertEqual([d.duration, d.price], [45, 5000]); d.set(beard: true, c); XCTAssertEqual([d.duration, d.price], [75, 5500])
        d.set(barber: "krisztian", c); XCTAssertEqual(d.duration, 60)
        d.set(duration: 90); d.set(barber: "lilla", c); XCTAssertEqual(d.duration, 90)
        d.choose(service: "beard", c); XCTAssertFalse(d.beard); XCTAssertEqual([d.duration, d.price], [30, 3000])
        XCTAssertEqual(d.problem, "Írd be a vendég nevét."); d.name = "Teszt"; XCTAssertEqual(d.problem, "Válassz kezdési időpontot."); d.start = 600; XCTAssertNil(d.problem)
        XCTAssertEqual(d.payload()["time"] as? String, "10:00"); XCTAssertEqual((d.payload()["clientRef"] as? String)?.count, 27)
        let b = book([booking("a", "10:00", 45)])
        XCTAssertEqual(d.warning(b, today: past), "Ekkor már foglalt: 10:00 a"); d.start = 480; XCTAssertEqual(d.warning(b, today: past), "Munkaidőn kívül van. Így is felveheted.")
        d.start = 720; XCTAssertNil(d.warning(b, today: past)); XCTAssertEqual(d.warning(b, today: mon, now: 800), "Ez az időpont már elmúlt. Így is felveheted.")
        d.set(isBreak: true, c); XCTAssertEqual([d.duration, d.price], [30, 0]); XCTAssertEqual(d.name, "Szünet")
        let e = Draft(b.find("a")!, config: c); XCTAssertFalse(e.isMoved); XCTAssertNil(e.payload()["clientRef"])
    }
    func testPlacing() {
        let b = book([booking("RV-a", "10:00", 45), booking("b", "11:15", 30)])
        XCTAssertEqual(b.firstFree(mon, barber: "lilla", length: 45, today: past), 540)
        XCTAssertEqual(b.firstFree(mon, barber: "lilla", length: 45, today: mon, now: 601), 705)
        XCTAssertNil(b.firstFree(Day("2026-12-13"), barber: "lilla", length: 45, today: past)); XCTAssertNil(b.firstFree(mon, barber: "lilla", length: 45, today: mon.adding(1)))
        XCTAssertEqual(b.fit(mon, barber: "lilla", start: 645, length: 30), 645); XCTAssertEqual(b.fit(mon, barber: "lilla", start: 570, length: 45), 555)
        XCTAssertEqual(b.fit(mon, barber: "lilla", start: 600, length: 45, ignoring: "RV-a"), 600); XCTAssertNil(b.fit(mon, barber: "lilla", start: 640, length: 300))
        XCTAssertEqual(b.step(mon, barber: "lilla", start: 555, length: 45, forward: true), 705); XCTAssertEqual(b.step(mon, barber: "lilla", start: 705, length: 45, forward: false), 555)
        XCTAssertEqual(b.step(mon, barber: "lilla", start: 547, length: 15, forward: true), 555); XCTAssertEqual(b.step(mon, barber: "lilla", start: 547, length: 15, forward: false), 540)
        XCTAssertNil(b.step(mon, barber: "lilla", start: 0, length: 30, forward: false))
    }
    func testExtra() {
        let b = book([booking("RV-1", "10:00", 30), booking("RX-1", "10:30", 15), booking("RV-2", "12:00", 30), booking("RX-2", "12:30", 15, status: "cancelled")])
        XCTAssertEqual(["RV-1", "RX-1", "RV-2"].map { b.extra(b.find($0)!) }, [15, 15, 0])
        let r = ExtraRule(barber: "lilla", barberName: "Lilla", service: "Hajvágás", minutes: 45)
        XCTAssertEqual([r.stepped(false), r.stepped(true)], [0, 60])
    }
    func testRepeats() {
        XCTAssertEqual(Repeat.week1.days(from: Day("2026-12-17")).map(\.key), ["2026-12-17", "2026-12-18", "2026-12-21", "2026-12-22", "2026-12-23"])
        XCTAssertEqual(Repeat.weekly4.days(from: mon).last?.key, "2027-01-04"); XCTAssertEqual(Repeat.once.days(from: mon), [mon])
    }
    func testClosedDayAndClashBlockSaving() {
        var d = Draft(day: mon, barber: "lilla", start: 600, config: c)
        let shut = book([], blocked: #"{"dates":["2026-12-14"],"slots":{}}"#), busy = book([booking("A", "10:00", 45)])
        XCTAssertTrue(d.isBlocked(shut)); XCTAssertEqual(d.warning(shut, today: past, now: 0), "Ez a nap le van zárva. Előbb nyisd meg.")
        XCTAssertTrue(d.isBlocked(busy)); XCTAssertFalse(d.isBlocked(book([])))
        d.start = 1200; XCTAssertFalse(d.isBlocked(busy)); XCTAssertNotNil(d.warning(busy, today: past, now: 0))       // munkaidőn kívül: szól, de menthető
        d.start = 600; d.repeats = .week1; XCTAssertFalse(d.isBlocked(busy))
    }
    func testExpiry() {
        let xml = #"<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>ExpirationDate</key><date>2026-12-31T13:05:00Z</date></dict></plist>"#
        let d = Expiry.date(in: Data([0x30, 0x82, 0xFF]) + Data(xml.utf8) + Data([0, 1, 2]))
        XCTAssertNotNil(d); XCTAssertNil(Expiry.date(in: Data([1, 2, 3])))
        guard let d else { return }
        XCTAssertEqual(Expiry.text(d, today: Day("2026-12-30")), "Holnap, csütörtök, dec. 31., 14:05")
        XCTAssertTrue(Expiry.isNear(d, now: d.addingTimeInterval(-47 * 3600))); XCTAssertFalse(Expiry.isNear(d, now: d.addingTimeInterval(-49 * 3600)))
        let r = Expiry.remindAt(d); XCTAssertEqual(Day(date: r).key, "2026-12-30"); XCTAssertEqual(Clock.now(r), 18 * 60)
    }

    func testShifts() throws {
        XCTAssertEqual(Shifts.total(base: 600..<1080, own: 480..<1200), [480..<1200])
        XCTAssertEqual(Shifts.total(base: 600..<1080, own: 660..<720), [600..<1080], "nem szűkít")
        XCTAssertEqual(Shifts.total(base: nil, own: 540..<840), [540..<840]); XCTAssertEqual(Shifts.total(base: 600..<840, own: nil), [600..<840])
        XCTAssertEqual(Shifts.total(base: 600..<840, own: 960..<1200), [600..<840, 960..<1200])
        XCTAssertEqual(Shifts.summary([nil, ["08:00", "19:00"], ["08:00", "19:00"], ["08:00", "19:00"], nil, nil, ["09:00", "14:00"]]), "H–Sze 8:00–19:00, Szo 9:00–14:00")
        XCTAssertEqual(Shifts.summary(Array(repeating: nil, count: 7)), "Nincs beállítva, a Reservio szerint")
        let d: ShiftData = try API.decode(Data(#"{"week":{"lilla":[null,["10:00","18:00"],null,null,null,null,null]},"days":{"2026-12-29":{"lilla":{"base":null,"own":["10:00","18:00"],"only":false}}}}"#.utf8))
        XCTAssertEqual(d.days["2026-12-29"]?["lilla"]?.own, ["10:00", "18:00"]); XCTAssertNil(d.week["lilla"]?[0])
    }
}
