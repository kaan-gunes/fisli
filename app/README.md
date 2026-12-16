# Fisli: teknik belge

Nasıl çalıştığı, ayarlar ve config.json, modeller, geliştirme araçları ve dağıtım. Genel tanıtım, kurulum ve kaynaktan derleme için depo kökündeki [README](../README.md).

## Nasıl çalışıyor

1. **Kısayol basılı:** Varsayılan kısayolda fn, ⌃ ve ⌥ birlikte basılı tutulur. Ekranın altında küçük bir gösterge belirir, mikrofon açılır. Model uyuyorsa bu sırada uyanır (large-v3 ile yaklaşık 0,7 sn). Mikrofon yalnız kısayol basılıyken açık; boştayken ses motoru kapalı mikrofonla hazır bekler, böylece kayıt daha çabuk başlar ve ilk hece kaybolmaz. Varsayılan giriş Bluetooth kulaklıksa Fisli kulaklığın mikrofonunu açmaz, Mac'in kendi mikrofonundan kaydeder (Mac'te mikrofon yoksa kablolu bir mikrofondan). Kulaklığın mikrofonu açılınca kulaklık görüşme moduna geçer, müzik boğuklaşır ve ilk heceler kaybolabilir. Kayıt yine de kulaklıktan yapılacaksa (ayar kapalıysa ya da başka mikrofon yoksa) ses motoru önceden hazırlanmaz.
2. **Tuşlardan biri bırakıldı:** Ses seçilen modele göre whisper.cpp’ye (Metal) veya transcribe.cpp’ye (GGUF, CPU) gider. Varsayılan dikte dili Türkçe. Whisper varsayılan olarak her adımda 5 adayı birlikte tartar (beam search). İpucu olarak sırayla kişisel sözlük, İngilizce terimleri Türkçe ekleriyle kullanan üç doğal cümle ("GitHub'a push'ladım" gibi) ve karışık konuşma örneği verilir. whisper.cpp ipucunun yalnız son 223 jetonunu tutar, fazlasını baştan, yani sözlükten keser. Bu yüzden sözlük uzadıkça ipucu kısalır: liste virgüllerle birlikte yaklaşık 160 harfi geçince üç doğal cümleden yalnız sonuncusu kalır, 300 harfi geçince o da çıkar. Terimler hep gider, ama liste yaklaşık 530 harfi (60-70 terim) geçerse whisper.cpp baştakileri keser.
3. **Yazma:** Önce Ayarlar'daki düzeltmeler uygulanır ("Git Hub" → "GitHub" gibi). Metin panoya konup Cmd+V gönderilir, sonra pano eski hâline döner. Cmd+V klavye düzenine göre gönderilir; Türkçe F ya da Dvorak'ta da doğru tuşa basılır.
4. **Uyku:** 10 dakika (Ayarlar'dan değişir) kullanılmazsa model bellekten atılır. Uygulama uyurken yaklaşık 75 MB bellek, %0 işlemci kullanır.

Kısayol basılıyken başka bir tuşa ya da kısayolda olmayan bir değiştiriciye basılırsa (fn ⌃ ⌥ ile ok tuşu ya da ⌘ gibi) kayıt iptal olur; normal kısayolların bozulmaz. Başka bir değiştirici zaten basılıyken kayıt hiç başlamaz. 0,4 saniyeden kısa basışlar yok sayılır.

## İlk açılış: Kurulum

Bir şey eksikse Fisli açılışta **Kurulum** penceresini gösterir. Sonradan da menüden "Kurulum…" ile açılır. Dört adım var; biten adım yeşil ✓ olur, pencere açıkken izinlere saniyede bir bakılır:

1. **Mikrofon:** "İzin ver" sistemin sorusunu açar. Daha önce reddettiysen düğme Sistem Ayarları'nı açar.
2. **Erişilebilirlik:** Yazıyı imlecin olduğu yere koymak ve kısayolu dinlemek için. Düğme Sistem Ayarları → Gizlilik ve Güvenlik → Erişilebilirlik'i açar; Fisli'nin düğmesini aç. Fisli listede varsa ama çalışmıyorsa "−" ile kaldırıp yeniden ekle. İzin gelince kısayol kendiliğinden dinlenmeye başlar, uygulamayı yeniden açmak gerekmez.
3. **Model:** Önerilen Whisper large-v3 (1,1 GB) için **İndir**’e bas veya **Diğer modeller…** ekranından başka bir model seç. Model zaten yüklüyse ya da config.json başka bir model dosyasını gösteriyorsa bu adım hazır görünür.
4. **Dene:** Bir metin kutusuna tıkla (pencerede de bir tane var), kısayola basılı tut, konuş, bırak. "Bitti" pencereyi kapatır.

Giriş İzleme izni gerekmez: Erişilebilirlik kısayolu dinlemeye de yetiyor.

## Ayarlar

Menüden "Ayarlar…" (⌘,). Fisli zaten açıkken uygulamayı Finder'dan yeniden açarsan da bu pencere gelir. Her değişiklik hemen geçerli olur ve `~/Library/Application Support/Fisli/config.json` dosyasına yazılır:

- **Kısayol:** fn ⌃ ⌥ (varsayılan), ⌃⌥, sağ ⌘, sağ ⌥, fn ya da **Özel kombinasyon…**. Değişince yeni kısayol hemen dinlenir, uygulamayı yeniden açmak gerekmez. Sağ ⌥, Türkçe klavyede @ gibi işaretlerle çakışabilir. Tek başına fn seçersen Sistem Ayarları → Klavye → "🌐 tuşuna basınca" seçeneğini **Hiçbir şey yapma** yap; yoksa fn emoji penceresini de açar.
  - **Özel kombinasyon…** seçilince altta bir kaydedici açılır: **Kaydet**'e bas, tuşları birlikte basılı tut, bırak. İlk tuş bırakılmadan önce basılı olanlar kaydedilir; **Vazgeç** ya da esc ayarı değiştirmeden kapatır. Kaydedici dinlerken bas-konuş kısayolu durur.
  - fn, ⌃, ⌥, ⇧ ve ⌘ tuşlarından istediğin kadarı birlikte olur. Birden çok tuşta sağ/sol fark etmez. Tek tuşta yalnız sağ ⌘, sağ ⌥, sağ ⌃ ya da fn olur: sol ⌘, ⌥ ve ⌃ başka kısayollarda sürekli basılıyor, tek başına ⇧ de büyük harf yazarken.
  - Harf, rakam ya da boşluk gibi tuşlar (⌥Space gibi) kombinasyona giremez. Fisli tuş olaylarını yalnız okur, yutamaz; basılı tutulan tuş öndeki uygulamaya yazılırdı.
- **Sözlük:** Her satıra bir terim (sık kullandığın adlar, ürünler). Bir sonraki diktede Whisper'a ipucu olur. Liste uzadıkça altında bir not çıkar: önce örnek cümlelerden yalnız birinin kullanıldığını, sonra örnek cümlelerin kapandığını (turuncu), liste çok uzunsa Whisper'ın baştaki terimleri görmediğini (kırmızı) söyler ve yaklaşık kaç harf silmen gerektiğini yazar (bkz. Nasıl çalışıyor).
- **Düzeltmeler:** Whisper'ın hep aynı biçimde yanlış yazdığı kelimeler için. Her satıra bir düzeltme: `Git Hub → GitHub`; ok yerine `->` da yazabilirsin. Büyük/küçük harf fark etmez; İ/i ve I/ı Türkçedeki gibi eşleşir, büyük I İngilizce kelimeler için i'ye de uyar. Yalnız kelimenin tamamı değişir: `Base → Supabase` kuralı "Firebase" ve "Basecamp" kelimelerine dokunmaz. Arkasındaki kesme ve ek de kalır: "Git Hub'a" → "GitHub'a". Kurallar çakışırsa uzun olan kazanır. Düzenli ifade yok, yazdığın metin aynen aranır. Okunamayan satırlar (okun bir yanı boşsa) yok sayılır ve altta kaç tane olduğu yazar.
- **Konuşma tanıma:** **Modeller ve tanıma ayarları…** ekranında modellerin boyutunu ve Türkçe desteğini görebilir, bir modeli indirip **Kullan** ile seçebilirsin. İlk indirme otomatik etkinleşir. Sonraki indirmelerin ardından etkin modeli sen seçersin. Yeni model bir sonraki diktede kullanılır. Katalogda model ailesini açarak dosya sürümünü seçebilirsin. **Yüklü** sekmesinden modeller arasında geçiş yapılır. **Tanıma ayarları** sekmesinden dikte dili ve Whisper’ın arama genişliği değişir.
- **Mikrofon:** "Bluetooth kulaklıkta Mac'in mikrofonunu kullan" açıksa (varsayılan) ve varsayılan giriş Bluetooth kulaklıksa kayıt Mac'in kendi mikrofonundan yapılır. Mac'te mikrofon yoksa kablolu bir mikrofon (USB, Thunderbolt, FireWire ya da PCI) seçilir. Sanal aygıtlar (NoMachine gibi), birleşik aygıtlar, AirPlay ve iPhone mikrofonu hiç seçilmez, sessizlik kaydedebilirler. Uygun mikrofon yoksa kulaklığınki kullanılır. Kapatırsan kayıt hep sistemin varsayılan girişinden yapılır. Değişiklik hemen geçerli olur.
- **Uyku süresi:** 1 ile 120 dakika arası.
- **Oturum açılınca başlat:** Fisli'yi macOS'in Giriş Öğeleri'ne ekler (Sistem Ayarları → Genel → Giriş Öğeleri'nde görünür). Yalnız `Fisli.app`'ten açıldığında çalışır; `swift build` çıktısında kapalı görünür. Bu ayar config.json'da tutulmaz, doğrusu sistemde.

### config.json (ileri düzey)

Ayarlar penceresindeki "config.json'u aç" düğmesiyle açılır. Elle yaptığın değişiklikler menü ya da Ayarlar penceresi açılınca okunur ve hemen uygulanır. Dosya okunamazsa Fisli varsayılanlarla çalışır ve dosyaya dokunmaz; ilk ayar değişikliğinde bozuk dosya `config.bozuk.json` olarak saklanır.

| Alan | Varsayılan | Ne işe yarar |
| --- | --- | --- |
| `modelPath` | `~/Library/Application Support/Fisli/models/ggml-large-v3-q5_0.bin` | Etkin `.bin` ya da `.gguf` modelinin yolu |
| `localModelPaths` | boş | Daha önce kullanılan yerel model dosyalarının yolları |
| `vocabulary` | Slack, Notion, Figma… | Sık kullandığın adlar; Whisper'a ipucu olur |
| `replacements` | boş | Düzeltmeler, her biri bir satır: `"Git Hub → GitHub"` |
| `language` | `tr` | Türkçe dikte. Otomatik algılama için `auto` |
| `beamSize` | `5` | Whisper’ın her adımda denediği aday sayısı (1–8) |
| `hotkey` | `fn+ctrl+option` | `+` ile birleşen tuş adları: `fn`, `ctrl`, `option`, `shift`, `command`. `right-` öneki yalnız sağdaki tuşu sayar (`right-command`). Sıra ve büyük/küçük harf fark etmez. Eski sürümlerin yazdığı `ctrl+option`, `right-command`, `right-option` ve `fn` aynen okunur. Geçersiz bir değerde varsayılan kullanılır |
| `idleMinutes` | `10` | Model kaç dakika boşta kalınca uyusun |
| `builtInMicWithBluetooth` | `true` | Varsayılan giriş Bluetooth kulaklıksa Mac'in kendi mikrofonundan (yoksa kablolu bir mikrofondan) kaydeder. `false`: kayıt hep sistemin varsayılan girişinden |
| `serverPath` | boş | whisper-server'ın yolu. Boşsa uygulamanın içindeki, uygulama paketi yoksa (`swift build` çıktısı) depo kökündeki `bin/whisper-server` kullanılır |

Eksik alanlar varsayılanla dolar; eski sürümün dosyası olduğu gibi açılır. Günlük: `~/Library/Logs/Fisli.log` (menüden "Günlüğü aç"; yalnız süreler ve hatalar, söylediğin metin yazılmaz). Her diktede mikrofonun ne kadar çabuk açıldığı da yazılır: `Mikrofon: ilk ses +… ms` satırındaki sayı, kısayola bastıktan kaç milisaniye sonra sesin yakalanmaya başladığını gösterir. Bu sürede söylenen kaybolur. Bluetooth kulaklık yerine başka bir mikrofon seçilince, seçim her değiştiğinde bir kez `Mikrofon: MacBook Pro Microphone (Bluetooth kulaklık yerine)` gibi bir satır yazılır.

## Model

Katalogda Türkçe destekleyen 25 dosya sürümü var. Whisper seçenekleri Tiny, Base, Small, Medium, Large-v1, Large-v2, Large-v3 ve Large-v3 Turbo modellerini kapsar. Qwen3-ASR 0.6B ve 1.7B, GGUF biçiminde iki sıkıştırma düzeyiyle sunulur.

- İndirmeler Hugging Face’ten gelir, boyut ve SHA-256 doğrulamasından sonra `~/Library/Application Support/Fisli/models/` klasörüne kaydedilir. Sunucu destekliyorsa yarım kalmış indirmeler devam eder.
- **Yerel model ekle…** düğmesi uyumlu Whisper `.bin` veya transcribe.cpp konuşma tanıma `.gguf` dosyasını seçer. Fisli dosyayı bulunduğu yerden açar. Yerel GGUF dosyalarının desteklediği diller modele göre değişir.
- Whisper’ın sözlük ipucu ve arama genişliği GGML Whisper modellerine uygulanır. Düzeltme kuralları iki motorda da çalışır.
- Modeller Time Machine yedeğine alınmaz; gerekirse yeniden indirilir.
- Model "yüklü" sayılır: `modelPath` var olan bir dosyayı gösteriyorsa, dosya modeller klasöründeyse ya da şu an kullanılan modelin yanındaysa. Böylece elle indirilmiş model yeniden indirilmez.
- `modelPath` başka bir GGML veya GGUF modelini de gösterebilir (örneğin elle indirilmiş bir dosya). Dosya silinirse Fisli listedeki ilk yüklü modeli seçer. Hiç model yoksa kurulum ekranı açılır.

## Geliştirme

Derleme, imza ve `whisper-server`'ın hazırlanması depo kökündeki [README](../README.md) içinde (Kaynaktan derleme).

`whisper-server` whisper.cpp v1.9.5'ten arm64 için derleniyor: Metal açık ve Metal kodu dosyanın içine gömülü, kütüphaneler statik bağlı, yanında başka dosya istemiyor. Derleme seçenekleri `../scripts/build-whisper-server.sh` içinde. `build-app.sh` dosyayı depo kökündeki `bin/` klasöründen alıp uygulamanın içine koyar; başka bir yol için `WHISPER_SERVER` ortam değişkeni kullanılır. Uygulama çalışırken sunucuyu şu sırayla arar: config.json'daki `serverPath`, uygulamanın içindeki `Contents/Resources/whisper-server`, depo kökündeki `bin/whisper-server`. Bu son yol derleme anında kaynak dosyanın yerinden çıkarılır ve yalnız düz `swift build` çıktısında var; `build-app.sh` `-DFISLI_APP_BUNDLE` ile derler, derleyen makinenin yolu Fisli.app'e girmez.

SwiftPM, transcribe.cpp’nin sabitlenmiş CTranscribe çerçevesini ilk derlemede indirir. `build-app.sh` çerçeveyi `Contents/Frameworks` altında paketler.

Testler: `swift test` (metin süzgeci, düzeltmeler, WAV, config.json uyumluluğu, Whisper ipucu ve istek alanları, model kataloğu, kısayol kararları, klavye düzeni, mikrofon seçimi). Uygulama simgesi `scripts/make-icon.swift` ile üretilir (`swift scripts/make-icon.swift` → `Resources/AppIcon.icns`). Sitedeki logoyla aynı beş çubuğu taşır, yalnız zemini farklı: sitede (`landing/assets/icon.svg`) daire, Dock ikonunda macOS kuralı gereği yuvarlatılmış kare.

Arayüzsüz araçlar (önce `swift build -c release`; `build-app.sh`'tan sonra da yeniden, yoksa `.build/release/Fisli` depodaki `whisper-server`'ı bulamaz):

- `.build/release/Fisli --transcribe kayit.wav` bir kaydı yazıya döker; süzgeç ve düzeltmeler uygulamadaki gibi uygulanır.
- `.build/release/Fisli --test-download <adres> <sha256> <bayt> <klasör> [--cancel-at <bayt>]` indiriciyi gerçek model yerine verilen dosyayla dener (ör. `file://` ya da yerel bir sunucu). Ayarlara ve günlüğe dokunmaz; `--cancel-at` verilirse o noktada vazgeçip kaldığı yerden sürdürür.
- `.build/release/Fisli --mic-latency [tekrar] [--default-mic]` kısayola basmadan kaydı açıp kapatır, mikrofonun açılış süresini önce eski yolla, sonra hazır motorla ölçer ve her seferinde mikrofonun kapandığına bakar. Başta hangi mikrofondan kaydettiğini yazar (`Kayıt aygıtı: …`); seçim uygulamadaki gibi config.json'daki `builtInMicWithBluetooth` ayarına uyar. Her kayıtta birimin gerçekten o aygıta bağlı olduğuna ve aygıtın çalıştığına bakar, değilse `HATA:` satırı yazar. Ses saklanmaz. Mikrofon izni, komutu çalıştıran uygulamaya (ör. Terminal) verilmiş olmalı; yoksa izin sormadan çıkar.
- `.build/release/Fisli --mic-record <saniye> <çıktı.wav> [--default-mic]` mikrofondan verilen süre kadar (1-30 sn) kaydeder ve 16 kHz mono WAV yazar. Mikrofon uygulamadaki gibi seçilir. Kullanılan aygıtı, örnek sayısını, beklenen sayıyı (saniye × 16000) ve oranını, tepe ve RMS seviyesini yazar. Örnekleme hızı yanlışsa oran 1'den belirgin biçimde sapar; açılış gecikmesi çıkarılınca oran 0,9-1,1 dışında kalırsa `HATA:` yazar. İzin yoksa izin sormadan çıkar; günlük satırları dosyaya değil ekrana gider.
- `--default-mic` verilirse `--mic-latency` ve `--mic-record` o çalıştırmada `builtInMicWithBluetooth` kapalıymış gibi davranır: varsayılan giriş Bluetooth olsa da ondan kaydeder. config.json okunmaz ve değişmez; Bluetooth yolu ayarlara dokunmadan denenir.

### Dağıtım (geliştirici için)

```bash
scripts/build-app.sh
scripts/make-dmg.sh        # build/Fisli-<sürüm>.dmg
```

Sürüm `Resources/Info.plist`'teki `CFBundleShortVersionString`'ten okunur. DMG'de Fisli.app ve Applications kısayolu var; yalnız macOS'in kendi `hdiutil`'i kullanılır.

Release'e DMG `Fisli.dmg` adıyla yüklenir (`scripts/make-dmg.sh` çıktısı `Fisli-<sürüm>.dmg`; yüklemeden önce adı değişir). Sitedeki indir düğmeleri ve kök README `releases/latest/download/Fisli.dmg` adresine bağlanıyor, o yüzden bu ad değişmemeli ve sürüm "pre-release" işaretlenmemeli: GitHub'ın "latest" bağlantısı ön sürümleri atlıyor.

Herkese açık dağıtım için bu yetmez. Fisli şimdi yerel sertifikayla (ya da ad-hoc) imzalanıyor ve Apple bu imzayı tanımıyor, o yüzden başka Mac'lerde ilk açılışta Gatekeeper uyarısı çıkıyor (nasıl geçileceği kök README'deki Kurulum bölümünde). Uyarısız açılması için gerekenler henüz kurulmadı:

- Apple Developer Program üyeliği (yıllık ücretli) ve "Developer ID Application" sertifikası.
- whisper-server'ın ve Fisli'nin bu sertifikayla, Hardened Runtime açık imzalanması. Hardened Runtime'da mikrofon için `com.apple.security.device.audio-input` yetkisi gerekir.
- DMG'nin `xcrun notarytool` ile Apple'a gönderilmesi, onay gelince `xcrun stapler staple` ile onayın DMG'ye iliştirilmesi.

## Ölçümler

Doğruluk sayıları depo kökündeki [README](../README.md) içinde (Doğruluk). Ölçüm `../tr-en-bench` ile yapılıyor: uygulamanın isteği orada `app` adıyla, ipucusuz düz Whisper (dil Türkçe) `tr` adıyla denenir. Ayarların tamamı [tr-en-bench/README.md](../tr-en-bench/README.md) içinde.
