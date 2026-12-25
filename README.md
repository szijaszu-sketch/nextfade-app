# Next Fade – iPhone app

A Next Fade fodrászszalon időpontkezelő appja a szalon munkatársainak (SwiftUI, iOS 18+). A belépéshez a szalon admin-hozzáférése kell; ebben a tárolóban nincs jelszó, kulcs vagy vendégadat, a `DemoServer.swift` nevei kitaláltak.

- `Core/` – adatok, naptárszabályok, szerverkapcsolat (Linuxon is tesztelhető: `swift test`)
- `App/` – képernyők
- `UITests/` – végigkattintás próbaadatokkal, képernyőképekkel
- `.github/workflows/app.yml` – minden feltöltésnél tesztel, fordít, és kiadja az aláíratlan `NextFade.ipa` fájlt és a SideStore frissítési forrását (`apps.json`)

A `Core/Schedule.swift` szabályai csak előrejelzések, a foglalásokról mindig a szerver dönt.
