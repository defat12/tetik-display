#!/bin/bash
# Tetik Display ses sürücüsünü kurar (yönetici şifresi ister).
# Installs the Tetik Display audio driver (asks for your admin password).
#
# Kurulunca Sistem Ayarları → Ses → Çıkış listesinde "Tetik Display" görünür.
# Kaldırmak için / To uninstall:  ./install.sh --uninstall
set -euo pipefail
cd "$(dirname "$0")"

HAL=/Library/Audio/Plug-Ins/HAL
TARGET="$HAL/TetikAudio.driver"

if [[ "${1:-}" == "--uninstall" ]]; then
  sudo rm -rf "$TARGET"
  sudo killall coreaudiod || true
  echo "Ses sürücüsü kaldırıldı / Audio driver removed."
  exit 0
fi

# Hazır sürüm zip'inde derlenmiş sürücü gelir; yoksa derle.
if [[ -d TetikAudio.driver ]]; then
  SRC=TetikAudio.driver
else
  ./build.sh
  SRC=build/TetikAudio.driver
fi

sudo mkdir -p "$HAL"
sudo rm -rf "$TARGET"
sudo cp -R "$SRC" "$TARGET"
sudo chown -R root:wheel "$TARGET"
# Ses servisini yeniden başlat (birkaç saniye ses kesilir).
sudo killall coreaudiod || true
echo "Kuruldu / Installed. Ses ayarlarında \"Tetik Display\" çıkışını görebilirsin."
