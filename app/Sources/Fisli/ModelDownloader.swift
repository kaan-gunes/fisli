import CryptoKit
import Foundation

/// Modeli indirir, SHA-256 ile doğrular ve modeller klasörüne koyar.
/// Aynı anda tek indirme olur. Vazgeçilen ya da bağlantısı kopan indirme, sunucu izin verirse
/// bir sonraki denemede kaldığı yerden sürer (uygulama yeniden açılsa da).
@MainActor
final class ModelDownloader: NSObject, ObservableObject {
  enum Phase {
    case idle
    case downloading(ModelInfo, received: Int64, total: Int64)
    case verifying(ModelInfo)
    case failed(ModelInfo, message: String)

    var model: ModelInfo? {
      switch self {
      case .idle: return nil
      case .downloading(let model, _, _), .verifying(let model), .failed(let model, _): return model
      }
    }
  }

  static let shared = ModelDownloader()

  @Published private(set) var phase = Phase.idle
  /// Model doğrulanıp yerine konunca çağrılır; ikinci değer dosyanın tam yolu
  var onInstalled: ((ModelInfo, URL) -> Void)?

  /// Modellerin konduğu klasör
  let directory: URL

  private lazy var session = URLSession(
    configuration: .default, delegate: self, delegateQueue: nil)
  private var task: URLSessionDownloadTask?
  private var current: ModelInfo?
  /// Bu deneme yarım kalmış bir indirmeden mi sürüyor
  private var resuming = false

  init(directory: URL = ModelCatalog.modelsDirectory) {
    self.directory = directory
  }

  var isBusy: Bool {
    switch phase {
    case .downloading, .verifying: return true
    case .idle, .failed: return false
    }
  }

  /// Durum bu modelle ilgiliyse onu, değilse .idle döner (her model satırı kendi durumunu gösterir)
  func phase(for model: ModelInfo) -> Phase {
    phase.model == model ? phase : .idle
  }

  /// Daha önce yarıda kalmış bir indirmesi var mı
  func hasPartialDownload(of model: ModelInfo) -> Bool {
    FileManager.default.fileExists(atPath: resumeURL(for: model).path)
  }

  // MARK: Başlat, vazgeç

  func start(_ model: ModelInfo) {
    start(model, allowResume: true)
  }

  func cancel() {
    guard let task, let model = current, case .downloading = phase else { return }
    self.task = nil
    current = nil
    phase = .idle
    Log.write("Model indirmesi durduruldu: \(model.fileName)")
    task.cancel(byProducingResumeData: { data in
      DispatchQueue.main.async {
        MainActor.assumeIsolated {
          // Bu arada aynı model yeniden başlatıldıysa eski kaldığı yer işe yaramaz
          guard !(self.isBusy && self.phase.model == model) else { return }
          self.storeResumeData(data, for: model)
        }
      }
    })
  }

  private func start(_ model: ModelInfo, allowResume: Bool) {
    guard !isBusy else { return }
    let fm = FileManager.default
    do {
      try fm.createDirectory(at: directory, withIntermediateDirectories: true)
    } catch {
      fail(model, "Modeller klasörü oluşturulamadı: \(error.localizedDescription)")
      return
    }
    // Yarım kalmış doğrulamadan artakalan dosya
    try? fm.removeItem(at: stagingURL(for: model))

    if let free = availableSpace(), free < model.size + 50_000_000 {
      fail(
        model,
        "Diskte yeterli yer yok: \(ByteFormat.gigabytes(model.size)) gerekiyor, \(ByteFormat.gigabytes(free)) boş."
      )
      return
    }

    var resumeData = allowResume ? try? Data(contentsOf: resumeURL(for: model)) : nil
    try? fm.removeItem(at: resumeURL(for: model))
    if let data = resumeData, !Self.isUsableResumeData(data) {
      // Bozuk kaldığı yer bilgisi URLSession'ı çökertiyor; baştan indir
      Log.write("Kaldığı yer bilgisi okunamadı, baştan indiriliyor")
      resumeData = nil
    }
    let task: URLSessionDownloadTask
    if let resumeData {
      task = session.downloadTask(withResumeData: resumeData)
    } else {
      task = session.downloadTask(with: model.url)
    }
    task.taskDescription = model.fileName
    self.task = task
    current = model
    resuming = resumeData != nil
    phase = .downloading(model, received: 0, total: model.size)
    Log.write("Model indiriliyor: \(model.fileName)\(resuming ? " (kaldığı yerden)" : "")")
    task.resume()
  }

  // MARK: İndirme olayları (ana iş parçacığında)

  private func progressed(taskID: Int, received: Int64) {
    guard taskID == task?.taskIdentifier, let model = current else { return }
    // Arayüz megabayt gösteriyor; her küçük parçada yenilemeye gerek yok
    if case .downloading(_, let shown, _) = phase, received - shown < 1_000_000,
      received < model.size
    {
      return
    }
    phase = .downloading(model, received: received, total: model.size)
  }

  private func resumed(taskID: Int, offset: Int64) {
    guard taskID == task?.taskIdentifier, let model = current else { return }
    Log.write("İndirme \(ByteFormat.megabytes(offset)) noktasından sürüyor")
    phase = .downloading(model, received: offset, total: model.size)
  }

  private func finished(taskID: Int, outcome: StageOutcome) {
    guard taskID == task?.taskIdentifier, let model = current else {
      // Vazgeçildikten hemen sonra bitmiş olabilir: artakalanı sil
      if case .staged(let url) = outcome { try? FileManager.default.removeItem(at: url) }
      return
    }
    task = nil
    switch outcome {
    case .httpError(let status):
      if resuming {
        restartFromScratch(model, reason: "HTTP \(status)")
      } else {
        fail(model, "Sunucu dosyayı vermedi (HTTP \(status)). Biraz sonra tekrar dene.")
      }
    case .moveFailed(let failure):
      fail(model, failure.message)
    case .staged(let url):
      verify(model, staged: url)
    }
  }

  private func failed(taskID: Int, failure: Failure, resumeData: Data?) {
    guard taskID == task?.taskIdentifier, let model = current else { return }
    task = nil
    if case .other = failure, resuming, resumeData == nil {
      // Kaldığı yer artık geçersiz (süresi dolmuş adres, silinmiş geçici dosya): baştan indir
      restartFromScratch(model, reason: failure.message)
      return
    }
    storeResumeData(resumeData, for: model)
    fail(model, failure.message)
  }

  private func restartFromScratch(_ model: ModelInfo, reason: String) {
    Log.write("Kaldığı yerden sürdürülemedi (\(reason)), baştan indiriliyor")
    current = nil
    phase = .idle
    start(model, allowResume: false)
  }

  private func fail(_ model: ModelInfo, _ message: String) {
    current = nil
    phase = .failed(model, message: message)
    Log.write("Model indirilemedi (\(model.fileName)): \(message)")
  }

  // MARK: Doğrulama

  private func verify(_ model: ModelInfo, staged: URL) {
    phase = .verifying(model)
    let destination = directory.appendingPathComponent(model.fileName)
    let started = Date()
    Task.detached(priority: .userInitiated) {
      let result = Self.install(model, staged: staged, destination: destination)
      await MainActor.run {
        self.current = nil
        switch result {
        case .success(let url):
          self.phase = .idle
          Log.write(
            String(
              format: "Model indirildi ve doğrulandı: %@ (doğrulama %.1f sn)", model.fileName,
              Date().timeIntervalSince(started)))
          self.onInstalled?(model, url)
        case .failure(let failure):
          self.fail(model, failure.message)
        }
      }
    }
  }

  /// Boyutu ve SHA-256'yı kontrol eder, tutarsa dosyayı tek hamlede yerine taşır
  nonisolated private static func install(
    _ model: ModelInfo, staged: URL, destination: URL
  ) -> Result<URL, Failure> {
    let fm = FileManager.default
    let size = (try? fm.attributesOfItem(atPath: staged.path)[.size] as? NSNumber)?.int64Value
    let digest = size == model.size ? try? sha256(of: staged) : nil
    guard let digest, digest == model.sha256 else {
      try? fm.removeItem(at: staged)
      return .failure(.other("İnen dosya doğrulanamadı, silindi."))
    }
    do {
      if fm.fileExists(atPath: destination.path) {
        _ = try fm.replaceItemAt(destination, withItemAt: staged)
      } else {
        try fm.moveItem(at: staged, to: destination)
      }
    } catch {
      try? fm.removeItem(at: staged)
      return .failure(Failure(error))
    }
    // 1 GB'lık model Time Machine yedeğini şişirmesin; gerekirse yeniden indirilir
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    var installed = destination
    try? installed.setResourceValues(values)
    return .success(destination)
  }

  /// Dosyayı parça parça okur; 1 GB'lık model belleğe alınmaz
  nonisolated static func sha256(of url: URL) throws -> String {
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    var hasher = SHA256()
    while true {
      let chunk = try autoreleasepool { try handle.read(upToCount: 8 << 20) }
      guard let chunk, !chunk.isEmpty else { break }
      hasher.update(data: chunk)
    }
    return hasher.finalize().map { String(format: "%02x", $0) }.joined()
  }

  // MARK: Dosyalar

  private func stagingURL(for model: ModelInfo) -> URL {
    directory.appendingPathComponent(model.fileName + ".part")
  }

  private func resumeURL(for model: ModelInfo) -> URL {
    directory.appendingPathComponent(model.fileName + ".resume")
  }

  private func storeResumeData(_ data: Data?, for model: ModelInfo) {
    guard let data else { return }
    try? data.write(to: resumeURL(for: model), options: .atomic)
  }

  /// URLSession geçersiz kaldığı yer bilgisinde hata döndürmek yerine çöküyor (Objective-C
  /// istisnası); o yüzden kullanmadan önce yapısına bakılır. Biçim: NSKeyedArchiver plist'i.
  nonisolated static func isUsableResumeData(_ data: Data) -> Bool {
    guard
      let plist = try? PropertyListSerialization.propertyList(from: data, format: nil)
        as? [String: Any]
    else { return false }
    if let objects = plist["$objects"] as? [Any] {
      return plist["$archiver"] as? String == "NSKeyedArchiver"
        && objects.contains { $0 as? String == "NSURLSessionDownloadURL" }
    }
    return plist["NSURLSessionDownloadURL"] != nil
  }

  private func availableSpace() -> Int64? {
    let values = try? directory.resourceValues(forKeys: [
      .volumeAvailableCapacityForImportantUsageKey
    ])
    return values?.volumeAvailableCapacityForImportantUsage
  }
}

// MARK: - URLSession

extension ModelDownloader: URLSessionDownloadDelegate {
  fileprivate enum StageOutcome {
    case staged(URL)
    case httpError(Int)
    case moveFailed(Failure)
  }

  nonisolated func urlSession(
    _ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
  ) {
    let id = downloadTask.taskIdentifier
    DispatchQueue.main.async {
      MainActor.assumeIsolated { self.progressed(taskID: id, received: totalBytesWritten) }
    }
  }

  nonisolated func urlSession(
    _ session: URLSession, downloadTask: URLSessionDownloadTask, didResumeAtOffset fileOffset: Int64,
    expectedTotalBytes: Int64
  ) {
    let id = downloadTask.taskIdentifier
    DispatchQueue.main.async {
      MainActor.assumeIsolated { self.resumed(taskID: id, offset: fileOffset) }
    }
  }

  /// Geçici dosya bu metottan çıkınca silinir; o yüzden hemen modeller klasörüne taşınır
  nonisolated func urlSession(
    _ session: URLSession, downloadTask: URLSessionDownloadTask,
    didFinishDownloadingTo location: URL
  ) {
    let id = downloadTask.taskIdentifier
    let outcome: StageOutcome
    let status = (downloadTask.response as? HTTPURLResponse)?.statusCode
    if let status, !(200...299).contains(status) {
      outcome = .httpError(status)
    } else if let name = downloadTask.taskDescription {
      let staged = directory.appendingPathComponent(name + ".part")
      do {
        try? FileManager.default.removeItem(at: staged)
        try FileManager.default.moveItem(at: location, to: staged)
        outcome = .staged(staged)
      } catch {
        outcome = .moveFailed(Failure(error))
      }
    } else {
      outcome = .moveFailed(.other("İndirme tanınmadı"))
    }
    DispatchQueue.main.async {
      MainActor.assumeIsolated { self.finished(taskID: id, outcome: outcome) }
    }
  }

  nonisolated func urlSession(
    _ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?
  ) {
    guard let error else { return }
    let id = task.taskIdentifier
    let resumeData = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data
    let failure = Failure(error)
    DispatchQueue.main.async {
      MainActor.assumeIsolated {
        self.failed(taskID: id, failure: failure, resumeData: resumeData)
      }
    }
  }
}

// MARK: - Hata mesajları

extension ModelDownloader {
  /// Kullanıcıya gösterilecek kısa Türkçe açıklamasıyla bir indirme hatası
  enum Failure: Error {
    /// Bağlantı sorunu: kaldığı yerden sürdürülebilir
    case network(String)
    case diskFull
    case other(String)

    var message: String {
      switch self {
      case .network(let text), .other(let text): return text
      case .diskFull: return "Diskte yer kalmadı. Biraz yer açıp tekrar dene."
      }
    }

    init(_ error: Error) {
      let error = error as NSError
      if Self.isDiskFull(error) {
        self = .diskFull
        return
      }
      guard error.domain == NSURLErrorDomain else {
        self = .other("İndirilemedi: \(error.localizedDescription)")
        return
      }
      switch error.code {
      case NSURLErrorNotConnectedToInternet, NSURLErrorDataNotAllowed,
        NSURLErrorInternationalRoamingOff:
        self = .network("İnternet bağlantısı yok. Bağlanınca tekrar dene.")
      case NSURLErrorNetworkConnectionLost, NSURLErrorTimedOut:
        self = .network("Bağlantı koptu.")
      case NSURLErrorCannotFindHost, NSURLErrorCannotConnectToHost, NSURLErrorDNSLookupFailed:
        self = .network("Sunucuya ulaşılamadı. İnternet bağlantını kontrol et.")
      default:
        self = .other("İndirilemedi: \(error.localizedDescription)")
      }
    }

    private static func isDiskFull(_ error: NSError) -> Bool {
      if error.domain == NSPOSIXErrorDomain, error.code == Int(ENOSPC) { return true }
      if error.domain == NSCocoaErrorDomain, error.code == NSFileWriteOutOfSpaceError { return true }
      if error.domain == NSURLErrorDomain, error.code == NSURLErrorCannotWriteToFile { return true }
      if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError {
        return isDiskFull(underlying)
      }
      return false
    }
  }
}
