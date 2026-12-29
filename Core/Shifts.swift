import Foundation

/// Műszakok: a Reservio munkaidejéhez adódnak hozzá, sosem szűkítik. Az összeadást
/// a szerver végzi, itt csak a szerkesztő előnézete készül.
struct ShiftData: Decodable, Sendable {
    /// borbély → a hét napjai vasárnaptól, [kezdés, végzés] vagy nil.
    var week: [String: [[String]?]]
    /// nap → borbély → miből áll össze.
    var days: [String: [String: ShiftDay]]
}

struct ShiftDay: Decodable, Sendable, Equatable {
    /// A Reservio szerint.
    var base: [String]?
    /// Az érvényes műszak: a napra szóló, ennek híján a heti.
    var own: [String]?
    /// Erre a napra külön be van állítva.
    var only: Bool
}

enum Shifts {
    /// A szerver ezen belül enged műszakot.
    static let limits = 300..<1380

    static func range(_ h: [String]?) -> Range<Int>? {
        guard let h, h.count == 2 else { return nil }
        let a = Clock.minutes(h[0]), b = Clock.minutes(h[1]) == 0 ? 1440 : Clock.minutes(h[1])
        return a < b ? a..<b : nil
    }
    static func text(_ r: Range<Int>) -> String { "\(r.lowerBound / 60):\(Clock.two(r.lowerBound % 60))–\(r.upperBound / 60):\(Clock.two(r.upperBound % 60))" }

    /// Ami végül foglalható: a kettő együtt, vagy két külön rész, ha nem érnek össze.
    static func total(base: Range<Int>?, own: Range<Int>?) -> [Range<Int>] {
        guard let a = base, let b = own else { return [base, own].compactMap { $0 } }
        if a.lowerBound > b.upperBound || b.lowerBound > a.upperBound { return [a, b].sorted { $0.lowerBound < $1.lowerBound } }
        return [min(a.lowerBound, b.lowerBound)..<max(a.upperBound, b.upperBound)]
    }

    /// „H–P 8:00–19:00, Szo 9:00–14:00"
    static func summary(_ week: [[String]?]) -> String {
        let order = [1, 2, 3, 4, 5, 6, 0].filter { week.indices.contains($0) }
        var out: [String] = [], i = 0
        while i < order.count {
            guard let h = range(week[order[i]]) else { i += 1; continue }
            var j = i
            while j + 1 < order.count, range(week[order[j + 1]]) == h { j += 1 }
            out.append(HU.daysShort[order[i]] + (j > i ? "–" + HU.daysShort[order[j]] : "") + " " + text(h))
            i = j + 1
        }
        return out.isEmpty ? "Nincs beállítva, a Reservio szerint" : out.joined(separator: ", ")
    }
}
