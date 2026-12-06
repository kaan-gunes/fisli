import Foundation

/// Arayüz açmadan çalışan geliştirme komutları
///   Fisli --transcribe kayit.wav
///       bir WAV dosyasını yazıya döker (süzgeç ve düzeltmeler uygulamadaki gibi)
///   Fisli --test-download <adres> <sha256> <bayt> <klasör> [--cancel-at <bayt>]
///       indiriciyi gerçek model yerine verilen dosyayla dener (ayarlara dokunmaz);
///       --cancel-at verilirse o noktada vazgeçip kaldığı yerden sürdürür
///   Fisli --mic-latency [tekrar]
///       kısayola basmadan kaydı açıp kapatarak mikrofonun açılış süresini ölçer;
///       mikrofon izni yoksa izin sormadan çıkar
enum DevCommands {
  /// Komut verildiyse çalıştırır ve süreci bitirir; verilmediyse hemen döner
  static func runIfRequested() {
    let args = CommandLine.arguments
    // Çıktı bir dosyaya ya da başka bir komuta giderken de satır satır görünsün
    setvbuf(stdout, nil, _IOLBF, 0)
    if let index = args.firstIndex(of: "--transcribe"), index + 1 < args.count {
      run { await transcribe(path: args[index + 1]) }
    }
    if let index = args.firstIndex(of: "--test-download"), index + 4 < args.count,
      let url = URL(string: args[index + 1]), let size = Int64(args[index + 3])
    {
      let cancelAt = args.firstIndex(of: "--cancel-at").flatMap { i in
        i + 1 < args.count ? Int64(args[i + 1]) : nil
      }
      let directory = URL(fileURLWithPath: args[index + 4], isDirectory: true)
      // Deneme indirmeleri gerçek günlüğe karışmasın; satırlar ekrana yazılır
      Log.printInstead = true
      run {
        await testDownload(
          url: url, sha256: args[index + 2], size: size, directory: directory, cancelAt: cancelAt)
      }
    }
    if let index = args.firstIndex(of: "--mic-latency") {
      let count = index + 1 < args.count ? Int(args[index + 1]) ?? 5 : 5
      // Ölçüm satırları gerçek günlüğe karışmasın; ekrana yazılır
      Log.printInstead = true
      run { await micLatency(count: min(50, max(1, count))) }
    }
  }

  private static func run(_ command: @escaping @MainActor () async -> Int32) -> Never {
    Task { @MainActor in exit(await command()) }
    RunLoop.main.run()
    exit(0)
  }

  @MainActor
  private static func transcribe(path: String) async -> Int32 {
    let engine = WhisperEngine(store: .shared)
    defer { engine.sleep() }
    do {
      let samples = try WAV.readSamples(from: URL(fileURLWithPath: path))
      let started = Date()
      let text = try await engine.transcribe(samples: samples)
      let cleaned = Replacements.apply(
        ConfigStore.shared.config.replacementRules, to: TextFilter.clean(text, prompt: engine.prompt))
      print(String(format: "%.2f sn: ", Date().timeIntervalSince(started)) + cleaned)
      return 0
    } catch {
      print("Hata: \(error)")
      return 1
    }
  }

  @MainActor
  private static func testDownload(
    url: URL, sha256: String, size: Int64, directory: URL, cancelAt: Int64?
  ) async -> Int32 {
    let model = ModelInfo(
      id: "test", title: "Deneme", detail: "", fileName: url.lastPathComponent, size: size,
      sha256: sha256, url: url)
    let downloader = ModelDownloader(directory: directory)
    var installed: URL?
    downloader.onInstalled = { _, url in installed = url }
    downloader.start(model)

    var cancelled = false
    var lastLine = ""
    let started = Date()
    while true {
      try? await Task.sleep(nanoseconds: 20_000_000)
      let line = describe(downloader.phase)
      if line != lastLine {
        print(String(format: "%6.2f sn  ", Date().timeIntervalSince(started)) + line)
        lastLine = line
      }
      if let installed {
        print("kuruldu: \(installed.path)")
        return 0
      }
      if case .failed = downloader.phase { return 1 }
      if let cancelAt, !cancelled, case .downloading(_, let received, _) = downloader.phase,
        received >= cancelAt
      {
        cancelled = true
        downloader.cancel()
        print("vazgeçildi: \(received) bayt")
        try? await Task.sleep(nanoseconds: 1_000_000_000)
        print("kaldığı yer kayıtlı: \(downloader.hasPartialDownload(of: model))")
        downloader.start(model)
      }
    }
  }

  /// Önce eski yol (her basışta motor sıfırdan açılır), sonra hazır motorla ölçer.
  /// Her kayıttan sonra mikrofonun gerçekten kapandığına bakar. Ses kaydedilmez, saklanmaz.
  @MainActor
  private static func micLatency(count: Int) async -> Int32 {
    guard Permissions.microphone else {
      let status = ["belirlenmedi", "kısıtlı", "reddedildi", "var"][
        min(3, max(0, Permissions.microphoneStatus.rawValue))]
      print("Mikrofon izni yok (durum: \(status)). Bu komut izin sormaz; ölçüm yapılmadı.")
      print("İzin, komutu çalıştıran uygulamaya verilir: Sistem Ayarları → Gizlilik ve Güvenlik → Mikrofon.")
      return 2
    }
    if AudioInput.defaultIsBluetooth {
      print("Not: varsayılan giriş Bluetooth; Fisli bu aygıtta motoru önceden hazırlamaz.")
    }
    let recorder = Recorder()
    var leftOpen = false

    print("— Hazırlanmamış motor (eski yol; ilki uygulamanın ilk diktesi gibi) —")
    recorder.keepsPrepared = false
    var cold: [Recorder.Latency] = []
    for _ in 0..<count {
      guard let latency = await measureOnce(recorder, leftOpen: &leftOpen) else { return 1 }
      cold.append(latency)
    }

    print("— Önceden hazırlanmış motor (yeni yol) —")
    recorder.keepsPrepared = true
    var warm: [Recorder.Latency] = []
    for _ in 0..<count {
      recorder.prepare()
      if AudioInput.isThisProcessRecording {
        print("HATA: hazır motor mikrofonu açık tutuyor")
        leftOpen = true
      }
      guard let latency = await measureOnce(recorder, leftOpen: &leftOpen) else { return 1 }
      warm.append(latency)
    }

    func median(_ values: [Double?]) -> String {
      let sorted = values.compactMap { $0 }.sorted()
      guard !sorted.isEmpty else { return "-" }
      return String(Int(sorted[sorted.count / 2].rounded()))
    }
    print("Özet (medyan, ms):")
    for (name, list) in [("hazırlanmamış", Array(cold.dropFirst())), ("hazır", warm)]
    where !list.isEmpty {
      print(
        "  \(name): ilk ses +\(median(list.map(\.firstSample))), "
          + "ilk tampon +\(median(list.map(\.firstBuffer))), açılış \(median(list.map(\.startCall)))"
      )
    }
    if let first = cold.first {
      print("  uygulamanın ilk kaydı: ilk ses +\(median([first.firstSample]))")
    }
    print(leftOpen ? "Mikrofon bir ara açık kaldı!" : "Her kayıttan sonra mikrofon kapandı.")
    return leftOpen ? 1 : 0
  }

  @MainActor
  private static func measureOnce(_ recorder: Recorder, leftOpen: inout Bool) async
    -> Recorder.Latency?
  {
    do {
      try recorder.start()
    } catch {
      print("Mikrofon açılamadı: \(error)")
      return nil
    }
    // İlk tampon gelsin (en çok 2 sn), sonra kısa bir kayıt
    let deadline = Date().addingTimeInterval(2)
    while !recorder.hasAudio, Date() < deadline {
      try? await Task.sleep(nanoseconds: 2_000_000)
    }
    try? await Task.sleep(nanoseconds: 300_000_000)
    _ = recorder.stop()
    // Kayıttan sonra hazırlık 0,3 sn sonra çalışır; sonrasına bak
    try? await Task.sleep(nanoseconds: 500_000_000)
    if AudioInput.isThisProcessRecording {
      print("HATA: kayıt bitti ama mikrofon açık")
      leftOpen = true
    }
    return recorder.lastLatency
  }

  private static func describe(_ phase: ModelDownloader.Phase) -> String {
    switch phase {
    case .idle: return "boşta"
    case .downloading(_, let received, let total):
      return "iniyor " + ByteFormat.progress(received, of: total)
    case .verifying: return "doğrulanıyor"
    case .failed(_, let message): return "hata: \(message)"
    }
  }
}
