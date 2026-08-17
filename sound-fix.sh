#!/bin/bash
#
# Forces the correct HDA codec routing for the internal speaker on the
# Huawei MateBook 16s (2023), Conexant SN6140 codec.
#
# Background
# ----------
# The internal speaker pin (NID 0x17) shares its DAC routing state with the
# headphone-jack pin (NID 0x16) at the hardware level, and needs an explicit
# EAPD + GPIO1 sequence that the generic Linux snd-hda-intel /
# patch_conexant.c driver does not send (no kernel quirk exists yet for this
# subsystem ID). These registers are reset on reboot, suspend, and codec
# runtime power management, so this daemon just keeps re-applying them.
#
# See docs/debug-journal.md for the full diagnostic process and verb
# reference. See README.md "Adapting this fix" if your NIDs differ.

set -u

DEV=/dev/snd/hwC0D0
CARD=0

# Wait for the audio device to appear (important at boot, before the codec
# driver has finished probing).
while [ ! -e "$DEV" ]; do
    sleep 1
done

while true; do
    # 0x16 (headphone jack) -> select DAC 0x11, the speaker-path DAC
    hda-verb "$DEV" 0x16 0x701 0x1 >/dev/null 2>&1
    # 0x17 (internal speaker): enable EAPD (external amp power)
    hda-verb "$DEV" 0x17 0x70C 0x2 >/dev/null 2>&1
    # 0x1 (Audio Function Group): GPIO1 direction = output
    hda-verb "$DEV" 0x1  0x717 0x2 >/dev/null 2>&1
    # 0x1: GPIO1 enable mask
    hda-verb "$DEV" 0x1  0x716 0x2 >/dev/null 2>&1
    # 0x1: GPIO1 data = 1 (drive high)
    hda-verb "$DEV" 0x1  0x715 0x2 >/dev/null 2>&1

    # Belt-and-suspenders: make sure the ALSA mixer switches agree too.
    amixer -c"$CARD" sset Speaker unmute >/dev/null 2>&1
    amixer -c"$CARD" sset Master  unmute >/dev/null 2>&1

    sleep 2
done
