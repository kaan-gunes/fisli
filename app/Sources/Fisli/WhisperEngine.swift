import Foundation

/// whisper.cpp'nin whisper-server'ını yönetir: ilk kullanımda uyandırır, boşta kalınca kapatır.
/// Uyurken ne işlemci ne bellek harcar; uyanması large-v3 ile yaklaşık 0,7 saniye.
@MainActor
final class WhisperEngine {
  enum EngineError: Error, CustomStringConvertible {
    case missingFile(String)
    case crashed
    case timeout
    case badResponse(String)

    var description: String {
      switch self {
      case .missingFile(let path): return "dosya yok: \(path)"
      case .crashed: return "whisper-server kapandı"
      case .timeout: return "whisper-server açılmadı"
      case .badResponse(let body): return "beklenmeyen cevap: \(body)"
      }
    }
  }

  /// Ayarlar her istekte buradan okunur: sözlük, dil ve uyku süresi değişince hemen geçerli olur
  private let store: ConfigStore
  private var config: Config { store.config }
  private var process: Process?
  /// Çalışan sürecin yüklediği model; ayarlardaki model değişince süreç yeniden açılır
  private var loadedModel: String?
  private var port = 0
  private var launching: Task<Void, Error>?
  private var idleTimer: Timer?

  init(store: ConfigStore) {
    self.store = store
    Self.killOrphan()
  }

  /// Kayıt başlarken çağrılır; model yüklenirken kullanıcı konuşmaya devam eder.
  /// Uyku sayacı burada da kurulur: kayıt iptal edilir ya da çok kısa kalırsa
  /// transcribe hiç çağrılmaz ve model yoksa sonsuza dek bellekte kalırdı.
  func warmUp() {
    _ = ensureRunning()
    scheduleSleep()
  }

  func transcribe(samples: [Float]) async throws -> String {
    let config = store.config
    idleTimer?.invalidate()
    try await ensureRunning().value
    defer { scheduleSleep() }

    let boundary = "fisli-\(UUID().uuidString)"
    var body = Data()
    func field(_ name: String, _ value: String) {
      body.append(
        "--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n"
          .data(using: .utf8)!)
    }
    body.append(
      "--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"audio.wav\"\r\nContent-Type: audio/wav\r\n\r\n"
        .data(using: .utf8)!)
    body.append(WAV.encode(samples))
    body.append("\r\n".data(using: .utf8)!)
    for (name, value) in Self.formFields(
      language: config.language, prompt: config.prompt, beamSize: config.beamSize)
    {
      field(name, value)
    }
    body.append("--\(boundary)--\r\n".data(using: .utf8)!)

    var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/inference")!)
    request.httpMethod = "POST"
    request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
    request.httpBody = body
    // Ses süresinin birkaç katı; çok uzun diktelerde de kesilmesin
    request.timeoutInterval = max(30, Double(samples.count) / 16_000 * 3)

    let (data, response) = try await URLSession.shared.data(for: request)
    guard (response as? HTTPURLResponse)?.statusCode == 200,
      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let text = json["text"] as? String
    else {
      throw EngineError.badResponse(String(decoding: data.prefix(200), as: UTF8.self))
    }
    return text
  }

  /// Ses dosyasının yanında giden alanlar, tr-en-bench'teki `app` ayarıyla aynı sırada.
  /// beam_size istek başına geçerli; whisper-server bir sonraki istekte varsayılana döner.
  nonisolated static func formFields(
    language: String, prompt: String, beamSize: Int = Config.defaults.beamSize
  ) -> [(String, String)] {
    [
      ("response_format", "json"),
      ("temperature", "0"),
      ("language", language),
      ("prompt", prompt),
      ("beam_size", String(beamSize)),
    ]
  }

  /// Modeli bellekten at
  func sleep() {
    idleTimer?.invalidate()
    launching?.cancel()
    launching = nil
    if let process, process.isRunning {
      process.terminate()
      Log.write("Model bellekten atıldı")
    }
    process = nil
    loadedModel = nil
    try? FileManager.default.removeItem(at: Self.pidFile)
  }

  /// Uyku süresi değişince bekleyen sayaç yeni süreyle yeniden kurulur
  func idleTimeChanged() {
    guard idleTimer?.isValid == true else { return }
    scheduleSleep()
  }

  // MARK: Süreç

  private func ensureRunning() -> Task<Void, Error> {
    if let launching, process?.isRunning == true {
      if loadedModel == config.expandedModelPath { return launching }
      // Bu arada başka model seçildi: eskisini kapat, yenisini yükle
      sleep()
    }
    let task = Task { try await self.launch() }
    launching = task
    return task
  }

  private func launch() async throws {
    let server = config.resolvedServerPath
    let model = config.expandedModelPath
    for path in [server, model] where !FileManager.default.fileExists(atPath: path) {
      throw EngineError.missingFile(path)
    }
    let port = Int.random(in: 20_000...29_999)
    let threads = max(1, min(8, ProcessInfo.processInfo.activeProcessorCount / 2))
    let process = Process()
    process.executableURL = URL(fileURLWithPath: server)
    process.arguments = [
      "-m", model, "--host", "127.0.0.1", "--port", String(port), "-t", String(threads),
    ]
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try process.run()
    self.process = process
    self.loadedModel = model
    self.port = port
    try? String(process.processIdentifier).write(to: Self.pidFile, atomically: true, encoding: .utf8)
    let started = Date()

    while Date().timeIntervalSince(started) < 60 {
      try Task.checkCancellation()
      guard process.isRunning else { throw EngineError.crashed }
      // Model yüklenmeden port açılmıyor; cevap gelmesi yeterli
      var ping = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/")!)
      ping.timeoutInterval = 1
      if (try? await URLSession.shared.data(for: ping)) != nil {
        Log.write(String(format: "Model yüklendi: %.1f sn", Date().timeIntervalSince(started)))
        return
      }
      try await Task.sleep(nanoseconds: 150_000_000)
    }
    process.terminate()
    throw EngineError.timeout
  }

  private func scheduleSleep() {
    idleTimer?.invalidate()
    idleTimer = Timer.scheduledTimer(withTimeInterval: config.idleMinutes * 60, repeats: false) {
      [weak self] _ in
      MainActor.assumeIsolated { self?.sleep() }
    }
  }

  private static let pidFile = Config.directory.appendingPathComponent("whisper-server.pid")

  /// Uygulama çökerse arkada kalan whisper-server'ı bir sonraki açılışta kapat
  private static func killOrphan() {
    guard let text = try? String(contentsOf: pidFile, encoding: .utf8),
      let pid = Int32(text.trimmingCharacters(in: .whitespacesAndNewlines))
    else { return }
    var size = 0
    var name = [CChar](repeating: 0, count: 1024)
    size = Int(proc_name(pid, &name, UInt32(name.count)))
    if size > 0, String(cString: name).hasPrefix("whisper-server") { kill(pid, SIGTERM) }
    try? FileManager.default.removeItem(at: pidFile)
  }
}
