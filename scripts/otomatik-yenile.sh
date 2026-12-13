#!/bin/bash
# iPad/iPhone uygulamasını kendiliğinden yeniler (ücretsiz Apple hesabında imza 7 günde dolar).
# Keeps the iPad/iPhone app signed: a free Apple ID signature runs out after 7 days.
#
#   scripts/otomatik-yenile.sh             kur · install
#   scripts/otomatik-yenile.sh --kaldir    kaldır · uninstall
#
# Her gün 04:00'te (Mac uykudaysa uyanınca) kabloyla takılı cihaza bakar; uygulama 5 günden
# eskiyse yeniden derleyip kurar ve açar. Kayıt: ~/Library/Logs/TetikDisplay/yenile.log
#
# Kaynak kodun bir kopyası ~/Library/Application Support/TetikDisplay/src altına alınır
# (macOS, arka plandaki işlerin Masaüstü/Belgeler klasörlerini okumasına izin vermez).
# Kodu güncelledikten sonra bu betiği yeniden çalıştırman yeterli.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LABEL=com.tetikdisplay.ipad-refresh
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
STATE="$HOME/Library/Application Support/TetikDisplay"
SRC="$STATE/src"
LOG="$HOME/Library/Logs/TetikDisplay/yenile.log"

if [[ "${1:-}" == "--kaldir" || "${1:-}" == "--uninstall" ]]; then
  launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
  rm -f "$PLIST"
  rm -rf "$SRC"
  echo "Otomatik yenileme kaldırıldı / Auto-refresh removed."
  exit 0
fi

mkdir -p "$STATE" "$(dirname "$LOG")" "$HOME/Library/LaunchAgents"
rsync -a --delete --exclude .git --exclude build --exclude .build --exclude xcuserdata \
  "$ROOT/" "$SRC/"

cat > "$PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array>
    <string>/bin/bash</string>
    <string>$SRC/scripts/kur.sh</string>
    <string>--ipad</string>
    <string>--if-expiring</string>
  </array>
  <key>StartCalendarInterval</key>
  <dict><key>Hour</key><integer>4</integer><key>Minute</key><integer>0</integer></dict>
  <key>RunAtLoad</key><true/>
  <key>ProcessType</key><string>Background</string>
  <key>StandardOutPath</key><string>$LOG</string>
  <key>StandardErrorPath</key><string>$LOG</string>
</dict>
</plist>
PLIST

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$PLIST"
echo "Otomatik yenileme kuruldu / Auto-refresh installed. Kayıt / log: $LOG"
