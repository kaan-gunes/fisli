import CoreGraphics
import XCTest

@testable import Fisli

final class HotkeyStateMachineTests: FisliTestCase {
  typealias Action = HotkeyStateMachine.Action

  private enum Step {
    case flags(CGEventFlags)
    case key
    case stop
  }

  private let none: CGEventFlags = []
  private let control: CGEventFlags = .maskControl
  private let controlOption: CGEventFlags = [.maskControl, .maskAlternate]
  /// Olaylarda hep bulunan, değiştirici sayılmayan bit
  private let nonCoalesced: CGEventFlags = .maskNonCoalesced

  private func run(_ hotkey: Hotkey, _ steps: [Step]) -> [Action?] {
    var machine = HotkeyStateMachine()
    return steps.map { step in
      switch step {
      case .flags(let flags): return machine.flagsChanged(flags, hotkey: hotkey)
      case .key: return machine.keyDown()
      case .stop: return machine.reset()
      }
    }
  }

  func testPressAndRelease() {
    XCTAssertEqual(
      run(
        .controlOption,
        [
          .flags(control), .flags(controlOption.union(nonCoalesced)), .flags(control), .flags(none),
        ]),
      [nil, .press, .release, nil])
  }

  func testReleaseInEitherOrder() {
    XCTAssertEqual(
      run(.controlOption, [.flags(.maskAlternate), .flags(controlOption), .flags(.maskAlternate)]),
      [nil, .press, .release])
  }

  func testRepeatedFlagsWhileHeldDoNothing() {
    XCTAssertEqual(
      run(.controlOption, [.flags(controlOption), .flags(controlOption), .flags(none)]),
      [.press, nil, .release])
  }

  func testKeyWhileHeldCancelsOnce() {
    // ⌃⌥+ok gibi normal kısayollar: kayıt iptal, bırakınca yazılmaz
    XCTAssertEqual(
      run(.controlOption, [.flags(controlOption), .key, .key, .flags(control), .flags(none)]),
      [.press, .cancel, nil, nil, nil])
  }

  func testKeyWhenIdleDoesNothing() {
    XCTAssertEqual(run(.controlOption, [.key, .flags(control), .key]), [nil, nil, nil])
  }

  func testExtraModifierWhileHeldCancels() {
    XCTAssertEqual(
      run(
        .controlOption,
        [
          .flags(controlOption), .flags(controlOption.union(.maskCommand)),
          .flags(controlOption.union([.maskCommand, .maskShift])), .flags(controlOption),
          .flags(none),
        ]),
      [.press, .cancel, nil, nil, nil])
  }

  func testNeverStartsWhileExtraModifierHeld() {
    // ⌘ zaten basılıyken ⌃⌥ eklenince başlamaz
    XCTAssertEqual(
      run(
        .controlOption,
        [
          .flags(.maskCommand), .flags(control.union(.maskCommand)),
          .flags(controlOption.union(.maskCommand)), .flags(.maskCommand), .flags(none),
        ]),
      [nil, nil, nil, nil, nil])
    XCTAssertEqual(
      run(.controlOption, [.flags(controlOption.union(.maskShift)), .flags(none)]), [nil, nil])
  }

  func testStartsWhenExtraModifierLetGoFirst() {
    // Bugünkü davranış: ⌘⌃⌥ basılıyken önce ⌘ bırakılırsa kalan ⌃⌥ basış sayılır
    XCTAssertEqual(
      run(.controlOption, [.flags(controlOption.union(.maskCommand)), .flags(controlOption)]),
      [nil, .press])
  }

  func testCapsLockIsNotAnExtraModifier() {
    XCTAssertEqual(
      run(.controlOption, [.flags(controlOption.union(.maskAlphaShift)), .flags(.maskAlphaShift)]),
      [.press, .release])
  }

  func testNewPressAfterCancelWorks() {
    XCTAssertEqual(
      run(.controlOption, [.flags(controlOption), .key, .flags(none), .flags(controlOption), .flags(none)]),
      [.press, .cancel, nil, .press, .release])
  }

  func testStopWhileHeldCancels() {
    XCTAssertEqual(run(.controlOption, [.flags(controlOption), .stop]), [.press, .cancel])
    // Zaten iptal edildiyse ikinci kez değil
    XCTAssertEqual(run(.controlOption, [.flags(controlOption), .key, .stop]), [.press, .cancel, nil])
    XCTAssertEqual(run(.controlOption, [.stop]), [nil])
    // Durduktan sonra temiz başlar
    XCTAssertEqual(
      run(.controlOption, [.flags(controlOption), .stop, .flags(none), .flags(controlOption)]),
      [.press, .cancel, nil, .press])
  }

  func testRightCommand() {
    let right = CGEventFlags(rawValue: CGEventFlags.maskCommand.rawValue | Hotkey.rightCommandBit)
    let left = CGEventFlags(rawValue: CGEventFlags.maskCommand.rawValue | 0x08)
    let both = CGEventFlags(rawValue: right.rawValue | 0x08)
    XCTAssertTrue(Hotkey.rightCommand.isHeld(right))
    XCTAssertFalse(Hotkey.rightCommand.isHeld(left))
    XCTAssertFalse(Hotkey.rightCommand.hasExtraModifier(both))
    // Sol ⌘ tek başına kayıt başlatmaz
    XCTAssertEqual(run(.rightCommand, [.flags(left), .flags(none)]), [nil, nil])
    XCTAssertEqual(run(.rightCommand, [.flags(right), .flags(none)]), [.press, .release])
    XCTAssertEqual(
      run(.rightCommand, [.flags(right), .flags(right.union(.maskShift)), .flags(none)]),
      [.press, .cancel, nil])
  }

  func testRightOption() {
    let right = CGEventFlags(rawValue: CGEventFlags.maskAlternate.rawValue | Hotkey.rightOptionBit)
    let left = CGEventFlags(rawValue: CGEventFlags.maskAlternate.rawValue | 0x20)
    XCTAssertEqual(run(.rightOption, [.flags(right), .flags(none)]), [.press, .release])
    XCTAssertEqual(run(.rightOption, [.flags(left), .flags(none)]), [nil, nil])
    // Sağ ⌥ ile @ gibi işaretler: tuşa basılınca iptal
    XCTAssertEqual(run(.rightOption, [.flags(right), .key, .flags(none)]), [.press, .cancel, nil])
  }

  func testFn() {
    XCTAssertEqual(
      run(.fn, [.flags(.maskSecondaryFn), .flags(none)]), [.press, .release])
    XCTAssertEqual(
      run(.fn, [.flags(.maskSecondaryFn), .flags([.maskSecondaryFn, .maskControl]), .flags(none)]),
      [.press, .cancel, nil])
    XCTAssertTrue(Hotkey.controlOption.hasExtraModifier(controlOption.union(.maskSecondaryFn)))
  }

  func testOtherHotkeysIgnoreControlOption() {
    for hotkey in [Hotkey.rightCommand, .rightOption, .fn, .fnControlOption] {
      XCTAssertEqual(run(hotkey, [.flags(controlOption), .flags(none)]), [nil, nil], hotkey.rawValue)
    }
  }

  // MARK: fn ⌃ ⌥ (varsayılan)

  private let fnControlOption: CGEventFlags = [.maskSecondaryFn, .maskControl, .maskAlternate]

  func testThreeKeysStartOnlyWhenAllHeldInAnyOrder() {
    let keys: [CGEventFlags] = [.maskSecondaryFn, .maskControl, .maskAlternate]
    let orders = [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]]
    for order in orders {
      let first = keys[order[0]]
      let second = first.union(keys[order[1]])
      XCTAssertEqual(
        run(.fnControlOption, [.flags(first), .flags(second), .flags(fnControlOption), .flags(none)]),
        [nil, nil, .press, .release], "\(order)")
    }
  }

  func testThreeKeysStopWhenAnyIsLetGo() {
    for key in [CGEventFlags.maskSecondaryFn, .maskControl, .maskAlternate] {
      let rest = fnControlOption.subtracting(key)
      XCTAssertEqual(
        run(.fnControlOption, [.flags(fnControlOption), .flags(rest), .flags(none)]),
        [.press, .release, nil], "\(key)")
    }
  }

  func testThreeKeysPressAgainAfterOneIsLetGo() {
    // Biri bırakılıp yeniden basılınca yeni bir kayıt başlar (⌃⌥'daki gibi)
    let rest = fnControlOption.subtracting(.maskSecondaryFn)
    XCTAssertEqual(
      run(.fnControlOption, [.flags(fnControlOption), .flags(rest), .flags(fnControlOption), .flags(none)]),
      [.press, .release, .press, .release])
  }

  func testThreeKeysCancelLikeControlOption() {
    // Tuşa basınca bir kez iptal, bırakınca yazılmaz
    XCTAssertEqual(
      run(.fnControlOption, [.flags(fnControlOption), .key, .key, .flags(control), .flags(none)]),
      [.press, .cancel, nil, nil, nil])
    // Fazladan ⌘ ya da ⇧: iptal
    XCTAssertEqual(
      run(
        .fnControlOption,
        [.flags(fnControlOption), .flags(fnControlOption.union(.maskCommand)), .flags(none)]),
      [.press, .cancel, nil])
    // ⇧ zaten basılıyken hiç başlamaz
    XCTAssertEqual(
      run(.fnControlOption, [.flags(fnControlOption.union(.maskShift)), .flags(none)]), [nil, nil])
    // Kısayol basılı değilken tuşa basmak bir şey yapmaz (ör. fn ⌃ ile ok tuşu)
    XCTAssertEqual(
      run(.fnControlOption, [.flags([.maskSecondaryFn, .maskControl]), .key, .flags(none)]),
      [nil, nil, nil])
    XCTAssertEqual(run(.fnControlOption, [.flags(fnControlOption), .stop]), [.press, .cancel])
  }

  func testControlOptionIgnoresFnControlOption() {
    // Eski ⌃⌥ seçiliyse fn fazladan değiştiricidir: üçlü basış başlatmaz
    XCTAssertEqual(run(.controlOption, [.flags(fnControlOption), .flags(none)]), [nil, nil])
  }

  // MARK: Özel kombinasyonlar

  func testCustomCombination() {
    let shiftCommand = Hotkey([.shift, .command])
    let held: CGEventFlags = [.maskShift, .maskCommand]
    XCTAssertEqual(
      run(shiftCommand, [.flags(.maskCommand), .flags(held), .flags(.maskShift), .flags(none)]),
      [nil, .press, .release, nil])
    XCTAssertEqual(
      run(shiftCommand, [.flags(held), .flags(held.union(.maskAlternate)), .flags(none)]),
      [.press, .cancel, nil])
    // Taraf fark etmez: sağ ⇧ ile sol ⌘ da olur
    let rightShiftLeftCommand = CGEventFlags(rawValue: held.rawValue | 0x04 | 0x08)
    XCTAssertEqual(run(shiftCommand, [.flags(rightShiftLeftCommand), .flags(none)]), [.press, .release])
  }

  func testRightControl() {
    let rightControl = Hotkey(rawValue: "right-ctrl")
    XCTAssertNotNil(rightControl)
    guard let rightControl else { return }
    let right = CGEventFlags(rawValue: CGEventFlags.maskControl.rawValue | 0x2000)
    let left = CGEventFlags(rawValue: CGEventFlags.maskControl.rawValue | 0x01)
    XCTAssertEqual(run(rightControl, [.flags(right), .flags(none)]), [.press, .release])
    XCTAssertEqual(run(rightControl, [.flags(left), .flags(none)]), [nil, nil])
  }
}
