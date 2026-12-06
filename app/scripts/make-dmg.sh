#!/usr/bin/env bash
# Derlenmiş uygulamadan dağıtılacak disk görüntüsünü yapar: build/Fisli-<sürüm>.dmg
# İçinde Fisli.app ve Applications kısayolu olur; kullanıcı simgeyi kısayolun üstüne sürükler.
# Önce scripts/build-app.sh çalışmış olmalı. Yalnız macOS'in kendi araçları (hdiutil) kullanılır.
#
# Kullanım: scripts/make-dmg.sh [uygulama.app] [çıktı klasörü]
#   varsayılanlar: build/Fisli.app ve build
#
# Not: Başka Mac'lerde sorunsuz açılması için uygulama Apple Developer ID ile imzalanıp
# notarize edilmeli (henüz kurulmadı). O zamana kadar ilk açılışta Gatekeeper uyarısı çıkar.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="${1:-$ROOT/build/Fisli.app}"
OUT_DIR="${2:-$ROOT/build}"
APP="${APP%/}"
PLIST="$APP/Contents/Info.plist"

if [[ ! -d "$APP" || ! -f "$PLIST" ]]; then
  echo "Uygulama bulunamadı: $APP (önce scripts/build-app.sh)" >&2
  exit 1
fi
EXECUTABLE="$(/usr/libexec/PlistBuddy -c "Print :CFBundleExecutable" "$PLIST" 2>/dev/null || true)"
if [[ -z "$EXECUTABLE" || ! -x "$APP/Contents/MacOS/$EXECUTABLE" ]]; then
  echo "Uygulama yarım görünüyor: Contents/MacOS/$EXECUTABLE yok (scripts/build-app.sh yeniden)" >&2
  exit 1
fi
VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$PLIST" 2>/dev/null || true)"
if [[ -z "$VERSION" ]]; then
  echo "Info.plist'te CFBundleShortVersionString yok: $PLIST" >&2
  exit 1
fi
if [[ ! -d "$APP/Contents/_CodeSignature" ]]; then
  echo "Uyarı: uygulama imzalı görünmüyor; başka Mac'lerde açılmayabilir" >&2
fi

mkdir -p "$OUT_DIR"
DMG="$(cd "$OUT_DIR" && pwd)/Fisli-$VERSION.dmg"
STAGING="$(mktemp -d "${TMPDIR:-/tmp}/fisli-dmg.XXXXXX")"
trap 'rm -rf "$STAGING"' EXIT

# ditto imzayı, izinleri ve sembolik bağları olduğu gibi korur
ditto "$APP" "$STAGING/$(basename "$APP")"
ln -s /Applications "$STAGING/Applications"

rm -f "$DMG"
hdiutil create -quiet -volname "Fisli" -srcfolder "$STAGING" -fs HFS+ -format UDZO \
  -imagekey zlib-level=9 "$DMG"
hdiutil verify -quiet "$DMG"
echo "Hazır: $DMG ($(du -h "$DMG" | cut -f1 | tr -d ' '))"
