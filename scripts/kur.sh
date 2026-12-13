#!/bin/bash
# Tetik Display'i kaynaktan tek komutla derleyip kurar.
# Builds and installs Tetik Display from source with one command.
#
#   scripts/kur.sh            Mac uygulaması + kabloyla takılı iPad/iPhone'lar · Mac app + every cabled iPad/iPhone
#   scripts/kur.sh --mac      sadece Mac · Mac only
#   scripts/kur.sh --ipad     sadece iPad/iPhone · devices only
#   scripts/kur.sh --ipad --if-expiring
#                             cihaz uygulamasını sadece süresi dolmak üzereyse yenile
#                             (ücretsiz Apple hesabında imza 7 gün geçerli) · refresh only when the
#                             7-day free-account signature is about to run out
#
# Gerekenler · Needs: Xcode, Xcode → Settings → Accounts'ta Apple ID'n.
# Takım kimliği anahtarlıktaki "Apple Development" sertifikasından bulunur; TEAM=XXXXXXXXXX ile değiştirebilirsin.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
STATE="$HOME/Library/Application Support/TetikDisplay"
BUILD="$HOME/Library/Caches/TetikDisplay/build"
LOGDIR="$HOME/Library/Logs/TetikDisplay"
REFRESH_DAYS="${REFRESH_DAYS:-5}"   # imza 7 gün; 2 gün pay bırak

DO_MAC=1 DO_DEV=1 IF_EXPIRING=0
for arg in "$@"; do
  case "$arg" in
    --mac) DO_MAC=1 DO_DEV=0 ;;
    --ipad) DO_MAC=0 DO_DEV=1 ;;
    --if-expiring) IF_EXPIRING=1 ;;
    -h|--help) sed -n '2,16p' "$0"; exit 0 ;;
    *) echo "Bilinmeyen seçenek / unknown option: $arg" >&2; exit 2 ;;
  esac
done

mkdir -p "$STATE" "$BUILD" "$LOGDIR"
log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*"; }

# Komut satırı araçları seçiliyse Xcode'u kullan.
if [[ -z "${DEVELOPER_DIR:-}" ]] && ! xcrun --find xcodebuild >/dev/null 2>&1; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
if [[ -z "${DEVELOPER_DIR:-}" ]] && [[ "$(xcode-select -p 2>/dev/null)" == /Library/Developer/CommandLineTools* ]]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

# Takım kimliği: "Apple Development" sertifikasının OU alanı.
if [[ -z "${TEAM:-}" ]]; then
  TEAM="$(security find-certificate -a -c "Apple Development" -p 2>/dev/null \
    | openssl x509 -noout -subject 2>/dev/null | sed -n 's/.*OU *= *\([A-Z0-9]\{10\}\).*/\1/p' | head -1)"
fi
if [[ -z "$TEAM" ]]; then
  echo "Apple Development sertifikası bulunamadı. Xcode → Settings → Accounts'a Apple ID'ni ekle," >&2
  echo "ya da TEAM=XXXXXXXXXX scripts/kur.sh ile çalıştır." >&2
  exit 1
fi
IDENTITY="$(security find-identity -v -p codesigning | sed -n 's/.*"\(Apple Development: .*\)"/\1/p' | head -1)"

# MARK: - Mac

install_mac() {
  log "Mac uygulaması derleniyor (takım $TEAM)..."
  xcodebuild -project "$ROOT/TetikDisplay.xcodeproj" -scheme TetikDisplay -configuration Release \
    -derivedDataPath "$BUILD/mac" DEVELOPMENT_TEAM="$TEAM" -allowProvisioningUpdates -quiet build
  local app="$BUILD/mac/Build/Products/Release/TetikDisplay.app"

  # Ses sürücüsünü uygulamanın içine koy: menüdeki "Kur" düğmesi buradan kurar.
  log "Ses sürücüsü derleniyor..."
  "$ROOT/AudioDriver/build.sh" >/dev/null
  rm -rf "$app/Contents/Resources/TetikAudio.driver"
  cp -R "$ROOT/AudioDriver/build/TetikAudio.driver" "$app/Contents/Resources/"
  codesign --force --sign "${IDENTITY:-$TEAM}" --options runtime \
    --preserve-metadata=entitlements,flags "$app"

  log "Uygulamalar klasörüne kuruluyor..."
  pkill -x TetikDisplay 2>/dev/null && sleep 1 || true
  rm -rf /Applications/TetikDisplay.app
  ditto "$app" /Applications/TetikDisplay.app
  xattr -dr com.apple.quarantine /Applications/TetikDisplay.app 2>/dev/null || true
  open /Applications/TetikDisplay.app
  log "Mac hazır: /Applications/TetikDisplay.app açıldı."
}

# MARK: - iPad / iPhone

# Şu an kabloyla takılı, eşleşmiş gerçek iPad/iPhone'lar (UDID).
connected_devices() {
  local json
  json="$(mktemp)"
  xcrun devicectl list devices --json-output "$json" >/dev/null 2>&1 || { rm -f "$json"; return 0; }
  /usr/bin/python3 - "$json" <<'PY'
import json, sys
data = json.load(open(sys.argv[1]))
for d in data.get("result", {}).get("devices", []):
    hw = d.get("hardwareProperties", {})
    conn = d.get("connectionProperties", {})
    if hw.get("reality") != "physical": continue
    if hw.get("platform") not in ("iOS", "iPadOS"): continue
    if conn.get("pairingState") != "paired": continue
    if conn.get("transportType") != "wired": continue   # sadece kabloyla takılı olanlar
    print(hw.get("udid", ""))
PY
  rm -f "$json"
}

device_app_built=""
build_device_app() {
  [[ -n "$device_app_built" ]] && return 0
  local udid="$1"
  log "iPad/iPhone uygulaması derleniyor..."
  xcodebuild -project "$ROOT/TetikDisplayPad/TetikDisplayPad.xcodeproj" -scheme TetikDisplayPad \
    -configuration Release -destination "id=$udid" -derivedDataPath "$BUILD/pad" \
    DEVELOPMENT_TEAM="$TEAM" -allowProvisioningUpdates -quiet build
  device_app_built="$BUILD/pad/Build/Products/Release-iphoneos/TetikDisplayPad.app"
}

install_devices() {
  local devices udid stamp age
  devices="$(connected_devices)"
  if [[ -z "$devices" ]]; then
    log "Bağlı iPad/iPhone yok, atlandı."
    return 0
  fi
  for udid in $devices; do
    stamp="$STATE/installed-$udid"
    if [[ $IF_EXPIRING == 1 && -f "$stamp" ]]; then
      age=$(( ( $(date +%s) - $(stat -f %m "$stamp") ) / 86400 ))
      if (( age < REFRESH_DAYS )); then
        log "$udid: $age gün önce kuruldu, yenilemeye gerek yok."
        continue
      fi
    fi
    build_device_app "$udid"
    log "$udid: kuruluyor..."
    xcrun devicectl device install app --device "$udid" "$device_app_built" >/dev/null
    touch "$stamp"
    # Kurulum uygulamayı kapatır; ekran kopmasın diye hemen yeniden aç (cihaz kilitliyse açılamaz).
    if xcrun devicectl device process launch --device "$udid" \
        "com.tetikdisplay.ipad.$TEAM" >/dev/null 2>&1; then
      log "$udid: kuruldu ve açıldı."
    else
      log "$udid: kuruldu. Açılmadıysa cihazın kilidini aç ve Tetik Display'e dokun."
      log "  (İlk kurulumda: Ayarlar → Genel → VPN ve Cihaz Yönetimi → geliştirici profiline Güven.)"
    fi
  done
}

[[ $DO_MAC == 1 ]] && install_mac
[[ $DO_DEV == 1 ]] && install_devices
exit 0
