import XCTest

@testable import Fisli

final class ModelCatalogTests: FisliTestCase {
  /// Katalogda olmayan bir model dosyası: eski sürümün ikinci modeli ya da elle indirilmiş bir
  /// model. Davranış dosya adından bağımsız.
  private let removedModelFile = "ggml-eski-model.bin"

  func testCatalog() {
    let model = ModelCatalog.largeV3
    XCTAssertEqual(model.fileName, "ggml-large-v3-q5_0.bin")
    XCTAssertEqual(model.size, 1_081_140_203)
    XCTAssertEqual(model.label, "Whisper large-v3 (1,1 GB)")
    XCTAssertEqual(
      model.sha256, "d75795ecff3f83b5faa89d1900604ad8c780abd5739fae406de19f23ecd98ad1")
    XCTAssertEqual(
      model.url.absoluteString,
      "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-q5_0.bin")
    XCTAssertEqual(Config.defaults.modelPath, ModelCatalog.defaultModelPath)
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
    XCTAssertEqual(ModelCatalog.model(forPath: "~/x/ggml-large-v3-q5_0.bin"), ModelCatalog.largeV3)
    // Katalogda olmayan her dosya elle verilmiş sayılır
    XCTAssertNil(ModelCatalog.model(forPath: "/a/" + removedModelFile))
    XCTAssertEqual(ModelCatalog.model(forPath: "/a/ggml-small.bin")?.variant, "F16")
  }

  func testCatalogVariantsAndImportedFiles() throws {
    let files = ModelCatalog.all.map(\.fileName)
    XCTAssertEqual(Set(files).count, files.count)
    XCTAssertEqual(ModelCatalog.all.filter { ModelCatalog.usesGGUF($0.fileName) }.count, 4)
    let root = try makeTemporaryDirectory()
    let gguf = root.appendingPathComponent("custom.GGUF")
    try Data("GGUF".utf8).write(to: gguf)
    XCTAssertTrue(ModelCatalog.canImport(gguf))
    let invalid = root.appendingPathComponent("invalid.bin")
    try touch(invalid)
    XCTAssertFalse(ModelCatalog.canImport(invalid))
    var config = Config.defaults
    config.modelPath = root.appendingPathComponent("missing.bin").path
    config.localModelPaths = [gguf.path, gguf.path]
    XCTAssertEqual(ModelCatalog.localModels(for: config), [gguf.path])
    XCTAssertEqual(ModelCatalog.anyInstalledPath(for: config, modelsDirectory: root), gguf.path)
  }

  func testAlternativeModelsAreRecognizedAndUsedAsFallback() throws {
    let (models, _) = try makeFolders()
    let config = Config.defaults
    let turbo = models.appendingPathComponent(ModelCatalog.turbo.fileName)
    let small = models.appendingPathComponent(ModelCatalog.small.fileName)
    try touch(small)
    XCTAssertEqual(ModelCatalog.model(forPath: small.path), ModelCatalog.small)
    XCTAssertEqual(ModelCatalog.anyInstalledPath(for: config, modelsDirectory: models), small.path)
    try touch(turbo)
    XCTAssertEqual(ModelCatalog.model(forPath: turbo.path), ModelCatalog.turbo)
    XCTAssertEqual(ModelCatalog.anyInstalledPath(for: config, modelsDirectory: models), turbo.path)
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
    let config = config(modelPath: manual.appendingPathComponent(ModelCatalog.largeV3.fileName))
    XCTAssertNil(ModelCatalog.installedPath(of: ModelCatalog.largeV3, config: config, modelsDirectory: models))
    XCTAssertFalse(ModelCatalog.isInstalled(ModelCatalog.largeV3, config: config, modelsDirectory: models))
    XCTAssertNil(ModelCatalog.anyInstalledPath(for: config, modelsDirectory: models))
    XCTAssertFalse(ModelCatalog.hasInstalledModel(config, modelsDirectory: models))
  }

  func testConfiguredPathIsFound() throws {
    let (models, manual) = try makeFolders()
    let file = manual.appendingPathComponent(ModelCatalog.largeV3.fileName)
    try touch(file)
    let config = config(modelPath: file)
    XCTAssertEqual(
      ModelCatalog.installedPath(of: ModelCatalog.largeV3, config: config, modelsDirectory: models), file.path)
    XCTAssertEqual(ModelCatalog.anyInstalledPath(for: config, modelsDirectory: models), file.path)
    XCTAssertTrue(ModelCatalog.hasInstalledModel(config, modelsDirectory: models))
  }

  func testModelsFolderIsFound() throws {
    let (models, manual) = try makeFolders()
    let file = models.appendingPathComponent(ModelCatalog.largeV3.fileName)
    try touch(file)
    // Ayarlardaki dosya yok; modeller klasöründeki model bulunur
    let config = config(modelPath: manual.appendingPathComponent("silinmis.bin"))
    XCTAssertEqual(
      ModelCatalog.installedPath(of: ModelCatalog.largeV3, config: config, modelsDirectory: models), file.path)
    XCTAssertEqual(ModelCatalog.anyInstalledPath(for: config, modelsDirectory: models), file.path)
    XCTAssertTrue(ModelCatalog.hasInstalledModel(config, modelsDirectory: models))
  }

  func testModelNextToConfiguredOneIsFound() throws {
    let (models, manual) = try makeFolders()
    let custom = manual.appendingPathComponent("ozel-model.bin")
    let file = manual.appendingPathComponent(ModelCatalog.largeV3.fileName)
    try touch(custom)
    try touch(file)
    let config = config(modelPath: custom)
    XCTAssertEqual(
      ModelCatalog.installedPath(of: ModelCatalog.largeV3, config: config, modelsDirectory: models), file.path)
    // Ayarlardaki dosya varsa önce o: elle verilmiş model kullanılmaya devam eder
    XCTAssertEqual(ModelCatalog.anyInstalledPath(for: config, modelsDirectory: models), custom.path)
  }

  func testRemovedModelStillWorksWhileItsFileExists() throws {
    // Eski sürümde ikinci model seçilmişse yolu elle verilmiş bir model gibi kullanılır
    let (models, _) = try makeFolders()
    let removed = models.appendingPathComponent(removedModelFile)
    try touch(removed)
    let config = config(modelPath: removed)
    XCTAssertNil(ModelCatalog.model(forPath: config.modelPath))
    XCTAssertEqual(ModelCatalog.anyInstalledPath(for: config, modelsDirectory: models), removed.path)
    XCTAssertTrue(ModelCatalog.hasInstalledModel(config, modelsDirectory: models))
  }

  func testRemovedModelFallsBackToLargeV3() throws {
    // Dosyası silinmişse large-v3'e düşülür: modeller klasöründe ya da eski dosyanın yanında
    let (models, manual) = try makeFolders()
    let config = config(modelPath: models.appendingPathComponent(removedModelFile))
    XCTAssertNil(ModelCatalog.anyInstalledPath(for: config, modelsDirectory: models))
    XCTAssertFalse(ModelCatalog.hasInstalledModel(config, modelsDirectory: models))

    let inModels = models.appendingPathComponent(ModelCatalog.largeV3.fileName)
    try touch(inModels)
    XCTAssertEqual(ModelCatalog.anyInstalledPath(for: config, modelsDirectory: models), inModels.path)

    let elsewhere = self.config(modelPath: manual.appendingPathComponent(removedModelFile))
    let nextTo = manual.appendingPathComponent(ModelCatalog.largeV3.fileName)
    try touch(nextTo)
    try FileManager.default.removeItem(at: inModels)
    XCTAssertEqual(ModelCatalog.anyInstalledPath(for: elsewhere, modelsDirectory: models), nextTo.path)
  }
}
