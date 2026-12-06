import CoreGraphics

/// Kısayolda kullanılabilen değiştirici tuşlar, Apple'ın sırasıyla (fn ⌃ ⌥ ⇧ ⌘).
/// Harf, rakam ya da boşluk gibi tuşlar kısayola giremez: dinleyici olayları yalnız okur,
/// yutamaz; basılı tutulan tuş öndeki uygulamaya yazılırdı.
enum HotkeyModifier: Int, CaseIterable, Comparable {
  case fn, control, option, shift, command

  static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }

  var flag: CGEventFlags {
    switch self {
    case .fn: return .maskSecondaryFn
    case .control: return .maskControl
    case .option: return .maskAlternate
    case .shift: return .maskShift
    case .command: return .maskCommand
    }
  }

  /// Tarafı ayıran cihaz bayrakları, IOKit NX_DEVICE*KEYMASK. fn'in tarafı yok.
  var sideBits: (left: UInt64, right: UInt64)? {
    switch self {
    case .fn: return nil
    case .control: return (0x01, 0x2000)
    case .option: return (0x20, Hotkey.rightOptionBit)
    case .shift: return (0x02, 0x04)
    case .command: return (0x08, Hotkey.rightCommandBit)
    }
  }

  /// config.json'daki adı
  var token: String {
    switch self {
    case .fn: return "fn"
    case .control: return "ctrl"
    case .option: return "option"
    case .shift: return "shift"
    case .command: return "command"
    }
  }

  var symbol: String {
    switch self {
    case .fn: return "fn"
    case .control: return "⌃"
    case .option: return "⌥"
    case .shift: return "⇧"
    case .command: return "⌘"
    }
  }

  var name: String {
    switch self {
    case .fn: return "fn"
    case .control: return "Control"
    case .option: return "Option"
    case .shift: return "Shift"
    case .command: return "Command"
    }
  }

  /// config.json'da elle yazılınca da tanınan adlar
  init?(token: String) {
    switch token {
    case "fn": self = .fn
    case "ctrl", "control": self = .control
    case "option", "opt", "alt": self = .option
    case "shift": self = .shift
    case "command", "cmd": self = .command
    default: return nil
    }
  }
}

/// Bas-konuş kısayolu: birlikte basılı tutulan değiştirici tuşlar. config.json'daki "hotkey"
/// alanı tuş adlarını + ile birleştirir, sıra ve büyük/küçük harf fark etmez:
///   "fn+ctrl+option" (varsayılan) fn, Control ve Option birlikte
///   "ctrl+option"    Control ve Option
///   "right-command"  sağ Command ("right-" öneki: yalnız sağdaki tuş sayılır)
///   "right-option"   sağ Option (Türkçe klavyede @ gibi işaretlerle çakışabilir)
///   "fn"             fn/🌐 tuşu (sistemin 🌐 eylemiyle çakışır)
/// Adlar: fn, ctrl, option, shift, command. Okunamayan ya da geçersiz değerde varsayılan kullanılır.
struct Hotkey: Hashable, Identifiable {
  /// Birlikte basılı tutulacak tuşlar
  let modifiers: Set<HotkeyModifier>
  /// Bunlarda yalnız sağdaki tuş sayılır (modifiers'ın alt kümesi). Tek tuşlu hazır seçenekler
  /// (sağ ⌘, sağ ⌥) böyle; birden çok tuşlu kısayollarda taraf fark etmez.
  let rightOnly: Set<HotkeyModifier>

  init(_ modifiers: Set<HotkeyModifier>, rightOnly: Set<HotkeyModifier> = []) {
    self.modifiers = modifiers
    self.rightOnly = rightOnly.intersection(modifiers).filter { $0.sideBits != nil }
  }

  static let fnControlOption = Hotkey([.fn, .control, .option])
  static let controlOption = Hotkey([.control, .option])
  static let rightCommand = Hotkey([.command], rightOnly: [.command])
  static let rightOption = Hotkey([.option], rightOnly: [.option])
  static let fn = Hotkey([.fn])

  /// Varsayılan
  static let standard = fnControlOption
  /// Ayarlar'daki listede bu sırayla
  static let presets: [Hotkey] = [.fnControlOption, .controlOption, .rightCommand, .rightOption, .fn]

  var isPreset: Bool { Self.presets.contains(self) }
  var id: String { rawValue }

  /// config.json'daki değer; boşsa, okunamıyorsa ya da geçersizse varsayılan
  init(config value: String?) {
    self = Hotkey(rawValue: value ?? "") ?? .standard
  }

  /// Okunamıyorsa ya da geçersizse (bkz. problem) nil
  init?(rawValue: String) {
    let tokens = rawValue.lowercased().replacingOccurrences(of: " ", with: "")
      .split(separator: "+", omittingEmptySubsequences: false)
    var modifiers = Set<HotkeyModifier>()
    var rightOnly = Set<HotkeyModifier>()
    for token in tokens {
      var name = Substring(token)
      let right = name.hasPrefix("right-")
      if right { name = name.dropFirst("right-".count) }
      guard let modifier = HotkeyModifier(token: String(name)),
        !modifiers.contains(modifier),
        !right || modifier.sideBits != nil
      else { return nil }
      modifiers.insert(modifier)
      if right { rightOnly.insert(modifier) }
    }
    let hotkey = Hotkey(modifiers, rightOnly: rightOnly)
    guard hotkey.problem == nil else { return nil }
    self = hotkey
  }

  /// config.json'a yazılan biçim, ör. "fn+ctrl+option", "right-command"
  var rawValue: String {
    sorted.map { (rightOnly.contains($0) ? "right-" : "") + $0.token }.joined(separator: "+")
  }

  private var sorted: [HotkeyModifier] { modifiers.sorted() }

  /// Kısa gösterim, ör. "fn ⌃ ⌥", "sağ ⌘"
  var symbols: String {
    sorted.map { (rightOnly.contains($0) ? "sağ " : "") + $0.symbol }.joined(separator: " ")
  }

  /// Menüde, Ayarlar'da ve kurulumda: "fn ⌃ ⌥ (fn+Control+Option)", "sağ ⌘", "fn"
  var label: String {
    guard modifiers.count > 1 else { return symbols }
    let names = sorted.map { (rightOnly.contains($0) ? "sağ " : "") + $0.name }
    return "\(symbols) (\(names.joined(separator: "+")))"
  }

  /// Metin yazarken zaten basılı tutulan ya da her kısayolda basılan tuşlar tek başına olmaz.
  /// Geçerliyse nil; değilse Ayarlar'daki kaydedicide gösterilen neden.
  var problem: String? {
    if modifiers.isEmpty {
      return "Kombinasyonda en az bir tuş olmalı."
    }
    if modifiers == [.shift] {
      return "Tek başına ⇧ büyük harf yazarken basılı tutuluyor; başka bir tuşla birlikte seç."
    }
    if modifiers.count == 1, let only = modifiers.first, only != .fn, !rightOnly.contains(only) {
      return "Tek başına sol \(only.symbol) başka kısayollarda sürekli basılıyor. Sağdaki "
        + "\(only.symbol) tuşunu ya da birkaç tuşu birlikte seç."
    }
    return nil
  }

  /// Ayarlar penceresinde seçimin altında gösterilen uyarı
  var note: String? {
    if self == .rightOption {
      return "Türkçe klavyede @ gibi işaretler sağ ⌥ ile yazılır; onlarla çakışabilir."
    }
    if self == .fn {
      return "fn tek başına 🌐 tuşunun eylemiyle (emoji, giriş kaynağı, dikte) çakışır: Sistem "
        + "Ayarları → Klavye'de \"🌐 tuşuna basınca\" seçeneğini \"Hiçbir şey yapma\" yap."
    }
    return nil
  }

  /// Kaydedicide basılı tuşlardan kısayol: tek tuşta yalnız sağdaki basılıysa "sağ" sayılır
  /// (sağ ⌘ gibi); birden çok tuşta taraf fark etmez.
  static func recorded(from flags: CGEventFlags) -> Hotkey {
    let modifiers = Set(HotkeyModifier.allCases.filter { flags.contains($0.flag) })
    guard modifiers.count == 1, let only = modifiers.first, let bits = only.sideBits,
      flags.rawValue & bits.right != 0, flags.rawValue & bits.left == 0
    else { return Hotkey(modifiers) }
    return Hotkey(modifiers, rightOnly: [only])
  }

  /// Tarafı ayıran (sağ/sol) cihaz bayrakları, IOKit NX_DEVICE*KEYMASK
  static let rightCommandBit: UInt64 = 0x10
  static let rightOptionBit: UInt64 = 0x40
  /// Kısayolun parçası olmayan bir değiştirici eklenince iptal etmek için bakılanlar
  static let modifierMask: CGEventFlags = [
    .maskCommand, .maskControl, .maskAlternate, .maskShift, .maskSecondaryFn,
  ]

  /// Kısayolun tuşlarının hepsi basılı mı (basma sırası fark etmez)
  func isHeld(_ flags: CGEventFlags) -> Bool {
    !modifiers.isEmpty
      && modifiers.allSatisfy { modifier in
        if rightOnly.contains(modifier), let bits = modifier.sideBits {
          return flags.rawValue & bits.right != 0
        }
        return flags.contains(modifier.flag)
      }
  }

  /// Kısayolda olmayan bir değiştirici de basılı mı (ör. ⌃⌥ ile birlikte ⌘). Kısayoldaki bir
  /// tuşun öbür tarafı fazladan sayılmaz: sağ ⌘ basılıyken sol ⌘ de basılabilir.
  func hasExtraModifier(_ flags: CGEventFlags) -> Bool {
    let held = flags.intersection(Self.modifierMask)
    let own = CGEventFlags(modifiers.map(\.flag))
    return !held.subtracting(own).isEmpty
  }
}

/// Basma, bırakma ve iptal kararları. Olay dinleyicisinden ayrı; CGEvent olmadan denenebilir.
///   - Kısayolun tuşlarının hepsi, başka değiştirici olmadan basılı hâle gelince: basıldı.
///     Basma sırası fark etmez: fn ⌃ ⌥'da son basılan tuş kaydı başlatır.
///   - Tuşlardan biri bırakılınca: bırakıldı (araya iptal girmediyse)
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

/// Ayarlar'daki "Özel kombinasyon…" kaydedicisinin kararları; NSEvent olmadan denenebilir.
///   - Tuşlar basıldıkça birikir; ilk tuş bırakılmadan hemen önce basılı olanlar kombinasyondur
///   - Hepsi bırakılınca kombinasyon denetlenir: geçerliyse kaydedilir, değilse nedeni döner
///   - Değiştirici olmayan bir tuşa basılırsa reddedilir; sonraki basış baştan sayılır
struct HotkeyCapture {
  enum Outcome: Equatable {
    case recorded(Hotkey)
    case rejected(String)
  }

  static let otherKeyMessage =
    "Yalnız fn, ⌃, ⌥, ⇧ ve ⌘ kaydedilir. Harf, rakam ya da boşluk tuşu basılı tutulunca "
    + "öndeki uygulamaya yazılırdı."

  private var previous: CGEventFlags = []
  private var chord: CGEventFlags?

  mutating func flagsChanged(_ flags: CGEventFlags) -> Outcome? {
    let held = Self.modifiers(in: flags)
    if chord == nil, !Self.modifiers(in: previous).isSubset(of: held) {
      chord = previous
    }
    previous = flags
    guard held.isEmpty, let chord else { return nil }
    self.chord = nil
    let hotkey = Hotkey.recorded(from: chord)
    if let problem = hotkey.problem { return .rejected(problem) }
    return .recorded(hotkey)
  }

  mutating func keyDown() -> Outcome {
    previous = []
    chord = nil
    return .rejected(Self.otherKeyMessage)
  }

  private static func modifiers(in flags: CGEventFlags) -> Set<HotkeyModifier> {
    Set(HotkeyModifier.allCases.filter { flags.contains($0.flag) })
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
  /// Ayarlar'da yeni kısayol kaydedilirken olaylar yok sayılır; süren kayıt iptal edilir
  var isPaused = false {
    didSet { if isPaused { perform(state.reset()) } }
  }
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
      guard !isPaused else { return }
      perform(state.flagsChanged(event.flags, hotkey: hotkey))
    case .keyDown:
      guard !isPaused else { return }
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
