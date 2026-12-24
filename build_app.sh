#!/bin/bash
# EZMusicProduction build script: engine + Flutter + package
set -e
cd "$(dirname "$0")"

# The brew Flutter (3.47+) needs macOS 14; this Mac runs 13 — pin the SDK.
# The pod wrapper runs CocoaPods with Homebrew's portable ruby (brew install
# hung on this network; the gem install needed the stdckdint shim — done).
FLUTTER_BIN="${FLUTTER_BIN:-$HOME/development/flutter-3.29.3/bin}"
export PATH="$FLUTTER_BIN:$HOME/.local/bin:$PATH"

BUILD_DIR="${CADENCE_BUILD_DIR:-build}"
if [ "${UNIVERSAL:-0}" = "1" ]; then
  BUILD_DIR="build-universal"
  echo "=== 0/3 Configure universal engine (arm64 + x86_64) ==="
  # Static FluidSynth and no libsndfile: the engine is self-contained and
  # runs on both Apple Silicon and Intel without Homebrew dependencies.
  # SF3 SoundFonts are not available in this build (SF2 is).
  cmake -S . -B "$BUILD_DIR" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_OSX_ARCHITECTURES="x86_64;arm64" \
    -DCMAKE_OSX_DEPLOYMENT_TARGET=12.0 \
    -DBUILD_SHARED_LIBS=OFF \
    -DCADENCE_SF3=OFF
fi

echo "=== 1/3 Engine (C++/JUCE) ==="
if [ "${UNIVERSAL:-0}" = "1" ]; then
  # Release only needs the shared engine. Building the universal CLI too
  # doubles the JUCE compile time for a test harness that users never run.
  cmake --build "$BUILD_DIR" --target cadence_engine_shared -j $(sysctl -n hw.ncpu)
else
  cmake --build "$BUILD_DIR" -j $(sysctl -n hw.ncpu)
fi

echo "=== 2/3 Flutter (UI) ==="
cd ui
# Versionado dinámico estilo Ubuntu: YY.MM.DD.N (N = build del día).
VER_DATE=$(date +%y.%m.%d)
COUNTER_FILE=".build_version_count"
LAST_DATE_FILE=".build_version_date"
LAST_DATE=$(cat "$LAST_DATE_FILE" 2>/dev/null || echo "")
if [ "$LAST_DATE" = "$VER_DATE" ]; then
  N=$(( $(cat "$COUNTER_FILE" 2>/dev/null || echo 0) + 1 ))
else
  N=1
fi
echo "$VER_DATE" > "$LAST_DATE_FILE"
echo "$N" > "$COUNTER_FILE"
VERSION="$VER_DATE.$N"
mkdir -p lib/generated
cat > lib/generated/version.dart <<EOF
// GENERADO por build_app.sh — no editar a mano.
const String kAppVersion = '$VERSION';
EOF
echo "versión: $VERSION"
# The engine dylib copied in after the previous build breaks Xcode's
# codesign ("subcomponent not signed") — remove it first so flutter build
# signs a clean bundle.
APP=build/macos/Build/Products/Release/EZMusicProduction.app
rm -f "$APP/Contents/MacOS/libcadence_engine.dylib"
flutter build macos --release
# pubspec stays at 1.0.0+1 for local development; the release bundle must
# report the generated release version (About, Finder, crash reports).
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" \
  "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $VERSION" \
  "$APP/Contents/Info.plist"

echo "=== 3/3 Package (copy engine dylib into app bundles) ==="
# Copying the dylib AFTER flutter signed the bundle breaks the seal, so the
# bundle must be re-signed. Order matters: the dylib FIRST (re-signing the app
# with an unsigned subcomponent fails with "code object is not signed at all").
# This used to be a silent `|| true`, which left the app with a broken seal
# ("a sealed resource is missing or invalid") on every build.
sign_bundle() { # $1 = ruta del .app
  echo "firmando $1"
  codesign --force --sign - "$1/Contents/MacOS/libcadence_engine.dylib"
  codesign --force --sign - "$1"
  codesign -v "$1"
}
APP=build/macos/Build/Products/Release/EZMusicProduction.app
cp "../$BUILD_DIR/engine/libcadence_engine.dylib" "$APP/Contents/MacOS/"
# SF2 redistribuibles empaquetados (la build universal no puede cargar SF3):
# piano Upright KW (CC0) y GM GeneralUser GS. Se cachean en la carpeta de
# usuario; si no hay red se reutiliza lo ya descargado.
SF_CACHE="${EZ_SOUNDFONTS_CACHE:-$HOME/Library/Application Support/EZMusicProduction/soundfonts}"
../tools/fetch_soundfonts.sh "$SF_CACHE" || echo "aviso: soundfonts no descargados"
SF_DEST="$APP/Contents/Resources/soundfonts"
mkdir -p "$SF_DEST"
for f in "GeneralUser GS.sf2" "UprightPianoKW-20220221.sf2" "UprightPianoKW.sf2"; do
  if [ -f "$SF_CACHE/$f" ]; then cp "$SF_CACHE/$f" "$SF_DEST/"; fi
done
sign_bundle "$APP"
# The Debug bundle (left over from `flutter run` sessions) must not keep a
# stale engine: launching it would silently run old code.
DEBUG_APP=build/macos/Build/Products/Debug/EZMusicProduction.app
if [ -d "$DEBUG_APP" ]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" \
    "$DEBUG_APP/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $VERSION" \
    "$DEBUG_APP/Contents/Info.plist"
  cp "../$BUILD_DIR/engine/libcadence_engine.dylib" "$DEBUG_APP/Contents/MacOS/"
  sign_bundle "$DEBUG_APP"
fi

echo "=== Done ==="
echo "App: $(pwd)/$APP"
echo "Abrir: open $APP"
