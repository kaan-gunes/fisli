import AppKit
import SwiftUI

/// Ayarlar'daki "Özel kombinasyon…" kaydedicisi. Ayarlar penceresine gelen tuş olaylarını okur,
/// bunun için izin gerekmez. Dinlerken bas-konuş kısayolu durur (AppDelegate isListening'e bakar),
/// böylece yeni kombinasyonu denerken dikte başlamaz. Kararlar HotkeyCapture'da.
@MainActor
final class HotkeyRecorder: ObservableObject {
  static let shared = HotkeyRecorder()

  @Published private(set) var isListening = false
  /// Dinlerken şu an basılı tuşlar, ör. "fn ⌃ ⌥"
  @Published private(set) var preview: String?
  /// Son reddedilen basışın nedeni
  @Published private(set) var message: String?

  private var capture = HotkeyCapture()
  private var monitor: Any?
  private var resignObserver: NSObjectProtocol?
  private var onRecorded: ((Hotkey) -> Void)?

  private static let escapeKeyCode: UInt16 = 53

  func start(onRecorded: @escaping (Hotkey) -> Void) {
    stop()
    self.onRecorded = onRecorded
    capture = HotkeyCapture()
    message = nil
    preview = nil
    monitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown]) {
      [weak self] event in
      // Yerel izleyici ana iş parçacığında çağrılır. nil dönen olay pencereye gitmez.
      let swallow = MainActor.assumeIsolated { self?.swallow(event) ?? false }
      return swallow ? nil : event
    }
    // Başka uygulamaya geçilirse olaylar gelmez; kısayol durmuş kalmasın
    resignObserver = NotificationCenter.default.addObserver(
      forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.stop() }
    }
    isListening = true
  }

  /// Dinlemeyi bırakır; kayıt yapılmadıysa ayar değişmez
  func stop() {
    if let monitor { NSEvent.removeMonitor(monitor) }
    if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
    monitor = nil
    resignObserver = nil
    onRecorded = nil
    preview = nil
    if isListening { isListening = false }
  }

  /// Kaydedici kapanınca eski uyarı bir dahaki açılışta görünmesin
  func reset() {
    stop()
    message = nil
  }

  /// Dinlerken tuşlar pencereye gitmez: boşluk bir düğmeye basmasın, harf bir kutuya yazılmasın
  private func swallow(_ event: NSEvent) -> Bool {
    guard isListening else { return false }
    switch event.type {
    case .flagsChanged:
      let flags = event.cgEvent?.flags ?? CGEventFlags(rawValue: UInt64(event.modifierFlags.rawValue))
      let held = Hotkey.recorded(from: flags)
      preview = held.modifiers.isEmpty ? nil : held.symbols
      switch capture.flagsChanged(flags) {
      case .recorded(let hotkey):
        let done = onRecorded
        message = nil
        stop()
        done?(hotkey)
      case .rejected(let reason):
        message = reason
      case nil:
        break
      }
      return true
    case .keyDown:
      if event.keyCode == Self.escapeKeyCode {
        stop()
        return true
      }
      if case .rejected(let reason) = capture.keyDown() { message = reason }
      return true
    default:
      return false
    }
  }
}

/// Ayarlar'da kısayol seçicisinin altında açılan kaydedici: Kaydet, tuşları basılı tut, bırak.
struct HotkeyRecorderView: View {
  @ObservedObject var recorder: HotkeyRecorder
  let onRecorded: (Hotkey) -> Void
  let onCancel: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        Text(status)
          .foregroundStyle(recorder.isListening ? Color.primary : Color.secondary)
        Spacer()
        if !recorder.isListening {
          Button("Kaydet") { recorder.start(onRecorded: onRecorded) }
        }
        Button("Vazgeç") {
          recorder.reset()
          onCancel()
        }
      }
      if let message = recorder.message {
        Text(message)
          .font(.caption)
          .foregroundStyle(.red)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  private var status: String {
    guard recorder.isListening else {
      return "Kaydet'e bas, sonra tuşları birlikte basılı tut."
    }
    if let preview = recorder.preview { return "Basılı: \(preview)" }
    return "Tuşları basılı tut, bırakınca kaydedilir (esc: dur)."
  }
}
