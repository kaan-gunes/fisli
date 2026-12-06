import Foundation
import ServiceManagement

/// "Oturum açılınca başlat": Fisli.app'i Giriş Öğeleri'ne ekler ya da çıkarır.
/// Durum config.json'da tutulmaz; doğrusu her zaman sistemde.
enum LoginItem {
  /// Yalnız .app paketinden çalışırken anlamlı (swift build çıktısında çalışmaz)
  static var isAvailable: Bool { Bundle.main.bundleURL.pathExtension == "app" }

  static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

  /// Kullanıcı Giriş Öğeleri'nde Fisli'yi kapatmışsa sistem onayı bekler
  static var needsApproval: Bool { SMAppService.mainApp.status == .requiresApproval }

  static func set(_ enabled: Bool) throws {
    if enabled {
      try SMAppService.mainApp.register()
    } else {
      try SMAppService.mainApp.unregister()
    }
    Log.write("Oturum açılınca başlat: \(enabled ? "açık" : "kapalı")")
  }

  static func openSystemSettings() {
    SMAppService.openSystemSettingsLoginItems()
  }
}
