import BackgroundTasks
import UserNotifications

/// Értesítés szerver nélkül: a rendszer időnként felébreszti az appot, az pedig
/// megnézi, jött-e új foglalás vagy lemondás. Hogy mikor, azt az iPhone dönti el
/// (azonnali értesítést az Apple csak fizetős fejlesztői fiókkal enged).
enum Watcher {
    static let task = "hu.nextfade.admin.refresh"
    private static let key = "notifiedAt"

    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: task, using: nil) { t in
            schedule()
            let work = Task {
                await check()
                t.setTaskCompleted(success: !Task.isCancelled)
            }
            t.expirationHandler = { work.cancel() }
        }
    }
    static func schedule() {
        guard Prefs.load().notify else { return }
        let r = BGAppRefreshTaskRequest(identifier: task)
        r.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(r)
    }
    static func cancel() {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: task)
        UserDefaults.standard.removeObject(forKey: key)
    }
    /// Amit az appban már láttál, arról nem szól újra.
    static func remember(_ feed: [FeedEvent]) {
        if let at = feed.first?.at { UserDefaults.standard.set(at, forKey: key) }
    }
    static func enable() async -> Bool {
        let ok = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
        if ok { planExpiry() }
        return ok
    }

    static func check() async {
        let prefs = Prefs.load(), api = API()
        guard prefs.notify, let last = UserDefaults.standard.string(forKey: key), !last.isEmpty,
              (try? await api.resume()) == true, let feed = (try? await api.feed())?.events else { return }
        let fresh = feed.filter { $0.at > last && (prefs.me == nil || prefs.me == "both" || $0.booking.barber == prefs.me) }
        remember(feed)
        for e in fresh.prefix(5).reversed() { await post(title: e.isNew ? "Új foglalás" : "Lemondás", body: text(e.booking), id: e.id) }
        if fresh.count > 5 { await post(title: "Next Fade", body: "És még \(fresh.count - 5) változás", id: "more") }
    }
    // MARK: Lejárat

    static let expires: Date? = {
        if CommandLine.arguments.contains("-lejar") { return Now.date.addingTimeInterval(28 * 3600) }        // próbához
        guard let u = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"), let d = try? Data(contentsOf: u) else { return nil }
        return Expiry.date(in: d)
    }()
    /// Előző este szól, hogy ideje újratelepíteni. Minden indításkor az aktuális lejárathoz igazodik.
    static func planExpiry() {
        let id = "expiry", center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [id])
        guard let d = expires else { return }
        let wait = Expiry.remindAt(d).timeIntervalSinceNow
        guard wait > 60 else { return }
        let c = UNMutableNotificationContent()
        c.title = "Hamarosan lejár az app"; c.sound = .default
        c.body = "Eddig működik: \(Clock.text(Clock.now(d))), \(Day(date: d).short) Csatlakoztasd a géphez, és telepítsd újra."
        center.add(UNNotificationRequest(identifier: id, content: c, trigger: UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false)))
    }

    static func text(_ b: Booking) -> String { "\(b.name), \(b.day.long()) \(b.time) · \(b.serviceText) · \(b.barberName)" }

    static func post(title: String, body: String, id: String) async {
        let c = UNMutableNotificationContent()
        c.title = title; c.body = body; c.sound = .default
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: c, trigger: nil))
    }
}
