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
    /// A képernyőn látszó első találat. A naptár a szomszéd napokat is előkészíti, azok nem számítanak.
    private func shown(_ format: String, _ arg: String, in q: XCUIElementQuery? = nil) -> XCUIElement {
        let all = (q ?? app.descendants(matching: .any)).matching(NSPredicate(format: format, arg)), end = Date().addingTimeInterval(12)
        repeat {
            for e in all.allElementsBoundByIndex where e.exists && e.isHittable { return e }
            Thread.sleep(forTimeInterval: 0.3)
        } while Date() < end
        return all.firstMatch
    }
    private func text(_ part: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", part)).firstMatch }
    /// A fő gombok nagybetűsek, ezért a kis- és nagybetű nem számít.
    private func button(_ label: String) -> XCUIElement { shown("label ==[c] %@", label, in: app.buttons) }
    private func card() -> XCUIElement { shown("label MATCHES %@", "^\\d\\d:\\d\\d, (Minta|Próba|Teszt|Példa).*") }

    func testCalendar() {
        launch(); see(card()); shot("01-naptar")
        app.swipeLeft(); see(button("Ma")); shot("02-kovetkezo-nap")
        button("Ma").tap(); button("Lilla").tap(); shot("03-csak-lilla")
        button("A nap beállításai").tap(); see(text("Zárva ezen a napon")); shot("04-nap-beallitasai")
    }
    func testBooking() {
        launch(); see(card()).tap(); see(text("Időtartam")); shot("05-foglalas")
    }
    private var chosen: XCUIElement { text("A választott időpont") }

    func testNewBooking() {
        launch(); see(button("Új foglalás")).tap()
        see(chosen); shot("06-idopont-valasztasa")
        let first = chosen.label
        button("Későbbi időpont").tap(); XCTAssertNotEqual(first, see(chosen).label)
        let second = chosen.label, grip = chosen.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5))
        grip.press(forDuration: 0.1, thenDragTo: grip.withOffset(.init(dx: 0, dy: 70)), withVelocity: .slow, thenHoldForDuration: 0.2)
        XCTAssertNotEqual(second, see(chosen).label); shot("07-huzas-utan")
        button("Tovább").tap()
        let name = see(app.textFields["Vendég neve"]); shot("08-vendeg-adatai")
        button("Foglalás mentése").tap(); see(text("Írd be a vendég nevét."))
        name.tap(); name.typeText("Proba Uj\n")
        button("Foglalás mentése").tap(); see(text("Felvéve")); shot("09-felveve")
        XCTAssertFalse(chosen.exists)
    }
    /// A hétsáv húzásra mindig egész hetet vált, és ugyanazon a hétköznapon marad.
    func testWeekSwipe() {
        launch(); see(card()); let strip = see(app.scrollViews["hetsav"])
        let from = strip.coordinate(withNormalizedOffset: .init(dx: 0.8, dy: 0.5)), to = strip.coordinate(withNormalizedOffset: .init(dx: 0.2, dy: 0.5))
        from.press(forDuration: 0.03, thenDragTo: to); see(text("Kedd, dec. 15.")); shot("22-kovetkezo-het")
        from.press(forDuration: 0.03, thenDragTo: to); from.press(forDuration: 0.03, thenDragTo: to); see(text("Kedd, dec. 29."))
        to.press(forDuration: 0.03, thenDragTo: from); see(text("Kedd, dec. 22."))
        shown("label CONTAINS %@", "péntek, dec. 25.", in: app.buttons).tap(); see(text("Péntek, dec. 25."))
    }
    /// Az alsó fogó a hosszt állítja, a kezdés marad.
    func testStretch() {
        launch(); see(button("Új foglalás")).tap(); see(chosen)
        for _ in 0..<3 { app.swipeLeft(); Thread.sleep(forTimeInterval: 0.5) }
        let was = see(shown("label BEGINSWITH %@", "A választott időpont")).label, start = was.components(separatedBy: "–")[0]
        button("Rövidebb").tap(); let short = see(shown("label BEGINSWITH %@", "A választott időpont")); XCTAssertNotEqual(was, short.label); XCTAssertTrue(short.label.hasPrefix(start))
        let before = short.label, f = short.frame, o = app.coordinate(withNormalizedOffset: .zero)
        let grip = o.withOffset(.init(dx: f.midX, dy: f.maxY - 20))
        grip.press(forDuration: 0.1, thenDragTo: grip.withOffset(.init(dx: 0, dy: 26)), withVelocity: .slow, thenHoldForDuration: 0.2)
        let after = see(shown("label BEGINSWITH %@", "A választott időpont")).label
        XCTAssertNotEqual(before, after); XCTAssertTrue(after.hasPrefix(start), after); shot("23-hosszabb")
    }
    func testShifts() {
        launch(); see(card()); button("A nap beállításai").tap(); button("Krisztián műszakja").tap(); see(text("Foglalható lesz")); shot("24-muszak")
        see(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Végzés")).firstMatch).tap(); see(button("20:00")).tap()
        see(text("9:00–20:00")); button("Műszak mentése").tap(); see(text("Műszak mentve")); see(text("9–20")); shot("25-muszak-utan")
        app.tabBars.buttons["Beállítás"].tap(); see(text("Heti műszakok")); app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Lilla,")).firstMatch.tap()
        see(text("Lilla heti műszakja")); app.switches.firstMatch.switches.firstMatch.tap(); see(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Kezdés")).firstMatch); shot("26-heti-muszak")
    }
    func testTapPlacesAndBreak() {
        launch(); see(button("Új foglalás")).tap(); see(chosen)
        button("Szünet").tap(); see(button("Szünet mentése")); shot("10-szunet")
        button("Hosszabb").tap(); button("Szünet mentése").tap(); see(text("Felvéve"))
        see(button("Új foglalás")).tap(); see(chosen); button("Mégse").tap(); see(button("Új foglalás")); XCTAssertFalse(chosen.exists)
    }
    func testClosedDayAndDiscard() {
        launch(); see(button("Új foglalás")).tap(); see(chosen); button("Tovább").tap()
        let name = see(app.textFields["Vendég neve"]); name.tap(); name.typeText("Proba Uj"); button("Vissza a naptárhoz").tap()
        see(button("Mégse")).tap(); see(text("Elveted a foglalást?")); shot("18-elvetes"); app.alerts.buttons["Elvetem"].tap(); see(button("Új foglalás"))
        button("A nap beállításai").tap(); see(text("Várható bevétel")); app.switches.firstMatch.switches.firstMatch.tap(); see(app.alerts.buttons["Lezárom"]).tap(); see(text("A nap lezárva"))
        button("Bezárás").tap(); shot("19-lezart-nap")
    }
    func testExtra() {
        launch(); let x = see(shown("label CONTAINS %@", "Ráhagyás, 15 perc"))
        x.tap(); see(button("30 perc ráhagyás")); shot("11-rahagyas")
        button("30 perc ráhagyás").tap(); see(text("Ráhagyás: 30 perc")); XCTAssertTrue(button("30 perc ráhagyás").isSelected)
    }
    func testDragMovesBooking() {
        launch(); let c = see(shown("label CONTAINS %@", "Szünet, 30 perc"))
        let before = c.label, from = c.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.3))
        from.press(forDuration: 0.7, thenDragTo: from.withOffset(.init(dx: 0, dy: 44)), withVelocity: .slow, thenHoldForDuration: 0.3)
        see(text("Áthelyezve")); shot("12-athelyezes-utan")
        XCTAssertTrue(before.hasPrefix("12:30")); see(shown("label CONTAINS %@", "13:00, Szünet"))
    }
    func testListsAndSettings() {
        launch(); see(card())
        app.tabBars.buttons["Keresés"].tap(); let f = see(app.searchFields.firstMatch); f.tap(); f.typeText("Minta"); see(text("Minta Áron")); shot("13-kereses")
        f.typeText("\n"); XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 8))        // a billentyűzet eltakarja a menüt
        app.tabBars.buttons["Események"].tap(); see(text("Foglalt")); shot("14-esemenyek")
        app.tabBars.buttons["Beállítás"].tap(); see(text("Kié ez a telefon?")); shot("15-beallitasok")
    }
    func testExpiryNotice() {
        launch("-lejar"); see(card()); see(text("Az app eddig működik")); shot("20-lejarat")
        app.tabBars.buttons["Beállítás"].tap(); see(text("Kié ez a telefon?")); app.swipeUp(); app.swipeUp(); see(text("Előtte telepítsd újra")); shot("21-beallitasok-alja")
    }
    func testLogin() {
        launch("-login"); let u = see(app.textFields["Felhasználónév"]); shot("16-belepes")
        u.tap(); u.typeText("demo"); let p = app.secureTextFields["Jelszó"]; p.tap(); p.typeText("rossz\n"); see(text("Hibás felhasználónév"))
        p.tap(); p.typeText("demo\n"); see(text("Közös, mindkettőnké")); shot("17-kie-a-telefon")
        text("Közös, mindkettőnké").tap(); see(card())
    }
}
