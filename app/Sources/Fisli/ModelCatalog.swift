import Foundation

/// İndirilebilen bir whisper.cpp modeli
struct ModelInfo: Hashable {
  /// Kullanıcıya görünen ad, ör. "Whisper large-v3"
  let title: String
  let fileName: String
  /// Bayt cinsinden tam boyut; indirme sonunda da kontrol edilir
  let size: Int64
  let sha256: String
  let url: URL

  /// "Whisper large-v3 (1,1 GB)"
  var label: String { "\(title) (\(ByteFormat.gigabytes(size)))" }
}

/// Uygulamanın indirdiği model ve nerede durduğu. Tek model var: large-v3 (q5_0). Başka bir ggml
/// modeli config.json'daki modelPath ile elle verilebilir; katalog onu tanımaz ama kullanılır.
enum ModelCatalog {
  private static let baseURL = "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/"

  static let largeV3 = ModelInfo(
    title: "Whisper large-v3", fileName: "ggml-large-v3-q5_0.bin", size: 1_081_140_203,
    sha256: "d75795ecff3f83b5faa89d1900604ad8c780abd5739fae406de19f23ecd98ad1",
    url: URL(string: baseURL + "ggml-large-v3-q5_0.bin")!)

  /// Yeni kurulumlarda modellerin indiği yer
  static let modelsDirectory = Config.directory.appendingPathComponent("models", isDirectory: true)

  /// Yeni kurulumun config.json'una yazılan yol
  static var defaultModelPath: String {
    (modelsDirectory.appendingPathComponent(largeV3.fileName).path as NSString)
      .abbreviatingWithTildeInPath
  }

  /// Ayarlardaki model yolu katalogdaki modeli mi gösteriyor (dosya adına göre); elle verilmiş
  /// başka bir dosyaysa nil
  static func model(forPath path: String) -> ModelInfo? {
    (path as NSString).lastPathComponent == largeV3.fileName ? largeV3 : nil
  }

  /// Model diskte varsa tam yolu. Bakılan yerler: ayarlardaki yol, modeller klasörü
  /// ve ayarlardaki modelin durduğu klasör (elle indirilmiş modeller yan yana durur).
  /// modelsDirectory yalnız testlerde değişir.
  static func installedPath(
    of model: ModelInfo, config: Config, modelsDirectory: URL = ModelCatalog.modelsDirectory
  ) -> String? {
    let fm = FileManager.default
    let current = config.expandedModelPath
    if (current as NSString).lastPathComponent == model.fileName, fm.fileExists(atPath: current) {
      return current
    }
    let candidates = [
      modelsDirectory.path,
      (current as NSString).deletingLastPathComponent,
    ]
    for directory in candidates {
      let path = (directory as NSString).appendingPathComponent(model.fileName)
      if fm.fileExists(atPath: path) { return path }
    }
    return nil
  }

  static func isInstalled(
    _ model: ModelInfo, config: Config, modelsDirectory: URL = ModelCatalog.modelsDirectory
  ) -> Bool {
    installedPath(of: model, config: config, modelsDirectory: modelsDirectory) != nil
  }

  /// Kullanılabilir bir model var mı: ayarlardaki dosya ya da katalogdaki model
  static func hasInstalledModel(
    _ config: Config, modelsDirectory: URL = ModelCatalog.modelsDirectory
  ) -> Bool {
    anyInstalledPath(for: config, modelsDirectory: modelsDirectory) != nil
  }

  /// Önce ayarlardaki dosya (elle verilmiş bir model de olabilir), yoksa yüklü large-v3.
  /// Ayarlardaki dosya silinmişse (ör. eski sürümün ikinci modeli) ConfigStore buna geçer.
  static func anyInstalledPath(
    for config: Config, modelsDirectory: URL = ModelCatalog.modelsDirectory
  ) -> String? {
    if FileManager.default.fileExists(atPath: config.expandedModelPath) {
      return config.expandedModelPath
    }
    return installedPath(of: largeV3, config: config, modelsDirectory: modelsDirectory)
  }
}

/// Türkçe biçimde boyutlar: "1,1 GB", "312 MB"
enum ByteFormat {
  private static let locale = Locale(identifier: "tr_TR")

  static func gigabytes(_ bytes: Int64) -> String {
    let value = Double(bytes) / 1_000_000_000
    return value.formatted(.number.precision(.fractionLength(1)).locale(locale)) + " GB"
  }

  static func megabytes(_ bytes: Int64) -> String {
    let value = Double(bytes) / 1_000_000
    return value.formatted(.number.precision(.fractionLength(0)).locale(locale)) + " MB"
  }

  /// "312 / 1.081 MB"
  static func progress(_ done: Int64, of total: Int64) -> String {
    let doneMB = (Double(done) / 1_000_000).formatted(
      .number.precision(.fractionLength(0)).locale(locale))
    return "\(doneMB) / \(megabytes(total))"
  }
}
