import Combine
import Foundation
import SwiftUI

/// Ayarların tek kaynağı. Pencereler, AppDelegate ve WhisperEngine hep buradan okur;
/// her değişiklik hemen config.json'a yazılır ve `changes` üzerinden duyurulur.
@MainActor
final class ConfigStore: ObservableObject {
  struct Change {
    let old: Config
    let new: Config
  }

  static let shared = ConfigStore()

  @Published private(set) var config: Config
  /// Kısayolu yeniden kurmak, modeli uyutmak gibi yan etkiler için
  let changes = PassthroughSubject<Change, Never>()

  /// Diskteki dosyanın son bilinen değişiklik zamanı; elle yapılan düzenlemeyi fark etmek için
  private var knownModificationDate: Date?
  /// Dosya okunamadıysa ilk yazmadan önce bozuk hâli yedeklenir
  private var brokenFileOnDisk = false

  private init() {
    let fm = FileManager.default
    try? fm.createDirectory(at: Config.directory, withIntermediateDirectories: true)
    switch Self.read() {
    case .success(let config):
      self.config = config
      knownModificationDate = Self.modificationDate()
    case .failure(let error):
      // Bozuk dosyanın üstüne hemen yazma: kullanıcı düzeltebilsin, o zamana kadar varsayılanlar
      Log.write("config.json okunamadı, varsayılanlar kullanılıyor: \(error)")
      self.config = .defaults
      brokenFileOnDisk = true
    case nil:
      self.config = .defaults
      save()
    }
  }

  /// Ayarı değiştirir, kaydeder ve değişikliği duyurur. Değer aynıysa bir şey yapmaz.
  func update(_ change: (inout Config) -> Void) {
    var next = config
    change(&next)
    apply(next, save: true)
  }

  /// SwiftUI denetimleri için tek alana bağlanan Binding
  func binding<Value>(_ keyPath: WritableKeyPath<Config, Value>) -> Binding<Value> {
    Binding(
      get: { self.config[keyPath: keyPath] },
      set: { value in self.update { $0[keyPath: keyPath] = value } })
  }

  func useModel(at path: String) {
    guard ModelCatalog.isModelFile(at: path) else { return }
    update { config in
      config.localModelPaths = ModelCatalog.localModels(for: config)
      config.modelPath = (path as NSString).abbreviatingWithTildeInPath
    }
  }

  /// config.json elle düzenlendiyse yeni hâlini okur ve uygular
  func reloadIfChangedOnDisk() {
    let date = Self.modificationDate()
    guard date != nil, date != knownModificationDate else { return }
    switch Self.read() {
    case .success(let loaded):
      knownModificationDate = date
      brokenFileOnDisk = false
      if loaded != config { Log.write("config.json dışarıda değişti, yeniden okundu") }
      apply(loaded, save: false)
    case .failure(let error):
      // Yarım kaydedilmiş olabilir; bir sonraki denemede yeniden bakılır
      Log.write("config.json okunamadı, eski ayarlarla devam: \(error)")
    case nil:
      break
    }
  }

  /// Kayıtlı model yerinde yoksa ama modeller klasöründe bir model varsa onu seçer
  func repairModelPathIfNeeded() {
    guard !ModelCatalog.isModelFile(at: config.expandedModelPath),
      let found = ModelCatalog.anyInstalledPath(for: config)
    else { return }
    Log.write("Model yolu bulunamadı, yüklü modele geçildi: \(found)")
    useModel(at: found)
  }

  // MARK: Dosya

  private func apply(_ next: Config, save shouldSave: Bool) {
    guard next != config else { return }
    let old = config
    config = next
    if shouldSave { save() }
    changes.send(Change(old: old, new: next))
  }

  private func save() {
    let fm = FileManager.default
    if brokenFileOnDisk {
      let backup = Config.directory.appendingPathComponent("config.bozuk.json")
      try? fm.removeItem(at: backup)
      try? fm.copyItem(at: Config.fileURL, to: backup)
      Log.write("Okunamayan config.json, config.bozuk.json olarak saklandı")
      brokenFileOnDisk = false
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    do {
      try encoder.encode(config).write(to: Config.fileURL, options: .atomic)
      knownModificationDate = Self.modificationDate()
    } catch {
      Log.write("config.json yazılamadı: \(error)")
    }
  }

  /// nil: dosya yok
  private static func read() -> Result<Config, Error>? {
    guard let data = try? Data(contentsOf: Config.fileURL) else { return nil }
    return Result { try JSONDecoder().decode(Config.self, from: data) }
  }

  private static func modificationDate() -> Date? {
    try? FileManager.default.attributesOfItem(atPath: Config.fileURL.path)[.modificationDate]
      as? Date
  }
}
