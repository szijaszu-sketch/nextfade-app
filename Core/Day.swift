import Foundation

/// Magyar naptár: minden dátum az üzlet idejében (Budapest) értendő, akkor is,
/// ha a telefon épp más időzónában van.
enum HU {
    static let zone = TimeZone(identifier: "Europe/Budapest")!
    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = zone
        c.firstWeekday = 2
        return c
    }()
    static let months = ["január", "február", "március", "április", "május", "június", "július", "augusztus", "szeptember", "október", "november", "december"]
    static let monthsShort = ["jan.", "febr.", "márc.", "ápr.", "máj.", "jún.", "júl.", "aug.", "szept.", "okt.", "nov.", "dec."]
    static let days = ["vasárnap", "hétfő", "kedd", "szerda", "csütörtök", "péntek", "szombat"]
    static let onDays = ["vasárnap", "hétfőn", "kedden", "szerdán", "csütörtökön", "pénteken", "szombaton"]
    static let daysShort = ["V", "H", "K", "Sze", "Cs", "P", "Szo"]
}

/// A pontos idő. A próbamód rögzíti, hogy a tesztek ne függjenek a napszaktól.
enum Now {
    nonisolated(unsafe) static var fixed: Date?
    static var date: Date { fixed ?? Date() }
}

/// Egy naptári nap, a szerver alakjában tárolva: „2026-12-25".
struct Day: Hashable, Comparable, Identifiable, Sendable {
    let key: String
    var id: String { key }

    init(_ key: String) { self.key = key }
    init(year: Int, month: Int, day: Int) {
        key = "\(year)-\(Clock.two(month))-\(Clock.two(day))"
    }
    init(date: Date) {
        let c = HU.calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: c.year ?? 2000, month: c.month ?? 1, day: c.day ?? 1)
    }

    static var today: Day { Day(date: Now.date) }
    static func < (a: Day, b: Day) -> Bool { a.key < b.key }

    var parts: (year: Int, month: Int, day: Int) {
        let p = key.split(separator: "-").compactMap { Int($0) }
        return p.count == 3 ? (p[0], p[1], p[2]) : (2000, 1, 1)
    }
    /// Dél: az óraátállítás napján sem csúszik át a szomszéd napra.
    var date: Date {
        let p = parts
        return HU.calendar.date(from: DateComponents(year: p.year, month: p.month, day: p.day, hour: 12)) ?? Date()
    }
    func adding(_ n: Int) -> Day { Day(date: HU.calendar.date(byAdding: .day, value: n, to: date) ?? date) }
    func distance(to other: Day) -> Int { HU.calendar.dateComponents([.day], from: date, to: other.date).day ?? 0 }

    /// 0 = vasárnap … 6 = szombat (így számol a szerver nyitvatartása is).
    var weekday: Int { HU.calendar.component(.weekday, from: date) - 1 }
    var isWeekend: Bool { weekday == 0 || weekday == 6 }
    var monday: Day { adding(-((weekday + 6) % 7)) }
    var month: String { String(key.prefix(7)) }

    /// „dec. 25."
    var short: String { "\(HU.monthsShort[parts.month - 1]) \(parts.day)." }
    /// „dec. 25.", más évben „2025. dec. 25."
    func shortWithYear(comparedTo d: Day = .today) -> String { parts.year == d.parts.year ? short : "\(parts.year). \(short)" }
    /// „Péntek, dec. 25."
    var title: String { HU.days[weekday].capitalizedFirst + ", " + short }
    /// „Ma, péntek, dec. 25."
    func long(today: Day = .today) -> String {
        let n = today.distance(to: self)
        let lead = n == 0 ? "Ma, " : n == 1 ? "Holnap, " : n == -1 ? "Tegnap, " : ""
        return lead + "\(HU.days[weekday]), \(short)"
    }
}

/// Napon belüli idő percben, és a kiírásuk.
enum Clock {
    static func two(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }
    static func minutes(_ s: String) -> Int {
        let p = s.split(separator: ":").compactMap { Int($0) }
        return p.count >= 2 ? p[0] * 60 + p[1] : 0
    }
    /// 570 → „09:30"
    static func text(_ m: Int) -> String { "\(two(m / 60)):\(two(m % 60))" }
    /// 570 → „9:30", 540 → „9"
    static func brief(_ m: Int) -> String { m % 60 == 0 ? "\(m / 60)" : "\(m / 60):\(two(m % 60))" }
    static func now(_ date: Date = Now.date) -> Int {
        let c = HU.calendar.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }
    static func length(_ m: Int) -> String {
        if m < 60 { return "\(m) perc" }
        return "\(m / 60) óra" + (m % 60 == 0 ? "" : " \(m % 60) perc")
    }
}

enum Money {
    /// 5500 → „5 500 Ft", nem törhető szóközzel.
    static func text(_ n: Int) -> String {
        var out = "", i = 0
        for ch in String(abs(n)).reversed() {
            if i > 0 && i % 3 == 0 { out.append("\u{00A0}") }
            out.append(ch); i += 1
        }
        return (n < 0 ? "-" : "") + String(out.reversed()) + "\u{00A0}Ft"
    }
}

enum Phone {
    static func digits(_ s: String) -> String { s.filter { $0.isASCII && $0.isNumber } }
    static func dialable(_ s: String) -> String { s.filter { $0 == "+" || ($0.isASCII && $0.isNumber) } }
    /// 06 30…, +36 30… és a szóközös alak ugyanaz: az utolsó 9 jegy dönt.
    static func same(_ a: String, _ b: String) -> Bool {
        let x = digits(a).suffix(9), y = digits(b).suffix(9)
        return x.count > 6 && x == y
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
