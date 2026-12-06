import AVFoundation
import CoreAudio

/// Mikrofonu yalnız kayıt sırasında açar; sesi 16 kHz mono Float olarak biriktirir.
/// Boştayken ses motoru hazır bekler: birimler kurulu ama mikrofon kapalı, turuncu işaret yanmaz.
/// Böylece kısayola basınca kayıt daha çabuk başlar ve ilk hece kaybolmaz.
final class Recorder {
  enum RecorderError: Error { case noInput }

  /// Bir kaydın açılış ölçümü. Süreler kısayola basıldığı andan itibaren, milisaniye.
  struct Latency {
    /// start() ne kadar sürdü (motorun ve mikrofonun açılması)
    var startCall: Double
    /// İlk tamponun ilk örneği ne zaman yakalandı; bundan önce söylenen kaybolur
    var firstSample: Double?
    /// İlk tampon uygulamaya ne zaman ulaştı
    var firstBuffer: Double?
    /// Baştaki tamamen sıfır örneklerin süresi; mikrofon geç uyanıyorsa büyür
    var leadingSilence: Double
    /// Motor, kısayola basılmadan önce hazır mıydı
    var wasPrepared: Bool

    /// Günlüğe yazılan satır; ses ya da metin içermez
    var summary: String {
      let engine = wasPrepared ? "hazır motor" : "soğuk motor"
      guard let firstSample, let firstBuffer else {
        return "Mikrofon: hiç ses gelmedi (açılış \(Self.ms(startCall)) ms, \(engine))"
      }
      return "Mikrofon: ilk ses +\(Self.ms(firstSample)) ms (açılış \(Self.ms(startCall)) ms, "
        + "ilk tampon +\(Self.ms(firstBuffer)) ms, baştaki sessizlik \(Self.ms(leadingSilence)) ms, "
        + "\(engine))"
    }

    private static func ms(_ value: Double) -> Int { Int(value.rounded()) }
  }

  /// 0…1 arası ses seviyesi, ana iş parçacığında
  var onLevel: ((Float) -> Void)?
  /// Boştayken motoru hazır tut. Hazır motor mikrofonu açık tutuyorsa kendiliğinden kapanır.
  var keepsPrepared = true
  /// Son kaydın açılış ölçümü
  private(set) var lastLatency: Latency?

  private let engine = AVAudioEngine()
  private let target = AVAudioFormat(
    commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!
  private var converter: AVAudioConverter?
  private var samples: [Float] = []
  private let lock = NSLock()
  private var isRecording = false
  private var isPrepared = false
  private var lastPrepare = Date.distantPast
  private var startCall: Double = 0
  private var wasPrepared = false
  /// Takılı dinleyicinin biçimi; nil: takılı değil
  private var tapFormat: AVAudioFormat?
  private var configurationObserver: NSObjectProtocol?

  // Ses iş parçacığında yazılır, lock ile korunur
  private var pressedAt: UInt64 = 0
  private var firstBufferAt: UInt64?
  private var firstSampleAt: UInt64?
  private var leadingZeros = 0
  private var heardSound = false

  init() {
    // Giriş aygıtı değişince (kulaklık takıldı gibi) motor kendini durdurup sıfırlar
    configurationObserver = NotificationCenter.default.addObserver(
      forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
    ) { [weak self] _ in
      self?.configurationChanged()
    }
  }

  deinit {
    if let configurationObserver {
      NotificationCenter.default.removeObserver(configurationObserver)
    }
  }

  /// Motoru mikrofonu açmadan hazırlar; ana iş parçacığında çağrılmalı. Kayıttaki adımların
  /// aynısı (dinleyiciyi tak, hazırla), yalnız başlatmadan durur.
  /// Yalnız mikrofon izni varken (izin sorusu çıkmasın) ve giriş Bluetooth değilken çalışır:
  /// AirPods gibi kulaklıklar hazırlıkta görüşme moduna geçip müziği bozmasın.
  func prepare() {
    guard keepsPrepared, !isRecording, !isPrepared, Permissions.microphone,
      !AudioInput.defaultIsBluetooth
    else { return }
    let input = engine.inputNode
    let format = input.outputFormat(forBus: 0)
    guard format.sampleRate > 0, format.channelCount > 0 else { return }
    _ = converter(for: format)
    installTap(on: input, format: format)
    engine.prepare()
    isPrepared = true
    lastPrepare = Date()
    // Hazır beklerken mikrofon açık sayılmamalı; sayılıyorsa bu oturumda hazırlamayı bırak
    if engine.isRunning || AudioInput.isThisProcessRecording {
      Log.write("Uyarı: hazır bekleyen ses motoru mikrofonu açık tuttu; önceden hazırlama kapatıldı")
      keepsPrepared = false
      reset()
    }
  }

  /// - pressedAt: kısayolun basıldığı an (mach_absolute_time); ölçüm buradan başlar
  func start(pressedAt: UInt64 = mach_absolute_time()) throws {
    lock.lock()
    samples.removeAll(keepingCapacity: true)
    self.pressedAt = pressedAt
    firstBufferAt = nil
    firstSampleAt = nil
    leadingZeros = 0
    heardSound = false
    lock.unlock()
    wasPrepared = isPrepared
    do {
      try open()
    } catch let error where wasPrepared {
      // Hazır motor bayatlamış olabilir (ör. uykudan sonra): eski yol gibi baştan bir kez daha
      Log.write("Hazır ses motoru açılamadı, baştan deneniyor: \(error)")
      reset()
      try open()
    }
    isRecording = true
    startCall = Self.milliseconds(from: pressedAt, to: mach_absolute_time())
  }

  func stop() -> [Float] {
    reset()
    let wasRecording = isRecording
    isRecording = false
    lock.lock()
    let result = samples
    let latency = Latency(
      startCall: startCall,
      firstSample: firstSampleAt.map { Self.milliseconds(from: pressedAt, to: $0) },
      firstBuffer: firstBufferAt.map { Self.milliseconds(from: pressedAt, to: $0) },
      leadingSilence: Double(leadingZeros) / target.sampleRate * 1000,
      wasPrepared: wasPrepared)
    lock.unlock()
    if wasRecording {
      lastLatency = latency
      Log.write(latency.summary)
    }
    // Bir sonraki dikte için yeniden hazırla; önce yazıya dökme isteği yola çıksın
    schedulePrepare(after: 0.3)
    return result
  }

  /// İlk tampon geldi mi (geliştirme komutu için)
  var hasAudio: Bool {
    lock.lock()
    defer { lock.unlock() }
    return firstBufferAt != nil
  }

  // MARK: Motor

  /// Dinleyiciyi takar (biçim değiştiyse yeniler), hazırlar ve mikrofonu açar
  private func open() throws {
    let input = engine.inputNode
    let format = input.outputFormat(forBus: 0)
    guard format.sampleRate > 0, format.channelCount > 0 else { throw RecorderError.noInput }
    _ = converter(for: format)
    installTap(on: input, format: format)
    engine.prepare()
    do {
      try engine.start()
    } catch {
      reset()
      throw error
    }
  }

  /// Dinleyiciyi çıkarır ve motoru durdurur: mikrofon kapanır, hazırlık bırakılır
  private func reset() {
    removeTap()
    engine.stop()
    isPrepared = false
  }

  private func installTap(on input: AVAudioInputNode, format: AVAudioFormat) {
    if let tapFormat {
      if tapFormat == format { return }
      input.removeTap(onBus: 0)
    }
    input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, when in
      self?.append(buffer, at: when)
    }
    tapFormat = format
  }

  private func removeTap() {
    guard tapFormat != nil else { return }
    engine.inputNode.removeTap(onBus: 0)
    tapFormat = nil
  }

  /// Giriş biçimi aynıysa dönüştürücü yeniden kurulmaz; önceki kaydın kalıntısı temizlenir
  private func converter(for format: AVAudioFormat) -> AVAudioConverter? {
    if let converter, converter.inputFormat == format {
      converter.reset()
      return converter
    }
    converter = AVAudioConverter(from: format, to: target)
    return converter
  }

  private func schedulePrepare(after delay: TimeInterval) {
    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
      guard let self, !self.isRecording else { return }
      self.verifyMicrophoneClosed()
      self.prepare()
    }
  }

  /// Kayıt bittikten sonra mikrofon gerçekten kapandı mı (turuncu işaret sönmeli)
  private func verifyMicrophoneClosed() {
    guard AudioInput.isThisProcessRecording else { return }
    Log.write("Uyarı: kayıt bittiği hâlde mikrofon açık görünüyor; ses motoru durduruldu")
    reset()
  }

  private func configurationChanged() {
    // Kayıt sırasındaki davranış değişmedi. Boştaysa eski aygıtın dinleyicisini çıkar ve
    // yeni aygıt için yeniden hazırla; hazırlamanın kendisi değişiklik bildirdiyse döngüye
    // girme, bir sonraki diktede hazırlanır.
    guard !isRecording else {
      isPrepared = false
      return
    }
    reset()
    guard Date().timeIntervalSince(lastPrepare) > 2 else { return }
    schedulePrepare(after: 1)
  }

  // MARK: Ses

  private func append(_ buffer: AVAudioPCMBuffer, at when: AVAudioTime) {
    let arrived = mach_absolute_time()
    guard let converter else { return }
    let ratio = target.sampleRate / buffer.format.sampleRate
    let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
    guard let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return }
    var consumed = false
    var error: NSError?
    converter.convert(to: output, error: &error) { _, status in
      if consumed {
        status.pointee = .noDataNow
        return nil
      }
      consumed = true
      status.pointee = .haveData
      return buffer
    }
    guard error == nil, let channel = output.floatChannelData?[0] else { return }
    let count = Int(output.frameLength)
    let chunk = Array(UnsafeBufferPointer(start: channel, count: count))
    var sum: Float = 0
    for value in chunk { sum += value * value }
    let level = count > 0 ? min(1, (sum / Float(count)).squareRoot() * 8) : 0
    lock.lock()
    if firstBufferAt == nil {
      firstBufferAt = arrived
      firstSampleAt = when.isHostTimeValid ? when.hostTime : arrived
    }
    if !heardSound {
      if let index = chunk.firstIndex(where: { $0 != 0 }) {
        heardSound = true
        leadingZeros += index
      } else {
        leadingZeros += count
      }
    }
    samples.append(contentsOf: chunk)
    lock.unlock()
    DispatchQueue.main.async { [weak self] in self?.onLevel?(level) }
  }

  private static func milliseconds(from start: UInt64, to end: UInt64) -> Double {
    (AVAudioTime.seconds(forHostTime: end) - AVAudioTime.seconds(forHostTime: start)) * 1000
  }
}

/// CoreAudio'dan salt okunur bilgiler; mikrofonu açmaz, izin sormaz
enum AudioInput {
  /// Varsayılan giriş aygıtı Bluetooth mu (AirPods gibi)
  static var defaultIsBluetooth: Bool {
    guard let device = defaultDevice,
      let transport = value(of: kAudioDevicePropertyTransportType, on: device)
    else { return false }
    return transport == kAudioDeviceTransportTypeBluetooth
      || transport == kAudioDeviceTransportTypeBluetoothLE
  }

  /// Bu süreç şu an mikrofondan ses alıyor mu (giriş akışı çalışıyor mu)
  static var isThisProcessRecording: Bool { isRecording(pid: getpid()) }

  static func isRecording(pid: pid_t) -> Bool {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyTranslatePIDToProcessObject,
      mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var pid = pid
    var process = AudioObjectID(kAudioObjectUnknown)
    var size = UInt32(MemoryLayout<AudioObjectID>.size)
    let status = AudioObjectGetPropertyData(
      AudioObjectID(kAudioObjectSystemObject), &address, UInt32(MemoryLayout<pid_t>.size), &pid,
      &size, &process)
    guard status == noErr, process != kAudioObjectUnknown else { return false }
    return (value(of: kAudioProcessPropertyIsRunningInput, on: process) ?? 0) != 0
  }

  private static var defaultDevice: AudioObjectID? {
    guard
      let device = value(
        of: kAudioHardwarePropertyDefaultInputDevice, on: AudioObjectID(kAudioObjectSystemObject)),
      device != kAudioObjectUnknown
    else { return nil }
    return device
  }

  private static func value(of selector: AudioObjectPropertySelector, on object: AudioObjectID)
    -> UInt32?
  {
    var address = AudioObjectPropertyAddress(
      mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    var value: UInt32 = 0
    var size = UInt32(MemoryLayout<UInt32>.size)
    let status = AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value)
    return status == noErr ? value : nil
  }
}

enum WAV {
  /// 16 kHz, 16 bit PCM mono WAV
  static func encode(_ samples: [Float]) -> Data {
    let sampleRate = 16_000
    var data = Data()
    func append<T: FixedWidthInteger>(_ value: T) {
      withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
    }
    let byteCount = samples.count * 2
    data.append(contentsOf: Array("RIFF".utf8))
    append(UInt32(36 + byteCount))
    data.append(contentsOf: Array("WAVEfmt ".utf8))
    append(UInt32(16))
    append(UInt16(1))
    append(UInt16(1))
    append(UInt32(sampleRate))
    append(UInt32(sampleRate * 2))
    append(UInt16(2))
    append(UInt16(16))
    data.append(contentsOf: Array("data".utf8))
    append(UInt32(byteCount))
    for sample in samples {
      let clamped = max(-1, min(1, sample))
      append(Int16(clamped * Float(Int16.max)))
    }
    return data
  }

  /// Geliştirme aracı için: 16 kHz mono PCM16 WAV'ı okur
  static func readSamples(from url: URL) throws -> [Float] {
    let data = try Data(contentsOf: url)
    var offset = 12
    while offset + 8 <= data.count {
      let id = String(decoding: data[offset..<offset + 4], as: UTF8.self)
      let size = Int(
        data[offset + 4..<offset + 8].withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) })
      if id == "data" {
        let body = data[offset + 8..<min(data.count, offset + 8 + size)]
        return body.withUnsafeBytes { raw in
          raw.bindMemory(to: Int16.self).map { Float($0) / Float(Int16.max) }
        }
      }
      offset += 8 + size + (size % 2)
    }
    throw CocoaError(.fileReadCorruptFile)
  }
}
