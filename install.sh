#!/bin/bash
# Installs the Huawei MateBook 16s internal speaker fix as a systemd service.
# Read this file before running it — it only does what's listed below.
set -e

echo "==> Installing dependency (hda-verb, from alsa-tools)..."
if command -v apt >/dev/null 2>&1; then
    sudo apt install -y alsa-tools
elif command -v dnf >/dev/null 2>&1; then
    sudo dnf install -y alsa-tools
elif command -v pacman >/dev/null 2>&1; then
    sudo pacman -S --noconfirm alsa-tools
else
    echo "Could not detect apt/dnf/pacman. Please install the package that"
    echo "provides 'hda-verb' manually, then re-run this script."
    exit 1
fi

echo "==> Installing daemon script to /usr/local/sbin/speaker-fix.sh..."
sudo cp "$(dirname "$0")/sound-fix.sh" /usr/local/sbin/speaker-fix.sh
sudo chmod +x /usr/local/sbin/speaker-fix.sh

echo "==> Installing systemd unit..."
sudo cp "$(dirname "$0")/speaker-fix.service" /etc/systemd/system/speaker-fix.service
sudo systemctl daemon-reload
sudo systemctl enable --now speaker-fix.service

echo "==> Done."
echo "    Check status with: systemctl status speaker-fix.service"
echo "    Test sound with:   pw-play /usr/share/sounds/alsa/Front_Center.wav"
