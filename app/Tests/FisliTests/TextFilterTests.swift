import XCTest

@testable import Fisli

final class TextFilterTests: FisliTestCase {
  private let prompt = Config.defaults.prompt

  func testKeepsNormalSpeech() {
    XCTAssertEqual(
      TextFilter.clean("Toplantıyı yarına alalım, report'u Slack'e atarım.", prompt: prompt),
      "Toplantıyı yarına alalım, report'u Slack'e atarım.")
  }

  func testDropsSubtitleHallucinations() {
    let lines = [
      "Altyazı M.K.", "  altyazı m.k.  ", "Altyazı MK", "ALTYAZI M.K.",
      "İzlediğiniz için teşekkürler.", "İzlediğiniz için teşekkür ederim!",
      "Abone olmayı unutmayın.", "Thank you for watching.", "Thanks for watching!",
      "[Müzik]", "(müzik)", "[MUSIC]", "[BLANK_AUDIO]", "(Sessizlik)",
    ]
    for line in lines {
      XCTAssertEqual(TextFilter.clean(line, prompt: prompt), "", line)
    }
  }

  func testKeepsHallucinationWordsInsideRealSpeech() {
    let text = "Altyazı M.K. diye bir kanal var mı, bakar mısın?"
    XCTAssertEqual(TextFilter.clean(text, prompt: prompt), text)
  }

  func testDropsPromptEcho() {
    // Anlaşılmayan seste Whisper ipucunu geri okuyabiliyor: örnek cümle, sözlük ya da ikisi birden
    XCTAssertEqual(TextFilter.clean(Config.codeSwitchSample, prompt: prompt), "")
    XCTAssertEqual(
      TextFilter.clean(Config.defaults.vocabulary.joined(separator: ", ") + ".", prompt: prompt), "")
    XCTAssertEqual(TextFilter.clean(prompt, prompt: prompt), "")
    XCTAssertEqual(TextFilter.clean(" \(prompt.uppercased())\n", prompt: prompt), "")
    // Doğal cümlelerden biri tek başına
    XCTAssertEqual(
      TextFilter.clean(
        "Notion'daki notları Linear issue'larına çevirdim; Figma, Jira ve Supabase tarafına da Cursor'da baktım.",
        prompt: prompt), "")
  }

  func testPromptEchoWithoutVocabulary() {
    var config = Config.defaults
    config.vocabulary = []
    XCTAssertEqual(config.prompt, Config.naturalPrompt + " " + Config.codeSwitchSample)
    XCTAssertEqual(TextFilter.clean(Config.codeSwitchSample, prompt: config.prompt), "")
    XCTAssertEqual(TextFilter.clean("Slack", prompt: config.prompt), "Slack")
  }

  func testJoinsLinesAndTrimsWhitespace() {
    XCTAssertEqual(TextFilter.clean("  Merhaba\n\n   dünya  ", prompt: prompt), "Merhaba dünya")
    XCTAssertEqual(
      TextFilter.clean("Birinci satır.\r\nİkinci satır.\n", prompt: prompt),
      "Birinci satır. İkinci satır.")
    XCTAssertEqual(TextFilter.clean("\tTamam\t", prompt: prompt), "Tamam")
  }

  func testEmptyAndPunctuationOnly() {
    XCTAssertEqual(TextFilter.clean("", prompt: prompt), "")
    XCTAssertEqual(TextFilter.clean(" \n\t ", prompt: prompt), "")
    XCTAssertEqual(TextFilter.clean("...", prompt: prompt), "")
    XCTAssertEqual(TextFilter.clean(" - ", prompt: prompt), "")
  }
}
