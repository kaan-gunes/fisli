import CoreGraphics

/// Bas-konuş kısayolu. config.json'daki "hotkey" alanı:
///   "ctrl+option"   (varsayılan) Control ve Option'a birlikte basılı tut
///   "right-command" sağ Command'a basılı tut
///   "right-option"  sağ Option'a basılı tut (Türkçe klavyede @ gibi işaretlerle çakışabilir)
///   "fn"            fn/Globe tuşuna basılı tut (emoji tuşuyla çakışır)
enum Hotkey: String, CaseIterable, Identifiable {
  case controlOption = "ctrl+option"
  case rightCommand = "right-command"
  case rightOption = "right-option"
  case fn

  var id: String { rawValue }

  init(config value: String?) {
    self = Hotkey(rawValue: (value ?? "").lowercased()) ?? .controlOption
  }

  var label: String {
    switch self {
    case .controlOption: return "⌃⌥ (Control+Option)"
    case .rightCommand: return "sağ ⌘"
    case .rightOption: return "sağ ⌥"
    case .fn: return "fn"
    }
  }

  /// Ayarlar penceresinde seçimin altında gösterilen uyarı
  var note: String? {
    switch self {
    case .rightOption:
      return "Türkçe klavyede @ gibi işaretler sağ ⌥ ile yazılır; onlarla çakışabilir."
    case .fn:
      return "fn emoji tuşuyla çakışır: Sistem Ayarları → Klavye'de \"🌐 tuşuna basınca\" seçeneğini \"Hiçbir şey yapma\" yap."
    case .controlOption, .rightCommand:
      return nil
    }
  }

  /// Tarafı ayıran (sağ/sol) cihaz bayrakları, IOKit NX_DEVICE*KEYMASK
  static let rightCommandBit: UInt64 = 0x10
  static let rightOptionBit: UInt64 = 0x40
  /// Kısayolun parçası olmayan bir değiştirici eklenince iptal etmek için bakılanlar
  static let modifierMask: CGEventFlags = [
    .maskCommand, .maskControl, .maskAlternate, .maskShift, .maskSecondaryFn,
  ]

  /// Kısayolun tuşları basılı mı
  func isHeld(_ flags: CGEventFlags) -> Bool {
    switch self {
    case .controlOption:
      return flags.contains(.maskControl) && flags.contains(.maskAlternate)
    case .rightCommand:
      return flags.rawValue & Self.rightCommandBit != 0
    case .rightOption:
      return flags.rawValue & Self.rightOptionBit != 0
    case .fn:
      return flags.contains(.maskSecondaryFn)
    }
  }

  /// Kısayolda olmayan bir değiştirici de basılı mı (ör. ⌃⌥ ile birlikte ⌘)
  func hasExtraModifier(_ flags: CGEventFlags) -> Bool {
    let held = flags.intersection(Self.modifierMask)
    let own: CGEventFlags
    switch self {
    case .controlOption: own = [.maskControl, .maskAlternate]
    case .rightCommand: own = .maskCommand
    case .rightOption: own = .maskAlternate
    case .fn: own = .maskSecondaryFn
    }
    return !held.subtracting(own).isEmpty
  }
}

/// Basma, bırakma ve iptal kararları. Olay dinleyicisinden ayrı; CGEvent olmadan denenebilir.
///   - Kısayolun tuşları başka değiştirici olmadan basılı hâle gelince: basıldı
///   - Bırakılınca: bırakıldı (araya iptal girmediyse)
///   - Basılıyken başka bir tuşa ya da değiştiriciye basılırsa: bir kez iptal
///   - Başka bir değiştirici zaten basılıyken hiç başlamaz
struct HotkeyStateMachine {
  enum Action: Equatable { case press, release, cancel }

  /// Kısayol basılı mı
  private(set) var active = false
  /// Bu basışta iptal edildi mi
  private(set) var interrupted = false

  /// Değiştirici tuşlar değişti (flagsChanged)
  mutating func flagsChanged(held: Bool, extraModifier: Bool) -> Action? {
    if extraModifier {
      // Basılıyken başka değiştirici eklendi: iptal. Basılı değilken: hiç başlatma.
      return active ? interrupt() : nil
    }
    guard held != active else { return nil }
    active = held
    if held {
      interrupted = false
      return .press
    }
    return interrupted ? nil : .release
  }

  /// Bayraklardan doğrudan (testler ve dinleyici için)
  mutating func flagsChanged(_ flags: CGEventFlags, hotkey: Hotkey) -> Action? {
    flagsChanged(held: hotkey.isHeld(flags), extraModifier: hotkey.hasExtraModifier(flags))
  }

  /// Bir tuşa basıldı (keyDown)
  mutating func keyDown() -> Action? {
    active ? interrupt() : nil
  }

  /// Dinleme durdu: kısayol basılıyken durduysa süren kayıt iptal edilir
  mutating func reset() -> Action? {
    let action: Action? = active && !interrupted ? .cancel : nil
    active = false
    interrupted = false
    return action
  }

  private mutating func interrupt() -> Action? {
    guard !interrupted else { return nil }
    interrupted = true
    return .cancel
  }
}

/// Kısayolu dinler: basılı tutunca onPress, bırakınca onRelease.
/// Kısayol basılıyken başka bir tuşa ya da başka bir değiştirici tuşa basılırsa
/// (Control+Option+ok gibi) kayıt iptal edilir; böylece normal kısayollar bozulmaz.
/// Olayları değiştirmeyen, yalnız dinleyen bir event tap; fn için yöntem TapWisper'ın
/// native/fn-monitor/main.swift dosyasından (MIT, © 2025 TapWisper).
final class HotkeyMonitor {
  var onPress: (() -> Void)?
  var onRelease: (() -> Void)?
  var onCancel: (() -> Void)?

  /// Değiştirmeden önce stop() çağrılmalı; yeni tuş start() ile dinlenir
  var hotkey: Hotkey
  private var tap: CFMachPort?
  private var source: CFRunLoopSource?
  private var state = HotkeyStateMachine()

  init(hotkey: Hotkey) {
    self.hotkey = hotkey
  }

  /// İzin yoksa tap oluşturmaz ve false döner: izinsiz kurulan tap olay almıyor,
  /// izin sonradan verilse de ölü kalıyor. İzin gelince yeniden çağrılmalı.
  func start() -> Bool {
    if tap != nil { return true }
    guard Permissions.canListenToKeyboard else { return false }
    let mask =
      (CGEventMask(1) << CGEventType.flagsChanged.rawValue)
      | (CGEventMask(1) << CGEventType.keyDown.rawValue)
    let context = Unmanaged.passUnretained(self).toOpaque()
    guard
      let tap = CGEvent.tapCreate(
        tap: .cgSessionEventTap,
        place: .headInsertEventTap,
        options: .listenOnly,
        eventsOfInterest: mask,
        callback: { _, type, event, context in
          if let context {
            Unmanaged<HotkeyMonitor>.fromOpaque(context).takeUnretainedValue()
              .handle(type: type, event: event)
          }
          return Unmanaged.passUnretained(event)
        },
        userInfo: context)
    else {
      Log.write("İzin var görünüyor ama klavye dinleyicisi kurulamadı")
      return false
    }
    self.tap = tap
    let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
    CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    self.source = source
    CGEvent.tapEnable(tap: tap, enable: true)
    return true
  }

  /// Dinlemeyi bırakır: tap'i kapatır ve çalışma döngüsünden çıkarır.
  /// Kısayol basılıyken çağrılırsa süren kayıt iptal edilir.
  func stop() {
    if let tap {
      CGEvent.tapEnable(tap: tap, enable: false)
      CFMachPortInvalidate(tap)
    }
    if let source {
      CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
    }
    tap = nil
    source = nil
    perform(state.reset())
  }

  var isRunning: Bool { tap != nil }

  private func handle(type: CGEventType, event: CGEvent) {
    switch type {
    case .tapDisabledByTimeout, .tapDisabledByUserInput:
      // Sistem yavaş kalan tap'i kapatır; hemen geri aç
      if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
    case .flagsChanged:
      perform(state.flagsChanged(event.flags, hotkey: hotkey))
    case .keyDown:
      perform(state.keyDown())
    default:
      break
    }
  }

  private func perform(_ action: HotkeyStateMachine.Action?) {
    switch action {
    case .press: onPress?()
    case .release: onRelease?()
    case .cancel: onCancel?()
    case nil: break
    }
  }
}
