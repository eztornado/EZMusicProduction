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
cleanup() {
  rm -rf "$TMP"
  rm -f "$DEST/.UprightPianoKW-20220221.sf2.tmp" \
    "$DEST/.GeneralUser-GS.sf2.tmp"
}
trap cleanup EXIT

download() { # $1 = url, $2 = salida
  curl -fL --retry 3 --retry-delay 2 --max-time 300 -o "$2" "$1"
}

file_size() { wc -c < "$1" | tr -d '[:space:]'; }

valid_sf2() { # $1 = fichero, $2 = tamaño mínimo en bytes
  [ -f "$1" ] || return 1
  local size
  size="$(file_size "$1")"
  [ "${size:-0}" -ge "$2" ]
}

# Upright Piano KW — SF2 oficial de FreePats (7z con bsdtar/libarchive).
if ! valid_sf2 "$DEST/UprightPianoKW-20220221.sf2" 10000000; then
  rm -f "$DEST/UprightPianoKW-20220221.sf2"
  echo "Descargando Upright Piano KW (CC0)..."
  download "https://freepats.zenvoid.org/Piano/UprightPianoKW/UprightPianoKW-SF2-20220221.7z" \
    "$TMP/upright.7z"
  mkdir -p "$TMP/upright"
  bsdtar -xf "$TMP/upright.7z" -C "$TMP/upright"
  SF2="$TMP/upright/UprightPianoKW-SF2-20220221/UprightPianoKW-20220221.sf2"
  if ! valid_sf2 "$SF2" 10000000; then
    echo "Error: Upright Piano KW incompleto o inválido" >&2
    exit 1
  fi
  cp "$SF2" "$DEST/.UprightPianoKW-20220221.sf2.tmp"
  mv -f "$DEST/.UprightPianoKW-20220221.sf2.tmp" \
    "$DEST/UprightPianoKW-20220221.sf2"
  cp "$TMP/upright/UprightPianoKW-SF2-20220221/cc0.txt" \
    "$DEST/UprightPianoKW-CC0.txt" 2>/dev/null || true
else
  echo "Upright Piano KW ya está instalado."
fi

# GeneralUser GS — SF2 del repositorio del autor.
if ! valid_sf2 "$DEST/GeneralUser GS.sf2" 10000000; then
  rm -f "$DEST/GeneralUser GS.sf2"
  echo "Descargando GeneralUser GS..."
  download "https://raw.githubusercontent.com/mrbumpy409/GeneralUser-GS/main/GeneralUser-GS.sf2" \
    "$TMP/GeneralUser GS.sf2"
  if ! valid_sf2 "$TMP/GeneralUser GS.sf2" 10000000; then
    echo "Error: descarga de GeneralUser GS incompleta o inválida" >&2
    exit 1
  fi
  cp "$TMP/GeneralUser GS.sf2" "$DEST/.GeneralUser-GS.sf2.tmp"
  mv -f "$DEST/.GeneralUser-GS.sf2.tmp" "$DEST/GeneralUser GS.sf2"
else
  echo "GeneralUser GS ya está instalado."
fi

echo "Soundfonts listos en: $DEST"
