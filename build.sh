#!/bin/zsh
# Max Dock — Apple Silicon uchun .app va .dmg yig'ish
# Ishlatish:  ./build.sh            (versiya: 0.1.2)
#             ./build.sh 0.1.3      (yangi versiya)
set -e
setopt pipefail
cd "$(dirname "$0")"

VERSION="${1:-$(cat .version)}"
BUILD="$(date +%Y%m%d%H%M)"
APP="build/Max Dock.app"

# "Max Dock Dev" sertifikati bo'lsa — barqaror imzo (ruxsatlar har build'da yo'qolmaydi)
IDENTITY="-"
if security find-identity -p codesigning 2>/dev/null | grep -q "Max Dock Dev"; then IDENTITY="Max Dock Dev"; fi
if [ -n "$MAC_CERT_P12" ] && [ "$IDENTITY" = "-" ]; then
  echo "❌ MAC_CERT_P12 bor, lekin «Max Dock Dev» sertifikati topilmadi"; exit 1
fi

# Butunlik tekshiruvi: dastur faqat shu sertifikat bilan imzolangan bo'lsa ishlaydi
SHIELD="Sources/MaxDock/Core/Shield.swift"
mkdir -p build; cp "$SHIELD" build/shield.bak
trap 'mv -f build/shield.bak "$SHIELD" 2>/dev/null || true' EXIT
if [ "$IDENTITY" != "-" ]; then
  PEM="$(security find-certificate -c "Max Dock Dev" -p)"
  [ -n "$PEM" ] || { echo "❌ Sertifikat o'qilmadi"; exit 1; }
  CERT_HASH="$(printf '%s\n' "$PEM" | openssl x509 -outform der | shasum -a 256 | cut -d' ' -f1)"
  [ ${#CERT_HASH} -eq 64 ] || { echo "❌ Sertifikat xeshi olinmadi"; exit 1; }
  sed -i '' "s/__MAX_CERT_SHA256__/$CERT_HASH/" "$SHIELD"
  echo "▶ Butunlik tekshiruvi yoqildi (${CERT_HASH:0:12}…)"
fi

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
  # Sertifikatsiz (oddiy) imzoda macOS ruxsatlarni (Accessibility, Screen Recording) kod xeshi bo'yicha eslab qoladi,
  # xesh esa har versiyada o'zgaradi — shuning uchun yangilanganda ruxsat qayta so'raladi.
  # Barqaror "designated requirement" (faqat identifikator) berilsa, ruxsat versiyalar orasida saqlanadi.
  codesign --force --sign - -r '=designated => identifier "uz.max.finder"' "$FL"
  codesign --force --sign - -r '=designated => identifier "uz.max.dock"' "$APP"
  DR_OUT="$(codesign -d -r- "$APP" 2>&1)"
  [[ "$DR_OUT" == *'identifier "uz.max.dock"'* ]] || { echo "❌ Barqaror imzo talabi o'rnatilmadi"; exit 1; }
else
  codesign --force --sign "$IDENTITY" "$FL"
  codesign --force --deep --sign "$IDENTITY" "$APP"
fi
codesign --verify --deep --strict "$APP"
if [ "$IDENTITY" != "-" ]; then
  rm -f build/leaf0 build/leaf1 build/leaf2 build/leaf3
  (cd build && codesign -d --extract-certificates=leaf "../$APP" 2>/dev/null)
  SIGNED="$(shasum -a 256 build/leaf0 | cut -d' ' -f1)"
  [ "$SIGNED" = "$CERT_HASH" ] || { echo "❌ Imzo sertifikati mos kelmadi"; exit 1; }
  rm -f build/leaf0 build/leaf1 build/leaf2 build/leaf3
fi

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
echo "Ishga tushirish: open \"$APP\""
