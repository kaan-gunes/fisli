import XCTest

@testable import Fisli

final class ReplacementsTests: FisliTestCase {
  private func apply(_ lines: [String], _ text: String) -> String {
    Replacements.apply(Replacements.rules(from: lines), to: text)
  }

  func testParse() {
    XCTAssertEqual(
      Replacements.parse("Git Hub → GitHub"),
      .init(find: "Git Hub", replacement: "GitHub"))
    XCTAssertEqual(
      Replacements.parse("  Git   Hub->GitHub  "),
      .init(find: "Git Hub", replacement: "GitHub"))
  }

  func testEmptyAndMalformedLinesAreIgnored() {
    for line in ["", "   ", "Git Hub", "Git Hub →", "→ GitHub", " -> ", "a → b → c", "a - > b"] {
      XCTAssertNil(Replacements.parse(line), line)
    }
    XCTAssertEqual(
      Replacements.rules(from: ["", "bozuk satır", "Git Hub -> GitHub"]),
      [.init(find: "Git Hub", replacement: "GitHub")])
  }

  func testKeepsTurkishSuffix() {
    let rules = ["Git Hub → GitHub"]
    XCTAssertEqual(apply(rules, "Git Hub'a push'ladım."), "GitHub'a push'ladım.")
    XCTAssertEqual(apply(rules, "Git Hub'ı açtım"), "GitHub'ı açtım")
    // macOS'in kıvrık kesmesi de olduğu gibi kalır
    XCTAssertEqual(apply(rules, "Git Hub’dan çektim"), "GitHub’dan çektim")
  }

  func testCaseInsensitive() {
    let rules = ["Supa base → Supabase"]
    XCTAssertEqual(apply(rules, "supa base ile"), "Supabase ile")
    XCTAssertEqual(apply(rules, "SUPA BASE ile"), "Supabase ile")
  }

  func testNeverMatchesInsideAWord() {
    let rules = ["Base → Supabase"]
    XCTAssertEqual(apply(rules, "Basecamp ve Firebase kalsın"), "Basecamp ve Firebase kalsın")
    XCTAssertEqual(apply(rules, "Base'e taşıdım, base."), "Supabase'e taşıdım, Supabase.")
  }

  func testTurkishLettersAreLetters() {
    let rules = ["Fisel → Fisli"]
    XCTAssertEqual(apply(rules, "Fiselçi"), "Fiselçi")
    XCTAssertEqual(apply(rules, "şFisel"), "şFisel")
    XCTAssertEqual(apply(rules, "Fisel'den yazdım"), "Fisli'den yazdım")
    XCTAssertEqual(apply(["bag → bug"], "bağ koptu, bag var"), "bağ koptu, bug var")
  }

  func testTurkishDottedAndDotlessI() {
    // İ ile i aynı harf
    XCTAssertEqual(apply(["istanbul → İstanbul"], "İSTANBUL'da"), "İstanbul'da")
    XCTAssertEqual(apply(["İnstagram → Instagram"], "instagram'a attım"), "Instagram'a attım")
    // ı ile I aynı harf, ı ile i ayrı harf
    XCTAssertEqual(apply(["ılık → sıcak"], "ILIK su"), "sıcak su")
    XCTAssertEqual(apply(["kir → leke"], "kır evi"), "kır evi")
    XCTAssertEqual(apply(["kir → leke"], "KİR var"), "leke var")
    // Büyük I İngilizce kelimede i'nin büyüğü
    XCTAssertEqual(apply(["github → GitHub"], "GITHUB'a attım"), "GitHub'a attım")
  }

  func testLongestRuleWins() {
    let rules = ["Git → git", "Git Hub → GitHub"]
    XCTAssertEqual(apply(rules, "Git Hub ve Git"), "GitHub ve git")
  }

  func testNoChainingAndNoRegex() {
    // Konulan metin yeniden taranmaz
    XCTAssertEqual(apply(["a → b", "b → c"], "a b"), "b c")
    // Nokta ve parantez olduğu gibi aranır
    XCTAssertEqual(apply(["node.js → Node.js"], "nodexjs ve node.js'i"), "nodexjs ve Node.js'i")
    XCTAssertEqual(apply(["(beta) → beta"], "sürüm (beta) çıktı"), "sürüm beta çıktı")
  }

  func testNoRulesLeavesTextAlone() {
    XCTAssertEqual(apply([], "Git Hub"), "Git Hub")
    XCTAssertEqual(apply(["Git Hub → GitHub"], ""), "")
  }
}
