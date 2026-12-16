import Foundation

/// ~/Library/Application Support/Fisli/config.json. İlk açılışta varsayılanlarla yazılır.
/// Okuma ve yazma ConfigStore'da; burada yalnız alanlar ve varsayılanlar var.
struct Config: Codable, Equatable {
  /// whisper.cpp ggml modeli
  var modelPath: String
  var localModelPaths: [String]
  /// Boş bırakılırsa uygulamanın içindeki whisper-server kullanılır
  var serverPath: String?
  /// "tr": dil tespitini atlar, testte en iyisi buydu
  var language: String
  /// Whisper'ın her adımda tartacağı aday sayısı
  var beamSize: Int
  /// Sık kullandığın adlar ve terimler; Whisper'a ipucu olarak verilir
  var vocabulary: [String]
  /// Düzeltmeler, satır satır: "Git Hub → GitHub" (-> da olur). Bkz. Replacements
  var replacements: [String]
  /// Son kullanımdan bu kadar dakika sonra model bellekten atılır
  var idleMinutes: Double
  /// Bas-konuş kısayolu: + ile birleşen tuş adları (fn, ctrl, option, shift, command); "right-"
  /// öneki yalnız sağdaki tuşu sayar. Varsayılan "fn+ctrl+option"; eski sürümlerin yazdığı
  /// "ctrl+option", "right-command", "right-option" ve "fn" aynen okunur. Bkz. Hotkey
  var hotkey: String?
  /// Varsayılan giriş Bluetooth kulaklıksa Mac'in kendi mikrofonundan (yoksa kablolu bir
  /// mikrofondan) kaydet: kulaklığın mikrofonu açılınca kulaklık görüşme moduna geçer, müzik
  /// bozulur. Bkz. AudioInput.captureDevice
  var builtInMicWithBluetooth: Bool

  static let directory = FileManager.default.urls(
    for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("Fisli", isDirectory: true)
  static let fileURL = directory.appendingPathComponent("config.json")

  static let defaults = Config(
    modelPath: ModelCatalog.defaultModelPath,
    localModelPaths: [],
    serverPath: nil,
    language: "tr",
    beamSize: 5,
    vocabulary: [
      "Slack", "Notion", "Figma", "Jira", "Linear", "GitHub", "Vercel", "AWS", "ChatGPT",
      "Cursor", "PagerDuty", "Zoom", "Google Meet", "Supabase",
    ],
    replacements: [],
    idleMinutes: 10,
    hotkey: Hotkey.standard.rawValue,
    builtInMicWithBluetooth: true
  )

  /// Uyku süresi için ayarlar penceresinin izin verdiği aralık (dakika)
  static let idleMinutesRange = 1...120
  static let beamSizeRange = 1...8

  /// TapWisper'ın karışık konuşma için Whisper'a verdiği örnek cümle
  static let codeSwitchSample = "Tamam, meeting sonrası report dosyasını Drive üzerinden atarım."

  /// Doğal, ekli karışık cümleler Whisper'a "Terim'ek" yazımını öğretiyor (tr-en-bench'te ölçüldü)
  static let naturalPrompt =
    "Copilot'la yazdığım branch'i GitHub'a push'ladım, Vercel preview'ı açılınca Slack'ten haber veririm. "
    + "Notion'daki notları Linear issue'larına çevirdim; Figma, Jira ve Supabase tarafına da Cursor'da baktım. "
    + naturalLastSentence

  /// Doğal cümlelerin sonuncusu; sözlük uzayınca ipucunda yalnız bu kalır
  static let naturalLastSentence =
    "ChatGPT'ye de Perplexity'ye de sordum, AWS alert'i PagerDuty'den geldi, Zoom'da ya da Google Meet'te konuşuruz."

  /// whisper.cpp (v1.9.5) istemin yalnız son 223 jetonunu tutar; fazlası baştan, yani sözlükten
  /// kesilir. Bu yüzden ipucu sözlük uzadıkça kısalır: en çok 560 baytsa üç doğal cümleyle, en çok
  /// 480 baytsa yalnız sonuncusuyla, daha uzunsa doğal cümlesiz. Sınırlar UTF-8 bayt: ş, ğ, ı gibi
  /// harfler 2 sayılır, whisper.cpp de kelimeyi bu harflerde bölüp daha çok jeton harcıyor.
  /// tr-en-bench'te 201 benzetilmiş sözlük whisper.cpp'nin kendi jeton sayacıyla denendi: ilk iki
  /// adım hiç 215 jetonu geçmedi.
  static let promptByteBudget = 560
  static let lastSentencePromptByteBudget = 480
  /// Doğal cümlesiz ipucu bunu geçerse baştaki terimler büyük olasılıkla kesiliyor (60-70 terim;
  /// Türkçe harfli listede daha erken). Ayarlar'da kırmızı uyarı çıkar.
  static let termsOnlyPromptWarningBytes = 600

  /// İpucunun sözlüğün uzunluğuna göre aldığı biçim
  enum PromptShape: Equatable {
    /// Terimler, üç doğal cümle, örnek cümle
    case allSentences
    /// Terimler, son doğal cümle, örnek cümle
    case lastSentence
    /// Terimler, örnek cümle
    case termsOnly
  }

  var promptShape: PromptShape {
    if prompt(with: Config.naturalPrompt).utf8.count <= Config.promptByteBudget {
      return .allSentences
    }
    if prompt(with: Config.naturalLastSentence).utf8.count <= Config.lastSentencePromptByteBudget {
      return .lastSentence
    }
    return .termsOnly
  }

  /// tr-en-bench'teki `app` ayarı: terimler, doğal cümleler, sonda örnek cümle (Whisper sonu
  /// daha çok önemsiyor). Sözlük uzadıkça doğal cümleler azalır, terimler kesilmesin.
  var prompt: String {
    switch promptShape {
    case .allSentences: return prompt(with: Config.naturalPrompt)
    case .lastSentence: return prompt(with: Config.naturalLastSentence)
    case .termsOnly: return vocabularyPrefix + Config.codeSwitchSample
    }
  }

  /// Ayarlar'da sözlüğün altında çıkan not
  struct PromptNote: Equatable {
    enum Level { case info, warning, critical }
    let level: Level
    let text: String
  }

  /// Üç doğal cümle de gidiyorsa nil. Bayt fazlası harf sayısı olarak verilir: Türkçe harf 2 bayt,
  /// yani söylenen sayı yeter de artar.
  var promptBudgetNote: PromptNote? {
    switch promptShape {
    case .allSentences:
      return nil
    case .lastSentence:
      let excess = prompt(with: Config.naturalPrompt).utf8.count - Config.promptByteBudget
      return PromptNote(
        level: .info,
        text: "Sözlük uzun olduğu için üç örnek cümleden yalnız biri kullanılıyor, terimlerin hepsi "
          + "yine Whisper'a gidiyor. Üçü de kullanılsın istersen listeden yaklaşık \(excess) harf sil.")
    case .termsOnly:
      let termsOnly = prompt.utf8.count
      if termsOnly > Config.termsOnlyPromptWarningBytes {
        return PromptNote(
          level: .critical,
          text: "Sözlük çok uzun: Whisper listenin başındaki terimleri görmüyor. Hepsini görmesi "
            + "için listeden yaklaşık \(termsOnly - Config.termsOnlyPromptWarningBytes) harf sil.")
      }
      let excess =
        prompt(with: Config.naturalLastSentence).utf8.count - Config.lastSentencePromptByteBudget
      return PromptNote(
        level: .warning,
        text: "Sözlük uzun: Whisper'a terimlerle birlikte giden örnek cümleler kapatıldı, terimlerin "
          + "hepsi yine gidiyor. Örnek cümleler İngilizce terimleri daha doğru yazdırıyor; birinin "
          + "geri gelmesi için listeden yaklaşık \(excess) harf sil.")
    }
  }

  private var vocabularyPrefix: String {
    vocabulary.isEmpty ? "" : vocabulary.joined(separator: ", ") + ". "
  }

  /// Terimler, verilen doğal cümleler, sonda örnek cümle
  private func prompt(with sentences: String) -> String {
    vocabularyPrefix + sentences + " " + Config.codeSwitchSample
  }

  /// Okunabilen düzeltmeler, uzun aranan önde
  var replacementRules: [Replacements.Rule] { Replacements.rules(from: replacements) }

  var selectedHotkey: Hotkey {
    get { Hotkey(config: hotkey) }
    set { hotkey = newValue.rawValue }
  }

  var expandedModelPath: String { (modelPath as NSString).expandingTildeInPath }
  var recognitionPrompt: String { ModelCatalog.usesGGUF(modelPath) ? "" : prompt }

  /// Sıra: ayarlardaki serverPath, uygulamanın içindeki whisper-server, yedek yol
  var resolvedServerPath: String {
    Config.serverPath(
      setting: serverPath,
      bundled: Bundle.main.url(forResource: "whisper-server", withExtension: nil)?.path)
  }

  static func serverPath(
    setting: String?, bundled: String?, fallback: String = fallbackServerPath
  ) -> String {
    if let setting, !setting.isEmpty { return (setting as NSString).expandingTildeInPath }
    return bundled ?? fallback
  }

  #if FISLI_APP_BUNDLE
    /// Fisli.app derlemesi (scripts/build-app.sh): sunucu paketin içinde olmalı. Depo yolu
    /// derlenmez, derleyen makinenin yolu uygulamaya girmesin; dosya yoksa hata bu yolu gösterir.
    static let fallbackServerPath = Bundle.main.bundleURL
      .appendingPathComponent("Contents/Resources/whisper-server").path
  #else
    /// Depo kökündeki bin/whisper-server: klondan `swift build` ile çalışırken uygulama paketi
    /// yok. Yol derleme anında bu dosyanın yerinden çıkarılır (app/Sources/Fisli/Config.swift).
    static let fallbackServerPath = URL(fileURLWithPath: #filePath)
      .deletingLastPathComponent()  // Fisli
      .deletingLastPathComponent()  // Sources
      .deletingLastPathComponent()  // app
      .deletingLastPathComponent()  // depo kökü
      .appendingPathComponent("bin/whisper-server").path
  #endif
}

extension Config {
  private enum CodingKeys: String, CodingKey {
    case modelPath, serverPath, language, vocabulary, replacements, idleMinutes, hotkey
    case builtInMicWithBluetooth, beamSize, localModelPaths
  }

  /// Eksik alanlar varsayılanla dolar: elle yazılmış ya da eski sürümden kalan dosyalar da açılır
  init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    let fallback = Config.defaults
    modelPath = try values.decodeIfPresent(String.self, forKey: .modelPath) ?? fallback.modelPath
    localModelPaths = try values.decodeIfPresent([String].self, forKey: .localModelPaths) ?? []
    serverPath = try values.decodeIfPresent(String.self, forKey: .serverPath)
    language = try values.decodeIfPresent(String.self, forKey: .language) ?? fallback.language
    let savedBeamSize = try values.decodeIfPresent(Int.self, forKey: .beamSize) ?? fallback.beamSize
    beamSize = Self.beamSizeRange.contains(savedBeamSize) ? savedBeamSize : fallback.beamSize
    vocabulary =
      try values.decodeIfPresent([String].self, forKey: .vocabulary) ?? fallback.vocabulary
    replacements =
      try values.decodeIfPresent([String].self, forKey: .replacements) ?? fallback.replacements
    idleMinutes =
      try values.decodeIfPresent(Double.self, forKey: .idleMinutes) ?? fallback.idleMinutes
    hotkey = try values.decodeIfPresent(String.self, forKey: .hotkey) ?? fallback.hotkey
    builtInMicWithBluetooth =
      try values.decodeIfPresent(Bool.self, forKey: .builtInMicWithBluetooth)
      ?? fallback.builtInMicWithBluetooth
  }
}

enum Log {
  static let fileURL = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("Logs/Fisli.log")

  /// Geliştirme komutları için: dosya yerine ekrana yaz
  static var printInstead = false

  /// Yalnız süre ve hata; söylenen metin günlüğe yazılmaz
  static func write(_ message: String) {
    if printInstead {
      print("günlük: \(message)")
      return
    }
    let line = "\(ISO8601DateFormatter().string(from: Date())) \(message)\n"
    guard let data = line.data(using: .utf8) else { return }
    if let handle = try? FileHandle(forWritingTo: fileURL) {
      handle.seekToEndOfFile()
      handle.write(data)
      try? handle.close()
    } else {
      try? data.write(to: fileURL)
    }
  }
}
