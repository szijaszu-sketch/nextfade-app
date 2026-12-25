// swift-tools-version:5.10
// Csak a képernyők nélküli rész tesztjeihez (Linuxon is fut). Az appot a project.yml írja le.
import PackageDescription
let package = Package(name: "NextFadeCore", targets: [
    .target(name: "NextFadeCore", path: "Core"),
    .testTarget(name: "CoreTests", dependencies: ["NextFadeCore"], path: "Tests/CoreTests"),
])
