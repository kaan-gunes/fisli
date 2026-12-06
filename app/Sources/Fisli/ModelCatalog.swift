import Foundation

/// İndirilebilen whisper.cpp modellerinden biri
struct ModelInfo: Identifiable, Hashable {
  let id: String
  /// Kullanıcıya görünen ad: "Doğru", "Hızlı"
  let title: String
  /// Bir satırlık açıklama
  let detail: String
  let fileName: String
  /// Bayt cinsinden tam boyut; indirme sonunda da kontrol edilir
  let size: Int64
  let sha256: String
  let url: URL

  /// "Doğru (1,1 GB)"
  var label: String { "\(title) (\(ByteFormat.gigabytes(size)))" }
}

/// Uygulamanın tanıdığı modeller ve nerede durdukları
enum ModelCatalog {
  private static let baseURL = "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/"

  static let accurate = model(
    id: "accurate", title: "Doğru", detail: "En iyi sonuç. Varsayılan.",
    fileName: "ggml-large-v3-q5_0.bin", size: 1_081_140_203,
    sha256: "d75795ecff3f83b5faa89d1900604ad8c780abd5739fae406de19f23ecd98ad1")

  static let fast = model(
    id: "fast", title: "Hızlı", detail: "Daha hızlı ve hafif, doğruluğu biraz daha düşük.",
    fileName: "ggml-large-v3-turbo-q5_0.bin", size: 574_041_195,
    sha256: "394221709cd5ad1f40c46e6031ca61bce88931e6e088c188294c6d5a55ffa7e2")

  static let all = [accurate, fast]

  /// Yeni kurulumlarda modellerin indiği yer
  static let modelsDirectory = Config.directory.appendingPathComponent("models", isDirectory: true)

  /// Yeni kurulumun config.json'una yazılan yol
  static var defaultModelPath: String {
    (modelsDirectory.appendingPathComponent(accurate.fileName).path as NSString)
      .abbreviatingWithTildeInPath
  }

  /// Ayarlardaki model yolu katalogdaki hangi modeli gösteriyor (dosya adına göre)
  static func model(forPath path: String) -> ModelInfo? {
    let name = (path as NSString).lastPathComponent
    return all.first { $0.fileName == name }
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

  /// Kullanılabilir bir model var mı: ayarlardaki dosya ya da katalogdaki modellerden biri
  static func hasInstalledModel(
    _ config: Config, modelsDirectory: URL = ModelCatalog.modelsDirectory
  ) -> Bool {
    anyInstalledPath(for: config, modelsDirectory: modelsDirectory) != nil
  }

  /// Önce ayarlardaki dosya, yoksa katalog sırasıyla ilk yüklü model
  static func anyInstalledPath(
    for config: Config, modelsDirectory: URL = ModelCatalog.modelsDirectory
  ) -> String? {
    if FileManager.default.fileExists(atPath: config.expandedModelPath) {
      return config.expandedModelPath
    }
    for model in all {
      if let path = installedPath(of: model, config: config, modelsDirectory: modelsDirectory) {
        return path
      }
    }
    return nil
  }

  private static func model(
    id: String, title: String, detail: String, fileName: String, size: Int64, sha256: String
  ) -> ModelInfo {
    ModelInfo(
      id: id, title: title, detail: detail, fileName: fileName, size: size, sha256: sha256,
      url: URL(string: baseURL + fileName)!)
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
