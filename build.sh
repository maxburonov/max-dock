#!/bin/zsh
# Max Dock 1.0 — Apple Silicon uchun .app va .dmg yig'ish
# Ishlatish:  ./build.sh            (versiya: .version)
#             ./build.sh 1.0.1      (yangi versiya)
set -e
setopt pipefail
cd "$(dirname "$0")"

VERSION="${1:-$(cat .version)}"
BUILD="$(date +%Y%m%d%H%M)"
APP="build/Max Dock.app"
TINYASR_REPO="https://github.com/dkaraush/tinyasr"
TINYASR_COMMIT="fcb04d3b46fde69a6f73461a75567f94d613f0f9"   # VoiceModels.commit bilan bir xil

IDENTITY="-"
if security find-identity -p codesigning 2>/dev/null | grep -q "Max Dock Dev"; then IDENTITY="Max Dock Dev"; fi

# ── tinyasr (Rust → statik kutubxona) ───────────────────────────────────────
LIB="Vendor/tinyasr/lib/libtinyasr.a"
STAMP="Vendor/tinyasr/lib/.commit"
if [ ! -f "$LIB" ] || [ "$(cat "$STAMP" 2>/dev/null)" != "$TINYASR_COMMIT" ]; then
  if ! command -v cargo >/dev/null 2>&1 && [ -x "$HOME/.cargo/bin/cargo" ]; then export PATH="$HOME/.cargo/bin:$PATH"; fi
  if ! command -v cargo >/dev/null 2>&1; then
    echo "❌ Rust (cargo) topilmadi — Max Ovoz uchun kerak. O'rnatish:"
    echo "   curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y"
    exit 1
  fi
  echo "▶ tinyasr yig'ilmoqda (${TINYASR_COMMIT:0:12})…"
  SRC="Vendor/tinyasr/src"
  if [ ! -d "$SRC/.git" ]; then
    rm -rf "$SRC"; mkdir -p "$SRC"
    git -C "$SRC" init -q
    git -C "$SRC" remote add origin "$TINYASR_REPO"
    # Faqat kod: modellar papkasi (1.3 GB) yuklanmaydi
    git -C "$SRC" sparse-checkout set --no-cone src include Cargo.toml README.md LICENSE
  fi
  git -C "$SRC" fetch -q --depth 1 --filter=blob:none origin "$TINYASR_COMMIT"
  git -C "$SRC" checkout -q FETCH_HEAD
  (cd "$SRC" && cargo build --release --features c-api --target aarch64-apple-darwin 2>&1 | grep -v "^warning: " || true)
  OUT="$SRC/target/aarch64-apple-darwin/release/libtinyasr.a"
  [ -f "$OUT" ] || { echo "❌ libtinyasr.a yig'ilmadi"; exit 1; }
  mkdir -p Vendor/tinyasr/lib
  cp "$OUT" "$LIB"
  cp "$SRC/include/tinyasr.h" Sources/CTinyASR/include/tinyasr.h
  echo "$TINYASR_COMMIT" > "$STAMP"
fi

# ── Swift ───────────────────────────────────────────────────────────────────
echo "▶ Kompilyatsiya (arm64, release)…"
swift build -c release --arch arm64
BIN="$(swift build -c release --arch arm64 --show-bin-path)/MaxDock"

echo "▶ .app paketi…"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/MaxDock"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" Resources/Info.plist > "$APP/Contents/Info.plist"

echo "▶ Ikonka…"
ICONSET="build/AppIcon.iconset"
rm -rf "$ICONSET"; mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
  sips -z $s $s Resources/AppIcon.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  d=$((s*2))
  sips -z $d $d Resources/AppIcon.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$APP/Contents/Resources/Templates"; cp -R Resources/Templates "$APP/Contents/Resources/Templates"

echo "▶ Max Finder yorlig'i…"
FL="$APP/Contents/Resources/Max Finder.app"
rm -rf "$FL"; mkdir -p "$FL/Contents/MacOS" "$FL/Contents/Resources"
swiftc -O -target arm64-apple-macos13.0 Resources/FinderLauncher/main.swift -o "$FL/Contents/MacOS/MaxFinder"
sed -e "s/__VERSION__/$VERSION/g" Resources/FinderLauncher/Info.plist > "$FL/Contents/Info.plist"
FSET="build/Finder.iconset"
rm -rf "$FSET"; mkdir -p "$FSET"
for s in 16 32 128 256 512; do
  sips -z $s $s Resources/FinderIcon.png --out "$FSET/icon_${s}x${s}.png" >/dev/null
  d=$((s*2))
  sips -z $d $d Resources/FinderIcon.png --out "$FSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$FSET" -o "$FL/Contents/Resources/AppIcon.icns"
rm -rf "$FSET"

strip -x "$APP/Contents/MacOS/MaxDock" || true
echo "▶ Imzolash ($IDENTITY)…"
if [ "$IDENTITY" = "-" ]; then
  # Barqaror "designated requirement" — ruxsatlar (Accessibility, Mikrofon) versiyalar orasida saqlanadi
  codesign --force --sign - -r '=designated => identifier "uz.max.finder"' "$FL"
  codesign --force --sign - -r '=designated => identifier "uz.max.dock"' "$APP"
else
  codesign --force --sign "$IDENTITY" "$FL"
  codesign --force --deep --sign "$IDENTITY" "$APP"
fi
codesign --verify --deep --strict "$APP"

echo "▶ DMG…"
DMG="build/MaxDock-$VERSION.dmg"
rm -f "$DMG"
STAGE="build/dmg"
rm -rf "$STAGE"; mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "Max Dock" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
rm -rf "$STAGE" "$ICONSET"

echo "✅ Tayyor: $APP"
echo "✅ DMG:    $DMG"
