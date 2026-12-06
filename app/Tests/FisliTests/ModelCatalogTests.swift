import XCTest

@testable import Fisli

final class ModelCatalogTests: FisliTestCase {
  func testCatalog() {
    XCTAssertEqual(ModelCatalog.all.map(\.id), ["accurate", "fast"])
    XCTAssertEqual(ModelCatalog.accurate.fileName, "ggml-large-v3-q5_0.bin")
    XCTAssertEqual(ModelCatalog.accurate.size, 1_081_140_203)
    XCTAssertEqual(ModelCatalog.fast.fileName, "ggml-large-v3-turbo-q5_0.bin")
    XCTAssertEqual(ModelCatalog.fast.size, 574_041_195)
    XCTAssertEqual(ModelCatalog.accurate.label, "Doğru (1,1 GB)")
    XCTAssertEqual(ModelCatalog.fast.label, "Hızlı (0,6 GB)")
  }

  func testChecksumsAndURLs() {
    let hex = CharacterSet(charactersIn: "0123456789abcdef")
    for model in ModelCatalog.all {
      XCTAssertEqual(model.sha256.count, 64, model.id)
      XCTAssertTrue(model.sha256.unicodeScalars.allSatisfy(hex.contains), model.id)
      XCTAssertEqual(
        model.url.absoluteString,
        "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/" + model.fileName)
    }
    XCTAssertEqual(
      ModelCatalog.accurate.sha256,
      "d75795ecff3f83b5faa89d1900604ad8c780abd5739fae406de19f23ecd98ad1")
    XCTAssertEqual(
      ModelCatalog.fast.sha256, "394221709cd5ad1f40c46e6031ca61bce88931e6e088c188294c6d5a55ffa7e2")
  }

  func testSHA256OfFile() throws {
    let url = try makeTemporaryDirectory().appendingPathComponent("abc.txt")
    try Data("abc".utf8).write(to: url)
    XCTAssertEqual(
      try ModelDownloader.sha256(of: url),
      "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
  }

  func testResumeDataCheck() {
    XCTAssertFalse(ModelDownloader.isUsableResumeData(Data("bozuk".utf8)))
    XCTAssertFalse(ModelDownloader.isUsableResumeData(Data()))
  }

  func testDefaultModelPath() {
    XCTAssertTrue(ModelCatalog.defaultModelPath.hasPrefix("~/"))
    XCTAssertTrue(ModelCatalog.defaultModelPath.hasSuffix("/Fisli/models/ggml-large-v3-q5_0.bin"))
  }

  func testModelForPath() {
    XCTAssertEqual(ModelCatalog.model(forPath: "~/x/ggml-large-v3-q5_0.bin"), ModelCatalog.accurate)
    XCTAssertEqual(ModelCatalog.model(forPath: "/a/ggml-large-v3-turbo-q5_0.bin"), ModelCatalog.fast)
    XCTAssertNil(ModelCatalog.model(forPath: "/a/ggml-small.bin"))
  }

  func testByteFormat() {
    XCTAssertEqual(ByteFormat.gigabytes(1_081_140_203), "1,1 GB")
    XCTAssertEqual(ByteFormat.megabytes(312_000_000), "312 MB")
    XCTAssertEqual(ByteFormat.progress(312_000_000, of: 1_081_140_203), "312 / 1.081 MB")
  }

  // MARK: Yüklü model bulma (geçici klasörlerle)

  /// root/models (modeller klasörü yerine) ve root/elle (elle indirilmiş modeller)
  private func makeFolders() throws -> (models: URL, manual: URL) {
    let root = try makeTemporaryDirectory()
    let models = root.appendingPathComponent("models", isDirectory: true)
    let manual = root.appendingPathComponent("elle", isDirectory: true)
    for url in [models, manual] {
      try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
    return (models, manual)
  }

  private func touch(_ url: URL) throws {
    try Data("model".utf8).write(to: url)
  }

  private func config(modelPath: URL) -> Config {
    var config = Config.defaults
    config.modelPath = modelPath.path
    return config
  }

  func testNothingInstalled() throws {
    let (models, manual) = try makeFolders()
    let config = config(modelPath: manual.appendingPathComponent(ModelCatalog.accurate.fileName))
    for model in ModelCatalog.all {
      XCTAssertNil(ModelCatalog.installedPath(of: model, config: config, modelsDirectory: models))
      XCTAssertFalse(ModelCatalog.isInstalled(model, config: config, modelsDirectory: models))
    }
    XCTAssertNil(ModelCatalog.anyInstalledPath(for: config, modelsDirectory: models))
    XCTAssertFalse(ModelCatalog.hasInstalledModel(config, modelsDirectory: models))
  }

  func testConfiguredPathIsFound() throws {
    let (models, manual) = try makeFolders()
    let file = manual.appendingPathComponent(ModelCatalog.accurate.fileName)
    try touch(file)
    let config = config(modelPath: file)
    XCTAssertEqual(
      ModelCatalog.installedPath(of: ModelCatalog.accurate, config: config, modelsDirectory: models), file.path)
    XCTAssertNil(ModelCatalog.installedPath(of: ModelCatalog.fast, config: config, modelsDirectory: models))
    XCTAssertEqual(ModelCatalog.anyInstalledPath(for: config, modelsDirectory: models), file.path)
  }

  func testModelsFolderIsFound() throws {
    let (models, manual) = try makeFolders()
    let fast = models.appendingPathComponent(ModelCatalog.fast.fileName)
    try touch(fast)
    // Ayarlardaki dosya yok; modeller klasöründeki Hızlı model bulunur
    let config = config(modelPath: manual.appendingPathComponent(ModelCatalog.accurate.fileName))
    XCTAssertEqual(
      ModelCatalog.installedPath(of: ModelCatalog.fast, config: config, modelsDirectory: models), fast.path)
    XCTAssertNil(ModelCatalog.installedPath(of: ModelCatalog.accurate, config: config, modelsDirectory: models))
    XCTAssertEqual(ModelCatalog.anyInstalledPath(for: config, modelsDirectory: models), fast.path)
    XCTAssertTrue(ModelCatalog.hasInstalledModel(config, modelsDirectory: models))
  }

  func testModelNextToConfiguredOneIsFound() throws {
    let (models, manual) = try makeFolders()
    let custom = manual.appendingPathComponent("ozel-model.bin")
    let fast = manual.appendingPathComponent(ModelCatalog.fast.fileName)
    try touch(custom)
    try touch(fast)
    let config = config(modelPath: custom)
    XCTAssertEqual(
      ModelCatalog.installedPath(of: ModelCatalog.fast, config: config, modelsDirectory: models), fast.path)
    // Ayarlardaki dosya varsa önce o
    XCTAssertEqual(ModelCatalog.anyInstalledPath(for: config, modelsDirectory: models), custom.path)
  }

  func testCatalogOrderWhenSeveralInstalled() throws {
    let (models, manual) = try makeFolders()
    try touch(models.appendingPathComponent(ModelCatalog.fast.fileName))
    try touch(models.appendingPathComponent(ModelCatalog.accurate.fileName))
    let config = config(modelPath: manual.appendingPathComponent("silinmis.bin"))
    XCTAssertEqual(
      ModelCatalog.anyInstalledPath(for: config, modelsDirectory: models),
      models.appendingPathComponent(ModelCatalog.accurate.fileName).path)
  }
}
