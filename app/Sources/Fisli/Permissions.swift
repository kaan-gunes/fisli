import AVFoundation
import AppKit
import ApplicationServices
import CoreGraphics

enum Permissions {
  /// Klavyeyi dinleyen tap için Erişilebilirlik ya da Giriş İzleme izinlerinden biri yetiyor
  static var canListenToKeyboard: Bool { accessibility || inputMonitoring }
  static var accessibility: Bool { AXIsProcessTrusted() }
  static var inputMonitoring: Bool { CGPreflightListenEventAccess() }

  static var microphoneStatus: AVAuthorizationStatus {
    AVCaptureDevice.authorizationStatus(for: .audio)
  }
  static var microphone: Bool { microphoneStatus == .authorized }
  /// Bir kez reddedildiyse sistem yeniden sormuyor; yalnız Sistem Ayarları'ndan açılır
  static var microphoneDenied: Bool {
    microphoneStatus == .denied || microphoneStatus == .restricted
  }

  /// Sistem Ayarları'nın ilgili gizlilik sayfasını açar (Privacy_Accessibility, Privacy_Microphone)
  static func openSettings(_ pane: String) {
    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
      NSWorkspace.shared.open(url)
    }
  }

  /// Sistem bir kez sorar; cevap ana iş parçacığında döner
  static func requestMicrophone(completion: @escaping @MainActor (Bool) -> Void) {
    guard microphoneStatus == .notDetermined else {
      Task { @MainActor in completion(microphone) }
      return
    }
    AVCaptureDevice.requestAccess(for: .audio) { granted in
      Log.write("Mikrofon izni: \(granted)")
      Task { @MainActor in completion(granted) }
    }
  }

  /// Erişilebilirlik: metni yapıştırmak için klavye olayı göndermek ve kısayolu dinlemek.
  /// Sistemin kendi penceresini açar ve Fisli'yi Erişilebilirlik listesine ekler (izni kapalı).
  /// Kullanıcı Sistem Ayarları'nda açınca kısayol kendiliğinden dinlenmeye başlar.
  static func requestAccessibility() {
    let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
    if !AXIsProcessTrustedWithOptions(options) {
      Log.write("Erişilebilirlik izni bekleniyor")
    }
  }
}
