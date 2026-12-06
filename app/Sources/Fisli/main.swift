import AppKit

// Geliştirme komutları (--transcribe, --test-download, --mic-latency) verildiyse arayüz açılmaz
DevCommands.runIfRequested()

// Uygulama ana iş parçacığında başlıyor
MainActor.assumeIsolated {
  let app = NSApplication.shared
  let delegate = AppDelegate()
  app.delegate = delegate
  app.setActivationPolicy(.accessory)
  app.run()
}
