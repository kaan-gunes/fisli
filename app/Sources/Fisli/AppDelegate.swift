import AppKit
import Combine

/// Menü çubuğunda duran, kısayola basılı tutulunca dinleyen, bırakınca yazan uygulama
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
  private enum State { case idle, recording, transcribing }

  private let store = ConfigStore.shared
  private let downloader = ModelDownloader.shared
  private lazy var engine = SpeechEngine(store: store)
  private lazy var recorder = Recorder(avoidsBluetoothMic: store.config.builtInMicWithBluetooth)
  private let overlay = Overlay()
  private let paster = Paster()
  private lazy var hotkeyMonitor = HotkeyMonitor(hotkey: store.config.selectedHotkey)
  private let setupWindow = SetupWindowController()
  private let settingsWindow = SettingsWindowController()
  private var state = State.idle
  private var statusItem: NSStatusItem!
  private let statusLine = NSMenuItem(title: "Başlıyor…", action: nil, keyEquivalent: "")
  private var hotkeyRetry: Timer?
  private var subscriptions = Set<AnyCancellable>()

  func applicationDidFinishLaunching(_ notification: Notification) {
    Log.write("Fisli açıldı; model: \(store.config.modelPath)")
    MainMenu.install()
    store.repairModelPathIfNeeded()
    setUpMenu()
    recorder.onLevel = { [weak self] level in self?.overlay.setLevel(level) }
    hotkeyMonitor.onPress = { [weak self] in self?.beginRecording() }
    hotkeyMonitor.onRelease = { [weak self] in self?.endRecording() }
    hotkeyMonitor.onCancel = { [weak self] in self?.cancelRecording() }

    // İlk model kurulumda otomatik seçilir. Etkin model varsa seçim kullanıcıya kalır.
    downloader.onInstalled = { [weak self] _, url in
      guard let self else { return }
      store.reloadIfChangedOnDisk()
      if !ModelCatalog.isModelFile(at: store.config.expandedModelPath) {
        store.useModel(at: url.path)
      }
    }
    store.changes
      .sink { [weak self] change in self?.configChanged(change) }
      .store(in: &subscriptions)
    downloader.$phase
      .receive(on: DispatchQueue.main)
      .sink { [weak self] _ in self?.refreshStatus() }
      .store(in: &subscriptions)
    // Ayarlar'da yeni kısayol kaydedilirken bas-konuş durur: denerken dikte başlamasın
    HotkeyRecorder.shared.$isListening
      .removeDuplicates()
      .sink { [weak self] listening in self?.hotkeyMonitor.isPaused = listening }
      .store(in: &subscriptions)

    startHotkey()
    if SetupWindowController.isNeeded(store.config) {
      setupWindow.show()
    }
    // Ses motorunu mikrofonu açmadan hazırla: ilk dikte de çabuk başlasın
    recorder.prepare()
  }

  func applicationWillTerminate(_ notification: Notification) {
    engine.sleep()
  }

  /// Uygulama zaten açıkken Finder'dan yeniden açılırsa: Dock'ta simgesi olmadığı için pencere göster
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    if SetupWindowController.isNeeded(store.config) {
      setupWindow.show()
    } else {
      settingsWindow.show()
    }
    return false
  }

  // MARK: Ayar değişiklikleri

  private func configChanged(_ change: ConfigStore.Change) {
    let old = change.old
    let new = change.new
    if old.selectedHotkey != new.selectedHotkey {
      // Eski tap kapanır, yenisi kurulur; uygulamayı yeniden açmaya gerek yok
      hotkeyMonitor.stop()
      hotkeyMonitor.hotkey = new.selectedHotkey
      Log.write("Kısayol değişti: \(new.selectedHotkey.label)")
      startHotkey()
    }
    if old.expandedModelPath != new.expandedModelPath || old.resolvedServerPath != new.resolvedServerPath {
      // Bir sonraki dikte yeni dosyayı yükler
      Log.write("Model değişti: \(new.modelPath)")
      if state != .transcribing { engine.sleep() }
    }
    if old.idleMinutes != new.idleMinutes {
      engine.idleTimeChanged()
    }
    if old.builtInMicWithBluetooth != new.builtInMicWithBluetooth {
      // Boştaki ses motoru bırakılır, yeni seçilen mikrofonda yeniden hazırlanır
      Log.write(
        "Bluetooth kulaklıkta Mac'in mikrofonu: \(new.builtInMicWithBluetooth ? "açık" : "kapalı")")
      recorder.avoidsBluetoothMic = new.builtInMicWithBluetooth
    }
    refreshStatus()
  }

  // MARK: Menü

  private func setUpMenu() {
    statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    statusItem.button?.image = NSImage(
      systemSymbolName: "waveform", accessibilityDescription: "Fisli")
    let menu = NSMenu()
    menu.delegate = self
    menu.addItem(statusLine)
    menu.addItem(.separator())
    menu.addItem(item("Ayarlar…", #selector(openSettings), key: ","))
    menu.addItem(item("Kurulum…", #selector(openSetup)))
    menu.addItem(item("Günlüğü aç", #selector(openLog)))
    menu.addItem(item("Modeli bellekten at", #selector(unloadModel)))
    menu.addItem(.separator())
    menu.addItem(item("Fisli'den çık", #selector(quit), key: "q"))
    statusItem.menu = menu
  }

  private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
    let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
    item.target = self
    return item
  }

  func menuWillOpen(_ menu: NSMenu) {
    // config.json elle düzenlendiyse menü açılırken fark edilsin
    store.reloadIfChangedOnDisk()
    refreshStatus()
  }

  /// Menünün en üstündeki durum satırı
  private func refreshStatus() {
    statusLine.title = statusText
  }

  private var statusText: String {
    guard hotkeyMonitor.isRunning else { return "İzin bekleniyor: \(permissionSummary)" }
    switch downloader.phase {
    case .downloading(let model, let received, let total):
      return "\(model.title) modeli iniyor: %\(Int(received * 100 / max(total, 1)))"
    case .verifying(let model):
      return "\(model.title) modeli doğrulanıyor…"
    case .idle, .failed:
      break
    }
    if !ModelCatalog.isModelFile(at: store.config.expandedModelPath) {
      return "Model yok: Kurulum'dan indir"
    }
    return "Hazır: \(hotkeyMonitor.hotkey.label) basılı tut ve konuş"
  }

  private var permissionSummary: String {
    "Erişilebilirlik \(Permissions.accessibility ? "var" : "yok"), Giriş İzleme \(Permissions.inputMonitoring ? "var" : "yok")"
  }

  @objc private func openSettings() { settingsWindow.show() }
  @objc private func openSetup() { setupWindow.show() }
  @objc private func openLog() { NSWorkspace.shared.open(Log.fileURL) }
  @objc private func unloadModel() {
    engine.sleep()
    refreshStatus()
  }
  @objc private func quit() { NSApp.terminate(nil) }

  // MARK: Kısayol

  /// İzin verilene kadar birkaç saniyede bir yeniden dener
  private var lastPermissionState = ""

  private func startHotkey() {
    // İzinlerin durumu her değiştiğinde günlüğe yaz: sorun çıkınca nerede takıldığı görünsün
    let permissions = permissionSummary
    if permissions != lastPermissionState {
      Log.write("İzinler: \(permissions)")
      lastPermissionState = permissions
    }
    if hotkeyMonitor.start() {
      hotkeyRetry?.invalidate()
      hotkeyRetry = nil
      refreshStatus()
      Log.write("Kısayol dinleniyor: \(hotkeyMonitor.hotkey.label)")
      return
    }
    refreshStatus()
    if hotkeyRetry == nil {
      hotkeyRetry = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
        MainActor.assumeIsolated { self?.startHotkey() }
      }
    }
  }

  // MARK: Kayıt akışı

  private func beginRecording() {
    // Açılış ölçümü buradan başlar: kısayolun uygulamaya ulaştığı an
    let pressedAt = mach_absolute_time()
    guard state == .idle else { return }
    // Eksik bir şey varsa kayda hiç başlama, kurulumda neyin eksik olduğu görünsün
    store.repairModelPathIfNeeded()
    if !ModelCatalog.isModelFile(at: store.config.expandedModelPath) {
      overlay.flash("Önce bir model indir")
      setupWindow.show()
      return
    }
    if Permissions.microphoneDenied {
      overlay.flash("Mikrofon izni yok")
      setupWindow.show()
      return
    }
    // Önce mikrofon: ilk hece kaybolmasın
    do {
      try recorder.start(pressedAt: pressedAt)
    } catch {
      Log.write("Mikrofon açılamadı: \(error)")
      overlay.flash("Mikrofon açılamadı")
      return
    }
    // Model uyuyorsa konuşurken uyansın: bırakınca beklemeyelim
    engine.warmUp()
    state = .recording
    overlay.show(.listening)
  }

  private func cancelRecording() {
    guard state == .recording else { return }
    _ = recorder.stop()
    state = .idle
    overlay.hide()
  }

  private func endRecording() {
    guard state == .recording else { return }
    let samples = recorder.stop()
    let seconds = Double(samples.count) / 16_000
    // Yanlışlıkla dokunma
    guard seconds >= 0.4 else {
      state = .idle
      overlay.hide()
      return
    }
    state = .transcribing
    overlay.show(.thinking)
    let started = Date()
    Task { @MainActor in
      let config = store.config
      defer {
        self.state = .idle
        if config.expandedModelPath != store.config.expandedModelPath
          || config.resolvedServerPath != store.config.resolvedServerPath
        {
          engine.sleep()
        }
      }
      do {
        let raw = try await engine.transcribe(samples: samples)
        // Önce Whisper'ın uydurmaları süzülür, sonra kullanıcının düzeltmeleri uygulanır
        let text = Replacements.apply(
          store.config.replacementRules, to: TextFilter.clean(raw, prompt: config.recognitionPrompt))
        Log.write(
          String(
            format: "%.1f sn ses → %.2f sn, %d karakter", seconds,
            Date().timeIntervalSince(started), text.count))
        overlay.hide()
        if !text.isEmpty { paster.paste(text) }
      } catch {
        Log.write("Transkripsiyon hatası: \(error)")
        overlay.flash("Yazıya dökülemedi")
      }
    }
  }
}
