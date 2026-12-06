#!/usr/bin/env swift
// Uygulama simgesini çizer: Resources/AppIcon.icns
// İşaret ../landing/assets/icon.svg ile aynı: turuncu yuvarlatılmış kare, beş ses çubuğu.
// macOS ölçüleri: 1024'lük tuvalde 824'lük gövde, köşeler macOS'teki gibi yumuşak (sürekli eğri).
// Gölge yok: yeni macOS sürümleri bu kalıba tam oturan simgeyi olduğu gibi gösteriyor.
// Kullanım: swift scripts/make-icon.swift [çıktı.icns]
import AppKit
import SwiftUI

// SVG'deki renkler ve 64×64'lük ızgaradaki çubuklar (x, y, genişlik, yükseklik)
let bodyColor = CGColor(srgbRed: 0xC2 / 255, green: 0x46 / 255, blue: 0x1F / 255, alpha: 1)
let barColor = CGColor(srgbRed: 0xFF / 255, green: 0xF8 / 255, blue: 0xF2 / 255, alpha: 1)
let bars: [CGRect] = [
  CGRect(x: 12, y: 27, width: 5, height: 10),
  CGRect(x: 21, y: 19, width: 5, height: 26),
  CGRect(x: 30, y: 13, width: 5, height: 38),
  CGRect(x: 39, y: 21, width: 5, height: 22),
  CGRect(x: 48, y: 28, width: 5, height: 8),
]

func drawIcon(pixels: Int) -> CGImage {
  let size = CGFloat(pixels)
  let context = CGContext(
    data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpace(name: CGColorSpace.sRGB)!,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  context.interpolationQuality = .high
  context.setShouldAntialias(true)

  // Gövde: Apple'ın ızgarası (1024'te 100 piksel boşluk, 185,4 köşe yarıçapı)
  let inset = size * 100 / 1024
  let body = CGRect(x: inset, y: inset, width: size - 2 * inset, height: size - 2 * inset)
  let shape = RoundedRectangle(cornerRadius: size * 185.4 / 1024, style: .continuous)
    .path(in: body).cgPath
  context.addPath(shape)
  context.setFillColor(bodyColor)
  context.fillPath()

  // Çubuklar: SVG'nin 64'lük ızgarası gövdeye oturtulur (SVG'de y aşağı, burada yukarı)
  let unit = body.width / 64
  // Küçük boyutlarda (16, 32 piksel) çubuklar tam piksellere, eşit aralıkla oturur; bulanıklaşmaz
  let snap = pixels <= 32
  let snapWidth = max(1, (5 * unit).rounded())
  let snapStep = max(snapWidth + 1, (9 * unit).rounded())
  let markCenter = body.minX + 32.5 * unit
  let snapStart = (markCenter - (4 * snapStep + snapWidth) / 2).rounded()
  context.setFillColor(barColor)
  for (index, bar) in bars.enumerated() {
    var rect = CGRect(
      x: body.minX + bar.minX * unit, y: body.minY + (64 - bar.maxY) * unit,
      width: bar.width * unit, height: bar.height * unit)
    if snap {
      rect = CGRect(
        x: snapStart + CGFloat(index) * snapStep, y: rect.minY.rounded(), width: snapWidth,
        height: max(1, rect.height.rounded()))
    }
    let radius = rect.width / 2
    context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
    context.fillPath()
  }
  return context.makeImage()!
}

func writePNG(_ image: CGImage, to url: URL, scale: Int) {
  let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
  let dpi = 72 * scale
  CGImageDestinationAddImage(
    destination, image,
    [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi] as CFDictionary)
  guard CGImageDestinationFinalize(destination) else {
    fatalError("PNG yazılamadı: \(url.path)")
  }
}

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let output =
  CommandLine.arguments.count > 1
  ? URL(fileURLWithPath: CommandLine.arguments[1])
  : root.appendingPathComponent("Resources/AppIcon.icns")

let work = FileManager.default.temporaryDirectory
  .appendingPathComponent("fisli-icon-\(UUID().uuidString)", isDirectory: true)
let iconset = work.appendingPathComponent("AppIcon.iconset", isDirectory: true)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

// iconutil'in beklediği adlar: icon_16x16.png, icon_16x16@2x.png … icon_512x512@2x.png
for points in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
    writePNG(drawIcon(pixels: points * scale), to: iconset.appendingPathComponent(name), scale: scale)
  }
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", "-o", output.path, iconset.path]
try iconutil.run()
iconutil.waitUntilExit()
try? FileManager.default.removeItem(at: work)
guard iconutil.terminationStatus == 0 else {
  FileHandle.standardError.write("iconutil başarısız oldu\n".data(using: .utf8)!)
  exit(1)
}
print("Hazır: \(output.path)")
