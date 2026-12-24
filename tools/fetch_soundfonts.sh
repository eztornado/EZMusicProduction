#!/bin/bash
# Descarga soundfonts opcionales redistribuibles a la carpeta de usuario de
# EZMusicProduction. Ambos funcionan sin libsndfile (SF2), imprescindible en
# la build universal/release (CADENCE_SF3=OFF).
#
#  - Upright Piano KW (FreePats, Kawai upright, CC0 1.0): 2 capas estéreo.
#  - GeneralUser GS v2.x (S. Christian Collins, GeneralUser GS License
#    v2.0): banco GM/GS completo; la licencia permite integrarlo y
#    redistribuirlo dentro de software.
#
# Uso: tools/fetch_soundfonts.sh [carpeta_destino]
set -euo pipefail

DEST="${1:-$HOME/Library/Application Support/EZMusicProduction/soundfonts}"
mkdir -p "$DEST"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

download() { # $1 = url, $2 = salida
  curl -fL --retry 3 --retry-delay 2 --max-time 300 -o "$2" "$1"
}

# Upright Piano KW — SF2 oficial de FreePats (7z con bsdtar/libarchive).
if [ ! -f "$DEST/UprightPianoKW-20220221.sf2" ]; then
  echo "Descargando Upright Piano KW (CC0)..."
  download "https://freepats.zenvoid.org/Piano/UprightPianoKW/UprightPianoKW-SF2-20220221.7z" \
    "$TMP/upright.7z"
  mkdir -p "$TMP/upright"
  bsdtar -xf "$TMP/upright.7z" -C "$TMP/upright"
  cp "$TMP/upright/UprightPianoKW-SF2-20220221/UprightPianoKW-20220221.sf2" "$DEST/"
  cp "$TMP/upright/UprightPianoKW-SF2-20220221/cc0.txt" \
    "$DEST/UprightPianoKW-CC0.txt" 2>/dev/null || true
else
  echo "Upright Piano KW ya está instalado."
fi

# GeneralUser GS — SF2 del repositorio del autor.
if [ ! -f "$DEST/GeneralUser GS.sf2" ]; then
  echo "Descargando GeneralUser GS..."
  download "https://raw.githubusercontent.com/mrbumpy409/GeneralUser-GS/main/GeneralUser-GS.sf2" \
    "$DEST/GeneralUser GS.sf2"
else
  echo "GeneralUser GS ya está instalado."
fi

echo "Soundfonts listos en: $DEST"
