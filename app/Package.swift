// swift-tools-version:6.0
import PackageDescription

let package = Package(
  name: "Fisli",
  platforms: [.macOS(.v14)],
  targets: [
    .executableTarget(name: "Fisli", path: "Sources/Fisli"),
    // swift test: arayüzsüz mantık (süzgeç, düzeltmeler, WAV, ayarlar, modeller, kısayol, klavye düzeni)
    .testTarget(name: "FisliTests", dependencies: ["Fisli"], path: "Tests/FisliTests"),
  ],
  swiftLanguageModes: [.v5]
)
