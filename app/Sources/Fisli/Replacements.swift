import Foundation

/// Kullanıcının düzeltmeleri: Whisper'ın hep aynı biçimde yanlış yazdığı adlar için
/// "Git Hub → GitHub" gibi kurallar. Yazıya dökülen metne yapıştırmadan önce uygulanır.
/// Kurallar düz metin; düzenli ifade sözdizimi yok, nokta ya da parantez olduğu gibi aranır.
enum Replacements {
  struct Rule: Equatable {
    /// Aranan; içindeki boşluk dizileri tek boşluğa indirilmiş
    let find: String
    let replacement: String
  }

  /// "yanlış → doğru" ya da klavyede yazması kolay olan "yanlış -> doğru"
  static let separators = ["→", "->"]

  /// Bir satırı kurala çevirir. Boş satır, oku olmayan ya da bir yanı boş kalan satır nil.
  static func parse(_ line: String) -> Rule? {
    let found = separators.compactMap { line.range(of: $0) }.min { $0.lowerBound < $1.lowerBound }
    guard let found else { return nil }
    let find = tidy(line[..<found.lowerBound])
    let replacement = tidy(line[found.upperBound...])
    guard !find.isEmpty, !replacement.isEmpty,
      !separators.contains(where: { replacement.contains($0) })
    else { return nil }
    return Rule(find: find, replacement: replacement)
  }

  /// Okunabilen satırlar, uzun aranan önde: aynı yerde iki kural tutarsa uzun olan kazanır
  static func rules(from lines: [String]) -> [Rule] {
    lines.compactMap(parse).enumerated()
      .sorted { a, b in
        a.element.find.count != b.element.find.count
          ? a.element.find.count > b.element.find.count : a.offset < b.offset
      }
      .map(\.element)
  }

  /// Metni soldan sağa tek geçişte tarar. Konulan metin yeniden taranmaz, kurallar zincirlenmez.
  static func apply(_ rules: [Rule], to text: String) -> String {
    guard !rules.isEmpty, !text.isEmpty else { return text }
    let chars = Array(text)
    let patterns = rules.map { (find: Array($0.find), replacement: $0.replacement) }
    var result = ""
    var i = 0
    scan: while i < chars.count {
      for pattern in patterns where matches(pattern.find, in: chars, at: i) {
        result += pattern.replacement
        i += pattern.find.count
        continue scan
      }
      result.append(chars[i])
      i += 1
    }
    return result
  }

  /// Aranan i'de başlıyor mu: büyük/küçük harf ayrımsız, iki ucu da kelime sınırında.
  /// "base" kelimenin ortasında başlamaz ("Firebase") ya da bitmez ("Basecamp"); arkasından
  /// gelen kesme ve ek ("Git Hub'a") eşleşmeye girmez, olduğu gibi kalır.
  private static func matches(_ find: [Character], in chars: [Character], at i: Int) -> Bool {
    guard let first = find.first, let last = find.last, i + find.count <= chars.count else {
      return false
    }
    if isWordCharacter(first), i > 0, isWordCharacter(chars[i - 1]) { return false }
    let end = i + find.count
    if isWordCharacter(last), end < chars.count, isWordCharacter(chars[end]) { return false }
    return zip(find, chars[i..<end]).allSatisfy { sameLetter($0, $1) }
  }

  /// Türkçe harfler de harf sayılır: "Fiselçi" bir kelime, içinde "Fisel" aranmaz
  private static func isWordCharacter(_ c: Character) -> Bool {
    c.isLetter || c.isNumber
  }

  /// Büyük/küçük harf ayrımsız karşılaştırma. İ ile i, ı ile I aynı harf; ı ile i ayrı harf.
  /// Büyük I, İngilizce kelimede i'nin büyüğü de olabileceği için ikisine de uyar.
  private static func sameLetter(_ a: Character, _ b: Character) -> Bool {
    if a == b || (a.isWhitespace && b.isWhitespace) { return true }
    let fa = fold(a)
    let fb = fold(b)
    if fa == fb { return true }
    return (fa == "I" && (fb == "i" || fb == "ı")) || (fb == "I" && (fa == "i" || fa == "ı"))
  }

  /// Karşılaştırma için küçük harf. Kesme işaretinin kıvrık biçimi (’) düzüne (') çevrilir:
  /// macOS metin kutusu yazarken ' işaretini kendiliğinden ’ yapabiliyor.
  private static func fold(_ c: Character) -> String {
    switch c {
    case "İ": return "i"
    case "I": return "I"
    case "’": return "'"
    default: return String(c).lowercased()
    }
  }

  private static func tidy(_ text: Substring) -> String {
    text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }
}
