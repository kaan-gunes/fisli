#!/usr/bin/env bash
# Fisli.app'i derler: build/Fisli.app
# whisper-server'ı uygulamanın içine koyar; WHISPER_SERVER ile başka bir yol verilebilir.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
SERVER="${WHISPER_SERVER:-$ROOT/../bin/whisper-server}"
APP="$ROOT/build/Fisli.app"

if [[ ! -f "$SERVER" ]]; then
  echo "whisper-server bulunamadı: $SERVER" >&2
  echo "(önce depo kökünde scripts/build-whisper-server.sh ya da WHISPER_SERVER=<yol>)" >&2
  exit 1
fi

# FISLI_APP_BUNDLE: depodaki bin/whisper-server yedeği derlenmez, uygulamaya derleyen makinenin
# yolu girmez (bkz. Config.fallbackServerPath). Düz `swift build` çıktısı yedeği kullanmaya devam eder.
swift build -c release -Xswiftc -DFISLI_APP_BUNDLE \
  -Xlinker -rpath -Xlinker '@executable_path/../Frameworks'
BUILD_PRODUCTS="$(swift build -c release --show-bin-path)"
TRANSCRIBE_ARTIFACT="$(find .build/artifacts -type d -name TranscribeCpp.xcframework -print -quit)"
if [[ ! -d "$BUILD_PRODUCTS/CTranscribe.framework" || -z "$TRANSCRIBE_ARTIFACT" ]]; then
  echo "CTranscribe derleme çıktısında bulunamadı." >&2
  exit 1
fi

# Çalışan Fisli'yi kapat: paket altından silinirse macOS izinleri tanımaz
WAS_RUNNING=0
if pgrep -x Fisli >/dev/null; then
  WAS_RUNNING=1
  osascript -e 'tell application id "app.fisli.dictation" to quit' >/dev/null 2>&1 || true
  # En çok ~5 sn bekle, kapanmazsa zorla kapat
  for _ in {1..25}; do pgrep -x Fisli >/dev/null || break; sleep 0.2; done
  if pgrep -x Fisli >/dev/null; then
    echo "Uyarı: Fisli kendiliğinden kapanmadı, zorla kapatılıyor"
    pkill -x Fisli || true
    for _ in {1..10}; do pgrep -x Fisli >/dev/null || break; sleep 0.2; done
  fi
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BUILD_PRODUCTS/Fisli" "$APP/Contents/MacOS/Fisli"
ditto "$BUILD_PRODUCTS/CTranscribe.framework" "$APP/Contents/Frameworks/CTranscribe.framework"
mkdir -p "$APP/Contents/Resources/TranscribeLicenses"
cp "$TRANSCRIBE_ARTIFACT"/LICENSE* "$APP/Contents/Resources/TranscribeLicenses/"
# Hata ayıklama kayıtları derleyen makinedeki kaynak ve .o yollarını taşır; uygulamaya girmesin.
# Bağlayıcının imzası önce kaldırılır (yoksa strip uyarı verir), imza aşağıda yeniden atılır.
codesign --remove-signature "$APP/Contents/MacOS/Fisli"
strip -S "$APP/Contents/MacOS/Fisli"
cp "$SERVER" "$APP/Contents/Resources/whisper-server"
cp Resources/Info.plist "$APP/Contents/Info.plist"
# Simge: scripts/make-icon.swift ile üretilir (landing/assets/icon.svg ile aynı işaret)
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# İmza: anahtar zincirinde "Fisli Yerel Imza" varsa onunla (izinler derlemeler arasında korunur),
# yoksa yerel ad-hoc imza (her derlemede Erişilebilirlik izni yeniden verilmeli).
# Başkalarına dağıtmak için Apple Developer ID ile imzalanıp notarize edilmeli.
SIGN_ID="${FISLI_SIGN_ID:-Fisli Yerel Imza}"
if security find-identity -p codesigning | grep -q "\"$SIGN_ID\""; then
  SIGN="$SIGN_ID"
else
  SIGN="-"
  echo "Uyarı: \"$SIGN_ID\" bulunamadı, ad-hoc imzalanıyor"
fi
codesign --force --sign "$SIGN" "$APP/Contents/Resources/whisper-server"
codesign --force --sign "$SIGN" "$APP/Contents/Frameworks/CTranscribe.framework"
codesign --force --sign "$SIGN" --identifier app.fisli.dictation "$APP"
codesign --verify --deep "$APP"
echo "Hazır: $APP"

# Önceden açıksa ya da FISLI_OPEN=1 ise yeniden aç; FISLI_NO_OPEN=1 ise açma
if [[ "${FISLI_NO_OPEN:-}" == 1 ]]; then
  if [[ $WAS_RUNNING == 1 ]]; then echo "Fisli kapatıldı, açılmadı (FISLI_NO_OPEN=1)"; fi
elif [[ $WAS_RUNNING == 1 ]]; then
  open "$APP"
  echo "Fisli kapatılıp yeniden açıldı"
elif [[ "${FISLI_OPEN:-}" == 1 ]]; then
  open "$APP"
  echo "Fisli açıldı"
fi
