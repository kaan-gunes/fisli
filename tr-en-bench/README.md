# TR-EN dikte testi

Fisli'nin Whisper ayarlarını gerçek ses kayıtlarıyla karşılaştıran düzenek. Bağımlılığı yok: Node 22 ya da daha yenisi, whisper.cpp'nin `whisper-server`'ı ve bir Whisper modeli yetiyor.

## Neyi ölçüyor

Türkiye'de iş konuşması çoğu zaman iki dilde akar: "Meeting'den sonra PR'ı review edip merge'lerim." Buna code-switching deniyor. Whisper bu cümlelerde üç türlü yanılıyor: İngilizce kelimeyi kulağa geldiği gibi Türkçe yazıyor ("container" yerine "konteyner", "Codex" yerine "kodeks"), Türkçeye çeviriyor ("to be honest" yerine "gerçekten") ya da ürün adını bozuyor ("Cursor" yerine "Curso"). Genel Türkçe konuşma testlerinde böyle cümle pek yok, bu yüzden bu hataları göstermiyorlar.

Düzenek iki şeye bakıyor: İngilizce terimler İngilizce yazılmış mı, cümlenin tamamı ne kadar doğru. Kayıtlar konuşanın kendi sesi, cümleler de onun işinden. Sonuç da o kişinin ağzına ve sözlüğüne göre çıkıyor; başkasının sayısı yalnız yön gösterir.

## Gerekenler

- **whisper-server:** Depo kökündeki `bin/` klasöründen alınır. Nasıl derlendiği `../app/README.md` dosyasında, Geliştirme bölümünde. Başka bir yol için `WHISPER_SERVER` ortam değişkeni.
- **Model:** `models/` klasörüne bir ya da birkaç `ggml-*.bin`. Fisli'nin "Doğru" modeli `ggml-large-v3-q5_0.bin`, "Hızlı" modeli `ggml-large-v3-turbo-q5_0.bin`. İkisi de [huggingface.co/ggerganov/whisper.cpp](https://huggingface.co/ggerganov/whisper.cpp/tree/main) adresinde.
- Ölçümler Apple Silicon'da Metal'le yapıldı. Başka donanımda da çalışır, yalnız süreler değişir.

## 1. Kayıt

```bash
node server.mjs
```

Chrome ya da Safari'de http://127.0.0.1:8766 adresini aç ve mikrofon izni ver. Space kaydı başlatır ve durdurur, oklar cümleler arasında gezdirir. Cümleleri okur gibi değil, birine sesli mesaj atar gibi söyle.

İlk açılışta `ornekler/ana.json` dosyası `veri/ana/sentences.json` olarak kopyalanır. Kayıtlar `veri/ana/recordings/` klasörüne 16 kHz mono WAV olarak düşer. Kopyadaki cümleleri kendi işine göre değiştirebilirsin: Jira kullanmıyorsan o cümleyi kendi aracınla yeniden yaz, `terms` listesini de ona göre güncelle. Önemli olan, referans metnin söylenenle aynı olması. Bir cümleyi farklı söylediysen yeniden kaydet ya da "Serbest konuşma" sekmesini kullan.

"Serbest konuşma" sekmesinde önce konuşur, sonra ne dediysen aynen yazarsın. Cümle `sentences.json` dosyasına `f01`, `f02` diye eklenir. En gerçekçi test verisi bu.

İkinci hazır set:

```bash
node server.mjs --set karisan
```

`--set` başka bir ad da alır. `ornekler/<ad>.json` varsa set ondan başlar. Yoksa `veri/<ad>/sentences.json` dosyasını elle yazarsın: `[{ "id": "x01", "text": "…", "terms": ["…"] }]`.

`veri/` klasörü git'e girmiyor. İçinde ses kayıtları, cümleler, sözlük ve sonuçlar var; hepsi kişisel.

## 2. Ölçüm

```bash
node run.mjs                # ana set
node run.mjs --set karisan
```

`models/` içindeki her model, bütün kayıtlardan şu ayarlarla geçer:

| Ad | Whisper'a giden istek |
| --- | --- |
| `tr` | Dil Türkçe, beam search (5), ipucu yok. Karşılaştırma noktası. |
| `app` | Fisli'nin isteğinin aynısı: dil Türkçe, sıcaklık 0, beam search (5); ipucu olarak sözlük, doğal cümleler ve örnek cümle. |
| `app+greedy` | Aynı ipucu, beam search olmadan. |

Motor adı `whisper <model> · <ayar>` biçiminde, örneğin `whisper large-v3-q5_0 · app`.

**Sözlük.** `app` ipucundaki terim listesi `veri/sozluk.json` dosyasından gelir: `["Slack", "Linear", "Figma"]` gibi bir JSON dizisi. Dosya yoksa uygulamanın varsayılan 14 terimi kullanılır. Fisli'nin Ayarlar penceresindeki sözlüğü bu dosyaya kopyalarsan ölçülen istek, uygulamanın senin makinende gönderdiği istekle aynı olur.

**İpucu.** whisper.cpp ipucunun yalnız son 223 jetonunu (token) tutuyor, fazlası baştan, yani sözlükten kesiliyor. Fisli bu yüzden ipucunu sözlüğün uzunluğuna göre kısaltıyor: Toplam 560 baytı geçmezse üç doğal cümle gider, 480 baytı geçmezse yalnız sonuncusu, daha uzunsa hiçbiri. Doğal cümleler sözlükteki terimleri Türkçe ekleriyle kullanıyor ("Slack'ten", "preview'ı", "push'ladım") ve Whisper'a İngilizce terimi kesme işaretiyle yazmayı gösteriyor. `run.mjs` aynı kuralı uyguluyor. `node run.mjs --prompts` her motorun ipucunu, bayt sayısını ve seçilen biçimi basar.

Uygulamanın isteği değişirse `run.mjs` içindeki "Fisli'nin isteği" bölümü de değişmeli. İkisi aynı kalmazsa ölçüm uygulamayı ölçmez.

**Önbellek.** Sonuçlar `veri/<set>/results/` altında, motor başına bir JSON dosyasında tutulur. Yeni kayıt eklenirse yalnız o kayıtlar çalışır. Sözlük ya da ipucu değişirse o motor bütün kayıtları yeniden çalıştırır.

Seçenekler:

- `--engines 'app$'` yalnız adı süzgece uyan motorları çalıştırır. Virgülle birden çok süzgeç alır. Sonda `$` olan yalnız onunla biten adları seçer: `app$` yazınca `app+greedy` dışarıda kalır.
- `--force` önbelleği yok sayar.
- `--report` motor çalıştırmadan tabloyu ve raporu yeniden yazar.
- `--diff "<A>" "<B>"` iki motoru cümle cümle karşılaştırır: terim isabeti ve WER, B'nin kaç cümlede daha iyi ya da kötü olduğu, kazanılan ve kaybedilen terimler, düzelen ve yeni çıkan yanlışlar. Adlar tam yazılır: `--diff "whisper large-v3-q5_0 · tr" "whisper large-v3-q5_0 · app"`. Çıktı `results/diff-….md` dosyasına da yazılır.
- `--prompts` hiçbir şey çalıştırmaz, Whisper'a gidecek ipuçlarını JSON satırları olarak basar.
- `--rec`, `--sentences` ve `--out` setin kayıt klasörünü, cümle dosyasını ve sonuç klasörünü tek tek değiştirir.

Başka bir bileşim için `run.mjs` içindeki `VARIANTS` listesine bir ad eklemek yeter. Örneğin `tr+greedy`, Whisper'ın hiç yardım almadığı hâli. Yeni bir çözme ayarı `OPTIONS` tablosuna bir satırdır.

Ayrıntılı rapor `veri/<set>/results/report.md` dosyasına yazılır: her cümle için her motorun çıktısı ve kaçırdığı terimler.

## Ölçütler

**İngilizce terim isabeti** asıl ölçüt. Her cümlenin `terms` listesindeki terim çıktıda İngilizce yazılışıyla geçiyor mu, ona bakılır. Türkçe ek serbest: "deploy'ladım" de geçer, "deployladım" da. "Diploy", "miting" ya da "toplantı" geçmez. İki harfli terimler (PR, Q4) tam eşleşmeli. Çıktı "back-end" gibi tireyle bölerse de geçer.

**WER** (kelime hata oranı): Çıktıyı referansa çevirmek için kaç kelime eklemek, silmek ya da değiştirmek gerektiği, referanstaki kelime sayısına bölünür. Büyük/küçük harf ve noktalama sayılmaz. Kesme işareti kelimeyi birleştirir, yani "PR'ı" ile "PRı" aynı. ı ile i aynı sayılır; ç, ş, ğ, ö ve ü ayrı harf.

**Süre** istek başına ortalamadır. **Hız**, kaydın süresinin işlem süresine oranı: "3× gerçek zaman" 3 saniyelik kaydın 1 saniyede yazıldığını söyler. İlk istek Metal'i ısıtmak için atılır, ölçüme girmez.

## Hazır setler

**ana** (`ornekler/ana.json`): 30 günlük iş cümlesi. Toplantı, kod, ürün ve girişim jargonu, araç adları (Slack, Figma, Jira…), İngilizce kalıplar ("by the way", "makes sense") ve birkaç cümlede küfür. Whisper küfrü yumuşatıyor mu, ona da bakılıyor.

**karisan** (`ornekler/karisan.json`): Whisper'ın karıştırdığı kelimeleri yakalamak için yazılmış 30 cümle. İçinde yapay zekâ ve geliştirici araçlarının adları (DeepSeek, Ollama, Xcode…), Türkçe kelimeye benzeyen İngilizceler (bug/bağ, launch/lunch, check/çek, call/kol), harf harf okunan kısaltmalar (PR, CLI, KPI, ASAP), ekli geliştirici terimleri, sürüm adları ve İngilizce dolgu sözleri var. Üç cümlede "cloud", "Google Cloud" ya da "iCloud" geçiyor, ikisinde yanında Türkçe "bulut" da var. Son üç cümle neredeyse tamamen Türkçe ve terim listeleri boş: "bağ", "kart", "kod", "bulut" gibi kelimeler İngilizceye kayıyor mu, ona WER'den bakılıyor.

Uygulamanın ipucundaki bazı kelimeler setlerde de geçiyor. Varsayılan sözlükten ana sette Slack, Notion, Figma, Jira, Vercel, AWS, Cursor, PagerDuty, Zoom ve Google Meet var; karisan setinde GitHub, Vercel, AWS, ChatGPT, Cursor ve Supabase, doğal cümlelerden de branch, push ve preview. Örnek cümledeki "meeting" iki sette de var. `app` bu terimlerde biraz iyimser çıkar.

## Sonuçlar

Ölçümler geliştiricinin kendi kayıtlarında yapıldı: ana setin 30 ve karisan setinin 30 cümlesi, tek konuşmacı, Apple M5. Yedi cümle bugünkü örneklerden farklı: Onlarda başka yapay zekâ aracı ve model adları geçiyor. Sözlük geliştiricinin 16 terimi: varsayılan 14 terim ve iki araç adı. Tek kişinin 60 kaydı olduğu için bir iki cümlelik fark gürültü sayılmalı.

| Ayar | ana: terim | ana: WER | karisan: terim | karisan: WER | Ort. süre (ana / karisan) |
| --- | ---: | ---: | ---: | ---: | ---: |
| large-v3 · `tr` | %75,8 | %27,0 | %71,4 | %19,2 | 0,8 / 1,0 sn |
| large-v3 · `app+greedy` | %81,1 | %19,8 | %80,2 | %14,6 | 1,0 / 1,0 sn |
| large-v3 · `app` | %82,1 | %19,4 | %78,6 | %14,0 | 0,9 / 1,2 sn |
| turbo · `tr` | %71,6 | %25,5 | %68,3 | %22,3 | 0,6 / 0,5 sn |
| turbo · `app` | %74,7 | %23,2 | %73,8 | %18,5 | 0,6 / 0,6 sn |

- **İpucu en büyük farkı yaratıyor.** large-v3'te ipucusuz `tr` ile `app` arasında terim isabeti ana sette 6, karisan setinde 7 puan arttı, WER iki sette de 5 puandan fazla düştü.
- **Doğal cümleler virgüllü listeden iyi.** Fisli'nin önceki isteği aynı sözlüğü yalnız liste ve örnek cümle olarak gönderiyordu. Beam search olmadan bu istek ana sette %78,9 terim ve %20,5 WER, karisan setinde %74,6 ve %19,2 aldı. Doğal cümleler eklenince (`app+greedy`) sonuç %81,1 / %19,8 ve %80,2 / %14,6 oldu. Farklı çıkan 17 karisan cümlesinin 13'ünde hata azaldı, hiçbirinde artmadı.
- **Beam search** WER'i iki sette de biraz düşürdü. Terim isabetinde ana sette 1 terim kazandırdı, karisan setinde 2 terim kaybettirdi. Fark birkaç cümlelik.
- **Doğal cümlelerde geçen ad, yalnız listede duran addan daha iyi tanınıyor.** Doğal cümlelerin önceki yazımında geliştiricinin sözlüğündeki iki yapay zekâ aracı adı da vardı. Bu adlar cümlelerden çıkıp yerlerine başka araçlar gelince, adların geçtiği 6 kayıtta isabet 4'ten 1'e indi: Whisper adı sesçe benzeyen bir İngilizce kelimeyle yazdı. Aynı iki ad listenin sonuna alınınca isabet 3'e çıktı. Bu altı kaydın dışında yeni cümleler eskisiyle aynı sonucu verdi; terim isabeti ve hata sayısı iki sette de değişmedi. Sözlükte en çok önemsenen adları listenin sonuna koymak bu kayıtlarda işe yaradı. Whisper bir adı hep aynı biçimde yanlış yazıyorsa Fisli'nin düzeltmeler listesi ("yanlış → doğru") de kullanılabilir.
- **Hızlı model** (turbo) large-v3'ten 1,5-2 kat hızlı, ama `app` ayarında terim isabeti 5-7 puan, WER 4 puan kadar kötü.
- **Dil modeliyle düzeltme denendi, bırakıldı.** Whisper çıktısını yerel bir dil modeline (Qwen3.5-4B, llama.cpp) düzelttirmek karisan setinde terim isabetini %80,2'den %84,1'e çıkardı. Ama neredeyse tamamen Türkçe olan kontrol cümlelerini bozdu: "sessiz moda" "silent moda" oldu, "gübre" "gbre" oldu. 4 cümle iyileşti, 4 cümle kötüleşti; üstüne yaklaşık 1 saniye gecikme ve 3 GB model geldi.
- Fisli internetsiz çalıştığı için bulut tabanlı konuşma tanıma servisleri düzenekte yok.
