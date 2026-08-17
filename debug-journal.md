# Debug journal: silent internal speakers on the Huawei MateBook 16s (2023)

Environment: Kali Linux (Debian-based), kernel `$(uname -r)` <!-- fill in -->,
Conexant SN6140, PipeWire + WirePlumber.

## 1. Ruling out the software stack

| Check | Command | Result |
|---|---|---|
| Card detected | `aplay -l` | `card 0: PCH [HDA Intel PCH], device 0: SN6140 Analog` — normal |
| Sink detected | `wpctl status` / `pactl list sinks` | `Built-in Audio Analog Stereo`, both `analog-output-speaker` and `analog-output-headphones` ports present |
| ALSA mixer | `amixer -c0 scontents` | `Speaker`: 100%, 0 dB, **on**. `Master`/`PCM`: fine. `Auto-Mute Mode`: Disabled |
| Raw ALSA access | `speaker-test -D hw:0,0 ...` | `Device or resource busy` |

The last line looked alarming but is a **red herring**: PipeWire holds the
PCM device open by design whenever it's active, so any direct `hw:` open
will report busy — that's expected behavior, not the bug. Testing must go
*through* PipeWire (`speaker-test -D pipewire`, or `pw-play`) rather than
around it.

Trying to stop PipeWire via `systemctl --user stop pipewire.service
wireplumber.service` didn't work either, because `pipewire.socket` is
socket-activated and immediately restarts it. (Fully stopping it — via
`systemctl --user mask` — turned out to be unnecessary: the actual fix
operates on `/dev/snd/hwC0D0`, the codec's control interface, which is a
different device node from the PCM stream PipeWire holds, so it never
conflicts with PipeWire at all.)

**Conclusion at this stage:** the mixer looks correct and PipeWire isn't
the obstacle, so the problem has to be lower — at the codec/pin level.

## 2. Codec node analysis

Installed `alsa-tools` (for `hda-verb`) and dumped the codec's full node
list:

```
cat /proc/asound/card0/codec#0 > codec_dump.txt
grep -iE "Codec:|Vendor Id|Subsystem" codec_dump.txt
grep -n -A 12 "Pin Complex" codec_dump.txt
```

```
Codec: Conexant SN6140
Vendor Id: 0x14f11f87
Subsystem Id: 0x19e53291
```

The two relevant pin nodes:

```
Node 0x16 [Pin Complex] ... Pin Default 0x03211040: [Jack] HP Out at Ext Left
  EAPD 0x2: EAPD
  Pin-ctls: 0xc0: OUT HP
  Connection: 2
     0x10* 0x11

Node 0x17 [Pin Complex] ... Pin Default 0x91170110: [Fixed] Speaker at Int Rear
  EAPD 0x2: EAPD
  Pin-ctls: 0x40: OUT
  Connection: 2
     0x10 0x11*
```

So on this unit: `0x16` = headphone jack, `0x17` = internal speaker, both can
connect to either DAC `0x10` or `0x11`, and `0x01` is the Audio Function
Group node that also exposes the board's GPIO pins. This matches the pin
layout reported for other MateBook 16s units (see Credits in the main
README), even though this exact subsystem ID (`0x19e53291`) hadn't been
confirmed publicly before.

Despite the connections already looking individually sane in this dump
(`0x16→0x10`, `0x17→0x11`, EAPD already showing `0x2` on both), sound still
did not reliably come out — consistent with the known Huawei board quirk
where the speaker pin's *effective* routing depends on a GPIO line as well
as the pin's own connection-select/EAPD state, not on those alone.

## 3. Confirming the fix

Applied, **in this order** (port switched to speaker *before* the verbs —
doing it after did not reliably work):

```bash
pactl set-sink-port alsa_output.pci-0000_00_1f.3.analog-stereo analog-output-speaker

hda-verb /dev/snd/hwC0D0 0x16 0x701 0x1   # HP jack -> DAC 0x11 (speaker path)
hda-verb /dev/snd/hwC0D0 0x17 0x70C 0x2   # internal speaker: EAPD enable
hda-verb /dev/snd/hwC0D0 0x1  0x717 0x2   # GPIO1 direction = output
hda-verb /dev/snd/hwC0D0 0x1  0x716 0x2   # GPIO1 enable mask
hda-verb /dev/snd/hwC0D0 0x1  0x715 0x2   # GPIO1 data = high

pw-play /usr/share/sounds/alsa/Front_Center.wav
```

Result: **sound confirmed from the internal speakers.**

Verb IDs used (standard HDA spec verbs, not vendor-specific):

| Verb | Meaning |
|---|---|
| `0x701` | Set Connection Select |
| `0x70C` | Set EAPD/BTL Enable |
| `0x715` / `0x716` / `0x717` | Set GPIO Data / Enable Mask / Direction |

## 4. Why a daemon is needed

These are runtime register writes, not persisted anywhere — they reset on:

- reboot
- suspend/resume
- codec runtime power management kicking the codec into a low-power state
  during idle

So [`sound-fix.sh`](../sound-fix.sh) just loops the same 5 commands every 2
seconds via a systemd service. Crude, but reliable, and every operation is a
single reversible register write — nothing is flashed or persisted to
firmware.

## 5. Open questions / next steps

- **Minimal command set not isolated.** All 5 `hda-verb` commands plus the
  port switch were confirmed together; it's likely not all 5 are strictly
  necessary (e.g. the `0x716` enable-mask write may be redundant with
  `0x717`). Bisecting this would make the fix cleaner.
- **Jack-sense (`GET_PIN_SENSE`, verb `0xF09`) on `0x16` read back `0x0` in
  both the plugged and unplugged state** on this unit, so it can't
  currently be used for automatic headphone/speaker switching the way the
  original 14s fix does. Either this board wires jack-sense differently, or
  it needs a `SET_PIN_SENSE` (`0x709`) probe immediately before reading, on
  a tighter timing loop than tested here. Unresolved.
- **The real fix belongs in the kernel.** The verb sequence above is exactly
  what a `SND_PCI_QUIRK` entry in `sound/pci/hda/patch_conexant.c` for
  subsystem `0x19e5xxxx` would need to do automatically, combined with the
  existing unsolicited-response jack callback. Filing this upstream (kernel
  Bugzilla / alsa-devel) with this journal attached is the logical next
  step for anyone who wants to take it further.
