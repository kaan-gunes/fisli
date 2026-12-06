import AppKit

/// Metni odaktaki alana yazar: panoya koyup Cmd+V gönderir, sonra panonun eski hâlini geri yükler.
/// Yöntem TapWisper'ın src/main/clipboard.ts dosyasındaki yaklaşımla aynı.
@MainActor
final class Paster {
  /// Cmd+V için klavye düzenine göre "v" tuşu (Türkçe F, Dvorak gibi düzenlerde 9 değil)
  private let pasteKey = PasteKeyResolver()

  func paste(_ text: String) {
    let board = NSPasteboard.general
    let saved: [[NSPasteboard.PasteboardType: Data]] =
      board.pasteboardItems?.map { item in
        var copy: [NSPasteboard.PasteboardType: Data] = [:]
        for type in item.types {
          if let data = item.data(forType: type) { copy[type] = data }
        }
        return copy
      } ?? []

    board.clearContents()
    board.setString(text, forType: .string)
    let ourChange = board.changeCount

    // Geçerli düzende "v" yazan tuş; ANSI ve Türkçe Q'da 9, Türkçe F'de 8, Dvorak'ta 47
    let key = pasteKey.keyCode
    let source = CGEventSource(stateID: .combinedSessionState)
    let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true)
    let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false)
    down?.flags = .maskCommand
    up?.flags = .maskCommand
    down?.post(tap: .cghidEventTap)
    up?.post(tap: .cghidEventTap)

    // Electron ve web uygulamaları panoyu geç okuyor; biraz bekle
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
      // Bu arada kullanıcı başka bir şey kopyaladıysa ona dokunma
      guard board.changeCount == ourChange, !saved.isEmpty else { return }
      board.clearContents()
      board.writeObjects(
        saved.map { copy in
          let item = NSPasteboardItem()
          for (type, data) in copy { item.setData(data, forType: type) }
          return item
        })
    }
  }
}

enum TextFilter {
  /// Whisper'ın sessizlikte uydurduğu, Türkçe altyazılardan öğrendiği kalıplar
  private static let hallucinations = [
    "altyazı m.k.", "altyazı mk", "izlediğiniz için teşekkürler", "izlediğiniz için teşekkür ederim",
    "abone olmayı unutmayın", "thank you for watching", "thanks for watching",
    "[müzik]", "(müzik)", "[music]", "[blank_audio]", "(sessizlik)",
  ]

  static func clean(_ raw: String, prompt: String) -> String {
    let text = raw.replacingOccurrences(of: #"\s*\n\s*"#, with: " ", options: .regularExpression)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    let normalized = normalize(text)
    guard !normalized.isEmpty else { return "" }
    if hallucinations.contains(where: { normalize($0) == normalized }) { return "" }
    // Anlaşılmayan seste Whisper ipucunu aynen geri okuyabiliyor: tamamını ya da bir cümlesini
    if normalize(prompt) == normalized { return "" }
    for sentence in prompt.components(separatedBy: ". ") where normalize(sentence) == normalized {
      return ""
    }
    return text
  }

  /// Türkçe küçük harf (İ → i), ardından ı → i: Whisper'ın "[BLANK_AUDIO]" ve "[MUSIC]"
  /// yazdıkları Türkçe kurala göre "blank_audıo" olup listedekiyle eşleşmiyordu
  private static func normalize(_ text: String) -> String {
    text.lowercased(with: Locale(identifier: "tr_TR"))
      .replacingOccurrences(of: "ı", with: "i")
      .components(separatedBy: CharacterSet.alphanumerics.inverted)
      .filter { !$0.isEmpty }
      .joined(separator: " ")
  }
}
