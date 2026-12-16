import SwiftUI
import UniformTypeIdentifiers

struct ModelSettingsSheet: View {
  @ObservedObject var store: ConfigStore
  @ObservedObject var downloader: ModelDownloader
  @Environment(\.dismiss) private var dismiss
  @State private var tab = Tab.catalog
  @State private var importing = false
  @State private var importError: String?

  private enum Tab: String, CaseIterable {
    case catalog = "Katalog"
    case installed = "Yüklü"
    case recognition = "Tanıma ayarları"
  }

  private var macPrefersTurkish: Bool {
    Locale.preferredLanguages.contains {
      Locale.Language(identifier: $0).languageCode?.identifier == "tr"
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: 8) {
        Text("Konuşma tanıma").font(.title2.bold())
        Text(macPrefersTurkish
          ? "Mac’in dil tercihleri arasında Türkçe var. Katalogdaki tüm modeller Türkçeyi destekler."
          : "Katalogdaki tüm modeller Türkçeyi destekler ve bu Mac’te çevrimdışı çalışır.")
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
        Picker("Görünüm", selection: $tab) {
          ForEach(Tab.allCases, id: \.self) { tab in
            Text(tab.rawValue).tag(tab)
          }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
      }
      .padding(20)

      Form {
        switch tab {
        case .catalog:
          ForEach(ModelCatalog.families) { family in
            DisclosureGroup {
              Text(family.description).foregroundStyle(.secondary)
              ForEach(family.variants, id: \.fileName) { model in
                modelRow(model, label: model.variant)
              }
            } label: {
              LabeledContent(family.title, value: "\(family.variants.count) sürüm")
            }
          }
        case .installed:
          installedModels
        case .recognition:
          recognitionSettings
        }
      }
      .formStyle(.grouped)

      Divider()
      HStack {
        Button("Yerel model ekle…") { importing = true }
        Spacer()
        Button("Bitti") { dismiss() }
          .keyboardShortcut(.defaultAction)
      }
      .padding(16)
    }
    .frame(width: 575, height: 625)
    .fileImporter(
      isPresented: $importing,
      allowedContentTypes: [.data],
      onCompletion: importModel)
    .alert("Model eklenemedi", isPresented: Binding(
      get: { importError != nil }, set: { if !$0 { importError = nil } }
    )) {
      Button("Tamam") { importError = nil }
    } message: {
      Text(importError ?? "")
    }
  }

  @ViewBuilder
  private var installedModels: some View {
    let installed = ModelCatalog.all.compactMap { model in
      ModelCatalog.installedPath(of: model, config: store.config).map { (model: model, path: $0) }
    }
    let installedPaths = Set(installed.map(\.path))
    let paths = ModelCatalog.localModels(for: store.config).filter { !installedPaths.contains($0) }
    if installed.isEmpty && paths.isEmpty {
      Text("Henüz model yüklü değil. Katalogdan indirebilir veya Mac’inden bir model ekleyebilirsin.")
        .foregroundStyle(.secondary)
    }
    ForEach(installed, id: \.model.fileName) { entry in
      LabeledContent {
        activationButton(path: entry.path, label: entry.model.variantLabel)
      } label: {
        VStack(alignment: .leading) {
          Text(entry.model.variantLabel)
          Text(ByteFormat.modelSize(entry.model.size)).foregroundStyle(.secondary)
        }
      }
    }
    ForEach(paths, id: \.self) { path in
      LabeledContent((path as NSString).lastPathComponent) {
        activationButton(path: path, label: (path as NSString).lastPathComponent)
      }
      .help(path)
    }
  }

  private var recognitionSettings: some View {
    Section {
      Picker("Dikte dili", selection: store.binding(\.language)) {
        Text("Türkçe (önerilen)").tag("tr")
        Text("Otomatik algıla").tag("auto")
        if !["tr", "auto"].contains(store.config.language) {
          Text(store.config.language).tag(store.config.language)
        }
      }
      Text("Türkçe, araya İngilizce terimler giren Türkçe dikte için önerilir.")
        .font(.callout).foregroundStyle(.secondary)
      if !ModelCatalog.usesGGUF(store.config.modelPath) {
        Stepper(value: store.binding(\.beamSize), in: Config.beamSizeRange) {
          LabeledContent("Arama genişliği", value: "\(store.config.beamSize)")
            .monospacedDigit()
        }
        Text("Daha yüksek değerle Whisper daha çok aday dener ve işlem süresi artabilir. Varsayılan 5.")
          .font(.callout).foregroundStyle(.secondary)
      }
    }
  }

  private func modelRow(_ model: ModelInfo, label: String) -> some View {
    let path = ModelCatalog.installedPath(of: model, config: store.config)
    return VStack(alignment: .leading, spacing: 6) {
      HStack {
        Text(label).fontWeight(.medium)
        Text(ByteFormat.modelSize(model.size)).foregroundStyle(.secondary)
        Spacer()
        if let path {
          activationButton(path: path, label: model.variantLabel)
        }
      }
      if path == nil {
        ModelDownloadView(model: model, downloader: downloader, showsSize: false)
      }
    }
    .padding(.vertical, 3)
  }

  @ViewBuilder
  private func activationButton(path: String, label: String) -> some View {
    if path == store.config.expandedModelPath {
      Label("Etkin", systemImage: "checkmark.circle.fill")
        .foregroundStyle(.green)
    } else {
      Button("Kullan") { store.useModel(at: path) }
        .accessibilityLabel("\(label) kullan")
    }
  }

  private func importModel(_ result: Result<URL, Error>) {
    do {
      let url = try result.get()
      guard ModelCatalog.canImport(url) else {
        importError = "Uyumlu bir Whisper .bin veya konuşma tanıma .gguf dosyası seç."
        return
      }
      store.useModel(at: url.path)
      tab = .installed
    } catch {
      importError = error.localizedDescription
    }
  }
}
