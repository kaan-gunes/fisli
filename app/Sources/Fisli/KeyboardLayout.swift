import Carbon
import CoreGraphics
import Foundation

/// Cmd+V hangi tuşla gönderilmeli: geçerli klavye düzeninde "v" yazan tuş.
/// ANSI/Türkçe Q'da V'nin yeri 9; Türkçe F'de V, ANSI C'nin yerinde (8), Dvorak'ta noktanın (47).
/// Sabit 9 gönderilirse F klavyede Cmd+Ö'ye, Dvorak'ta Cmd+K'ye basılmış olur.
enum KeyboardLayout {
  /// ANSI düzende V tuşunun yeri (kVK_ANSI_V); bir şey bulunamazsa bu kullanılır
  static let fallbackKeyCode: CGKeyCode = 9

  /// İstenen karakteri yazan tuş. Önce Command basılıyken bakılır: kısayollar o katmanla eşleşir
  /// ("Dvorak - QWERTY ⌘" gibi düzenler Command'la QWERTY'ye döner, Rusça Command'la Latin yazar).
  /// O katmanda yoksa düz katmana, orada da yoksa 9'a düşer.
  /// - translate: tuş kodu ve Command basılı mı → o tuşun yazdığı metin (yazmıyorsa nil)
  static func keyCode(
    producing character: String, translate: (CGKeyCode, _ command: Bool) -> String?
  ) -> CGKeyCode {
    for command in [true, false] {
      // 9 da yazıyorsa o: QWERTY düzenlerde davranış hiç değişmesin
      if translate(fallbackKeyCode, command) == character { return fallbackKeyCode }
      for code in CGKeyCode(0)...127 where translate(code, command) == character {
        return code
      }
    }
    return fallbackKeyCode
  }

  /// Bir düzen verisinde (kTISPropertyUnicodeKeyLayoutData) karakteri yazan tuş; veri yoksa 9
  static func keyCode(producing character: String, layoutData: Data?) -> CGKeyCode {
    guard let layoutData, !layoutData.isEmpty else { return fallbackKeyCode }
    let keyboardType = UInt32(LMGetKbdType())
    return keyCode(producing: character) { code, command in
      text(for: code, command: command, layoutData: layoutData, keyboardType: keyboardType)
    }
  }

  /// UCKeyTranslate: tuşa (ölü tuş beklemeden) basılınca yazılan metin
  static func text(
    for code: CGKeyCode, command: Bool, layoutData: Data, keyboardType: UInt32
  ) -> String? {
    layoutData.withUnsafeBytes { raw -> String? in
      guard let layout = raw.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return nil }
      var deadKeyState: UInt32 = 0
      var length = 0
      var chars = [UniChar](repeating: 0, count: 4)
      let modifiers: UInt32 = command ? UInt32((cmdKey >> 8) & 0xFF) : 0
      let status = UCKeyTranslate(
        layout, UInt16(code), UInt16(kUCKeyActionDown), modifiers, keyboardType,
        OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeyState, chars.count, &length, &chars)
      guard status == noErr, length > 0 else { return nil }
      return String(utf16CodeUnits: chars, count: length)
    }
  }
}

/// Yapıştırma tuşunu düzen başına bir kez hesaplar; düzen değişince (ör. Q'dan F'ye geçince)
/// bir sonraki yapıştırmada yeniden bakar. Her yapıştırmada yalnız düzenin adı okunur.
@MainActor
final class PasteKeyResolver {
  struct Layout {
    /// Önbellek anahtarı: düzen adı ve klavye tipi (ANSI/ISO/JIS)
    let id: String
    let data: Data?
  }

  private let currentLayout: @MainActor () -> Layout?
  private var cachedID: String?
  private var cachedKeyCode = KeyboardLayout.fallbackKeyCode

  /// currentLayout testlerde değiştirilir; uygulamada sistemin geçerli düzeni
  init(currentLayout: @escaping @MainActor () -> Layout? = PasteKeyResolver.systemLayout) {
    self.currentLayout = currentLayout
  }

  /// Cmd ile birlikte gönderilecek "v" tuşu
  var keyCode: CGKeyCode {
    guard let layout = currentLayout() else { return KeyboardLayout.fallbackKeyCode }
    if layout.id == cachedID { return cachedKeyCode }
    let code = KeyboardLayout.keyCode(producing: "v", layoutData: layout.data)
    cachedID = layout.id
    cachedKeyCode = code
    Log.write("Klavye düzeni: \(layout.id), yapıştırma tuşu: \(code)")
    return code
  }

  /// Sistemin geçerli klavye düzeni. Japonca gibi giriş yöntemlerinde altındaki düzen;
  /// düzen verisi yoksa ASCII yazabilen düzen. (TIS ana iş parçacığında çağrılmalı.)
  static func systemLayout() -> Layout? {
    let keyboardType = LMGetKbdType()
    func layout(_ source: TISInputSource?) -> Layout? {
      guard let source,
        let data = property(source, kTISPropertyUnicodeKeyLayoutData) as? Data
      else { return nil }
      let name = property(source, kTISPropertyInputSourceID) as? String ?? "?"
      return Layout(id: "\(name)#\(keyboardType)", data: data)
    }
    return layout(TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue())
      ?? layout(TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue())
  }

  private static func property(_ source: TISInputSource, _ key: CFString) -> AnyObject? {
    guard let pointer = TISGetInputSourceProperty(source, key) else { return nil }
    return Unmanaged<AnyObject>.fromOpaque(pointer).takeUnretainedValue()
  }
}
