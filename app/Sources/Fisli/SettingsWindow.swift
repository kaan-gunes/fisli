import AppKit
import SwiftUI

/// Ayarlar penceresi. Her değişiklik hemen uygulanır ve config.json'a yazılır.
@MainActor
final class SettingsWindowController {
  private lazy var host: WindowHost = {
    let host = WindowHost(title: "Fisli Ayarları") {
      AnyView(SettingsView(store: .shared, downloader: .shared))
    }
    // config.json elle düzenlenip pencereye dönülünce yeni değerler görünsün
    host.onBecomeKey = { ConfigStore.shared.reloadIfChangedOnDisk() }
    // Pencere kapanınca kaydedici dinlemeyi bırakır, bas-konuş kısayolu yeniden çalışır
    host.onClose = { HotkeyRecorder.shared.reset() }
    return host
  }()

  func show() {
    ConfigStore.shared.reloadIfChangedOnDisk()
    host.show()
  }
}

struct SettingsView: View {
  @ObservedObject var store: ConfigStore
  @ObservedObject var downloader: ModelDownloader

  @State private var vocabularyText: String
  @State private var replacementsText: String
  @State private var launchAtLogin = LoginItem.isEnabled
  @State private var loginMessage: String?
  @State private var loginNeedsApproval = LoginItem.needsApproval
  @State private var showingHotkeyRecorder = false

  /// Kısayol seçicisinde "Özel kombinasyon…": seçilince ayar değişmez, kaydedici açılır
  private static let recordHotkeyTag = "kaydet"

  /// Pencere her açılışta yeniden kurulduğu için başlangıç değerleri güncel ayarlardan gelir
  init(store: ConfigStore, downloader: ModelDownloader) {
    self.store = store
    self.downloader = downloader
    _vocabularyText = State(initialValue: store.config.vocabulary.joined(separator: "\n"))
    _replacementsText = State(initialValue: store.config.replacements.joined(separator: "\n"))
  }

  var body: some View {
    Form {
      hotkeySection
      vocabularySection
      replacementsSection
      modelSection
      microphoneSection
      generalSection
      advancedSection
    }
    .formStyle(.grouped)
    .frame(width: 520, height: 740)
    .onChange(of: store.config.vocabulary) { _, terms in
      // Dışarıdan (config.json) değiştiyse göster; yazarken imleç yerinde kalsın
      if Self.lines(from: vocabularyText) != terms {
        vocabularyText = terms.joined(separator: "\n")
      }
    }
    .onChange(of: store.config.replacements) { _, rules in
      if Self.lines(from: replacementsText) != rules {
        replacementsText = rules.joined(separator: "\n")
      }
    }
  }

  // MARK: Bölümler

  private var hotkeySection: some View {
    Section {
      Picker("Basılı tutulacak tuş", selection: hotkeyChoice) {
        ForEach(Hotkey.presets) { hotkey in
          Text(hotkey.label).tag(hotkey.rawValue)
        }
        let current = store.config.selectedHotkey
        if !current.isPreset {
          Text("Özel: \(current.symbols)").tag(current.rawValue)
        }
        Text("Özel kombinasyon…").tag(Self.recordHotkeyTag)
      }
      if showingHotkeyRecorder {
        HotkeyRecorderView(
          recorder: .shared,
          onRecorded: { hotkey in
            store.update { $0.selectedHotkey = hotkey }
            showingHotkeyRecorder = false
          },
          onCancel: { showingHotkeyRecorder = false })
      }
    } header: {
      Text("Kısayol")
    } footer: {
      VStack(alignment: .leading, spacing: 4) {
        Text("Tuşların hepsi basılıyken dinler, biri bırakılınca yazar.")
        if showingHotkeyRecorder {
          Text("fn, ⌃, ⌥, ⇧ ve ⌘ tuşlarından istediğin kadarını birlikte seçebilirsin. Tek tuşta "
            + "sağ ⌘, sağ ⌥, sağ ⌃ ya da fn olur.")
        }
        if let note = store.config.selectedHotkey.note {
          Text(note)
        }
      }
      .footnoteStyle()
    }
  }

  private var vocabularySection: some View {
    Section {
      TextEditor(text: $vocabularyText)
        .font(.body)
        .frame(height: 110)
        .scrollContentBackground(.hidden)
        .onChange(of: vocabularyText) { _, text in
          let terms = Self.lines(from: text)
          if terms != store.config.vocabulary {
            store.update { $0.vocabulary = terms }
          }
        }
    } header: {
      Text("Sözlük")
    } footer: {
      VStack(alignment: .leading, spacing: 4) {
        Text("Her satıra bir terim: sık kullandığın adlar, ürünler, kısaltmalar. Bir sonraki diktede geçerli olur.")
        if let note = store.config.promptBudgetNote {
          Text(note.text).foregroundStyle(note.level.color)
        }
      }
      .footnoteStyle()
    }
  }

  private var replacementsSection: some View {
    Section {
      TextEditor(text: $replacementsText)
        .font(.body)
        .frame(height: 70)
        .scrollContentBackground(.hidden)
        .onChange(of: replacementsText) { _, text in
          let rules = Self.lines(from: text)
          if rules != store.config.replacements {
            store.update { $0.replacements = rules }
          }
        }
    } header: {
      Text("Düzeltmeler")
    } footer: {
      VStack(alignment: .leading, spacing: 4) {
        Text("Whisper'ın hep aynı yanlış yazdığı kelimeler için her satıra bir düzeltme: Git Hub → GitHub (-> da olur). Büyük/küçük harf fark etmez. Yalnız kelimenin tamamı değişir, arkasındaki ek kalır: Git Hub'a → GitHub'a.")
        if unreadableReplacements > 0 {
          Text("\(unreadableReplacements) satır okunamadı: okun (→ ya da ->) iki yanında da yazı olmalı.")
            .foregroundStyle(.orange)
        }
      }
      .footnoteStyle()
    }
  }

  private var modelSection: some View {
    let model = ModelCatalog.largeV3
    let installed = ModelCatalog.installedPath(of: model, config: store.config)
    return Section {
      LabeledContent(model.label) {
        if installed != nil {
          Label("Yüklü", systemImage: "checkmark.circle.fill")
            .foregroundStyle(.green)
        } else {
          Text("Yüklü değil").foregroundStyle(.secondary)
        }
      }
      if ModelCatalog.model(forPath: store.config.modelPath) == nil {
        // config.json'da elle verilmiş başka bir model
        HStack {
          Text("Kullanılan: \((store.config.modelPath as NSString).lastPathComponent) (config.json)")
            .foregroundStyle(.secondary)
          Spacer()
          if let installed {
            Button("\(model.title) kullan") { use(installed) }
          }
        }
      }
      if installed == nil {
        ModelDownloadView(model: model, downloader: downloader)
      }
    } header: {
      Text("Model")
    } footer: {
      Text("Model ~/Library/Application Support/Fisli/models klasörüne iner. Başka bir ggml modeli kullanmak için config.json'daki modelPath'e onun yolunu yaz; bir sonraki dikte o modelle yapılır.")
        .footnoteStyle()
    }
  }

  private var microphoneSection: some View {
    Section {
      Toggle(
        "Bluetooth kulaklıkta Mac'in mikrofonunu kullan",
        isOn: store.binding(\.builtInMicWithBluetooth))
    } header: {
      Text("Mikrofon")
    } footer: {
      Text("Kulaklık, mikrofonu açılınca görüşme moduna geçer. Müzik boğuklaşır, ilk heceler kaybolabilir. Mac'te mikrofon yoksa kablolu bir mikrofon, o da yoksa kulaklığınki kullanılır.")
        .footnoteStyle()
    }
  }

  private var generalSection: some View {
    Section {
      LabeledContent("Uyku süresi") {
        HStack(spacing: 6) {
          Text("\(idleMinutes.wrappedValue) dk").monospacedDigit()
          Stepper("Uyku süresi", value: idleMinutes, in: Config.idleMinutesRange)
            .labelsHidden()
        }
      }
      Toggle("Oturum açılınca başlat", isOn: loginBinding)
        .disabled(!LoginItem.isAvailable)
      if loginNeedsApproval {
        HStack {
          Text("Sistem Ayarları'nda onay bekliyor.")
            .foregroundStyle(.secondary)
          Spacer()
          Button("Giriş Öğeleri'ni aç") { LoginItem.openSystemSettings() }
        }
      }
      if let loginMessage {
        Text(loginMessage)
          .font(.caption)
          .foregroundStyle(.red)
          .fixedSize(horizontal: false, vertical: true)
      }
    } header: {
      Text("Genel")
    } footer: {
      VStack(alignment: .leading, spacing: 4) {
        Text("Model bu kadar dakika kullanılmazsa bellekten atılır; sonraki diktede yeniden yüklenir.")
        if !LoginItem.isAvailable {
          Text("\"Oturum açılınca başlat\" yalnız Fisli.app'ten açıldığında çalışır.")
        }
      }
      .footnoteStyle()
    }
  }

  private var advancedSection: some View {
    Section {
      HStack {
        Text("İleri düzey ayarlar (dil, whisper-server yolu) dosyada.")
          .foregroundStyle(.secondary)
        Spacer()
        Button("config.json'u aç") { NSWorkspace.shared.open(Config.fileURL) }
      }
    }
  }

  // MARK: Bağlantılar

  /// Hazır seçenekler ve kayıtlı özel kombinasyon config'teki değerle seçilir
  private var hotkeyChoice: Binding<String> {
    Binding(
      get: { store.config.selectedHotkey.rawValue },
      set: { tag in
        if tag == Self.recordHotkeyTag {
          showingHotkeyRecorder = true
          return
        }
        HotkeyRecorder.shared.reset()
        showingHotkeyRecorder = false
        if let hotkey = Hotkey(rawValue: tag) {
          store.update { $0.selectedHotkey = hotkey }
        }
      })
  }

  private var idleMinutes: Binding<Int> {
    Binding(
      get: {
        let range = Config.idleMinutesRange
        return min(range.upperBound, max(range.lowerBound, Int(store.config.idleMinutes.rounded())))
      },
      set: { minutes in store.update { $0.idleMinutes = Double(minutes) } })
  }

  private var loginBinding: Binding<Bool> {
    Binding(
      get: { launchAtLogin },
      set: { enabled in
        do {
          try LoginItem.set(enabled)
          loginMessage = nil
        } catch {
          Log.write("Oturum açılınca başlat değiştirilemedi: \(error)")
          loginMessage = "Değiştirilemedi: \(error.localizedDescription)"
        }
        launchAtLogin = LoginItem.isEnabled
        loginNeedsApproval = LoginItem.needsApproval
      })
  }

  // MARK: Model

  /// Elle verilmiş modelden yüklü large-v3'e döner. İndirme bitince de
  /// ModelDownloader.onInstalled inen modeli seçer.
  private func use(_ path: String) {
    store.update { $0.modelPath = (path as NSString).abbreviatingWithTildeInPath }
  }

  private var unreadableReplacements: Int {
    store.config.replacements.filter { Replacements.parse($0) == nil }.count
  }

  /// Sözlükte ve düzeltmelerde her satır bir öğe; boş satırlar ve baştaki/sondaki boşluklar atılır
  private static func lines(from text: String) -> [String] {
    text.components(separatedBy: .newlines)
      .map { $0.trimmingCharacters(in: .whitespaces) }
      .filter { !$0.isEmpty }
  }
}

extension Config.PromptNote.Level {
  /// Bilgi gri, örnek cümlelerin kapanması turuncu, terimlerin kesilmesi kırmızı
  fileprivate var color: Color {
    switch self {
    case .info: return .secondary
    case .warning: return .orange
    case .critical: return .red
    }
  }
}

extension View {
  /// Bölüm altındaki açıklama: küçük, gri, sola yaslı (gruplu formda varsayılanı sağa yaslı)
  fileprivate func footnoteStyle() -> some View {
    font(.caption)
      .foregroundStyle(.secondary)
      .multilineTextAlignment(.leading)
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, 10)
  }
}
