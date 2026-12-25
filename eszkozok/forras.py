"""A SideStore frissítési forrása: ebből tudja a telefon, hogy van új változat."""
import datetime, json, os, sys
version, repo, out = sys.argv[1:]
app = {
    "name": "Next Fade", "bundleIdentifier": "hu.nextfade.admin", "developerName": "Next Fade", "subtitle": "Időpontok kezelése",
    "localizedDescription": "A Next Fade időpontjainak kezelése. Belépés csak a szalon munkatársainak.",
    "iconURL": f"https://raw.githubusercontent.com/{repo}/main/App/Resources/Assets.xcassets/AppIcon.appiconset/icon.png", "tintColor": "FF1F3D",
    "versions": [{"version": version, "date": datetime.date.today().isoformat(), "size": os.path.getsize(f"{out}/NextFade.ipa"), "minOSVersion": "18.0",
                  "localizedDescription": "Frissítés", "downloadURL": f"https://github.com/{repo}/releases/download/v{version}/NextFade.ipa"}],
}
json.dump({"name": "Next Fade", "identifier": "hu.nextfade.source", "apps": [app]}, open(f"{out}/apps.json", "w"), ensure_ascii=False, indent=1)
