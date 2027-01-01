#!/bin/bash
# Saca las capturas del README en el simulador, con el modo demostración de la app (TBox/Demo.swift):
# biblioteca ficticia con contenido libre, sin cuenta ni red.
#
# Uso: tools/screenshots.sh <UDID del simulador> <ruta a TBox.app (compilación Debug)> <carpeta de salida>
# Quedan fuera, porque el simulador no las puede montar solo: el widget, la extensión de Safari y la Dynamic Island.
set -u
UDID=$1
APP=$2
OUT=$3
BID=io.github.maniac75.tbox
# La edición vigente de la bienvenida: pasándola como "ya vista", la app abre directo.
EDITION=$(sed -nE 's/.*version: "([^"]+)".*/\1/p' TBox/WhatsNew.swift | head -1)
[ -n "$EDITION" ] || { echo "No se encontró la edición de la bienvenida en TBox/WhatsNew.swift"; exit 1; }

mkdir -p "$OUT"
xcrun simctl boot "$UDID" 2>/dev/null || true
xcrun simctl bootstatus "$UDID" -b
xcrun simctl install "$UDID" "$APP"
xcrun simctl ui "$UDID" appearance dark
xcrun simctl status_bar "$UDID" override --time "9:41" --batteryState charged --batteryLevel 100 \
  --cellularMode active --cellularBars 4 --wifiBars 3 || true

FAIL=0
# shot <idioma> <región> <nombre> <bienvenida vista> [argumentos de arranque…]
shot() {
  lang=$1; region=$2; name=$3; seen=$4; shift 4
  xcrun simctl terminate "$UDID" "$BID" 2>/dev/null || true
  xcrun simctl launch "$UDID" "$BID" -demo 1 -welcome.seen "$seen" \
    -AppleLanguages "($lang)" -AppleLocale "$region" "$@" >/dev/null 2>&1 || { echo "FALLO al abrir $lang-$name"; FAIL=1; }
  sleep 7
  xcrun simctl io "$UDID" screenshot "$OUT/$lang-$name.png" >/dev/null 2>&1 || FAIL=1
  if xcrun simctl spawn "$UDID" launchctl list | grep -q "$BID"; then
    echo "ok $lang-$name"
  else
    echo "CERRADA $lang-$name"
    FAIL=1
  fi
}

for pair in "en en_US" "es es_CL"; do
  set -- $pair
  lang=$1; region=$2
  shot "$lang" "$region" library "$EDITION"
  shot "$lang" "$region" library-video "$EDITION" -library.type Video
  shot "$lang" "$region" multiselect "$EDITION" -demo.screen select
  shot "$lang" "$region" detail "$EDITION" -demo.screen detail
  shot "$lang" "$region" file-menu "$EDITION" -demo.screen file-menu
  shot "$lang" "$region" pick-files "$EDITION" -demo.screen pick
  shot "$lang" "$region" tags "$EDITION" -demo.screen tags
  shot "$lang" "$region" tag-list "$EDITION" -demo.screen tag-list
  shot "$lang" "$region" assistant "$EDITION" -demo.screen assistant
  shot "$lang" "$region" account "$EDITION" -demo.screen account
  shot "$lang" "$region" whats-new "0.1.0"
done
# Al final, porque dejan una actividad en la Dynamic Island.
shot en en_US downloads "$EDITION" -demo.screen downloads
shot es es_CL downloads "$EDITION" -demo.screen downloads
xcrun simctl terminate "$UDID" "$BID" 2>/dev/null || true

ls -la "$OUT"
exit $FAIL
