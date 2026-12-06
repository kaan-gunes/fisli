import SwiftUI

/// Bir modelin indirme denetimi: İndir düğmesi, ilerleme çubuğu ve Vazgeç, doğrulama, hata.
/// Kurulum ve Ayarlar pencereleri aynı indiriciyi paylaşır.
struct ModelDownloadView: View {
  let model: ModelInfo
  @ObservedObject var downloader: ModelDownloader

  var body: some View {
    switch downloader.phase(for: model) {
    case .idle:
      idle
    case .downloading(_, let received, let total):
      VStack(alignment: .leading, spacing: 4) {
        ProgressView(value: Double(min(received, total)), total: Double(max(total, 1)))
        HStack {
          Text(ByteFormat.progress(received, of: total))
            .monospacedDigit()
            .foregroundStyle(.secondary)
          Spacer()
          Button("Vazgeç") { downloader.cancel() }
        }
      }
    case .verifying:
      HStack(spacing: 8) {
        ProgressView().controlSize(.small)
        Text("Doğrulanıyor…").foregroundStyle(.secondary)
      }
    case .failed(_, let message):
      VStack(alignment: .leading, spacing: 6) {
        Label(message, systemImage: "exclamationmark.triangle.fill")
          .foregroundStyle(.red)
          .fixedSize(horizontal: false, vertical: true)
        Button("Tekrar dene") { downloader.start(model) }
      }
    }
  }

  private var idle: some View {
    let partial = downloader.hasPartialDownload(of: model)
    return VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 10) {
        Button(partial ? "İndirmeye devam et" : "İndir") { downloader.start(model) }
          .disabled(downloader.isBusy)
        Text(
          partial
            ? "Kaldığı yerden sürer."
            : "\(ByteFormat.gigabytes(model.size)), bir kez indirilir."
        )
        .foregroundStyle(.secondary)
      }
      if downloader.isBusy, let other = downloader.phase.model {
        Text("Önce \(other.title) modelinin indirmesi bitsin.")
          .font(.caption)
          .foregroundStyle(.secondary)
      }
    }
  }
}
