import SwiftUI

/// İlk açılış penceresi: izinler, model, deneme. Bir şey eksikse açılışta kendiliğinden çıkar.
@MainActor
final class SetupWindowController {
  private let permissions = PermissionWatcher()
  private lazy var host: WindowHost = {
    let host = WindowHost(title: "Fisli Kurulumu") { [unowned self] in
      AnyView(
        SetupView(
          permissions: permissions, store: .shared, downloader: .shared,
          // self.host: yerel host'u kendi başlatıcısında yakalamak Swift 6.3'te derleme hatası
          onDone: { [unowned self] in self.host.close() }))
    }
    host.onClose = { [unowned self] in permissions.stop() }
    return host
  }()

  /// Mikrofon, Erişilebilirlik ya da model eksikse kurulum gerekir
  static func isNeeded(_ config: Config) -> Bool {
    !Permissions.microphone || !Permissions.accessibility
      || !ModelCatalog.hasInstalledModel(config)
  }

  func show() {
    permissions.start()
    host.show()
  }
}

/// Pencere açıkken izinlere saniyede bir bakar; Sistem Ayarları'nda verilen izin hemen ✓ olur
@MainActor
final class PermissionWatcher: ObservableObject {
  @Published private(set) var microphone = Permissions.microphone
  @Published private(set) var microphoneDenied = Permissions.microphoneDenied
  @Published private(set) var accessibility = Permissions.accessibility
  private var timer: Timer?

  func start() {
    refresh()
    guard timer == nil else { return }
    timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.refresh() }
    }
  }

  func stop() {
    timer?.invalidate()
    timer = nil
  }

  func refresh() {
    // Yalnız değişince yayınla: SwiftUI her saniye boşuna yeniden çizmesin
    if microphone != Permissions.microphone { microphone = Permissions.microphone }
    if microphoneDenied != Permissions.microphoneDenied {
      microphoneDenied = Permissions.microphoneDenied
    }
    if accessibility != Permissions.accessibility { accessibility = Permissions.accessibility }
  }
}

struct SetupView: View {
  @ObservedObject var permissions: PermissionWatcher
  @ObservedObject var store: ConfigStore
  @ObservedObject var downloader: ModelDownloader
  let onDone: () -> Void

  @State private var choice = ModelCatalog.accurate
  @State private var trial = ""
  /// Sistemin Erişilebilirlik penceresi bir kez açılır; sonraki tıklamalar yalnız ayarları açar
  @State private var askedAccessibility = false

  private var modelReady: Bool { ModelCatalog.hasInstalledModel(store.config) }
  private var allDone: Bool { permissions.microphone && permissions.accessibility && modelReady }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: 4) {
        Text("Fisli'yi kuralım").font(.title2.bold())
        Text("Birkaç adımda hazır. Her şey bu Mac'te çalışır, sesin dışarı çıkmaz.")
          .foregroundStyle(.secondary)
      }
      .padding(.bottom, 8)

      SetupStep(number: 1, title: "Mikrofon", done: permissions.microphone) {
        microphoneStep
      }
      Divider()
      SetupStep(number: 2, title: "Erişilebilirlik", done: permissions.accessibility) {
        accessibilityStep
      }
      Divider()
      SetupStep(number: 3, title: "Model", done: modelReady) {
        modelStep
      }
      Divider()
      SetupStep(number: 4, title: "Dene", done: false) {
        tryStep
      }

      HStack {
        Spacer()
        // Return kısayolu yok: deneme kutusunda Enter'a basınca pencere kapanmasın
        Button("Bitti", action: onDone)
          .buttonStyle(.borderedProminent)
          .controlSize(.large)
      }
      .padding(.top, 12)
    }
    .padding(24)
    .frame(width: 480)
    .onAppear {
      // Süren bir indirme varsa onu göster
      if let model = downloader.phase.model { choice = model }
    }
  }

  // MARK: Adımlar

  @ViewBuilder private var microphoneStep: some View {
    Text("Konuştuğunu duymak için. Ses yalnız kısayol basılıyken dinlenir.")
      .foregroundStyle(.secondary)
    if !permissions.microphone {
      if permissions.microphoneDenied {
        Button("Sistem Ayarları'nı aç") { Permissions.openSettings("Privacy_Microphone") }
        Text("Daha önce reddedilmiş; listede Fisli'yi aç.")
          .font(.caption).foregroundStyle(.secondary)
      } else {
        Button("İzin ver") {
          Permissions.requestMicrophone { _ in permissions.refresh() }
        }
      }
    }
  }

  @ViewBuilder private var accessibilityStep: some View {
    Text("Yazıyı imlecin olduğu yere koymak ve kısayolu dinlemek için gerekli.")
      .foregroundStyle(.secondary)
      .fixedSize(horizontal: false, vertical: true)
    if !permissions.accessibility {
      Button("Sistem Ayarları'nı aç") {
        if !askedAccessibility {
          // Fisli'yi Erişilebilirlik listesine ekler; kullanıcıya yalnız düğmeyi açmak kalır
          Permissions.requestAccessibility()
          askedAccessibility = true
        }
        Permissions.openSettings("Privacy_Accessibility")
      }
      Text("Fisli listede varsa ama çalışmıyorsa \"−\" ile kaldırıp yeniden ekle.")
        .font(.caption).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  @ViewBuilder private var modelStep: some View {
    if modelReady {
      Text("Hazır: \(currentModelName)").foregroundStyle(.secondary)
    } else {
      Text("Konuşmayı yazıya döken model. İnternet yalnız bu indirme için gerekir.")
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      Picker("", selection: $choice) {
        ForEach(ModelCatalog.all) { model in
          Text(model.label).tag(model)
        }
      }
      .pickerStyle(.segmented)
      .labelsHidden()
      .disabled(downloader.isBusy)
      .frame(maxWidth: 300)
      Text(choice.detail).font(.caption).foregroundStyle(.secondary)
      ModelDownloadView(model: choice, downloader: downloader)
        .padding(.top, 2)
    }
  }

  @ViewBuilder private var tryStep: some View {
    Text(
      "Bir metin kutusuna tıkla, \(store.config.selectedHotkey.label) basılı tut, konuş, bırak."
    )
    .foregroundStyle(allDone ? Color.primary : Color.secondary)
    .fixedSize(horizontal: false, vertical: true)
    TextField("Burada deneyebilirsin", text: $trial, axis: .vertical)
      .lineLimit(2...4)
      .textFieldStyle(.roundedBorder)
      .disabled(!allDone)
    if !allDone {
      Text("Önce yukarıdaki adımları bitir.")
        .font(.caption).foregroundStyle(.secondary)
    }
  }

  private var currentModelName: String {
    if let model = ModelCatalog.model(forPath: store.config.modelPath),
      ModelCatalog.isInstalled(model, config: store.config)
    {
      return model.label
    }
    return (store.config.modelPath as NSString).lastPathComponent
  }
}

/// Numaralı adım: solda numara ya da ✓, sağda başlık ve içerik
private struct SetupStep<Content: View>: View {
  let number: Int
  let title: String
  let done: Bool
  let content: Content

  init(number: Int, title: String, done: Bool, @ViewBuilder content: () -> Content) {
    self.number = number
    self.title = title
    self.done = done
    self.content = content()
  }

  var body: some View {
    HStack(alignment: .top, spacing: 12) {
      badge
      VStack(alignment: .leading, spacing: 6) {
        Text(title).font(.headline)
        content
      }
      Spacer(minLength: 0)
    }
    .padding(.vertical, 14)
  }

  private var badge: some View {
    ZStack {
      if done {
        Image(systemName: "checkmark.circle.fill")
          .font(.system(size: 22))
          .foregroundStyle(.green)
      } else {
        Circle()
          .strokeBorder(Color.secondary.opacity(0.6), lineWidth: 1.5)
        Text("\(number)")
          .font(.system(size: 12, weight: .semibold))
          .foregroundStyle(.secondary)
      }
    }
    .frame(width: 22, height: 22)
    .accessibilityLabel(done ? "\(title): tamam" : "\(title): bekliyor")
  }
}
