# Katkı

Hata bildirimi, öneri ve pull request'ler açık. Büyük bir değişikliğe başlamadan önce bir issue açıp ne yapmak istediğini yazarsan boşa emek gitmez.

## Geliştirme ortamı

- Apple Silicon bir Mac, macOS 14 ya da sonrası, Xcode 16 ya da sonrası (Swift 6).
- `whisper-server` için cmake (`brew install cmake`). Sonra depo kökünde:

  ```bash
  scripts/build-whisper-server.sh   # → bin/whisper-server
  ```

- Uygulama `app/` klasöründe, bağımlılığı olmayan bir Swift paketi:

  ```bash
  cd app
  swift build                       # .build/debug/Fisli
  scripts/build-app.sh              # build/Fisli.app, imzalı
  ```

  `swift build` çıktısı `whisper-server`'ı depodaki `bin/` klasöründen alır. İzinlerin derlemeler arasında korunması için imza ayarı [README](README.md) içindeki İmza bölümünde anlatılıyor; ayarlamazsan ad-hoc imzalanır.

- Model uygulamanın içinden indirilir. Arayüzsüz araçlar (`--transcribe`, `--test-download`, `--mic-latency`) [app/README.md](app/README.md) içindeki Geliştirme bölümünde.

## Testler

```bash
cd app
swift test
```

Testler arayüzsüz mantığı kapsıyor: metin süzgeci, düzeltmeler, WAV, config.json uyumluluğu, Whisper ipucu ve istek alanları, model kataloğu, kısayol kararları, klavye düzeni. Mikrofon, izin, ağ ya da model istemiyorlar. Sistemdeki klavye düzenlerine bakan testler, bir düzen o makinede yoksa atlanıyor. GitHub Actions her push ve pull request'te macOS üzerinde `swift test` çalıştırıyor.

## Doğruluğu ölçmek

İpucunu, modeli ya da Whisper'a giden isteği değiştiren bir öneri ölçümle gelmeli. `tr-en-bench/` ile kendi sesinden bir set kaydet, değişiklikten önce ve sonra çalıştır, iki sonucu PR açıklamasına ekle. Kayıtlar kişisel veri sayılır ve git'e girmez; PR'a ses dosyası koyma. Ayrıntılar: [tr-en-bench/README.md](tr-en-bench/README.md).

## Kurallar

- Kod yorumları ve kullanıcının gördüğü metinler Türkçe. Tür, işlev ve değişken adları İngilizce.
- PR'lar küçük ve tek konulu olsun. Birbirinden bağımsız işleri ayrı PR'lara böl.
- Mantık içeren her değişiklik testle gelsin: süzgeç, düzeltme kuralları, ayar okuma, ipucu gibi. Arayüz değişikliğinde ekran görüntüsü işe yarar.
- Söylenen metin ve ses Mac'ten çıkmaz, diske ve günlüğe yazılmaz. Günlüğe yalnız süreler ve hatalar girer.
- Uygulama yalnız Apple'ın çerçevelerini kullanıyor. Yeni bir bağımlılık eklemeden önce issue açıp konuşalım.
- Üçüncü taraf koddan bir şey uyarlarsan kaynağını yorumda belirt ve [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) dosyasına ekle.

Katkıların projenin [MIT lisansı](LICENSE) altında yayımlanır.
