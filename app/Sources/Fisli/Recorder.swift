import AVFoundation
import AudioToolbox
import CoreAudio
import IOKit

/// Mikrofonu yalnız kayıt sırasında açar; sesi 16 kHz mono Float olarak biriktirir.
/// Kayıt tek başına bir AUHAL giriş biriminden yapılır: yalnız giriş açık, çıkış kapalı, seçilen
/// aygıta bağlı (bkz. AudioInput.captureDevice). Varsayılan giriş Bluetooth kulaklıksa Mac'in kendi
/// mikrofonu seçilir, kulaklık görüşme moduna geçip müziği bozmasın.
/// Boştayken birim hazır bekler: kurulu ve başlatılmaya hazır ama mikrofon kapalı, turuncu işaret
/// yanmaz. Böylece kısayola basınca kayıt daha çabuk başlar ve ilk hece kaybolmaz.
final class Recorder {
  enum RecorderError: Error, CustomStringConvertible {
    case noInput
    /// AUHAL kurulumunun ya da başlatılmasının bir adımı hata verdi
    case audioUnit(String, OSStatus)

    var description: String {
      switch self {
      case .noInput: return "giriş aygıtı yok"
      case .audioUnit(let step, let status): return "\(step): hata \(status)"
      }
    }
  }

  /// Bir kaydın açılış ölçümü. Süreler kısayola basıldığı andan itibaren, milisaniye.
  struct Latency {
    /// start() ne kadar sürdü (birimin kurulması ve mikrofonun açılması)
    var startCall: Double
    /// İlk tamponun ilk örneği ne zaman yakalandı; bundan önce söylenen kaybolur
    var firstSample: Double?
    /// İlk tampon uygulamaya ne zaman ulaştı
    var firstBuffer: Double?
    /// Baştaki tamamen sıfır örneklerin süresi; mikrofon geç uyanıyorsa büyür
    var leadingSilence: Double
    /// Birim, kısayola basılmadan önce hazır mıydı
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
  /// Boştayken birimi hazır tut. Hazır birim mikrofonu açık tutuyorsa kendiliğinden kapanır.
  var keepsPrepared = true
  /// Varsayılan giriş Bluetooth ise başka bir mikrofondan kaydet (Ayarlar). Değişince boştaki
  /// birim bırakılır ve yeni aygıtta yeniden hazırlanır.
  var avoidsBluetoothMic: Bool {
    didSet {
      guard avoidsBluetoothMic != oldValue, !isRecording else { return }
      teardown()
      schedulePrepare(after: 0.3)
    }
  }
  /// Son kaydın açılış ölçümü
  private(set) var lastLatency: Latency?

  private let target = AVAudioFormat(
    commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!
  /// Dönüştürme, biriktirme ve seviye burada; ses iş parçacığı yalnız kopyalayıp buraya atar
  private let processing = DispatchQueue(label: "Fisli.Recorder", qos: .userInteractive)
  /// Yalnız processing kuyruğunda kullanılır
  private var converter: AVAudioConverter?
  private let lock = NSLock()
  private var isRecording = false
  private var lastPrepare = Date.distantPast
  private var startCall: Double = 0
  private var wasPrepared = false
  /// Kurulu (AudioUnitInitialize) giriş birimi; nil: kurulu değil
  private var unit: InputUnit?
  /// Kayıt sürerken aygıt ya da örnekleme hızı değişti: kayıt bitince birim bırakılır
  private var unitIsStale = false
  private var deviceListener: AudioObjectPropertyListenerBlock?
  /// Varsayılanın yerine seçilip günlüğe yazılan aygıt; aynı satır her kayıtta tekrarlanmasın
  private var loggedSubstitute: AudioObjectID?

  // processing kuyruğunda yazılır, lock ile korunur
  private var samples: [Float] = []
  private var capturing = false
  private var pressedAt: UInt64 = 0
  private var firstBufferAt: UInt64?
  private var firstSampleAt: UInt64?
  private var leadingZeros = 0
  private var heardSound = false
  private var renderErrors = 0
  private var lastRenderError: OSStatus = noErr

  /// - avoidsBluetoothMic: varsayılan giriş Bluetooth ise başka bir mikrofondan kaydet
  init(avoidsBluetoothMic: Bool = true) {
    self.avoidsBluetoothMic = avoidsBluetoothMic
    // Varsayılan giriş, aygıt listesi ya da bağlı aygıtın hızı değişince (kulaklık bağlandı gibi)
    // birim yeni aygıta kurulur
    let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
      self?.inputDevicesChanged()
    }
    AudioInput.addChangeListener(listener)
    deviceListener = listener
  }

  deinit {
    teardown()
    if let deviceListener {
      AudioInput.removeChangeListener(deviceListener)
    }
  }

  /// Birimi mikrofonu açmadan hazırlar; ana iş parçacığında çağrılmalı. Kayıttaki adımların
  /// aynısı (aygıtı seç, birimi kur, AudioUnitInitialize), yalnız başlatmadan durur.
  /// Yalnız mikrofon izni varken (izin sorusu çıkmasın) ve kaydın yapılacağı aygıt Bluetooth
  /// değilken çalışır: AirPods gibi kulaklıklar hazırlıkta görüşme moduna geçip müziği bozmasın.
  func prepare() {
    guard keepsPrepared, !isRecording, Permissions.microphone else { return }
    let device = captureDevice()
    if let unit, let device, unit.matches(device) { return }
    // Başka aygıtta ya da hızda kurulu birim (kulaklık bağlandı, ayar değişti gibi) bırakılır
    teardown()
    guard let device, !device.isBluetooth else { return }
    do {
      try build(on: device)
    } catch {
      Log.write("Kayıt birimi hazırlanamadı (\(device.name)): \(error)")
      return
    }
    lastPrepare = Date()
    // Hazır beklerken mikrofon açık sayılmamalı; sayılıyorsa bu oturumda hazırlamayı bırak
    if AudioInput.isThisProcessRecording {
      Log.write("Uyarı: hazır bekleyen kayıt birimi mikrofonu açık tuttu; önceden hazırlama kapatıldı")
      keepsPrepared = false
      teardown()
    }
  }

  /// Bir sonraki kaydın yapılacağı aygıt; mikrofonu açmaz, birim kurmaz
  func selectInputDevice() -> AudioInput.Device? { captureDevice() }

  /// Birimin gerçekten bağlı olduğu aygıt (geliştirme komutu denetlesin diye); nil: birim kurulu değil
  var boundDeviceID: AudioObjectID? { unit?.currentDevice }

  /// - pressedAt: kısayolun basıldığı an (mach_absolute_time); ölçüm buradan başlar
  func start(pressedAt: UInt64 = mach_absolute_time()) throws {
    guard let device = captureDevice() else { throw RecorderError.noInput }
    // Hazırlıktan beri aygıt ya da hızı değiştiyse (kulaklık bağlandı gibi) birim yeniden kurulur
    if let unit, !unit.matches(device) { teardown() }
    wasPrepared = unit != nil
    do {
      try open(on: device, pressedAt: pressedAt)
    } catch let error where wasPrepared {
      // Hazır birim bayatlamış olabilir (ör. uykudan sonra): baştan kurup bir kez daha dene
      Log.write("Hazır kayıt birimi açılamadı, baştan deneniyor: \(error)")
      teardown()
      try open(on: device, pressedAt: pressedAt)
    }
    isRecording = true
    startCall = Self.milliseconds(from: pressedAt, to: mach_absolute_time())
  }

  func stop() -> [Float] {
    let wasRecording = isRecording
    unit?.stop()
    // Ses iş parçacığından kuyruğa düşmüş tamponlar da kayda girsin: kuyruk boşalana kadar bekle,
    // sonra yakalamayı kapat; geç gelen tampon olursa atılır
    processing.sync {
      lock.lock()
      capturing = false
      lock.unlock()
    }
    isRecording = false
    lock.lock()
    // Kayıt başlamadan çağrıldıysa önceki kaydın sesi geri verilmez
    let result = wasRecording ? samples : []
    let gotAudio = firstBufferAt != nil
    let latency = Latency(
      startCall: startCall,
      firstSample: firstSampleAt.map { Self.milliseconds(from: pressedAt, to: $0) },
      firstBuffer: firstBufferAt.map { Self.milliseconds(from: pressedAt, to: $0) },
      leadingSilence: Double(leadingZeros) / target.sampleRate * 1000,
      wasPrepared: wasPrepared)
    let errors = renderErrors
    let lastError = lastRenderError
    lock.unlock()
    // Birim bir sonraki dikte için kurulu kalır. Bluetooth'ta (hazır beklenmez), hazırlık
    // kapalıyken, kayıt sırasında aygıt değiştiyse ya da birim bozuk göründüyse (hiç tampon
    // gelmedi ya da okuma hatası oldu, ör. uykudan sonra) bırakılır; sonraki kayıt yenisini kurar.
    let broken = wasRecording && (!gotAudio || errors > 0)
    if let unit, !keepsPrepared || unitIsStale || unit.device.isBluetooth || broken {
      teardown()
    }
    if wasRecording {
      lastLatency = latency
      Log.write(latency.summary)
      if errors > 0 {
        Log.write("Uyarı: \(errors) ses tamponu okunamadı (son hata \(lastError))")
      }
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

  // MARK: Aygıt

  /// Ayara göre kaydın yapılacağı aygıt. Varsayılan girişin yerine başka bir aygıt seçildiyse
  /// seçim değiştiğinde günlüğe bir satır yazar.
  private func captureDevice() -> AudioInput.Device? {
    let device = AudioInput.captureDevice(avoidingBluetooth: avoidsBluetoothMic)
    let substitute = device.flatMap { $0.isDefault ? nil : $0.id }
    if substitute != loggedSubstitute {
      loggedSubstitute = substitute
      if let device, substitute != nil {
        Log.write("Mikrofon: \(device.name) (Bluetooth kulaklık yerine)")
      }
    }
    return device
  }

  /// Varsayılan giriş, aygıt listesi ya da bağlı aygıtın hızı değişti. Birim seçilecek aygıtta
  /// ve aynı hızdaysa bir şey yapılmaz. Kayıt sürerken dokunulmaz, kayıt bitince birim bırakılır.
  /// Boştaysa birim bırakılıp yeniden hazırlanır; hazırlamanın kendisi değişiklik bildirdiyse
  /// döngüye girme, bir sonraki diktede hazırlanır.
  private func inputDevicesChanged() {
    let device = captureDevice()
    if let unit, let device, unit.matches(device) { return }
    guard !isRecording else {
      if unit != nil { unitIsStale = true }
      return
    }
    teardown()
    guard Date().timeIntervalSince(lastPrepare) > 2 else { return }
    schedulePrepare(after: 1)
  }

  // MARK: Birim

  /// Birimi seçilen aygıta kurar (AudioUnitInitialize dahil); mikrofon kapalı kalır.
  /// Örnekleme hızı aygıtınki: AUHAL girişte hız dönüştürmez, 16 kHz'e AVAudioConverter iner.
  private func build(on device: AudioInput.Device) throws {
    guard let rate = AudioInput.nominalSampleRate(of: device.id) else {
      throw RecorderError.noInput
    }
    let processing = self.processing
    let unit = try InputUnit(
      device: device, nominalRate: rate,
      deliver: { [weak self] frames, hostTime, arrived in
        processing.async { self?.append(frames, hostTime: hostTime, arrived: arrived) }
      },
      failed: { [weak self] status in
        processing.async { self?.renderFailed(status) }
      })
    self.unit = unit
    unitIsStale = false
    if let deviceListener {
      AudioInput.addRateListener(deviceListener, on: device.id)
    }
    // Dönüştürücü ilk kayıttan önce kurulsun
    let format = unit.format
    processing.async { [weak self] in self?.useConverter(for: format) }
  }

  /// Birimi gerekirse kurar, ölçümü sıfırlar ve mikrofonu açar (AudioOutputUnitStart)
  private func open(on device: AudioInput.Device, pressedAt: UInt64) throws {
    if unit == nil { try build(on: device) }
    guard let unit else { throw RecorderError.noInput }
    // Kuyruk sırayla çalışır: dönüştürücü ilk tampondan önce temizlenir
    let format = unit.format
    processing.async { [weak self] in self?.useConverter(for: format) }
    lock.lock()
    samples.removeAll(keepingCapacity: true)
    self.pressedAt = pressedAt
    firstBufferAt = nil
    firstSampleAt = nil
    leadingZeros = 0
    heardSound = false
    renderErrors = 0
    lastRenderError = noErr
    capturing = true
    lock.unlock()
    do {
      try unit.start()
    } catch {
      lock.lock()
      capturing = false
      lock.unlock()
      teardown()
      throw error
    }
  }

  /// Birimi durdurup bırakır (AudioUnitUninitialize, AudioComponentInstanceDispose):
  /// mikrofon kapanır, hazırlık gider
  private func teardown() {
    guard let unit else { return }
    if let deviceListener {
      AudioInput.removeRateListener(deviceListener, on: unit.device.id)
    }
    unit.stop()
    self.unit = nil
    unitIsStale = false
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
    Log.write("Uyarı: kayıt bittiği hâlde mikrofon açık görünüyor; kayıt birimi bırakıldı")
    teardown()
  }

  // MARK: Ses (processing kuyruğu)

  /// Birimin biçimi aynıysa dönüştürücü yeniden kurulmaz; önceki kaydın kalıntısı temizlenir
  private func useConverter(for format: AVAudioFormat) {
    if let converter, converter.inputFormat == format {
      converter.reset()
      return
    }
    converter = AVAudioConverter(from: format, to: target)
  }

  private func renderFailed(_ status: OSStatus) {
    lock.lock()
    if capturing {
      renderErrors += 1
      lastRenderError = status
    }
    lock.unlock()
  }

  private func append(_ frames: [Float], hostTime: UInt64?, arrived: UInt64) {
    lock.lock()
    let isCapturing = capturing
    lock.unlock()
    guard isCapturing, !frames.isEmpty, let converter,
      let input = AVAudioPCMBuffer(
        pcmFormat: converter.inputFormat, frameCapacity: AVAudioFrameCount(frames.count)),
      let inputChannel = input.floatChannelData?[0]
    else { return }
    input.frameLength = AVAudioFrameCount(frames.count)
    frames.withUnsafeBufferPointer { source in
      inputChannel.update(from: source.baseAddress!, count: frames.count)
    }
    let ratio = target.sampleRate / converter.inputFormat.sampleRate
    let capacity = AVAudioFrameCount(Double(frames.count) * ratio) + 64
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
      return input
    }
    guard error == nil, let channel = output.floatChannelData?[0] else { return }
    let count = Int(output.frameLength)
    let chunk = Array(UnsafeBufferPointer(start: channel, count: count))
    var sum: Float = 0
    for value in chunk { sum += value * value }
    let level = count > 0 ? min(1, (sum / Float(count)).squareRoot() * 8) : 0
    lock.lock()
    guard capturing else {
      lock.unlock()
      return
    }
    if firstBufferAt == nil {
      firstBufferAt = arrived
      firstSampleAt = hostTime ?? arrived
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

/// Tek başına AUHAL giriş birimi (kAudioUnitSubType_HALOutput): yalnız giriş açık, çıkış kapalı,
/// seçilen aygıta bağlı. Kurulunca başlatılmaya hazırdır (AudioUnitInitialize); mikrofon ancak
/// start() ile açılır. Çıkış birimi yok: macOS kulaklığın hoparlörüyle birleşik aygıt kurmaz.
/// Ana iş parçacığında kurulur, başlatılır ve durdurulur; render ses iş parçacığında çalışır.
private final class InputUnit {
  let device: AudioInput.Device
  /// Birimin uygulamaya verdiği biçim: aygıtın hızında, mono, Float32, ayrık kanallı
  let format: AVAudioFormat
  /// Kurulurken aygıtın bildirdiği hız; değişirse birim yeniden kurulur
  let nominalRate: Double
  private let unit: AudioUnit
  /// Önceden ayrılmış render tamponu; ses iş parçacığında bellek ayrılmasın
  private let buffer: UnsafeMutablePointer<Float>
  private let capacity: UInt32
  private let deliver: (_ frames: [Float], _ hostTime: UInt64?, _ arrived: UInt64) -> Void
  private let failed: (OSStatus) -> Void
  private var isInitialized = false
  private(set) var isRunning = false

  /// Sıra: giriş açık, çıkış kapalı, aygıt, biçim, geri çağrı, AudioUnitInitialize. Aygıt
  /// atanmadan önce birim yalnız varsayılan çıkışı tanır; hiçbir adımda Bluetooth girişe
  /// bağlanmaz (o aygıt seçilmediyse).
  init(
    device: AudioInput.Device, nominalRate: Double,
    deliver: @escaping (_ frames: [Float], _ hostTime: UInt64?, _ arrived: UInt64) -> Void,
    failed: @escaping (OSStatus) -> Void
  ) throws {
    var description = AudioComponentDescription(
      componentType: kAudioUnitType_Output, componentSubType: kAudioUnitSubType_HALOutput,
      componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0,
      componentFlagsMask: 0)
    guard let component = AudioComponentFindNext(nil, &description) else {
      throw Recorder.RecorderError.audioUnit("AUHAL bulunamadı", -1)
    }
    var instance: AudioUnit?
    let created = AudioComponentInstanceNew(component, &instance)
    guard created == noErr, let instance else {
      throw Recorder.RecorderError.audioUnit("AudioComponentInstanceNew", created)
    }
    var rate = nominalRate
    var maxFrames: UInt32 = 4096
    do {
      // 1. Giriş (öğe 1) açık
      try Self.set(instance, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Input, 1,
        UInt32(1), "EnableIO giriş")
      // 2. Çıkış (öğe 0) kapalı
      try Self.set(instance, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Output, 0,
        UInt32(0), "EnableIO çıkış")
      // 3. Seçilen aygıt
      try Self.set(instance, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
        device.id, "CurrentDevice")
      // Aygıt tarafındaki biçim (giriş kapsamı, öğe 1) bildirilen hızdan farklıysa onu kullan:
      // AUHAL girişte hız dönüştürmez
      if let deviceRate = Self.streamFormat(of: instance, scope: kAudioUnitScope_Input)?
        .mSampleRate, deviceRate > 0, deviceRate != nominalRate
      {
        Log.write(
          "Uyarı: \(device.name) \(Int(nominalRate)) Hz bildiriyor, akışı \(Int(deviceRate)) Hz; "
            + "akışın hızı kullanılıyor")
        rate = deviceRate
      }
      // 4. Uygulamaya gelen biçim (çıkış kapsamı, öğe 1)
      guard
        let format = AVAudioFormat(
          commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: 1, interleaved: false)
      else { throw Recorder.RecorderError.noInput }
      try Self.set(instance, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 1,
        format.streamDescription.pointee, "StreamFormat")
      var size = UInt32(MemoryLayout<UInt32>.size)
      var slice: UInt32 = 0
      if AudioUnitGetProperty(
        instance, kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0, &slice,
        &size) == noErr
      {
        maxFrames = max(maxFrames, slice)
      }
      self.format = format
    } catch {
      AudioComponentInstanceDispose(instance)
      throw error
    }
    self.device = device
    self.nominalRate = nominalRate
    self.unit = instance
    self.capacity = maxFrames
    self.buffer = .allocate(capacity: Int(maxFrames))
    self.deliver = deliver
    self.failed = failed
    // 5. Giriş geri çağrısı: ses AudioUnitRender ile önceden ayrılmış tampona okunur
    try Self.set(
      instance, kAudioOutputUnitProperty_SetInputCallback, kAudioUnitScope_Global, 0,
      AURenderCallbackStruct(
        inputProc: inputUnitCallback, inputProcRefCon: Unmanaged.passUnretained(self).toOpaque()),
      "SetInputCallback")
    let status = AudioUnitInitialize(instance)
    guard status == noErr else {
      throw Recorder.RecorderError.audioUnit("AudioUnitInitialize", status)
    }
    isInitialized = true
  }

  deinit {
    stop()
    if isInitialized { AudioUnitUninitialize(unit) }
    AudioComponentInstanceDispose(unit)
    buffer.deallocate()
  }

  /// Aynı aygıtta ve aygıt hızı değişmemişse birim yeniden kurulmadan kullanılır
  func matches(_ device: AudioInput.Device) -> Bool {
    device.id == self.device.id && AudioInput.nominalSampleRate(of: device.id) == nominalRate
  }

  /// Birimin bağlı olduğu aygıt, birimin kendisinden okunur
  var currentDevice: AudioObjectID? {
    var id = AudioObjectID(kAudioObjectUnknown)
    var size = UInt32(MemoryLayout<AudioObjectID>.size)
    let status = AudioUnitGetProperty(
      unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &id, &size)
    return status == noErr && id != kAudioObjectUnknown ? id : nil
  }

  /// Mikrofonu açar
  func start() throws {
    guard !isRunning else { return }
    let status = AudioOutputUnitStart(unit)
    guard status == noErr else {
      throw Recorder.RecorderError.audioUnit("AudioOutputUnitStart", status)
    }
    isRunning = true
  }

  /// Mikrofonu kapatır; dönünce geri çağrı bir daha çalışmaz. Birim kurulu kalır.
  func stop() {
    guard isRunning else { return }
    AudioOutputUnitStop(unit)
    isRunning = false
  }

  /// Ses iş parçacığı: tamponu oku, kopyala, işleme kuyruğuna bırak
  fileprivate func render(
    _ flags: UnsafeMutablePointer<AudioUnitRenderActionFlags>,
    _ timeStamp: UnsafePointer<AudioTimeStamp>, _ frames: UInt32
  ) -> OSStatus {
    let arrived = mach_absolute_time()
    guard frames <= capacity else {
      failed(kAudioUnitErr_TooManyFramesToProcess)
      return kAudioUnitErr_TooManyFramesToProcess
    }
    var list = AudioBufferList(
      mNumberBuffers: 1,
      mBuffers: AudioBuffer(
        mNumberChannels: 1, mDataByteSize: frames * UInt32(MemoryLayout<Float>.size),
        mData: UnsafeMutableRawPointer(buffer)))
    let status = AudioUnitRender(unit, flags, timeStamp, 1, frames, &list)
    guard status == noErr else {
      failed(status)
      return status
    }
    guard let data = list.mBuffers.mData else { return noErr }
    let count = Int(list.mBuffers.mDataByteSize) / MemoryLayout<Float>.size
    let chunk = Array(
      UnsafeBufferPointer(start: data.assumingMemoryBound(to: Float.self), count: count))
    let stamp = timeStamp.pointee
    deliver(chunk, stamp.mFlags.contains(.hostTimeValid) ? stamp.mHostTime : nil, arrived)
    return noErr
  }

  private static func set<Value>(
    _ unit: AudioUnit, _ property: AudioUnitPropertyID, _ scope: AudioUnitScope,
    _ element: AudioUnitElement, _ value: Value, _ step: String
  ) throws {
    let status = withUnsafeBytes(of: value) { bytes in
      AudioUnitSetProperty(unit, property, scope, element, bytes.baseAddress, UInt32(bytes.count))
    }
    guard status == noErr else { throw Recorder.RecorderError.audioUnit(step, status) }
  }

  private static func streamFormat(of unit: AudioUnit, scope: AudioUnitScope)
    -> AudioStreamBasicDescription?
  {
    var format = AudioStreamBasicDescription()
    var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
    let status = AudioUnitGetProperty(
      unit, kAudioUnitProperty_StreamFormat, scope, 1, &format, &size)
    return status == noErr ? format : nil
  }
}

/// AUHAL'ın giriş geri çağrısı; ses iş parçacığında çalışır
private func inputUnitCallback(
  _ refCon: UnsafeMutableRawPointer, _ flags: UnsafeMutablePointer<AudioUnitRenderActionFlags>,
  _ timeStamp: UnsafePointer<AudioTimeStamp>, _ bus: UInt32, _ frames: UInt32,
  _ data: UnsafeMutablePointer<AudioBufferList>?
) -> OSStatus {
  Unmanaged<InputUnit>.fromOpaque(refCon).takeUnretainedValue().render(flags, timeStamp, frames)
}

/// CoreAudio'dan salt okunur bilgiler; mikrofonu açmaz, izin sormaz
enum AudioInput {
  /// Bir ses aygıtının kayıt seçimi için gereken özeti
  struct Device: Equatable {
    var id: AudioObjectID
    var uid: String
    var name: String
    /// kAudioDeviceTransportType…: yerleşik, USB, Bluetooth, sanal…
    var transport: UInt32
    /// Giriş kanalı var mı (mikrofon mu)
    var hasInput: Bool
    /// Sistemin varsayılan giriş aygıtı mı
    var isDefault: Bool

    var isBluetooth: Bool {
      transport == kAudioDeviceTransportTypeBluetooth
        || transport == kAudioDeviceTransportTypeBluetoothLE
    }
  }

  /// Mac'in kendi mikrofonu yoksa Bluetooth yerine seçilebilecek kablolu bağlantılar
  static let wiredTransports: Set<UInt32> = [
    kAudioDeviceTransportTypeUSB, kAudioDeviceTransportTypeThunderbolt,
    kAudioDeviceTransportTypeFireWire, kAudioDeviceTransportTypePCI,
  ]

  /// Kaydın yapılacağı aygıt. Varsayılan giriş Bluetooth değilse ya da `avoidingBluetooth`
  /// kapalıysa varsayılan giriş. Bluetooth ise önce Mac'in kendi mikrofonu, yoksa kablolu bir
  /// mikrofon (USB, Thunderbolt, FireWire, PCI): kulaklığın mikrofonu açılınca kulaklık görüşme
  /// moduna geçer, müzik bozulur, ilk heceler kaybolur. Sanal (NoMachine gibi), birleşik
  /// (aggregate), AirPlay ve iPhone aygıtları seçilmez, sessizlik kaydedebilirler. Uygun aygıt
  /// yoksa yine varsayılan giriş; varsayılan giriş yoksa nil.
  /// - lidClosed: MacBook'un kapağı kapalı (harici ekranla). Apple silicon ve T2'li MacBook'larda
  ///   dahili mikrofon o zaman donanımdan kesilir, sessizlik kaydeder; yerleşik aygıt atlanır.
  static func captureDevice(from devices: [Device], avoidingBluetooth: Bool, lidClosed: Bool)
    -> Device?
  {
    guard let fallback = devices.first(where: \.isDefault) else { return nil }
    guard avoidingBluetooth, fallback.isBluetooth else { return fallback }
    let others = devices.filter { $0.hasInput && !$0.isDefault }
    let builtIn =
      lidClosed ? nil : others.first { $0.transport == kAudioDeviceTransportTypeBuiltIn }
    return builtIn
      ?? others.first { wiredTransports.contains($0.transport) }
      ?? fallback
  }

  /// Şu anki aygıtlara ve kapağın durumuna göre kaydın yapılacağı aygıt. Her seçimde yeniden
  /// okunur: kapak kapanınca hazır birim bir sonraki kayıtta başka aygıta kurulur.
  static func captureDevice(avoidingBluetooth: Bool) -> Device? {
    captureDevice(
      from: devices, avoidingBluetooth: avoidingBluetooth,
      lidClosed: avoidingBluetooth && isLidClosed)
  }

  /// MacBook'un kapağı kapalı mı (IOPMrootDomain'deki AppleClamshellState). Özellik yoksa
  /// (masaüstü Mac ya da bilinmiyor) açık sayılır. Salt okunur.
  static var isLidClosed: Bool {
    let service = IOServiceGetMatchingService(
      kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
    guard service != IO_OBJECT_NULL else { return false }
    defer { IOObjectRelease(service) }
    guard
      let value = IORegistryEntryCreateCFProperty(
        service, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)?
        .takeRetainedValue()
    else { return false }
    return (value as? Bool) ?? false
  }

  /// Sistemdeki ses aygıtları; kapanmış ve gizli olanlar atlanır
  static var devices: [Device] {
    let defaultID = defaultDevice
    return deviceIDs.compactMap { id in
      guard (value(of: kAudioDevicePropertyDeviceIsAlive, on: id) ?? 1) != 0,
        (value(of: kAudioDevicePropertyIsHidden, on: id) ?? 0) == 0
      else { return nil }
      return Device(
        id: id,
        uid: string(of: kAudioDevicePropertyDeviceUID, on: id) ?? "",
        name: string(of: kAudioObjectPropertyName, on: id) ?? "Adsız aygıt",
        transport: value(of: kAudioDevicePropertyTransportType, on: id) ?? 0,
        hasInput: inputChannelCount(of: id) > 0,
        isDefault: id == defaultID)
    }
  }

  /// Varsayılan giriş ya da aygıt listesi değişince dinleyici ana kuyrukta çağrılır.
  /// Kaldırmak için aynı blok removeChangeListener'a verilmeli.
  static func addChangeListener(_ listener: @escaping AudioObjectPropertyListenerBlock) {
    for var address in changeAddresses {
      let status = AudioObjectAddPropertyListenerBlock(
        AudioObjectID(kAudioObjectSystemObject), &address, .main, listener)
      if status != noErr { Log.write("Uyarı: ses aygıtları izlenemiyor (hata \(status))") }
    }
  }

  static func removeChangeListener(_ listener: @escaping AudioObjectPropertyListenerBlock) {
    for var address in changeAddresses {
      AudioObjectRemovePropertyListenerBlock(
        AudioObjectID(kAudioObjectSystemObject), &address, .main, listener)
    }
  }

  /// Aygıtın örnekleme hızı değişince dinleyici ana kuyrukta çağrılır
  static func addRateListener(
    _ listener: @escaping AudioObjectPropertyListenerBlock, on device: AudioObjectID
  ) {
    var address = rateAddress
    let status = AudioObjectAddPropertyListenerBlock(device, &address, .main, listener)
    if status != noErr { Log.write("Uyarı: mikrofonun hızı izlenemiyor (hata \(status))") }
  }

  static func removeRateListener(
    _ listener: @escaping AudioObjectPropertyListenerBlock, on device: AudioObjectID
  ) {
    var address = rateAddress
    AudioObjectRemovePropertyListenerBlock(device, &address, .main, listener)
  }

  /// Aygıtın şu anki örnekleme hızı (Hz)
  static func nominalSampleRate(of device: AudioObjectID) -> Double? {
    var address = rateAddress
    var rate: Float64 = 0
    var size = UInt32(MemoryLayout<Float64>.size)
    let status = AudioObjectGetPropertyData(device, &address, 0, nil, &size, &rate)
    return status == noErr && rate > 0 ? rate : nil
  }

  /// Aygıtta herhangi bir süreç için ses akıyor mu
  static func isRunningSomewhere(_ device: AudioObjectID) -> Bool {
    (value(of: kAudioDevicePropertyDeviceIsRunningSomewhere, on: device) ?? 0) != 0
  }

  private static let rateAddress = AudioObjectPropertyAddress(
    mSelector: kAudioDevicePropertyNominalSampleRate, mScope: kAudioObjectPropertyScopeGlobal,
    mElement: kAudioObjectPropertyElementMain)

  private static let changeAddresses = [
    kAudioHardwarePropertyDefaultInputDevice, kAudioHardwarePropertyDevices,
  ].map {
    AudioObjectPropertyAddress(
      mSelector: $0, mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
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

  private static var deviceIDs: [AudioObjectID] {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    let system = AudioObjectID(kAudioObjectSystemObject)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0
    else { return [] }
    var ids = [AudioObjectID](
      repeating: AudioObjectID(kAudioObjectUnknown),
      count: Int(size) / MemoryLayout<AudioObjectID>.size)
    guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else {
      return []
    }
    return Array(ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
  }

  /// Giriş akışlarındaki kanal sayısı; çıkışı olan ama girişi olmayan aygıtta 0
  private static func inputChannelCount(of device: AudioObjectID) -> Int {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioDevicePropertyStreamConfiguration, mScope: kAudioObjectPropertyScopeInput,
      mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr,
      size >= UInt32(MemoryLayout<AudioBufferList>.size)
    else { return 0 }
    let raw = UnsafeMutableRawPointer.allocate(
      byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
    defer { raw.deallocate() }
    guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, raw) == noErr else {
      return 0
    }
    let buffers = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
    return buffers.reduce(0) { $0 + Int($1.mNumberChannels) }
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

  private static func string(of selector: AudioObjectPropertySelector, on object: AudioObjectID)
    -> String?
  {
    var address = AudioObjectPropertyAddress(
      mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    var value: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    let status = AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value)
    guard status == noErr, let value else { return nil }
    return value.takeRetainedValue() as String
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
