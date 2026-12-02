#!/usr/bin/env bash
# Instala My Tube en el Simulador, activa la pantalla de CarPlay y guarda capturas.
# El Simulador no exige que Apple apruebe el permiso de CarPlay: basta con la firma local ("-").
set -uo pipefail
UDID="$1"
OUT="${2:-carplay-shots}"
APP="build/Sim/Build/Products/Debug-iphonesimulator/MyTube.app"
mkdir -p "$OUT"

echo "== Permisos embebidos en la app =="
codesign -d --entitlements - "$APP" 2>&1 | tee "$OUT/entitlements.txt"

xcrun simctl boot "$UDID" 2>/dev/null || true
xcrun simctl bootstatus "$UDID" -b
open -a Simulator --args -CurrentDeviceUDID "$UDID"
sleep 15
xcrun simctl install "$UDID" "$APP"
xcrun simctl launch "$UDID" com.mao2319.mytube || true
sleep 8
xcrun simctl io "$UDID" screenshot "$OUT/1-iphone.png" || true

echo "== Activando pantalla CarPlay (I/O → External Displays → CarPlay) =="
osascript <<'APPLESCRIPT' || echo "No se pudo activar CarPlay por menú"
tell application "Simulator" to activate
delay 2
tell application "System Events" to tell process "Simulator"
  set displaysMenu to menu 1 of menu item "External Displays" of menu "I/O" of menu bar 1
  set names to name of every menu item of displaysMenu
  log "Opciones: " & (names as text)
  click (first menu item of displaysMenu whose name contains "CarPlay")
end tell
APPLESCRIPT
sleep 20

xcrun simctl io "$UDID" screenshot --display=external "$OUT/2-carplay-home.png" \
  || echo "simctl no pudo capturar la pantalla externa"
screencapture -x "$OUT/3-escritorio-mac.png" || true
ls -la "$OUT"
