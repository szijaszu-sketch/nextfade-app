import XCTest

/// Végigjárja a képernyőket kitalált adatokkal, és mindegyikről képet készít.
final class ScreenTests: XCTestCase {
    private var app: XCUIApplication!
    override func setUp() { continueAfterFailure = false }

    private func launch(_ extra: String...) {
        app = XCUIApplication()
        app.launchArguments = ["-demo"] + extra
        app.launch()
    }
    private func shot(_ name: String) {
        Thread.sleep(forTimeInterval: 0.7)
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }
    @discardableResult private func see(_ e: XCUIElement, _ file: StaticString = #filePath, _ line: UInt = #line) -> XCUIElement {
        XCTAssertTrue(e.waitForExistence(timeout: 12), "Nem látszik: \(e)", file: file, line: line); return e
    }
    private func text(_ part: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch }
    private func card() -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label MATCHES %@", "^\\d\\d:\\d\\d, (Minta|Próba|Teszt|Példa).*")).firstMatch }

    func testCalendar() {
        launch(); see(card()); shot("01-naptar")
        app.swipeLeft(); see(app.buttons["Ma"]); shot("02-kovetkezo-nap")
        app.buttons["Ma"].tap(); app.buttons["Lilla"].firstMatch.tap(); shot("03-csak-lilla")
        app.buttons["A nap beállításai"].tap(); see(text("Zárva ezen a napon")); shot("04-nap-beallitasai")
    }
    func testBooking() {
        launch(); see(card()).tap(); see(text("Időtartam")); shot("05-foglalas")
    }
    func testNewBooking() {
        launch(); see(app.buttons["Új foglalás"]).tap()
        let name = see(app.textFields["Vendég neve"]); shot("06-uj-foglalas")
        app.buttons["Foglalás mentése"].tap(); see(text("Írd be a vendég nevét."))
        name.tap(); name.typeText("Proba Uj\n")
        app.swipeUp()
        app.buttons["Foglalás mentése"].tap(); see(text("Válassz kezdési")); shot("07-hianyzo-idopont")
        let other = app.buttons["Más időpont"]
        for _ in 0..<4 where !other.isHittable { app.scrollViews.containing(.button, identifier: "Más időpont").firstMatch.swipeLeft() }
        other.tap(); app.buttons["Foglalás mentése"].tap()
        see(text("Felvéve")); shot("08-felveve")
    }
    func testDragMovesBooking() {
        launch(); let c = see(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Szünet, 30 perc")).firstMatch)
        let before = c.label, from = c.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.3))
        from.press(forDuration: 0.7, thenDragTo: from.withOffset(.init(dx: 0, dy: 44)), withVelocity: .slow, thenHoldForDuration: 0.3)
        see(text("Áthelyezve")); shot("09-athelyezes-utan")
        XCTAssertNotEqual(before, c.label)
    }
    func testListsAndSettings() {
        launch(); see(card())
        app.tabBars.buttons["Keresés"].tap(); let f = see(app.searchFields.firstMatch); f.tap(); f.typeText("Minta"); see(text("Minta Áron")); shot("10-kereses")
        app.tabBars.buttons["Események"].tap(); see(text("Foglalt")); shot("11-esemenyek")
        app.tabBars.buttons["Beállítás"].tap(); see(text("Kié ez a telefon?")); shot("12-beallitasok")
    }
    func testLoginAndLight() {
        launch("-login", "-light"); let u = see(app.textFields["Felhasználónév"]); shot("13-belepes")
        u.tap(); u.typeText("demo"); let p = app.secureTextFields["Jelszó"]; p.tap(); p.typeText("rossz\n"); see(text("Hibás felhasználónév"))
        p.tap(); p.typeText("demo\n"); see(text("Közös, mindkettőnké")); shot("14-kie-a-telefon")
        text("Közös, mindkettőnké").tap(); see(card()); shot("15-vilagos")
    }
}
