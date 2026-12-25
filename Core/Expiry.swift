import Foundation

/// Az ingyenes aláírás 7 napig él. A telepítéskor az appba kerülő igazolásból
/// olvassuk ki, meddig indul el az app, hogy időben szólhassunk.
enum Expiry {
    static func date(in profile: Data) -> Date? {
        guard let a = profile.range(of: Data("<?xml".utf8)), let z = profile.range(of: Data("</plist>".utf8), in: a.lowerBound..<profile.endIndex),
              let p = try? PropertyListSerialization.propertyList(from: Data(profile[a.lowerBound..<z.upperBound]), format: nil) as? [String: Any] else { return nil }
        return p["ExpirationDate"] as? Date
    }
    /// „Holnap, péntek, dec. 25., 14:05"
    static func text(_ d: Date, today: Day = .today) -> String { "\(Day(date: d).long(today: today)), \(Clock.text(Clock.now(d)))" }
    /// Két napon belül már látszik a naptár fölött is.
    static func isNear(_ d: Date, now: Date = Now.date) -> Bool { d.timeIntervalSince(now) < 48 * 3600 }
    /// Mikor szóljon: a lejárat előtti napon 18 órakor, de legkésőbb 3 órával előtte.
    static func remindAt(_ d: Date) -> Date {
        let eve = Day(date: d).adding(-1).date.addingTimeInterval(6 * 3600)
        return min(eve, d.addingTimeInterval(-3 * 3600))
    }
}
