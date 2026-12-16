import Foundation

/// İndirilebilen bir konuşma tanıma modeli
struct ModelInfo: Hashable {
  /// Kullanıcıya görünen ad, ör. "Whisper large-v3"
  let title: String
  let fileName: String
  /// Bayt cinsinden tam boyut; indirme sonunda da kontrol edilir
  let size: Int64
  let sha256: String
  let url: URL
  var variant = ""

  var label: String { "\(title) (\(ByteFormat.modelSize(size)))" }
  var variantLabel: String { variant.isEmpty ? title : "\(title) · \(variant)" }
}

struct ModelFamily: Identifiable {
  let title: String
  let description: String
  let variants: [ModelInfo]
  var id: String { title }
}

/// Türkçe destekleyen modeller, öneri sırasıyla.
enum ModelCatalog {
  private static let whisperURL = "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/"

  private static let whisperFamilies: [ModelFamily] = [
    family("Whisper large-v3", "Türkçe-İngilizce karışık dikte için Fisli’nin önerdiği model.", baseURL: whisperURL, files: [
      ("ggml-large-v3-q5_0.bin", "Q5_0", 1_081_140_203,
        "d75795ecff3f83b5faa89d1900604ad8c780abd5739fae406de19f23ecd98ad1"),
      ("ggml-large-v3.bin", "F16", 3_095_033_483,
        "64d182b440b98d5203c4f9bd541544d84c605196c4f7b845dfa11fb23594d1e2"),
    ]),
    family("Whisper large-v3 turbo", "Large-v3’ün daha hızlı çalışmak üzere küçültülmüş sürümü.", baseURL: whisperURL, files: [
      ("ggml-large-v3-turbo-q5_0.bin", "Q5_0", 574_041_195,
        "394221709cd5ad1f40c46e6031ca61bce88931e6e088c188294c6d5a55ffa7e2"),
      ("ggml-large-v3-turbo-q8_0.bin", "Q8_0", 874_188_075,
        "317eb69c11673c9de1e1f0d459b253999804ec71ac4c23c17ecf5fbe24e259a1"),
      ("ggml-large-v3-turbo.bin", "F16", 1_624_555_275,
        "1fc70f774d38eb169993ac391eea357ef47c88757ef72ee5943879b7e8e2bc69"),
    ]),
    family("Whisper medium", "Large ve Small arasında boyut ve işlem yükü.", baseURL: whisperURL, files: [
      ("ggml-medium-q5_0.bin", "Q5_0", 539_212_467,
        "19fea4b380c3a618ec4723c3eef2eb785ffba0d0538cf43f8f235e7b3b34220f"),
      ("ggml-medium-q8_0.bin", "Q8_0", 823_369_779,
        "42a1ffcbe4167d224232443396968db4d02d4e8e87e213d3ee2e03095dea6502"),
      ("ggml-medium.bin", "F16", 1_533_763_059,
        "6c14d5adee5f86394037b4e4e8b59f1673b6cee10e3cf0b11bbdbee79c156208"),
    ]),
    family("Whisper small", "Daha az bellek ve disk alanı isteyen çok dilli model.", baseURL: whisperURL, files: [
      ("ggml-small-q5_1.bin", "Q5_1", 190_085_487,
        "ae85e4a935d7a567bd102fe55afc16bb595bdb618e11b2fc7591bc08120411bb"),
      ("ggml-small-q8_0.bin", "Q8_0", 264_464_607,
        "49c8fb02b65e6049d5fa6c04f81f53b867b5ec9540406812c643f177317f779f"),
      ("ggml-small.bin", "F16", 487_601_967,
        "1be3a9b2063867b937e64e2ec7483364a79917e157fa98c5d94b5c1fffea987b"),
    ]),
    family("Whisper base", "Hız ve düşük bellek kullanımı için küçük bir Whisper modeli.", baseURL: whisperURL, files: [
      ("ggml-base-q5_1.bin", "Q5_1", 59_707_625,
        "422f1ae452ade6f30a004d7e5c6a43195e4433bc370bf23fac9cc591f01a8898"),
      ("ggml-base-q8_0.bin", "Q8_0", 81_768_585,
        "c577b9a86e7e048a0b7eada054f4dd79a56bbfa911fbdacf900ac5b567cbb7d9"),
      ("ggml-base.bin", "F16", 147_951_465,
        "60ed5bc3dd14eea856493d334349b405782ddcaf0028d4b5df4088345fba2efe"),
    ]),
    family("Whisper tiny", "En küçük Whisper modeli. Kısa ve net dikteler için denenebilir.", baseURL: whisperURL, files: [
      ("ggml-tiny-q5_1.bin", "Q5_1", 32_152_673,
        "818710568da3ca15689e31a743197b520007872ff9576237bda97bd1b469c3d7"),
      ("ggml-tiny-q8_0.bin", "Q8_0", 43_537_433,
        "c2085835d3f50733e2ff6e4b41ae8a2b8d8110461e18821b09a15c40c42d1cca"),
      ("ggml-tiny.bin", "F16", 77_691_713,
        "be07e048e1e599ad46341c8d2a135645097a538221678b7acdd1b1919c6e1b21"),
    ]),
    family("Whisper large-v2", "Whisper large serisinin önceki çok dilli modeli.", baseURL: whisperURL, files: [
      ("ggml-large-v2-q5_0.bin", "Q5_0", 1_080_732_091,
        "3a214837221e4530dbc1fe8d734f302af393eb30bd0ed046042ebf4baf70f6f2"),
      ("ggml-large-v2-q8_0.bin", "Q8_0", 1_656_129_691,
        "fef54e6d898246a65c8285bfa83bd1807e27fadf54d5d4e81754c47634737e8c"),
      ("ggml-large-v2.bin", "F16", 3_094_623_691,
        "9a423fe4d40c82774b6af34115b8b935f34152246eb19e80e376071d3f999487"),
    ]),
    family("Whisper large-v1", "Whisper large serisinin ilk çok dilli modeli.", baseURL: whisperURL, files: [
      ("ggml-large-v1.bin", "F16", 3_094_623_691,
        "7d99f41a10525d0206bddadd86760181fa920438b6b33237e3118ff6c83bb53d"),
    ]),
  ]

  private static let ggufFamilies: [ModelFamily] = [
    family("Qwen3-ASR 0.6B", "Qwen’in daha küçük, 30 dilli konuşma tanıma modeli.",
      baseURL: "https://huggingface.co/handy-computer/Qwen3-ASR-0.6B-gguf/resolve/7e7c69a577fa2725dfedbe34b5e999336e30a19b/",
      files: [
        ("Qwen3-ASR-0.6B-Q5_K_M.gguf", "Q5_K_M", 645_356_192,
          "062a7bcb18675c2fe5ffd0e8b354eac6a1ceada9b2af9ef7168746ae16b54358"),
        ("Qwen3-ASR-0.6B-Q8_0.gguf", "Q8_0", 850_423_456,
          "f081b2d5e23bd669d92cc331d722a8a0681943b8e6f34b48996fd5c319b5acd8"),
      ]),
    family("Qwen3-ASR 1.7B", "Qwen’in daha büyük, 30 dilli konuşma tanıma modeli.",
      baseURL: "https://huggingface.co/handy-computer/Qwen3-ASR-1.7B-gguf/resolve/0e0a596e3959c3f3f2ab7d443a5b6f0f4a4bba6f/",
      files: [
        ("Qwen3-ASR-1.7B-Q5_K_M.gguf", "Q5_K_M", 1_517_290_464,
          "034c557fe92ff8fcd9a9c041cbdaad347be0a86a58d3a348f63cf3f0180879d0"),
        ("Qwen3-ASR-1.7B-Q8_0.gguf", "Q8_0", 2_185_030_624,
          "9a0d81792dfea2d5f278b8a63deb3ea6e02139ce42c2301f32ea19c4f77526b7"),
      ]),
  ]

  static let families = [whisperFamilies[0], whisperFamilies[1]] + ggufFamilies
    + Array(whisperFamilies.dropFirst(2))
  static let all = families.flatMap(\.variants)
  static let largeV3 = whisperFamilies[0].variants[0]
  static let turbo = whisperFamilies[1].variants[0]
  static let small = whisperFamilies[3].variants[0]

  private static func family(
    _ title: String, _ description: String, baseURL: String,
    files: [(name: String, variant: String, size: Int64, sha256: String)]
  ) -> ModelFamily {
    ModelFamily(title: title, description: description, variants: files.map { file in
      ModelInfo(title: title, fileName: file.name, size: file.size, sha256: file.sha256,
        url: URL(string: baseURL + file.name)!, variant: file.variant)
    })
  }

  static func usesGGUF(_ path: String) -> Bool {
    (path as NSString).pathExtension.lowercased() == "gguf"
  }

  /// Yöneticiye eklenmiş dosyalar ve eski config.json ile seçilmiş özel dosya.
  static func localModels(for config: Config) -> [String] {
    var seen = Set<String>()
    return ([config.modelPath] + config.localModelPaths)
      .map { ($0 as NSString).expandingTildeInPath }
      .filter { path in
        let managed = (path as NSString).deletingLastPathComponent == modelsDirectory.path
        return (!managed || model(forPath: path) == nil)
          && isModelFile(at: path) && seen.insert(path).inserted
      }
  }

  static func canImport(_ url: URL) -> Bool {
    let ext = url.pathExtension.lowercased()
    guard ["bin", "gguf"].contains(ext), isModelFile(at: url.path),
      let file = try? FileHandle(forReadingFrom: url)
    else { return false }
    defer { try? file.close() }
    let magic = try? file.read(upToCount: 4)
    return magic == Data((ext == "gguf" ? "GGUF" : "lmgg").utf8)
  }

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
    let name = (path as NSString).lastPathComponent
    return all.first { $0.fileName == name }
  }

  /// Model diskte varsa tam yolu. Bakılan yerler: ayarlardaki yol, modeller klasörü
  /// ve ayarlardaki modelin durduğu klasör (elle indirilmiş modeller yan yana durur).
  /// modelsDirectory yalnız testlerde değişir.
  static func installedPath(
    of model: ModelInfo, config: Config, modelsDirectory: URL = ModelCatalog.modelsDirectory
  ) -> String? {
    let current = config.expandedModelPath
    if (current as NSString).lastPathComponent == model.fileName, isModelFile(at: current) {
      return current
    }
    let candidates = [
      modelsDirectory.path,
      (current as NSString).deletingLastPathComponent,
    ]
    for directory in candidates {
      let path = (directory as NSString).appendingPathComponent(model.fileName)
      if isModelFile(at: path) { return path }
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

  static func isModelFile(at path: String) -> Bool {
    var isDirectory: ObjCBool = false
    return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory)
      && !isDirectory.boolValue
  }

  /// Önce kayıtlı dosya, yoksa öneri sırasındaki ilk yüklü model.
  static func anyInstalledPath(
    for config: Config, modelsDirectory: URL = ModelCatalog.modelsDirectory
  ) -> String? {
    if isModelFile(at: config.expandedModelPath) {
      return config.expandedModelPath
    }
    for model in all {
      if let path = installedPath(of: model, config: config, modelsDirectory: modelsDirectory) {
        return path
      }
    }
    return localModels(for: config).first
  }
}

/// Türkçe biçimde boyutlar: "1,1 GB", "312 MB"
enum ByteFormat {
  private static let locale = Locale(identifier: "tr_TR")

  static func modelSize(_ bytes: Int64) -> String {
    bytes < 1_000_000_000 ? megabytes(bytes) : gigabytes(bytes)
  }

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
