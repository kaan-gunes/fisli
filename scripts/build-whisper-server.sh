#!/usr/bin/env bash
# whisper.cpp'nin whisper-server'ını derler ve depo kökündeki bin/whisper-server'a koyar.
# app/scripts/build-app.sh bu dosyayı Fisli.app'in içine alır.
#
# Apple Silicon (arm64) için: Metal açık ve Metal kodu dosyanın içine gömülü, kütüphaneler statik
# bağlı; yanında başka dosya istemiyor.
#
# Kullanım: scripts/build-whisper-server.sh
#   WHISPER_CPP_DIR: whisper.cpp kaynağının indirileceği klasör
#                    (varsayılan ~/Library/Caches/fisli-build/whisper.cpp-<sürüm>)
set -euo pipefail

VERSION="v1.9.5"
REPO_URL="https://github.com/ggml-org/whisper.cpp.git"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="${WHISPER_CPP_DIR:-$HOME/Library/Caches/fisli-build/whisper.cpp-$VERSION}"
BUILD="$SRC/build"
OUT="$ROOT/bin/whisper-server"

# Gerekenler. macOS'te /usr/bin/git, Command Line Tools yokken de var ama kurulum penceresi
# açar; bu yüzden önce Command Line Tools'a bakılır.
missing=0
if ! xcode-select -p >/dev/null 2>&1; then
  echo "Xcode Command Line Tools yok (git ve derleyici bununla gelir). Kurmak için:" >&2
  echo "  xcode-select --install" >&2
  missing=1
elif ! git --version >/dev/null 2>&1; then
  echo "git çalışmıyor. Xcode Command Line Tools'u yeniden kur: xcode-select --install" >&2
  missing=1
fi
if ! command -v cmake >/dev/null 2>&1; then
  echo "cmake yok. Homebrew ile: brew install cmake" >&2
  echo "  ya da https://cmake.org/download/ adresinden indirip kur." >&2
  missing=1
fi
if [[ $missing != 0 ]]; then
  exit 1
fi
if [[ "$(uname -m)" != arm64 ]]; then
  echo "Uyarı: bu Mac arm64 değil; çıkan dosya yalnız Apple Silicon'da çalışır." >&2
fi

# Kaynak: istenen sürüm etiketi, yalnız son durum (--depth 1). Yarım kalmış klonu baştan alır.
if [[ ! -f "$SRC/CMakeLists.txt" ]]; then
  rm -rf "$SRC"
  mkdir -p "$(dirname "$SRC")"
  git clone --depth 1 --branch "$VERSION" "$REPO_URL" "$SRC"
fi
HEAD_TAG="$(git -C "$SRC" describe --tags --exact-match 2>/dev/null || true)"
if [[ "$HEAD_TAG" != "$VERSION" ]]; then
  echo "$SRC klasörü $VERSION değil (${HEAD_TAG:-etiketsiz}). Klasörü silip yeniden çalıştır." >&2
  exit 1
fi

cmake -S "$SRC" -B "$BUILD" \
  -DWHISPER_BUILD_TESTS=OFF \
  -DWHISPER_BUILD_EXAMPLES=ON \
  -DWHISPER_BUILD_SERVER=ON \
  -DCMAKE_BUILD_TYPE=Release \
  -DGGML_NATIVE=OFF \
  -DGGML_OPENMP=OFF \
  -DBUILD_SHARED_LIBS=OFF \
  -DGGML_METAL=ON \
  -DGGML_METAL_EMBED_LIBRARY=ON \
  -DCMAKE_OSX_ARCHITECTURES=arm64 \
  -DCMAKE_OSX_DEPLOYMENT_TARGET=11.0
cmake --build "$BUILD" --config Release --target whisper-server -j "$(sysctl -n hw.ncpu)"

mkdir -p "$ROOT/bin"
cp "$BUILD/bin/whisper-server" "$OUT"
echo "Hazır: $OUT ($(lipo -archs "$OUT" 2>/dev/null || echo "?"))"
