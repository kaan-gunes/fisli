import CoreGraphics
import XCTest

@testable import Fisli

/// Kısayolun config.json biçimi, gösterimi, geçerlilik kuralları ve Ayarlar'daki kaydedici
final class HotkeyTests: FisliTestCase {
  // MARK: Ayrıştırma

  func testParsingIgnoresOrderCaseAndSpaces() {
    for value in ["fn+ctrl+option", "option+fn+ctrl", "Ctrl + Option + FN", "control+alt+fn"] {
      XCTAssertEqual(Hotkey(rawValue: value), .fnControlOption, value)
    }
    XCTAssertEqual(Hotkey(rawValue: "cmd+shift"), Hotkey([.shift, .command]))
    XCTAssertEqual(Hotkey(rawValue: "opt+ctrl"), .controlOption)
  }

  func testRawValueIsCanonical() {
    XCTAssertEqual(Hotkey.fnControlOption.rawValue, "fn+ctrl+option")
    XCTAssertEqual(Hotkey.controlOption.rawValue, "ctrl+option")
    XCTAssertEqual(Hotkey.rightCommand.rawValue, "right-command")
    XCTAssertEqual(Hotkey.rightOption.rawValue, "right-option")
    XCTAssertEqual(Hotkey.fn.rawValue, "fn")
    XCTAssertEqual(Hotkey(rawValue: "command+shift+option+ctrl+fn")?.rawValue, "fn+ctrl+option+shift+command")
    for hotkey in Hotkey.presets {
      XCTAssertEqual(Hotkey(rawValue: hotkey.rawValue), hotkey)
    }
  }

  func testUnreadableValues() {
    for value in [
      "", "+", "ctrl+", "ctrl++option", "space", "ctrl+space", "option+a", "ctrl+ctrl",
      "command+right-command", "right-fn", "left-command", "hyper",
    ] {
      XCTAssertNil(Hotkey(rawValue: value), value)
      XCTAssertEqual(Hotkey(config: value), .standard, value)
    }
  }

  func testRejectedCombinations() {
    // Metin yazarken ya da her kısayolda basılan tek tuşlar
    for value in ["shift", "right-shift", "command", "option", "ctrl"] {
      XCTAssertNil(Hotkey(rawValue: value), value)
    }
    XCTAssertNotNil(Hotkey([.shift]).problem)
    XCTAssertNotNil(Hotkey([.command]).problem)
    XCTAssertNotNil(Hotkey([]).problem)
    // Tek tuşta sağdaki ya da fn olur, ⇧ başka bir tuşla birlikte olur
    for value in ["right-command", "right-option", "right-ctrl", "fn", "shift+fn", "shift+command"] {
      XCTAssertNotNil(Hotkey(rawValue: value), value)
    }
  }

  func testPresetsComeFirstWithNewDefault() {
    XCTAssertEqual(Hotkey.standard, .fnControlOption)
    XCTAssertEqual(Hotkey.presets.first, .fnControlOption)
    XCTAssertEqual(
      Hotkey.presets.map(\.rawValue),
      ["fn+ctrl+option", "ctrl+option", "right-command", "right-option", "fn"])
    XCTAssertTrue(Hotkey.presets.allSatisfy { $0.problem == nil })
    XCTAssertFalse(Hotkey([.shift, .command]).isPreset)
  }

  // MARK: Gösterim

  func testLabels() {
    XCTAssertEqual(Hotkey.fnControlOption.symbols, "fn ⌃ ⌥")
    XCTAssertEqual(Hotkey.fnControlOption.label, "fn ⌃ ⌥ (fn+Control+Option)")
    XCTAssertEqual(Hotkey.controlOption.label, "⌃ ⌥ (Control+Option)")
    XCTAssertEqual(Hotkey.rightCommand.label, "sağ ⌘")
    XCTAssertEqual(Hotkey.rightOption.label, "sağ ⌥")
    XCTAssertEqual(Hotkey.fn.label, "fn")
    XCTAssertEqual(Hotkey([.command, .shift, .control]).symbols, "⌃ ⇧ ⌘")
  }

  func testNotes() {
    XCTAssertNotNil(Hotkey.fn.note)
    XCTAssertNotNil(Hotkey.rightOption.note)
    XCTAssertNil(Hotkey.fnControlOption.note)
    XCTAssertNil(Hotkey.controlOption.note)
  }

  // MARK: Kaydedici

  private func record(_ steps: [CGEventFlags?]) -> [HotkeyCapture.Outcome?] {
    var capture = HotkeyCapture()
    return steps.map { step in
      if let flags = step { return capture.flagsChanged(flags) }
      return capture.keyDown()
    }
  }

  func testRecordsChordWhenAllLetGo() {
    let fnControl: CGEventFlags = [.maskSecondaryFn, .maskControl]
    let all: CGEventFlags = [.maskSecondaryFn, .maskControl, .maskAlternate]
    XCTAssertEqual(
      record([.maskControl, fnControl, all, fnControl, .maskControl, []]),
      [nil, nil, nil, nil, nil, .recorded(.fnControlOption)])
    // Hepsi aynı anda bırakılınca da
    XCTAssertEqual(record([.maskAlternate, all, []]), [nil, nil, .recorded(.fnControlOption)])
  }

  func testChordIsWhatWasHeldBeforeFirstRelease() {
    // ⌃⌥ basılı, ⌥ bırakıldı, sonra ⇧ eklendi: kaydedilen ⌃⌥
    let controlOption: CGEventFlags = [.maskControl, .maskAlternate]
    XCTAssertEqual(
      record([controlOption, .maskControl, [.maskControl, .maskShift], []]),
      [nil, nil, nil, .recorded(.controlOption)])
  }

  func testRecordsSideOnlyForSingleKey() {
    let rightCommand = CGEventFlags(rawValue: CGEventFlags.maskCommand.rawValue | 0x10)
    XCTAssertEqual(record([rightCommand, []]), [nil, .recorded(.rightCommand)])
    let rightOption = CGEventFlags(rawValue: CGEventFlags.maskAlternate.rawValue | 0x40)
    XCTAssertEqual(record([rightOption, []]), [nil, .recorded(.rightOption)])
    // Birden çok tuşta taraf yazılmaz
    let rightBoth = CGEventFlags(rawValue: rightCommand.rawValue | rightOption.rawValue)
    XCTAssertEqual(record([rightBoth, []]), [nil, .recorded(Hotkey([.option, .command]))])
    XCTAssertEqual(record([.maskSecondaryFn, []]), [nil, .recorded(.fn)])
  }

  func testRejectsTextKeysAndLoneModifiers() {
    let leftCommand = CGEventFlags(rawValue: CGEventFlags.maskCommand.rawValue | 0x08)
    guard case .rejected = record([leftCommand, []])[1] else {
      return XCTFail("sol ⌘ tek başına kaydedilmemeli")
    }
    guard case .rejected = record([.maskShift, []])[1] else {
      return XCTFail("⇧ tek başına kaydedilmemeli")
    }
    // ⌥ ile boşluk: değiştirici olmayan tuş reddedilir, o basış kaydedilmez
    XCTAssertEqual(
      record([.maskAlternate, nil, []]),
      [nil, .rejected(HotkeyCapture.otherKeyMessage), nil])
  }

  func testNewAttemptAfterRejection() {
    let controlOption: CGEventFlags = [.maskControl, .maskAlternate]
    XCTAssertEqual(
      record([.maskShift, [], .maskControl, controlOption, []]).last ?? nil,
      .recorded(.controlOption))
    XCTAssertEqual(
      record([.maskControl, nil, [], controlOption, .maskAlternate, []]).last ?? nil,
      .recorded(.controlOption))
  }
}
