import Foundation

/// Arayüz açmadan çalışan geliştirme komutları
///   Fisli --transcribe kayit.wav
///       bir WAV dosyasını yazıya döker (süzgeç ve düzeltmeler uygulamadaki gibi)
///   Fisli --test-download <adres> <sha256> <bayt> <klasör> [--cancel-at <bayt>]
///       indiriciyi gerçek model yerine verilen dosyayla dener (ayarlara dokunmaz);
///       --cancel-at verilirse o noktada vazgeçip kaldığı yerden sürdürür
///   Fisli --mic-latency [tekrar] [--default-mic]
///       kısayola basmadan kaydı açıp kapatarak mikrofonun açılış süresini ölçer ve hangi
///       mikrofonla kaydettiğini yazar; mikrofon izni yoksa izin sormadan çıkar
///   Fisli --mic-record <saniye> <çıktı.wav> [--default-mic]
///       mikrofondan 1-30 sn kaydedip 16 kHz mono WAV yazar; aygıtı, örnek sayısını, beklenen
///       sayıyla oranını ve seviyeyi yazar. Mikrofon izni yoksa izin sormadan çıkar
///   --default-mic: o çalıştırmada builtInMicWithBluetooth kapalıymış gibi sistemin varsayılan
///       girişinden kaydeder (Bluetooth olsa da); config.json'a dokunmaz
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
    let defaultMic = args.contains("--default-mic")
    if let index = args.firstIndex(of: "--mic-latency") {
      let count = index + 1 < args.count ? Int(args[index + 1]) ?? 5 : 5
      // Ölçüm satırları gerçek günlüğe karışmasın; ekrana yazılır
      Log.printInstead = true
      run { await micLatency(count: min(50, max(1, count)), defaultMic: defaultMic) }
    }
    if let index = args.firstIndex(of: "--mic-record") {
      guard index + 2 < args.count, let seconds = Double(args[index + 1]), seconds.isFinite else {
        print("Kullanım: Fisli --mic-record <saniye> <çıktı.wav> [--default-mic]")
        exit(2)
      }
      let output = URL(fileURLWithPath: args[index + 2])
      // Kayıt satırları gerçek günlüğe karışmasın; ekrana yazılır
      Log.printInstead = true
      run {
        await micRecord(seconds: min(30, max(1, seconds)), output: output, defaultMic: defaultMic)
      }
    }
  }

  private static func run(_ command: @escaping @MainActor () async -> Int32) -> Never {
    Task { @MainActor in exit(await command()) }
    RunLoop.main.run()
    exit(0)
  }

  @MainActor
  private static func transcribe(path: String) async -> Int32 {
    let engine = SpeechEngine(store: .shared)
    defer { engine.sleep() }
    do {
      let samples = try WAV.readSamples(from: URL(fileURLWithPath: path))
      let started = Date()
      let text = try await engine.transcribe(samples: samples)
      let config = ConfigStore.shared.config
      let cleaned = Replacements.apply(
        config.replacementRules, to: TextFilter.clean(text, prompt: config.recognitionPrompt))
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
      title: "Deneme", fileName: url.lastPathComponent, size: size, sha256: sha256, url: url)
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
  private static func micLatency(count: Int, defaultMic: Bool) async -> Int32 {
    guard microphoneAllowed(otherwise: "ölçüm yapılmadı") else { return 2 }
    let recorder = Recorder(avoidsBluetoothMic: avoidsBluetoothMic(defaultMic: defaultMic))
    recorder.keepsPrepared = false
    let device = recorder.selectInputDevice()
    printInputDevice(device)
    var leftOpen = false

    print("— Hazırlanmamış motor (eski yol; ilki uygulamanın ilk diktesi gibi) —")
    var cold: [Recorder.Latency] = []
    for _ in 0..<count {
      guard let latency = await measureOnce(recorder, device: device, leftOpen: &leftOpen)
      else { return 1 }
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
      guard let latency = await measureOnce(recorder, device: device, leftOpen: &leftOpen)
      else { return 1 }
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

  /// Verilen süre kadar kaydedip WAV yazar. Örnek sayısı beklenenden (saniye × 16000) belirgin
  /// biçimde saparsa örnekleme hızı yanlış demektir; başlangıç gecikmesi ayrıca hesaba katılır.
  @MainActor
  private static func micRecord(seconds: Double, output: URL, defaultMic: Bool) async -> Int32 {
    guard microphoneAllowed(otherwise: "kayıt yapılmadı") else { return 2 }
    let recorder = Recorder(avoidsBluetoothMic: avoidsBluetoothMic(defaultMic: defaultMic))
    recorder.keepsPrepared = false
    let device = recorder.selectInputDevice()
    printInputDevice(device)
    print(String(format: "%.1f sn kaydediliyor…", seconds))
    let started = mach_absolute_time()
    do {
      try recorder.start(pressedAt: started)
    } catch {
      print("Mikrofon açılamadı: \(error)")
      return 1
    }
    let deadline = Date().addingTimeInterval(seconds)
    let audioDeadline = Date().addingTimeInterval(min(2, seconds))
    while !recorder.hasAudio, Date() < audioDeadline {
      try? await Task.sleep(nanoseconds: 2_000_000)
    }
    var failed = !checkBinding(recorder, device: device)
    let remaining = deadline.timeIntervalSinceNow
    if remaining > 0 {
      try? await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000))
    }
    let samples = recorder.stop()
    let stopped = mach_absolute_time()

    let expected = Int((seconds * 16_000).rounded())
    print(
      "Örnek: \(samples.count), beklenen \(expected) (\(String(format: "%.1f", seconds)) sn × 16000), "
        + "oran \(String(format: "%.3f", Double(samples.count) / Double(expected)))")
    // Ses ilk örnekten itibaren aktı; açılış gecikmesi çıkarılınca oran 1'e yakın olmalı
    if let firstSample = recorder.lastLatency?.firstSample {
      let flowing =
        (hostSeconds(stopped) - hostSeconds(started)) - firstSample / 1000
      if flowing > 0 {
        let ratio = Double(samples.count) / (flowing * 16_000)
        print(
          "Sesin aktığı süre: \(String(format: "%.2f", flowing)) sn, buna göre oran "
            + String(format: "%.3f", ratio))
        if ratio < 0.9 || ratio > 1.1 {
          print("HATA: örnek sayısı süreyle uyuşmuyor; örnekleme hızı yanlış olabilir")
          failed = true
        }
      }
    }
    if samples.isEmpty {
      print("HATA: hiç ses gelmedi")
      failed = true
    } else {
      var peak: Float = 0
      var sum: Float = 0
      for value in samples {
        peak = max(peak, abs(value))
        sum += value * value
      }
      let rms = (sum / Float(samples.count)).squareRoot()
      print("Seviye: tepe \(levelText(peak)), RMS \(levelText(rms))")
      if peak == 0 { print("Uyarı: kayıt tamamen sessiz (hepsi sıfır)") }
    }

    do {
      try WAV.encode(samples).write(to: output, options: .atomic)
      print("Yazıldı: \(output.path)")
    } catch {
      print("WAV yazılamadı: \(error)")
      return 1
    }
    try? await Task.sleep(nanoseconds: 500_000_000)
    if AudioInput.isThisProcessRecording {
      print("HATA: kayıt bitti ama mikrofon açık")
      failed = true
    }
    return failed ? 1 : 0
  }

  private static func levelText(_ value: Float) -> String {
    guard value > 0 else { return "0 (-∞ dBFS)" }
    return String(format: "%.4f (%.1f dBFS)", value, 20 * log10(value))
  }

  /// mach_absolute_time değerini saniyeye çevirir
  private static func hostSeconds(_ hostTime: UInt64) -> Double {
    var timebase = mach_timebase_info_data_t()
    mach_timebase_info(&timebase)
    return Double(hostTime) * Double(timebase.numer) / Double(timebase.denom) / 1_000_000_000
  }

  /// İzin varsa true; yoksa izin sormadan nedenini yazar
  private static func microphoneAllowed(otherwise outcome: String) -> Bool {
    guard !Permissions.microphone else { return true }
    let status = ["belirlenmedi", "kısıtlı", "reddedildi", "var"][
      min(3, max(0, Permissions.microphoneStatus.rawValue))]
    print("Mikrofon izni yok (durum: \(status)). Bu komut izin sormaz; \(outcome).")
    print("İzin, komutu çalıştıran uygulamaya verilir: Sistem Ayarları → Gizlilik ve Güvenlik → Mikrofon.")
    return false
  }

  /// Uygulamadaki ayarla aynı mikrofon seçilir. --default-mic: bu çalıştırmada ayar kapalıymış
  /// gibi sistemin varsayılan girişi; config.json okunmaz, değişmez.
  @MainActor
  private static func avoidsBluetoothMic(defaultMic: Bool) -> Bool {
    if defaultMic {
      print("--default-mic: sistemin varsayılan girişi kullanılıyor (config.json değişmedi)")
      return false
    }
    return ConfigStore.shared.config.builtInMicWithBluetooth
  }

  /// Kayıt sürerken birim seçilen aygıta bağlı ve aygıt çalışıyor mu; değilse HATA yazar
  @MainActor
  private static func checkBinding(_ recorder: Recorder, device: AudioInput.Device?) -> Bool {
    guard let device else { return true }
    var ok = true
    if let bound = recorder.boundDeviceID, bound != device.id {
      let name = AudioInput.devices.first { $0.id == bound }?.name ?? "\(bound)"
      print("HATA: kayıt birimi \(device.name) yerine \(name) aygıtına bağlı")
      ok = false
    }
    if !AudioInput.isRunningSomewhere(device.id) {
      print("HATA: kayıt sürerken \(device.name) çalışmıyor")
      ok = false
    }
    return ok
  }

  /// Kaydın yapıldığı aygıt; varsayılan girişin yerine seçildiyse o da yazılır
  private static func printInputDevice(_ device: AudioInput.Device?) {
    guard let device else {
      print("Kayıt aygıtı: bulunamadı")
      return
    }
    var line = "Kayıt aygıtı: \(device.name)"
    if !device.isDefault,
      let defaultName = AudioInput.devices.first(where: \.isDefault)?.name
    {
      line += " (varsayılan giriş \(defaultName) yerine)"
    }
    if device.isBluetooth {
      line += "; Bluetooth olduğu için motor önceden hazırlanmaz"
    }
    print(line)
  }

  /// - device: seçilen aygıt; kayıt sırasında birimin gerçekten ona bağlı olduğuna bakılır
  @MainActor
  private static func measureOnce(
    _ recorder: Recorder, device: AudioInput.Device?, leftOpen: inout Bool
  ) async -> Recorder.Latency? {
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
    _ = checkBinding(recorder, device: device)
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
