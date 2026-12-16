// swift-tools-version:6.0
import PackageDescription

let package = Package(
  name: "Fisli",
  platforms: [.macOS(.v14)],
  targets: [
    .binaryTarget(
      name: "CTranscribe",
      url: "https://github.com/handy-computer/transcribe.cpp/releases/download/v0.2.3/TranscribeCpp.xcframework.zip",
      checksum: "944be4d5232f39c99608f676a2ddda2516e0ed3c9fb6db50685ffa8d20a8b9c9"),
    .executableTarget(name: "Fisli", dependencies: ["CTranscribe"], path: "Sources/Fisli"),
    // swift test: arayüzsüz mantık (süzgeç, düzeltmeler, WAV, ayarlar, modeller, kısayol, klavye düzeni)
    .testTarget(name: "FisliTests", dependencies: ["Fisli"], path: "Tests/FisliTests"),
  ],
  swiftLanguageModes: [.v5]
)
