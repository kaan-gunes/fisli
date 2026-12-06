import AppKit
import SwiftUI

/// Menü çubuğu uygulamasında bir SwiftUI penceresi. Kapatınca bellekte kalır;
/// kapalıyken yeniden açılınca içerik baştan kurulur, böylece hep güncel durumla açılır.
@MainActor
final class WindowHost: NSObject, NSWindowDelegate {
  var onClose: (() -> Void)?
  var onBecomeKey: (() -> Void)?

  private let window: NSWindow
  private let makeContent: () -> AnyView

  init(title: String, content: @escaping () -> AnyView) {
    makeContent = content
    window = NSWindow(
      contentRect: .zero, styleMask: [.titled, .closable, .miniaturizable], backing: .buffered,
      defer: true)
    window.title = title
    window.isReleasedWhenClosed = false
    super.init()
    window.delegate = self
  }

  func show() {
    if !window.isVisible {
      window.contentViewController = NSHostingController(rootView: makeContent())
      window.center()
    }
    // Uygulama Dock'ta görünmediği için pencereyi öne getirmek üzere etkinleştirilmeli
    NSApp.activate(ignoringOtherApps: true)
    window.makeKeyAndOrderFront(nil)
  }

  func close() {
    window.close()
  }

  func windowWillClose(_ notification: Notification) {
    onClose?()
  }

  func windowDidBecomeKey(_ notification: Notification) {
    onBecomeKey?()
  }
}

/// Uygulamanın görünmeyen ana menüsü. Menü çubuğunda çıkmaz ama ⌘C, ⌘V, ⌘A, ⌘Z ve ⌘W
/// pencerelerdeki metin kutularında bunun sayesinde çalışır (Fisli'nin yapıştırması da ⌘V).
enum MainMenu {
  @MainActor
  static func install() {
    let main = NSMenu()

    let appMenu = NSMenu(title: "Fisli")
    appMenu.addItem(
      withTitle: "Pencereyi kapat", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    main.addItem(submenu: appMenu)

    let edit = NSMenu(title: "Düzen")
    edit.addItem(withTitle: "Geri al", action: Selector(("undo:")), keyEquivalent: "z")
    edit.addItem(withTitle: "Yinele", action: Selector(("redo:")), keyEquivalent: "z")
      .keyEquivalentModifierMask = [.command, .shift]
    edit.addItem(.separator())
    edit.addItem(withTitle: "Kes", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
    edit.addItem(withTitle: "Kopyala", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
    edit.addItem(withTitle: "Yapıştır", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
    edit.addItem(
      withTitle: "Tümünü seç", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
    main.addItem(submenu: edit)

    NSApp.mainMenu = main
  }
}

extension NSMenu {
  fileprivate func addItem(submenu: NSMenu) {
    let item = NSMenuItem(title: submenu.title, action: nil, keyEquivalent: "")
    item.submenu = submenu
    addItem(item)
  }
}
