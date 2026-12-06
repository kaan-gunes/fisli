import Carbon
import XCTest

@testable import Fisli

@MainActor
final class KeyboardLayoutTests: FisliTestCase {
  // MARK: Arama kuralları (sahte düzenlerle)

  func testFallsBackToANSIVWhenNothingTypesV() {
    XCTAssertEqual(KeyboardLayout.keyCode(producing: "v") { _, _ in nil }, 9)
    XCTAssertEqual(KeyboardLayout.keyCode(producing: "v") { _, _ in "ж" }, 9)
  }

  func testFallsBackWithoutLayoutData() {
    XCTAssertEqual(KeyboardLayout.keyCode(producing: "v", layoutData: nil), 9)
    XCTAssertEqual(KeyboardLayout.keyCode(producing: "v", layoutData: Data()), 9)
  }

  func testFindsMovedKey() {
    XCTAssertEqual(KeyboardLayout.keyCode(producing: "v") { code, _ in code == 8 ? "v" : "x" }, 8)
  }

  func testPrefersANSIVWhenItAlsoTypesV() {
    XCTAssertEqual(
      KeyboardLayout.keyCode(producing: "v") { code, _ in code == 3 || code == 9 ? "v" : nil }, 9)
  }

  func testCommandLayerWinsOverPlainLayer() {
    // "Dvorak - QWERTY ⌘": düz katmanda v noktanın yerinde, Command'la QWERTY
    let code = KeyboardLayout.keyCode(producing: "v") { code, command in
      if command { return code == 9 ? "v" : nil }
      return code == 47 ? "v" : nil
    }
    XCTAssertEqual(code, 9)
  }

  func testPlainLayerWhenCommandLayerHasNoV() {
    XCTAssertEqual(
      KeyboardLayout.keyCode(producing: "v") { code, command in
        !command && code == 47 ? "v" : nil
      }, 47)
  }

  func testUppercaseDoesNotCount() {
    XCTAssertEqual(KeyboardLayout.keyCode(producing: "v") { code, _ in code == 5 ? "V" : nil }, 9)
  }

  // MARK: Sistemdeki gerçek düzenler

  /// Sistemde yoksa nil: CI makinesinde ya da başka macOS sürümünde bazı düzenler olmayabilir
  private func systemLayoutData(_ id: String) -> Data? {
    let filter = [kTISPropertyInputSourceID as String: id] as CFDictionary
    guard
      let list = TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource],
      let source = list.first,
      let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
    else { return nil }
    return Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
  }

  private func layoutData(_ id: String) throws -> Data {
    guard let data = systemLayoutData(id) else { throw XCTSkip("\(id) bu sistemde yok") }
    return data
  }

  func testRealLayouts() throws {
    let expected: [(String, CGKeyCode)] = [
      ("com.apple.keylayout.US", 9),
      ("com.apple.keylayout.Turkish-QWERTY-PC", 9),
      ("com.apple.keylayout.Turkish-QWERTY", 9),
      ("com.apple.keylayout.Turkish", 8),  // Türkçe F
      ("com.apple.keylayout.Turkish-Standard", 8),
      ("com.apple.keylayout.Dvorak", 47),
      ("com.apple.keylayout.DVORAK-QWERTYCMD", 9),
      ("com.apple.keylayout.Colemak", 9),
      ("com.apple.keylayout.Russian", 9),  // Command'la Latin
    ]
    // Eksik düzen testi düşürmez: olanlar denenir, eksikler sonda atlandı diye bildirilir.
    // (XCTSkip bir XCTAssert'in içinden atılırsa atlama değil hata sayılıyor.)
    var missing: [String] = []
    for (id, code) in expected {
      guard let data = systemLayoutData(id) else {
        missing.append(id)
        continue
      }
      XCTAssertEqual(KeyboardLayout.keyCode(producing: "v", layoutData: data), code, id)
    }
    if !missing.isEmpty {
      throw XCTSkip("Bu sistemde olmayan düzenler: \(missing.joined(separator: ", "))")
    }
  }

  // MARK: Önbellek

  func testResolverCachesPerLayout() throws {
    let turkishF = try layoutData("com.apple.keylayout.Turkish")
    let dvorak = try layoutData("com.apple.keylayout.Dvorak")
    var current: PasteKeyResolver.Layout? = .init(id: "tr-f", data: turkishF)
    let resolver = PasteKeyResolver { current }
    XCTAssertEqual(resolver.keyCode, 8)
    // Aynı ad: yeniden hesaplanmaz (veri değişse bile önbellekten)
    current = .init(id: "tr-f", data: dvorak)
    XCTAssertEqual(resolver.keyCode, 8)
    // Düzen değişti: yeniden hesaplanır
    current = .init(id: "dvorak", data: dvorak)
    XCTAssertEqual(resolver.keyCode, 47)
    // Düzen okunamazsa 9
    current = nil
    XCTAssertEqual(resolver.keyCode, 9)
    current = .init(id: "bos", data: nil)
    XCTAssertEqual(resolver.keyCode, 9)
  }

  func testCurrentSystemLayout() {
    let resolver = PasteKeyResolver()
    let code = resolver.keyCode
    XCTAssertLessThan(code, 128)
    XCTAssertEqual(resolver.keyCode, code)
  }
}
