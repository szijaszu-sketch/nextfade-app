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
    private var chosen: XCUIElement { text("A választott időpont") }

    func testNewBooking() {
        launch(); see(app.buttons["Új foglalás"]).tap()
        see(chosen); shot("06-idopont-valasztasa")
        let first = chosen.label
        app.buttons["Későbbi időpont"].tap(); XCTAssertNotEqual(first, see(chosen).label)
        let second = chosen.label, grip = chosen.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5))
        grip.press(forDuration: 0.1, thenDragTo: grip.withOffset(.init(dx: 0, dy: 70)), withVelocity: .slow, thenHoldForDuration: 0.2)
        XCTAssertNotEqual(second, see(chosen).label); shot("07-huzas-utan")
        app.buttons["Tovább"].tap()
        let name = see(app.textFields["Vendég neve"]); shot("08-vendeg-adatai")
        app.buttons["Foglalás mentése"].tap(); see(text("Írd be a vendég nevét."))
        name.tap(); name.typeText("Proba Uj\n")
        app.buttons["Foglalás mentése"].tap(); see(text("Felvéve")); shot("09-felveve")
        XCTAssertFalse(chosen.exists)
    }
    func testTapPlacesAndBreak() {
        launch(); see(app.buttons["Új foglalás"]).tap(); see(chosen)
        app.buttons["Szünet"].firstMatch.tap(); see(app.buttons["Szünet mentése"]); shot("10-szunet")
        app.buttons["Hosszabb"].tap(); app.buttons["Szünet mentése"].tap(); see(text("Felvéve"))
        see(app.buttons["Új foglalás"]).tap(); see(chosen); app.buttons["Mégse"].tap(); see(app.buttons["Új foglalás"]); XCTAssertFalse(chosen.exists)
    }
    func testExtra() {
        launch(); let x = see(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Ráhagyás, 15 perc")).firstMatch)
        x.tap(); see(app.buttons["30 perc ráhagyás"]); shot("11-rahagyas")
        app.buttons["30 perc ráhagyás"].tap(); see(text("Ráhagyás: 30 perc")); XCTAssertTrue(app.buttons["30 perc ráhagyás"].isSelected)
    }
    func testDragMovesBooking() {
        launch(); let c = see(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Szünet, 30 perc")).firstMatch)
        let before = c.label, from = c.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.3))
        from.press(forDuration: 0.7, thenDragTo: from.withOffset(.init(dx: 0, dy: 44)), withVelocity: .slow, thenHoldForDuration: 0.3)
        see(text("Áthelyezve")); shot("12-athelyezes-utan")
        XCTAssertNotEqual(before, c.label)
    }
    func testListsAndSettings() {
        launch(); see(card())
        app.tabBars.buttons["Keresés"].tap(); let f = see(app.searchFields.firstMatch); f.tap(); f.typeText("Minta"); see(text("Minta Áron")); shot("13-kereses")
        app.tabBars.buttons["Események"].tap(); see(text("Foglalt")); shot("14-esemenyek")
        app.tabBars.buttons["Beállítás"].tap(); see(text("Kié ez a telefon?")); shot("15-beallitasok")
    }
    func testLogin() {
        launch("-login"); let u = see(app.textFields["Felhasználónév"]); shot("16-belepes")
        u.tap(); u.typeText("demo"); let p = app.secureTextFields["Jelszó"]; p.tap(); p.typeText("rossz\n"); see(text("Hibás felhasználónév"))
        p.tap(); p.typeText("demo\n"); see(text("Közös, mindkettőnké")); shot("17-kie-a-telefon")
        text("Közös, mindkettőnké").tap(); see(card())
    }
}
