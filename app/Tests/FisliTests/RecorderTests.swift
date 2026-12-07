import CoreAudio
import XCTest

@testable import Fisli

final class RecorderTests: FisliTestCase {
  func testLatencySummary() {
    let latency = Recorder.Latency(
      startCall: 41.6, firstSample: 38.2, firstBuffer: 142.9, leadingSilence: 0, wasPrepared: true)
    XCTAssertEqual(
      latency.summary,
      "Mikrofon: ilk ses +38 ms (açılış 42 ms, ilk tampon +143 ms, baştaki sessizlik 0 ms, hazır motor)"
    )
  }

  func testLatencySummaryWithoutAudio() {
    let latency = Recorder.Latency(
      startCall: 120, firstSample: nil, firstBuffer: nil, leadingSilence: 0, wasPrepared: false)
    XCTAssertEqual(latency.summary, "Mikrofon: hiç ses gelmedi (açılış 120 ms, soğuk motor)")
  }

  func testThisProcessIsNotRecording() {
    // Salt okunur CoreAudio sorgusu: mikrofonu açmaz, izin sormaz
    XCTAssertFalse(AudioInput.isThisProcessRecording)
    XCTAssertFalse(AudioInput.isRecording(pid: -1))
  }

  // MARK: Kayıt aygıtı seçimi

  private func device(
    _ id: AudioObjectID, _ name: String, _ transport: UInt32, input: Bool = true,
    isDefault: Bool = false
  ) -> AudioInput.Device {
    AudioInput.Device(
      id: id, uid: "uid-\(id)", name: name, transport: transport, hasInput: input,
      isDefault: isDefault)
  }

  private var earbuds: AudioInput.Device {
    device(114, "soundcore Liberty 4 Pro", kAudioDeviceTransportTypeBluetooth, isDefault: true)
  }
  private var builtInMic: AudioInput.Device {
    device(96, "MacBook Pro Microphone", kAudioDeviceTransportTypeBuiltIn)
  }
  private var usbMic: AudioInput.Device {
    device(70, "USB Mikrofon", kAudioDeviceTransportTypeUSB)
  }
  /// Kayıt için hiç seçilmemesi gerekenler; bazıları sessizlik kaydeder
  private var unsuitable: [AudioInput.Device] {
    [
      device(101, "MacBook Pro Speakers", kAudioDeviceTransportTypeBuiltIn, input: false),
      device(108, "soundcore Liberty 4 Pro", kAudioDeviceTransportTypeBluetooth, input: false),
      device(60, "NoMachine Audio Adapter", kAudioDeviceTransportTypeVirtual),
      device(81, "NoMachine Microphone Adapter", kAudioDeviceTransportTypeVirtual),
      device(90, "Birleşik aygıt", kAudioDeviceTransportTypeAggregate),
      device(91, "Apple TV", kAudioDeviceTransportTypeAirPlay),
      device(92, "iPhone Mikrofonu", kAudioDeviceTransportTypeContinuityCaptureWireless),
      device(93, "iPhone (kablolu)", kAudioDeviceTransportTypeContinuityCaptureWired),
      device(94, "Bilinmeyen", kAudioDeviceTransportTypeUnknown),
      device(95, "İkinci kulaklık", kAudioDeviceTransportTypeBluetoothLE),
    ]
  }

  func testBluetoothDefaultPrefersBuiltInMic() {
    // Sanal aygıtlar ve USB mikrofon listede önce gelse de Mac'in kendi mikrofonu seçilir
    let devices = unsuitable + [usbMic, earbuds, builtInMic]
    XCTAssertEqual(
      AudioInput.captureDevice(from: devices, avoidingBluetooth: true, lidClosed: false), builtInMic)
  }

  func testBluetoothDefaultFallsBackToWiredMic() {
    // Mac mini gibi kendi mikrofonu olmayan Mac: kablolu mikrofon
    let devices = unsuitable + [earbuds, usbMic]
    XCTAssertEqual(AudioInput.captureDevice(from: devices, avoidingBluetooth: true, lidClosed: false), usbMic)
    for transport in [
      kAudioDeviceTransportTypeThunderbolt, kAudioDeviceTransportTypeFireWire,
      kAudioDeviceTransportTypePCI,
    ] {
      let wired = device(71, "Ses kartı", transport)
      XCTAssertEqual(
        AudioInput.captureDevice(from: unsuitable + [earbuds, wired], avoidingBluetooth: true, lidClosed: false),
        wired)
    }
  }

  func testVirtualAndWirelessDevicesAreNeverChosen() {
    // Yalnız sanal, birleşik, AirPlay, iPhone ve başka Bluetooth aygıtları var: varsayılan kalır
    let devices = unsuitable + [earbuds]
    XCTAssertEqual(AudioInput.captureDevice(from: devices, avoidingBluetooth: true, lidClosed: false), earbuds)
  }

  func testNoAlternativeKeepsBluetoothDefault() {
    XCTAssertEqual(AudioInput.captureDevice(from: [earbuds], avoidingBluetooth: true, lidClosed: false), earbuds)
    // Bluetooth LE kulaklık da Bluetooth sayılır
    let le = device(120, "LE kulaklık", kAudioDeviceTransportTypeBluetoothLE, isDefault: true)
    XCTAssertTrue(le.isBluetooth)
    XCTAssertEqual(
      AudioInput.captureDevice(from: [le, builtInMic], avoidingBluetooth: true, lidClosed: false), builtInMic)
  }

  func testNonBluetoothDefaultIsKept() {
    // Varsayılan USB mikrofonsa bugünkü gibi o kullanılır, yerleşik mikrofona geçilmez
    var defaultUSB = usbMic
    defaultUSB.isDefault = true
    let devices = [builtInMic, defaultUSB] + unsuitable
    XCTAssertEqual(AudioInput.captureDevice(from: devices, avoidingBluetooth: true, lidClosed: false), defaultUSB)
    var defaultBuiltIn = builtInMic
    defaultBuiltIn.isDefault = true
    XCTAssertEqual(
      AudioInput.captureDevice(from: [usbMic, defaultBuiltIn], avoidingBluetooth: true, lidClosed: false),
      defaultBuiltIn)
  }

  func testSettingOffKeepsBluetoothDefault() {
    let devices = [builtInMic, usbMic, earbuds]
    XCTAssertEqual(AudioInput.captureDevice(from: devices, avoidingBluetooth: false, lidClosed: false), earbuds)
  }

  func testLidClosedSkipsBuiltInMic() {
    // Kapak kapalıyken (harici ekranla) dahili mikrofon sessizlik kaydeder: kablolu mikrofon
    let devices = unsuitable + [builtInMic, earbuds, usbMic]
    XCTAssertEqual(
      AudioInput.captureDevice(from: devices, avoidingBluetooth: true, lidClosed: true), usbMic)
    XCTAssertEqual(
      AudioInput.captureDevice(from: devices, avoidingBluetooth: true, lidClosed: false),
      builtInMic)
  }

  func testLidClosedWithoutWiredMicKeepsDefault() {
    // Kablolu mikrofon yoksa kulaklığınki kullanılır
    let devices = unsuitable + [builtInMic, earbuds]
    XCTAssertEqual(
      AudioInput.captureDevice(from: devices, avoidingBluetooth: true, lidClosed: true), earbuds)
    // Varsayılan Bluetooth değilse kapak seçimi değiştirmez
    var defaultUSB = usbMic
    defaultUSB.isDefault = true
    XCTAssertEqual(
      AudioInput.captureDevice(
        from: [builtInMic, defaultUSB], avoidingBluetooth: true, lidClosed: true),
      defaultUSB)
  }

  func testNoDefaultInput() {
    XCTAssertNil(AudioInput.captureDevice(from: [], avoidingBluetooth: true, lidClosed: false))
    XCTAssertNil(AudioInput.captureDevice(from: [builtInMic, usbMic], avoidingBluetooth: true, lidClosed: false))
  }

  func testDeviceListIsReadOnly() {
    // Gerçek aygıt listesi: salt okunur, mikrofonu açmaz. CI makinesinde liste boş olabilir.
    let devices = AudioInput.devices
    XCTAssertLessThanOrEqual(devices.filter(\.isDefault).count, 1)
    // Kapak durumu salt okunur IOKit sorgusu; masaüstünde ya da CI'da özellik yoksa açık sayılır
    _ = AudioInput.isLidClosed
    if let chosen = AudioInput.captureDevice(avoidingBluetooth: true) {
      XCTAssertTrue(devices.contains { $0.id == chosen.id })
    }
    XCTAssertFalse(AudioInput.isThisProcessRecording)
  }
}
