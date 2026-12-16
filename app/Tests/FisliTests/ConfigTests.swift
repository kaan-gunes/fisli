import XCTest

@testable import Fisli

final class ConfigTests: FisliTestCase {
  private func decode(_ json: String) throws -> Config {
    try JSONDecoder().decode(Config.self, from: Data(json.utf8))
  }

  func testEmptyFileGivesDefaults() throws {
    XCTAssertEqual(try decode("{}"), Config.defaults)
  }

  func testDefaults() {
    let config = Config.defaults
    XCTAssertEqual(config.language, "tr")
    XCTAssertEqual(config.idleMinutes, 10)
    XCTAssertEqual(config.hotkey, "fn+ctrl+option")
    XCTAssertEqual(config.selectedHotkey, .fnControlOption)
    XCTAssertNil(config.serverPath)
    XCTAssertEqual(config.modelPath, ModelCatalog.defaultModelPath)
    XCTAssertTrue(config.vocabulary.contains("Slack"))
    XCTAssertTrue(config.builtInMicWithBluetooth)
  }

  func testOldFileWithoutHotkey() throws {
    // Kısayol ayarı gelmeden önceki sürümün yazdığı dosya: eksik alan varsayılanla dolar
    let config = try decode(
      """
      {
        "idleMinutes" : 5,
        "language" : "tr",
        "modelPath" : "~/modeller/ggml-large-v3-q5_0.bin",
        "vocabulary" : ["Deniz", "Fisli"]
      }
      """)
    XCTAssertEqual(config.hotkey, "fn+ctrl+option")
    XCTAssertEqual(config.selectedHotkey, .fnControlOption)
    XCTAssertEqual(config.idleMinutes, 5)
    XCTAssertEqual(config.vocabulary, ["Deniz", "Fisli"])
    XCTAssertEqual(config.replacements, [])
    XCTAssertEqual(config.modelPath, "~/modeller/ggml-large-v3-q5_0.bin")
    XCTAssertNil(config.serverPath)
    XCTAssertTrue(config.builtInMicWithBluetooth)
  }

  func testBuiltInMicWithBluetoothField() throws {
    XCTAssertFalse(try decode(#"{ "builtInMicWithBluetooth": false }"#).builtInMicWithBluetooth)
    XCTAssertTrue(try decode(#"{ "builtInMicWithBluetooth": true }"#).builtInMicWithBluetooth)
    XCTAssertThrowsError(try decode(#"{ "builtInMicWithBluetooth": "evet" }"#))
  }

  func testEachMissingFieldFallsBackSeparately() throws {
    let config = try decode(#"{ "vocabulary": [], "hotkey": "fn", "serverPath": "~/bin/ws" }"#)
    XCTAssertEqual(config.vocabulary, [])
    XCTAssertEqual(config.selectedHotkey, .fn)
    XCTAssertEqual(config.serverPath, "~/bin/ws")
    XCTAssertEqual(config.modelPath, Config.defaults.modelPath)
    XCTAssertEqual(config.language, Config.defaults.language)
    XCTAssertEqual(config.idleMinutes, Config.defaults.idleMinutes)
  }

  func testUnknownFieldsAreIgnored() throws {
    XCTAssertEqual(try decode(#"{ "eskiAyar": true, "language": "en" }"#).language, "en")
  }

  func testWrongTypeThrows() {
    // ConfigStore bu durumda dosyaya dokunmadan varsayılanlarla çalışır
    XCTAssertThrowsError(try decode(#"{ "idleMinutes": "on" }"#))
    XCTAssertThrowsError(try decode(#"{ "vocabulary": "Slack" }"#))
    XCTAssertThrowsError(try decode("[]"))
  }

  func testRoundTrip() throws {
    var config = Config.defaults
    config.serverPath = "/tmp/whisper-server"
    config.selectedHotkey = .rightOption
    config.idleMinutes = 2.5
    config.builtInMicWithBluetooth = false
    let data = try JSONEncoder().encode(config)
    XCTAssertEqual(try JSONDecoder().decode(Config.self, from: data), config)
    let keys = try JSONSerialization.jsonObject(with: data) as? [String: Any]
    XCTAssertEqual(
      Set(keys?.keys.map { $0 } ?? []),
      [
        "modelPath", "serverPath", "language", "vocabulary", "replacements", "idleMinutes", "hotkey",
        "builtInMicWithBluetooth",
      ])
  }

  func testReplacementsField() throws {
    XCTAssertEqual(Config.defaults.replacements, [])
    let config = try decode(#"{ "replacements": ["Git Hub → GitHub", "bozuk satır"] }"#)
    XCTAssertEqual(config.replacements, ["Git Hub → GitHub", "bozuk satır"])
    XCTAssertEqual(config.replacementRules, [.init(find: "Git Hub", replacement: "GitHub")])
    XCTAssertEqual(config.vocabulary, Config.defaults.vocabulary)
  }

  func testHotkeyParsing() {
    XCTAssertEqual(Hotkey(config: nil), .fnControlOption)
    XCTAssertEqual(Hotkey(config: ""), .fnControlOption)
    XCTAssertEqual(Hotkey(config: "bilinmeyen"), .fnControlOption)
    XCTAssertEqual(Hotkey(config: "RIGHT-COMMAND"), .rightCommand)
    XCTAssertEqual(Hotkey(config: "right-option"), .rightOption)
    XCTAssertEqual(Hotkey(config: "Fn"), .fn)
    var config = Config.defaults
    config.hotkey = "saçma"
    XCTAssertEqual(config.selectedHotkey, .fnControlOption)
    config.selectedHotkey = .fn
    XCTAssertEqual(config.hotkey, "fn")
    config.selectedHotkey = Hotkey([.shift, .command])
    XCTAssertEqual(config.hotkey, "shift+command")
  }

  func testOldHotkeyValuesStillRead() throws {
    // Önceki sürümlerin yazdığı dört değer aynı kısayol olarak okunur, yazınca da aynı kalır
    let old: [String: Hotkey] = [
      "ctrl+option": .controlOption, "right-command": .rightCommand,
      "right-option": .rightOption, "fn": .fn,
    ]
    for (value, hotkey) in old {
      let config = try decode(#"{ "hotkey": "\#(value)" }"#)
      XCTAssertEqual(config.selectedHotkey, hotkey, value)
      XCTAssertEqual(hotkey.rawValue, value)
    }
  }

  func testCustomHotkeySurvivesSaving() throws {
    var config = Config.defaults
    config.selectedHotkey = Hotkey([.fn, .control, .option, .shift])
    let data = try JSONEncoder().encode(config)
    let read = try JSONDecoder().decode(Config.self, from: data)
    XCTAssertEqual(read.hotkey, "fn+ctrl+option+shift")
    XCTAssertEqual(read.selectedHotkey, Hotkey([.fn, .control, .option, .shift]))
  }

  func testPrompt() {
    // tr-en-bench'teki `app` sırası: terimler, doğal cümleler, sonda örnek cümle
    var config = Config.defaults
    config.vocabulary = ["Deniz", "Fisli"]
    XCTAssertEqual(
      config.prompt, "Deniz, Fisli. " + Config.naturalPrompt + " " + Config.codeSwitchSample)
    XCTAssertEqual(
      Config.defaults.prompt,
      Config.defaults.vocabulary.joined(separator: ", ") + ". " + Config.naturalPrompt + " "
        + Config.codeSwitchSample)
  }

  func testPromptWithoutVocabulary() {
    var config = Config.defaults
    config.vocabulary = []
    XCTAssertEqual(config.prompt, Config.naturalPrompt + " " + Config.codeSwitchSample)
  }

  /// Tek terimlik sözlük: ipucunda terimden başka `rest` varken ipucu tam `bytes` bayt olur
  private func vocabulary(promptBytes bytes: Int, rest: String) -> [String] {
    [String(repeating: "a", count: bytes - ", ".count - rest.utf8.count)]
  }

  private let allRest = Config.naturalPrompt + " " + Config.codeSwitchSample
  private let lastRest = Config.naturalLastSentence + " " + Config.codeSwitchSample

  func testPromptStepBoundaries() {
    XCTAssertTrue(Config.naturalPrompt.hasSuffix(" " + Config.naturalLastSentence))
    var config = Config.defaults

    // 1. adım: 560 bayta kadar üç doğal cümle
    for bytes in [559, 560] {
      config.vocabulary = vocabulary(promptBytes: bytes, rest: allRest)
      XCTAssertEqual(config.promptShape, .allSentences, "\(bytes)")
      XCTAssertEqual(config.prompt.utf8.count, bytes)
    }

    // 2. adım: yalnız son doğal cümle, aynı ayırıcılarla
    config.vocabulary = vocabulary(promptBytes: 561, rest: allRest)
    XCTAssertEqual(config.promptShape, .lastSentence)
    XCTAssertEqual(
      config.prompt,
      config.vocabulary[0] + ". " + Config.naturalLastSentence + " " + Config.codeSwitchSample)
    for bytes in [479, 480] {
      config.vocabulary = vocabulary(promptBytes: bytes, rest: lastRest)
      XCTAssertEqual(config.promptShape, .lastSentence, "\(bytes)")
      XCTAssertEqual(config.prompt.utf8.count, bytes)
    }

    // 3. adım: bugünkü yedek biçim, terimler ve örnek cümle
    config.vocabulary = vocabulary(promptBytes: 481, rest: lastRest)
    XCTAssertEqual(config.promptShape, .termsOnly)
    XCTAssertEqual(config.prompt, config.vocabulary[0] + ". " + Config.codeSwitchSample)
  }

  func testPromptStepsWithRealTerms() {
    // 16 terimlik gerçekçi sözlük (ipucu 534 bayt) üç cümleyle sığıyor
    let realTerms = [
      "Slack", "Notion", "Figma", "Jira", "Linear", "GitHub", "Vercel", "AWS", "Docker",
      "Google Docs", "ChatGPT", "Cursor", "PagerDuty", "Zoom", "Google Meet", "Supabase",
    ]
    var config = Config.defaults
    config.vocabulary = realTerms
    XCTAssertEqual(config.promptShape, .allSentences)
    config.vocabulary = realTerms + ["Kubernetes", "Terraform"]  // 557 bayt
    XCTAssertEqual(config.promptShape, .allSentences)
    config.vocabulary = realTerms + ["Kubernetes", "Terraform", "Datadog"]  // 566 bayt
    XCTAssertEqual(config.promptShape, .lastSentence)

    // Sınır bayt üzerinden: Türkçe harfli üç kısa terim karakterle sığardı, baytla sığmıyor
    config.vocabulary = realTerms + ["Şişecam", "Doğuş", "Ağaoğlu"]
    let full =
      config.vocabulary.joined(separator: ", ") + ". " + Config.naturalPrompt + " "
      + Config.codeSwitchSample
    XCTAssertLessThanOrEqual(full.count, Config.promptByteBudget)
    XCTAssertEqual(config.promptShape, .lastSentence)

    // Boş sözlük değişmedi: üç doğal cümle ve örnek cümle
    config.vocabulary = []
    XCTAssertEqual(config.promptShape, .allSentences)
  }

  func testPromptBudgetNote() {
    XCTAssertNil(Config.defaults.promptBudgetNote)
    var config = Config.defaults
    config.vocabulary = []
    XCTAssertNil(config.promptBudgetNote)

    // 2. adım: hafif not, üç cümleye dönmek için kaç harf
    config.vocabulary = vocabulary(promptBytes: 566, rest: allRest)
    XCTAssertEqual(config.promptBudgetNote?.level, .info)
    XCTAssertTrue(config.promptBudgetNote?.text.contains("yaklaşık 6 harf sil") == true)

    // 3. adım: turuncu not, bir cümlenin dönmesi için kaç harf
    config.vocabulary = vocabulary(promptBytes: 487, rest: lastRest)
    XCTAssertEqual(config.promptBudgetNote?.level, .warning)
    XCTAssertTrue(config.promptBudgetNote?.text.contains("yaklaşık 7 harf sil") == true)

    // Doğal cümlesiz ipucu 600 baytı geçince: baştaki terimler kesiliyor
    config.vocabulary = vocabulary(promptBytes: 600, rest: Config.codeSwitchSample)
    XCTAssertEqual(config.promptBudgetNote?.level, .warning)
    config.vocabulary = vocabulary(promptBytes: 612, rest: Config.codeSwitchSample)
    XCTAssertEqual(config.promptBudgetNote?.level, .critical)
    XCTAssertTrue(config.promptBudgetNote?.text.contains("yaklaşık 12 harf sil") == true)
  }

  func testRequestFields() {
    // tr-en-bench'teki `app` ayarıyla aynı istek
    let fields = WhisperEngine.formFields(language: "tr", prompt: "ipucu").map { "\($0)=\($1)" }
    XCTAssertEqual(
      fields,
      ["response_format=json", "temperature=0", "language=tr", "prompt=ipucu", "beam_size=5"])
  }

  func testSavedRecognitionOptionsReachRequest() throws {
    let decoder = JSONDecoder()
    let config = try decoder.decode(Config.self, from: Data(#"{"language":"auto","beamSize":2}"#.utf8))
    let fields = WhisperEngine.formFields(
      language: config.language, prompt: config.prompt, beamSize: config.beamSize)
    let values = Dictionary(uniqueKeysWithValues: fields)
    XCTAssertEqual(values["language"], "auto")
    XCTAssertEqual(values["beam_size"], "2")
    let invalid = try decoder.decode(Config.self, from: Data(#"{"beamSize":0}"#.utf8))
    XCTAssertEqual(invalid.beamSize, Config.defaults.beamSize)
  }

  func testPaths() {
    var config = Config.defaults
    config.modelPath = "~/modeller/a.bin"
    XCTAssertEqual(config.expandedModelPath, NSHomeDirectory() + "/modeller/a.bin")
    config.serverPath = "~/bin/whisper-server"
    XCTAssertEqual(config.resolvedServerPath, NSHomeDirectory() + "/bin/whisper-server")
    // Boşsa uygulamanın içindeki; testte uygulama paketi yok, depodaki kullanılır
    config.serverPath = ""
    XCTAssertEqual(config.resolvedServerPath, Config.fallbackServerPath)
    config.serverPath = nil
    XCTAssertEqual(config.resolvedServerPath, Config.fallbackServerPath)
  }

  func testServerPathOrder() {
    let bundled = "/Uygulama/Fisli.app/Contents/Resources/whisper-server"
    let fallback = "/depo/bin/whisper-server"
    XCTAssertEqual(
      Config.serverPath(setting: "~/ws", bundled: bundled, fallback: fallback),
      NSHomeDirectory() + "/ws")
    XCTAssertEqual(
      Config.serverPath(setting: "", bundled: bundled, fallback: fallback), bundled)
    XCTAssertEqual(
      Config.serverPath(setting: nil, bundled: bundled, fallback: fallback), bundled)
    XCTAssertEqual(
      Config.serverPath(setting: nil, bundled: nil, fallback: fallback), fallback)
  }

  func testFallbackServerPathIsRepositoryBin() {
    // swift test FISLI_APP_BUNDLE'sız derlenir: yedek yol depodaki bin/whisper-server.
    // Bu dosya app/Tests/FisliTests/ altında; depo kökü dört klasör yukarıda
    let root = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
    XCTAssertEqual(
      Config.fallbackServerPath, root.appendingPathComponent("bin/whisper-server").path)
  }
}
