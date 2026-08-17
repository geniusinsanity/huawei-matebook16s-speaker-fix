#!/bin/bash
# Removes the speaker fix daemon. Your ALSA/PipeWire configuration is
# otherwise untouched — this only removes the two files install.sh created.
set -e

sudo systemctl disable --now speaker-fix.service 2>/dev/null || true
sudo rm -f /etc/systemd/system/speaker-fix.service
sudo rm -f /usr/local/sbin/speaker-fix.sh
sudo systemctl daemon-reload

echo "Removed."
