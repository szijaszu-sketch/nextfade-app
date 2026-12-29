import SwiftUI
import Observation

struct Prefs: Codable, Equatable {
    var me: String?              // borbély azonosítója, vagy „both"
    var filter = "all"
    var zoom = 1
    var showCancelled = false
    var notify = false

    /// Egy negyedóra magassága.
    var quarter: CGFloat { [18, 22, 28][min(2, max(0, zoom))] }

    static func load() -> Prefs {
        guard let d = UserDefaults.standard.data(forKey: "prefs"), let p = try? JSONDecoder().decode(Prefs.self, from: d) else { return Prefs() }
        return p
    }
    func save() { if let d = try? JSONEncoder().encode(self) { UserDefaults.standard.set(d, forKey: "prefs") } }
}

/// A letöltött adatok helyi másolata, hogy net nélkül is látszódjon a mai nap.
/// Zárolt telefonnál a rendszer titkosítva tartja, kilépéskor törlődik.
enum Cache {
    private static var dir: URL {
        let u = URL.applicationSupportDirectory.appending(path: "cache")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    static func write(_ d: Data, _ name: String) { try? d.write(to: dir.appending(path: name), options: [.atomic, .completeFileProtection]) }
    static func read(_ name: String) -> Data? { try? Data(contentsOf: dir.appending(path: name)) }
    static func clear() { try? FileManager.default.removeItem(at: dir) }
}

@MainActor @Observable
final class AppModel {
    enum Phase: Equatable { case starting, login, ready, failed(String) }
    enum Tab: Hashable { case calendar, search, feed, settings }

    private(set) var phase = Phase.starting
    var tab = Tab.calendar
    var day = Day.today
    var book: ScheduleBook?
    var online = true
    var feed: [FeedEvent] = []
    /// Az épp mentett foglalás, amíg a naptárban leérkezik.
    private(set) var landed: String?
    var seenAt = UserDefaults.standard.string(forKey: "seenAt") ?? ""
    var toast: Toast?
    var askWho = false
    /// Felvétel vagy áthelyezés közben: a naptárban látszó, mozgatható időpont.
    var placing: Draft?
    /// Nyitott lap alatt nem lapozunk el a másnapra.
    @ObservationIgnored var covered = false
    @ObservationIgnored private var shownToday = Day.today
    /// Foglalások, amelyeket a Reservio nem vett át.
    private(set) var unsynced: [Booking] = []
    var prefs = Prefs.load() { didSet { if prefs != oldValue { prefs.save() } } }

    let api: API
    private var version = 0
    private var loading: [String: Task<Void, Error>] = [:]

    init(api: API) { self.api = api }

    static func makeAPI() -> API {
        #if DEBUG
        let p = ProcessInfo.processInfo
        if p.arguments.contains("-demo") || p.environment["XCTestConfigurationFilePath"] != nil { return DemoServer.api() }
        #endif
        return API()
    }

    var config: Config? { book?.config }
    var barbers: [Barber] { config?.barbers ?? [] }
    var shown: [String] { prefs.filter == "all" ? barbers.map(\.id) : [prefs.filter] }
    var unseen: Int { seenAt.isEmpty ? 0 : feed.filter { $0.at > seenAt }.count }

    // MARK: Indulás, belépés

    func start() async {
        if phase != .ready { phase = .starting }
        if let d = Cache.read("config"), let c: Config = try? API.decode(d) {
            book = ScheduleBook(config: c)
            if let m = Cache.read("month"), let p: MonthPayload = try? API.decode(m), let any = p.bookings.first { book?.months[any.day.month] = MonthData(p) }
        }
        // Aki már belépett, annak azonnal a legutóbbi adatok látszanak, közben frissül.
        let known = book != nil && UserDefaults.standard.bool(forKey: "signedIn")
        if known { phase = .ready }
        do {
            guard try await api.resume() else { signedOut(); return }
            try await open()
        } catch let e as APIError where e.needsLogin { signedOut()
        } catch is CancellationError {
        } catch where known { online = false
        } catch { phase = .failed(error.localizedDescription) }
    }

    private func open() async throws {
        let d = try await api.configData()
        let c: Config = try API.decode(d)
        Cache.write(d, "config")
        if book == nil { book = ScheduleBook(config: c) } else { book?.config = c }
        if prefs.filter != "all", c.barber(prefs.filter) == nil { prefs.filter = "all" }
        UserDefaults.standard.set(true, forKey: "signedIn")
        online = true; phase = .ready
        if prefs.me == nil { askWho = true }
        try? await ensure(day)
        await loadFeed()
    }

    func login(_ user: String, _ password: String) async throws {
        try await api.login(user: user, password: password, device: "\(UIDevice.current.model) · Next Fade app")
        try await open()
    }

    func logout() async {
        do { try await api.logout() } catch { toast = Toast(text: error.localizedDescription); return }
        signedOut()
    }

    private func signedOut() {
        Cache.clear(); Watcher.cancel()
        UserDefaults.standard.removeObject(forKey: "signedIn")
        UserDefaults.standard.removeObject(forKey: "seenAt")
        book = nil; feed = []; unsynced = []; placing = nil; version = 0; seenAt = ""; tab = .calendar; day = .today
        phase = .login
    }

    /// Bármelyik kérés hibája itt fut át: lejárt belépésnél a belépő jön, net nélkül a jelzés.
    func note(_ error: Error) {
        guard let e = error as? APIError else { return }
        if e.needsLogin { signedOut() } else if e.isOffline { online = false }
    }
    func say(_ text: String, undo: (() -> Void)? = nil) {
        toast = Toast(text: text, actionLabel: undo == nil ? nil : "Visszavonás", action: undo)
    }
    /// Művelet futtatása; hiba esetén üzenet. Igaz, ha sikerült.
    @discardableResult
    func attempt(_ work: () async throws -> Void) async -> Bool {
        do { try await work(); online = true; return true }
        catch is CancellationError { return false }
        catch { note(error); say(error.localizedDescription); return false }
    }

    // MARK: Adatok

    private func loadMonth(_ m: String) async throws {
        if let t = loading[m] { return try await t.value }
        let t = Task { @MainActor in
            defer { loading[m] = nil }
            let d = try await api.monthData(m)
            let p: MonthPayload = try API.decode(d)
            book?.months[m] = MonthData(p)
            version = max(version, p.version)
            online = true
            if m == Day.today.month { Cache.write(d, "month") }
        }
        loading[m] = t
        try await t.value
    }

    /// A nap és a szomszédai hónapjai; ami hiányzik vagy elavult, letölti.
    func ensure(_ d: Day) async throws {
        let need = Set([d.adding(-1).month, d.month, d.adding(1).month]).filter { (book?.months[$0]?.version ?? -1) < version || book?.months[$0] == nil }
        do { for m in need.sorted(by: { a, _ in a == d.month }) { try await loadMonth(m) } }
        catch { note(error); throw error }
    }
    func ensure(month: String) async {
        guard book?.months[month] == nil || book!.months[month]!.version < version else { return }
        do { try await loadMonth(month) } catch { note(error) }
    }

    func resync() async {
        do { version = max(version, try await api.version()); online = true; try await ensure(day) } catch { note(error) }
    }
    func reload() async { await resync(); await loadFeed() }

    /// Amíg az app látszik, 20 másodpercenként megnézi, változott-e valami.
    func keepFresh() async {
        turnDay(back: true)
        while !Task.isCancelled {
            turnDay(back: false)
            if phase == .ready { await reloadIfChanged() }
            try? await Task.sleep(for: .seconds(20))
        }
    }
    /// Éjfél után ne a tegnapi nap maradjon nyitva, különben arra venne fel foglalást.
    private func turnDay(back: Bool) {
        let t = Day.today
        guard t != shownToday, placing == nil, !covered else { return }
        shownToday = t
        if back || day < t { day = t }
    }
    private func reloadIfChanged() async {
        do {
            let v = try await api.version()
            let back = !online
            online = true
            if v != version || back { version = v; try await ensure(day); await loadFeed() }
        } catch { note(error) }
    }

    func loadFeed() async {
        guard let f = try? await api.feed() else { return }
        feed = f.events; unsynced = f.unseen ?? []
        if seenAt.isEmpty { markSeen() }
        Watcher.remember(f.events)
    }
    func markSeen() {
        seenAt = feed.first?.at ?? ISO8601DateFormatter().string(from: Date())
        UserDefaults.standard.set(seenAt, forKey: "seenAt")
    }

    // MARK: Műveletek

    func show(_ d: Day) { day = d; tab = .calendar }

    /// Mentés után a kártya egy pillanatra megemelkedik, majd leérkezik a helyére.
    private func land(_ b: Booking) {
        Task {
            try? await Task.sleep(for: .milliseconds(320))      // a lap addigra lecsúszik róla
            landed = b.id
            try? await Task.sleep(for: .milliseconds(240))
            if landed == b.id { landed = nil }
        }
    }

    @discardableResult
    func save(_ id: String, _ patch: [String: Any]) async throws -> Booking {
        do {
            let b = try await api.update(id, patch)
            book?.put(b); land(b)
            Task { await resync() }
            return b
        } catch { note(error); throw error }
    }
    func create(_ body: [String: Any]) async throws {
        do { let b = try await api.create(body); book?.put(b); land(b); Task { await resync() } } catch { note(error); throw error }
    }
    func delete(_ b: Booking) async throws {
        do { try await api.delete(b.id) } catch { note(error); throw error }
        book?.remove(b.id)
        Task { await resync() }
        say("Törölve") { [weak self] in
            Task { await self?.attempt { if let r = try await self?.api.restore(b.id) { self?.book?.put(r); self?.say("Visszaállítva") } } }
        }
    }
    /// Ráhagyás a Reservio-foglalás után; visszavonható.
    @discardableResult
    func setExtra(_ b: Booking, _ minutes: Int, undoable: Bool = true) async -> Bool {
        let old = book?.extra(b) ?? 0
        return await attempt {
            if let x = try await api.setExtra(b.id, minutes: minutes) { book?.put(x) }
            Task { await resync() }
            say(minutes > 0 ? "Ráhagyás: \(minutes) perc" : "Nincs ráhagyás", undo: undoable ? { [weak self] in Task { await self?.setExtra(b, old, undoable: false) } } : nil)
        }
    }

    // MARK: Időpont helye a naptárban

    /// Plusz gomb (hely nélkül) vagy koppintás egy üres időre.
    func startPlacing(barber: String? = nil, at start: Int? = nil) {
        guard let config, let book else { return }
        let me = prefs.me ?? "both"
        let who = barber ?? (prefs.filter != "all" ? prefs.filter : me != "both" ? me : config.barbers.first?.id ?? "")
        var d = Draft(day: start == nil ? max(day, .today) : day, barber: who, start: start, config: config)
        if let start { d.start = book.fit(d.day, barber: who, start: start, length: d.duration) ?? start } else {
            for n in 0..<21 {
                let k = d.day.adding(n)
                if let m = book.firstFree(k, barber: who, length: d.duration) { d.day = k; d.start = m; break }
            }
            if d.start == nil { d.start = 600 }
        }
        place(d)
    }
    func place(_ d: Draft) {
        placing = d; tab = .calendar
        if prefs.filter != "all", prefs.filter != d.barber { prefs.filter = d.barber }
        if day != d.day { day = d.day }
    }
    func changePlacing(_ change: (inout Draft) -> Void) {
        guard var d = placing else { return }
        change(&d)
        if let s = d.start, let m = book?.fit(d.day, barber: d.barber, start: s, length: d.duration, ignoring: d.original?.id) { d.start = m }
        placing = d
    }
    /// Hossz állítása húzással vagy gombbal: a kezdés marad, és a következő foglalásnál megáll.
    func resizePlacing(to wanted: Int, telling: Bool = true) {
        guard var d = placing, let s = d.start, let book else { return }
        let n = book.longest(d.day, barber: d.barber, start: s, wanted: wanted, ignoring: d.original?.id)
        if telling, n < wanted, n <= d.duration { return say("Ennyi már nem fér be a következő foglalásig.") }
        guard n != d.duration else { return }
        d.set(duration: n); placing = d
    }
    func stepPlacing(forward: Bool) {
        guard let d = placing, let s = d.start else { return }
        if let m = book?.step(d.day, barber: d.barber, start: s, length: d.duration, forward: forward, ignoring: d.original?.id) { placing?.start = m }
    }

    /// Mentés: új foglalás, szünet vagy módosítás.
    @discardableResult
    func commit(_ d: Draft, mail: Bool? = nil) async throws -> Booking? {
        var result: Booking?
        if let o = d.original {
            var p = d.payload()
            if let mail { p["notifyGuest"] = mail }
            result = try await save(o.id, p)
            say(d.isMoved ? "Áthelyezve: \(d.day.long()) \(Clock.text(d.start ?? 0))" : "Mentve")
        } else if d.isBreak, d.repeats != .once {
            say(try await createBreaks(d))
        } else {
            try await create(d.payload())
            say("Felvéve: \(d.day.long()) \(Clock.text(d.start ?? 0))")
        }
        placing = nil
        if tab == .calendar { day = d.day }
        return result
    }

    func setClosed(_ d: Day, _ on: Bool) async {
        await attempt {
            try await api.setClosed(d, on)
            if on { book?.months[d.month]?.closedDays.insert(d.key) } else { book?.months[d.month]?.closedDays.remove(d.key) }
            say(on ? "A nap lezárva" : "A nap újra foglalható")
        }
        await resync()
    }

    /// Szünet több napra. A foglalt vagy szabad napokat kihagyja, és meg is mondja, melyeket.
    func createBreaks(_ draft: Draft) async throws -> String {
        var ok = 0, skipped: [Day] = []
        for d in draft.repeats.days(from: draft.day) {
            await ensure(month: d.month)
            guard let book, book.hours(d, draft.barber) != nil, !book.isClosed(d) else { skipped.append(d); continue }
            do { let b = try await api.create(draft.payload(on: d)); self.book?.put(b); ok += 1 }
            catch let e as APIError where e.code == 409 { skipped.append(d) }
            catch { note(error); throw error }
        }
        await resync()
        return "\(ok) szünet felvéve" + (skipped.isEmpty ? "" : ", kimaradt: " + skipped.map(\.short).joined(separator: ", "))
    }
}
