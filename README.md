# Fisli

> **English:** Fisli is an offline dictation app for macOS, tuned for speech that mixes Turkish and English, such as "GitHub'a push'ladım". It lives in the menu bar: hold fn+Control+Option (or a combination you pick in Settings), speak, release, and the text is pasted at the cursor. Recognition runs on the Mac with whisper.cpp or transcribe.cpp; after the one-time model download nothing leaves the machine. Free and open source (MIT); needs an Apple Silicon Mac with macOS 14 or later.

Fisli, Türkçe konuşup araya İngilizce terim katanlar için internetsiz çalışan, ücretsiz ve açık kaynak (MIT) bir macOS dikte uygulaması. Türkçe kelimeleri Türkçe, İngilizce terimleri İngilizce yazar, hiçbir şeyi çevirmez. Konuşma tanıma Mac'in içinde, varsayılan olarak Whisper large-v3 ile yapılır, ses bilgisayardan çıkmaz. Uygulama menü çubuğunda durur. fn, Control ve Option tuşlarını (fn ⌃ ⌥) birlikte basılı tutup konuşursun, bırakınca söylediğin imlecin olduğu yere yazılır. Kısayolu Ayarlar'dan değiştirebilirsin.

Tanıtım sayfası: https://kaan-gunes.github.io/fisli/

## Ne yapıyor

- Konuşma tanıma Mac’in içinde çalışır. Whisper modelleri [whisper.cpp](https://github.com/ggml-org/whisper.cpp), Qwen3-ASR ve uyumlu GGUF modelleri [transcribe.cpp](https://github.com/handy-computer/transcribe.cpp) ile açılır. Hesap, abonelik ya da API anahtarı yok.
- Varsayılan dikte dili Türkçe. Ayarlar’dan otomatik dil algılama da seçilebilir. Whisper'a ipucu olarak kişisel sözlük ve İngilizce terimleri Türkçe ekleriyle kullanan örnek cümleler verilir. Böylece "push'ladım", "Slack'ten" gibi kelimelerde terim İngilizce yazılır, ek Türkçe kalır.
- Metin panoya konup Cmd+V ile yapıştırılır, sonra pano eski hâline döner. Türkçe F ve Dvorak gibi klavye düzenlerinde de doğru tuş gönderilir.
- Whisper'ın hep aynı biçimde yanlış yazdığı kelimeler için düzeltme kuralı eklenebilir: `Git Hub → GitHub`.
- Bir süre kullanılmayınca model bellekten atılır. Fisli boşta yaklaşık 75 MB bellek kullanır, işlemciyi kullanmaz.
- Varsayılan giriş Bluetooth kulaklıksa (AirPods gibi) kayıt Mac'in kendi mikrofonundan yapılır. Kulaklık görüşme moduna geçmez, müzik bozulmadan çalmaya devam eder. Ayarlar'dan kapatılabilir.

## Durum

Erken bir sürüm (0.1.1). Uygulama Apple Developer ID ile imzalanmadı ve notarize edilmedi, bu yüzden macOS ilk açılışta uyarı verir. Nasıl açılacağı aşağıda.

## Gereksinimler

- Apple Silicon (M serisi) bir Mac. Intel Mac'lerde çalışmaz.
- macOS 14 (Sonoma) ya da sonrası.
- Model için seçtiğin sürüme göre disk alanı. Önerilen Large-v3 1,1 GB. İnternet model indirilirken gerekir.

## Kurulum

Son sürümü [Fisli.dmg](https://github.com/kaan-gunes/fisli/releases/latest/download/Fisli.dmg) olarak indir. Sürüm notları GitHub'daki [Releases](https://github.com/kaan-gunes/fisli/releases) sayfasında. Kurulum şöyle:

1. `Fisli.dmg` dosyasını aç, Fisli'yi yanındaki **Applications** klasörüne sürükle.
2. Fisli'yi disk görüntüsünün içinden değil, Uygulamalar klasöründen aç. İzinler Uygulamalar'daki Fisli'ye verilir.
3. Fisli notarize edilmediği için macOS ilk açılışta onu doğrulayamadığını söyler ve açmaz. Bir kez izin vermek yeter:
   - **macOS 14:** Fisli'ye sağ tıkla, **Aç**'ı seç, çıkan pencerede yine **Aç**'a bas.
   - **macOS 15 ve sonrası:** Uyarıyı kapat, Sistem Ayarları → **Gizlilik ve Güvenlik**'i aç. Sayfanın altındaki **Yine de Aç** düğmesine bas, parolanı gir, gelen pencerede bir kez daha **Aç** de.
4. İlk açılışta **Kurulum** penceresi gelir: mikrofon izni, Erişilebilirlik izni (kısayolu dinlemek ve yazıyı yapıştırmak için), model indirme ve kısa bir deneme. Adımların ayrıntısı [app/README.md](app/README.md) içinde.

Model indikten sonra Fisli internetsiz çalışır.

## Kaynaktan derleme

Gerekenler: Xcode 16 ya da sonrası (Swift 6) ve `whisper-server`'ı derlemek için cmake (`brew install cmake`).

```bash
git clone https://github.com/kaan-gunes/fisli.git
cd fisli
scripts/build-whisper-server.sh   # whisper.cpp v1.9.5 → bin/whisper-server
cd app
scripts/build-app.sh              # → app/build/Fisli.app
open build/Fisli.app
```

- `scripts/build-whisper-server.sh` whisper.cpp'nin v1.9.5 etiketini `~/Library/Caches/fisli-build/` altına indirir. `whisper-server`'ı arm64 için, Metal açık ve kütüphaneler statik bağlı derleyip depo kökündeki `bin/` klasörüne koyar. `bin/` git'e girmez.
- `app/scripts/build-app.sh` uygulamayı derler, `whisper-server`'ı içine koyar ve imzalar. Başka bir `whisper-server` kullanmak için `WHISPER_SERVER=<yol>` verilebilir.
- Model uygulamanın içinden indirilir: Kurulum penceresinden ya da Ayarlar'dan.
- `cd app && swift build` ile derlenen `Fisli` de çalışır. Uygulama paketi olmadığı için `whisper-server`'ı depodaki `bin/` klasöründen alır.

### İmza

`build-app.sh` anahtar zincirinde "Fisli Yerel Imza" adlı bir kod imzalama sertifikası arar. Bulursa uygulamayı onunla imzalar ve macOS verilen izinleri (Erişilebilirlik, mikrofon) derlemeler arasında hatırlar. Bulamazsa ad-hoc imzalar. O zaman her yeniden derlemede Erişilebilirlik izni geçersiz olur: Sistem Ayarları → Gizlilik ve Güvenlik → Erişilebilirlik listesinde eski Fisli'yi "−" ile silip yenisine izin vermek gerekir. Ara sıra derleyen biri için ad-hoc imza yeter.

Kendinden imzalı sertifika oluşturmak için (menü adları İngilizce arayüze göre):

1. Keychain Access'i (Anahtar Zinciri Erişimi) aç. Menüden **Keychain Access → Certificate Assistant → Create a Certificate…** seç.
2. Name: `Fisli Yerel Imza`, Identity Type: **Self-Signed Root**, Certificate Type: **Code Signing**. **Create**'e bas.
3. Sertifika `security find-identity -p codesigning` çıktısında görünmeli. İlk imzalamada macOS, `codesign`'ın anahtara erişmesi için izin sorabilir; **Always Allow** de.

Sertifikanın adı farklıysa `FISLI_SIGN_ID=<ad>` ile verilebilir. Bu imza yalnız onu oluşturan Mac'te işe yarar. Başkalarına dağıtılacak bir sürüm için Developer ID ve notarization gerekir; eksikler [app/README.md](app/README.md) içindeki Dağıtım bölümünde.

## Kullanım

fn, ⌃ ve ⌥ tuşlarını birlikte basılı tut, konuş, bırak. Basma sırası fark etmez; üçünden biri bırakılınca kayıt biter. Basılıyken ekranın altında küçük bir gösterge çıkar; mikrofon yalnız bu sırada açık. 0,4 saniyeden kısa basışlar yok sayılır. Kısayol basılıyken başka bir tuşa ya da değiştiriciye basılırsa (ok tuşu ya da ⌘ gibi) kayıt iptal olur, böylece normal kısayollar bozulmaz.

Ayarlar menüden açılır (⌘,):

- **Kısayol:** fn ⌃ ⌥ (varsayılan), ⌃⌥, sağ ⌘, sağ ⌥, fn ya da "Özel kombinasyon…" ile kaydettiğin kendi kombinasyonun. Kombinasyon fn, ⌃, ⌥, ⇧ ve ⌘ tuşlarından oluşur; harf ya da boşluk gibi tuşlar giremez.
- **Sözlük:** Sık kullanılan adlar ve terimler, her satıra bir tane. Whisper'a ipucu olarak gider.
- **Düzeltmeler:** `yanlış → doğru` biçiminde kurallar. Yalnız kelimenin tamamı değişir, arkasındaki Türkçe ek korunur.
- **Konuşma tanıma:** **Modeller ve tanıma ayarları…** ekranından Türkçe destekleyen 25 Whisper ve Qwen3-ASR sürümü arasından seçim yapabilirsin. **Yerel model ekle…** ile uyumlu bir `.bin` veya `.gguf` dosyasını da açabilirsin.
- **Mikrofon:** Bluetooth kulaklık bağlıyken kayıt Mac'in kendi mikrofonundan yapılır, böylece kulaklık görüşme moduna geçmez ve müzik bozulmaz (varsayılan açık).
- **Uyku süresi:** Model kaç dakika kullanılmayınca bellekten atılsın (varsayılan 10).
- **Oturum açılınca başlat.**

Ayarlar `~/Library/Application Support/Fisli/config.json` dosyasında durur. Bütün alanlar ve ayrıntılar [app/README.md](app/README.md#ayarlar) içinde.

## Doğruluk

Ölçümler geliştiricinin kendi kayıtlarında yapıldı: tek konuşmacı, 30'ar kayıtlık iki set, large-v3 (q5_0) modeli. "Ana" set İngilizce terimlerle dolu plaza Türkçesi. "Karışan kelimeler" setinde ise bilerek birbirine benzeyen, kolay karışan kelimeler var. Okun solunda düz Whisper (dil Türkçe, ipucu yok), sağında Fisli'nin varsayılan ayarı (14 terimlik varsayılan sözlük, doğal örnek cümleler, beam search 5).

| Set | İngilizce terim isabeti | Kelime hata oranı (WER) |
| --- | --- | --- |
| Ana (30 kayıt) | %75,8 → %82,1 | %27,0 → %19,0 |
| Karışan kelimeler (30 kayıt) | %71,4 → %77,8 | %19,2 → %14,4 |

Model M5 işlemcili bir Mac'te 23 saniyelik bir cümleyi yaklaşık 1,9 saniyede yazıya döküyor.

Sık kullandığın adları sözlüğe eklersen o adlar daha sık doğru yazılır. Setler küçük ve tek bir sese ait; başka ses, mikrofon ve konularda sonuç farklı çıkabilir. Yöntem ve bütün sonuçlar: [tr-en-bench/README.md](tr-en-bench/README.md).

## Gizlilik

- Model indikten sonra Fisli ağa çıkmaz. Ağ yalnız modeli Hugging Face'ten indirmek için kullanılır. Whisper sesi `127.0.0.1` üzerinden aynı Mac’te çalışan `whisper-server`’a gönderir. GGUF modelleri uygulama içinde çalışır.
- Ses bellekte tutulur, Fisli onu diske yazmaz.
- Günlük (`~/Library/Logs/Fisli.log`) yalnız süreleri ve hataları tutar, söylenen metin yazılmaz.
- Metin yapıştırılmak için kısa süre panoya konur, yarım saniye sonra panonun eski içeriği geri gelir. Pano geçmişi tutan bir uygulama varsa metin orada da görünebilir. Pano önceden boşsa metin panoda kalır.

## Ölçüm düzeneği

`tr-en-bench/` klasöründe Türkçe-İngilizce karışık konuşmayı hangi motorun ve hangi ayarın daha iyi yazdığını ölçen bir düzenek var. Tarayıcıda kendi sesini kaydedip motorları ve ayarları aynı kayıtlar üzerinde karşılaştırırsın. Ayrıntılar: [tr-en-bench/README.md](tr-en-bench/README.md).

## Katkı

Hata bildirimi ve öneriler için GitHub'daki [Issues](https://github.com/kaan-gunes/fisli/issues) sayfası. Geliştirme ortamı, testler ve kurallar: [CONTRIBUTING.md](CONTRIBUTING.md).

## Lisans

MIT, bkz. [LICENSE](LICENSE). Üçüncü taraf lisansları: [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
