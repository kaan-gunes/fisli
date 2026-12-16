import CTranscribe
import Foundation

/// GGML Whisper dosyalarını mevcut sunucu, GGUF dosyalarını transcribe.cpp çalıştırır.
@MainActor
final class SpeechEngine {
  private let store: ConfigStore
  private let whisper: WhisperEngine
  private let gguf = GGUFSession()
  private var idleTimer: Timer?

  init(store: ConfigStore) {
    self.store = store
    whisper = WhisperEngine(store: store)
  }

  func warmUp() {
    let path = store.config.expandedModelPath
    if ModelCatalog.usesGGUF(path) {
      gguf.warmUp(path: path)
      scheduleSleep()
    } else {
      whisper.warmUp()
    }
  }

  func transcribe(samples: [Float]) async throws -> String {
    let config = store.config
    let path = config.expandedModelPath
    guard ModelCatalog.usesGGUF(path) else {
      return try await whisper.transcribe(samples: samples)
    }
    idleTimer?.invalidate()
    defer { scheduleSleep() }
    return try await gguf.run(path: path, language: config.language, samples: samples)
  }

  func sleep() {
    idleTimer?.invalidate()
    gguf.sleep()
    whisper.sleep()
  }

  func idleTimeChanged() {
    if idleTimer?.isValid == true { scheduleSleep() }
    whisper.idleTimeChanged()
  }

  private func scheduleSleep() {
    idleTimer?.invalidate()
    idleTimer = Timer.scheduledTimer(withTimeInterval: store.config.idleMinutes * 60, repeats: false) {
      [weak self] _ in
      MainActor.assumeIsolated { self?.gguf.sleep() }
    }
  }
}

/// Yükleme, dikte ve belleği boşaltma aynı kuyrukta çalışır. Metal/UI iş parçacığını bekletmez.
final class GGUFSession: @unchecked Sendable {
  private let queue = DispatchQueue(label: "app.fisli.gguf", qos: .userInitiated)
  private var model: OpaquePointer?
  private var session: OpaquePointer?
  private var loadedPath: String?
  private var languages: [String] = []

  deinit { close() }

  func warmUp(path: String) {
    queue.async { _ = try? self.open(path) }
  }

  func sleep() {
    queue.async { self.close() }
  }

  func run(path: String, language: String, samples: [Float]) async throws -> String {
    try await withCheckedThrowingContinuation { continuation in
      queue.async {
        continuation.resume(with: Result {
          let session = try self.open(path)
          let language = self.languageHint(language)
          var params = transcribe_run_params()
          transcribe_run_params_init(&params)
          params.timestamps = TRANSCRIBE_TIMESTAMPS_NONE
          return try samples.withUnsafeBufferPointer { pcm in
            if language == "auto" || language.isEmpty {
              return try self.decode(session, pcm: pcm, params: &params)
            }
            return try language.withCString { code in
              params.language = code
              return try self.decode(session, pcm: pcm, params: &params)
            }
          }
        })
      }
    }
  }

  private func open(_ path: String) throws -> OpaquePointer {
    if let session, loadedPath == path { return session }
    close()
    do {
      // v0.2.3'te Nemotron'un Metal oturumu kapanırken ggml assert'i oluşabiliyor.
      var options = transcribe_model_load_params()
      transcribe_model_load_params_init(&options)
      options.backend = TRANSCRIBE_BACKEND_CPU
      try Self.check(transcribe_model_load_file(path, &options, &model))
      try Self.check(transcribe_session_init(model, nil, &session))
      guard let session else { throw Failure(detail: "Model yüklenemedi") }
      var caps = transcribe_capabilities()
      transcribe_capabilities_init(&caps)
      try Self.check(transcribe_model_get_capabilities(model, &caps))
      languages = caps.languages.map { codes in
        (0..<Int(caps.n_languages)).compactMap { codes[$0].map { String(cString: $0) } }
      } ?? []
      loadedPath = path
      return session
    } catch {
      close()
      throw error
    }
  }

  private func decode(
    _ session: OpaquePointer, pcm: UnsafeBufferPointer<Float>,
    params: inout transcribe_run_params
  ) throws -> String {
    try Self.check(transcribe_run(session, pcm.baseAddress, Int32(pcm.count), &params))
    return transcribe_full_text(session).map { String(cString: $0) } ?? ""
  }

  // Nemotron gibi bazı modeller "tr" yerine "tr-TR" kabul eder.
  private func languageHint(_ requested: String) -> String {
    if let exact = languages.first(where: { $0.caseInsensitiveCompare(requested) == .orderedSame }) {
      return exact
    }
    let prefix = requested.lowercased() + "-"
    return languages.first { $0.lowercased().hasPrefix(prefix) } ?? requested
  }

  private func close() {
    transcribe_session_free(session)
    session = nil
    transcribe_model_free(model)
    model = nil
    loadedPath = nil
    languages = []
  }

  private static func check(_ status: transcribe_status) throws {
    guard status == TRANSCRIBE_OK else {
      throw Failure(detail: String(cString: transcribe_status_string(Int32(status.rawValue))))
    }
  }

  private struct Failure: Error, CustomStringConvertible {
    let detail: String
    var description: String { "transcribe.cpp: \(detail)" }
  }
}
