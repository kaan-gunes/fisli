import AppKit

/// Ekranın altında beliren küçük hap: dinlerken sesle oynayan çubuklar, yazarken üç nokta.
/// Odağı çalmaz, tıklamaları geçirir, tam ekran uygulamaların üstünde de görünür.
@MainActor
final class Overlay {
  enum Mode: Equatable {
    case listening
    case thinking
    case message(String)
  }

  private let panel: NSPanel
  private let pill = PillView(frame: .zero)
  private var hideWork: DispatchWorkItem?

  init() {
    panel = NSPanel(
      contentRect: NSRect(x: 0, y: 0, width: 120, height: 34),
      styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered,
      defer: true)
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    panel.level = .statusBar
    panel.ignoresMouseEvents = true
    panel.hidesOnDeactivate = false
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    panel.contentView = pill
  }

  func show(_ mode: Mode) {
    hideWork?.cancel()
    pill.mode = mode
    let size = pill.preferredSize
    // İmlecin olduğu ekranın altına, ortaya
    let mouse = NSEvent.mouseLocation
    let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
    if let frame = screen?.visibleFrame {
      panel.setFrame(
        NSRect(x: frame.midX - size.width / 2, y: frame.minY + 28, width: size.width, height: size.height),
        display: true)
    }
    panel.alphaValue = 1
    panel.orderFrontRegardless()
    pill.startAnimating()
  }

  func hide() {
    hideWork?.cancel()
    pill.stopAnimating()
    panel.orderOut(nil)
  }

  func setLevel(_ level: Float) {
    pill.push(level: CGFloat(level))
  }

  /// Kısa bir uyarı gösterip kendiliğinden kaybolur
  func flash(_ text: String) {
    show(.message(text))
    let work = DispatchWorkItem { [weak self] in self?.hide() }
    hideWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: work)
  }
}

final class PillView: NSView {
  var mode: Overlay.Mode = .listening {
    didSet {
      if mode == .listening { history = Array(repeating: 0, count: PillView.barCount) }
      needsDisplay = true
    }
  }

  private static let barCount = 11
  private var history = Array(repeating: CGFloat(0), count: PillView.barCount)
  private var smoothed: CGFloat = 0
  private var phase: CGFloat = 0
  private var timer: Timer?

  private var messageText: String? {
    if case .message(let text) = mode { return text }
    return nil
  }

  private var textAttributes: [NSAttributedString.Key: Any] {
    [.font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: NSColor.white]
  }

  var preferredSize: NSSize {
    if let text = messageText {
      let width = (text as NSString).size(withAttributes: textAttributes).width
      return NSSize(width: ceil(width) + 32, height: 34)
    }
    return NSSize(width: 104, height: 34)
  }

  func push(level: CGFloat) {
    // Hızlı yükselsin, yavaş insin
    smoothed = level > smoothed ? level : smoothed * 0.75 + level * 0.25
    history.removeFirst()
    history.append(smoothed)
  }

  func startAnimating() {
    guard timer == nil else { return }
    timer = Timer.scheduledTimer(withTimeInterval: 1 / 30, repeats: true) { [weak self] _ in
      guard let self else { return }
      self.phase += 0.18
      self.needsDisplay = true
    }
  }

  func stopAnimating() {
    timer?.invalidate()
    timer = nil
  }

  override func draw(_ dirtyRect: NSRect) {
    let bounds = self.bounds
    let background = NSBezierPath(
      roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2)
    NSColor(white: 0.08, alpha: 0.88).setFill()
    background.fill()
    NSColor(white: 1, alpha: 0.12).setStroke()
    background.lineWidth = 1
    background.stroke()

    switch mode {
    case .listening:
      drawBars(in: bounds)
    case .thinking:
      drawDots(in: bounds)
    case .message(let text):
      let size = (text as NSString).size(withAttributes: textAttributes)
      (text as NSString).draw(
        at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2),
        withAttributes: textAttributes)
    }
  }

  private func drawBars(in bounds: NSRect) {
    let barWidth: CGFloat = 3
    let gap: CGFloat = 3.5
    let total = CGFloat(history.count) * barWidth + CGFloat(history.count - 1) * gap
    var x = bounds.midX - total / 2
    NSColor.white.setFill()
    for (index, value) in history.enumerated() {
      // Sessizken de hafifçe dalgalansın, uygulamanın dinlediği belli olsun
      let idle = 0.12 + 0.06 * sin(phase + CGFloat(index) * 0.7)
      let height = max(3, (bounds.height - 14) * max(idle, min(1, value)))
      let rect = NSRect(x: x, y: bounds.midY - height / 2, width: barWidth, height: height)
      NSBezierPath(roundedRect: rect, xRadius: barWidth / 2, yRadius: barWidth / 2).fill()
      x += barWidth + gap
    }
  }

  private func drawDots(in bounds: NSRect) {
    let radius: CGFloat = 3.5
    for index in 0..<3 {
      let alpha = 0.35 + 0.65 * max(0, sin(phase - CGFloat(index) * 0.9))
      NSColor(white: 1, alpha: alpha).setFill()
      let center = NSPoint(x: bounds.midX + CGFloat(index - 1) * 14, y: bounds.midY)
      NSBezierPath(
        ovalIn: NSRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
      ).fill()
    }
  }
}
