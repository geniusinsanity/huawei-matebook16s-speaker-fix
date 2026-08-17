# Huawei MateBook 16s (2023) — Internal Speaker Fix (Conexant SN6140 / Linux)

Fixes silent internal speakers on the **Huawei MateBook 16s (2023)** under Linux
(tested on Kali Linux, should apply to any Debian/Ubuntu/Arch/Fedora-based distro
with the same codec). Headphones, HDMI and the microphone all work out of the box —
only the internal speakers are affected.

## Symptoms

- `aplay -l` / `wpctl status` / `pactl list sinks` all detect the card and sink
  correctly ("Built-in Audio Analog Stereo", codec `Conexant SN6140`).
- ALSA mixer shows `Speaker` unmuted at 100% / 0 dB — but **no sound** comes out
  of the internal speakers.
- Headphones work initially, but can also stop working after switching the
  active PipeWire port back and forth.
- Windows (dual boot / same hardware) plays sound normally — so this is a
  **Linux driver issue, not a hardware fault**.
- `speaker-test -D hw:0,0` fails with `Device or resource busy` — this is a red
  herring, not the actual bug (PipeWire legitimately holds the PCM device;
  see below).

## Root cause

The Conexant SN6140 codec on this board has an undocumented hardware/firmware
quirk: the **internal speaker pin (NID `0x17`) shares its DAC routing state
with the headphone-jack pin (NID `0x16`)**, and needs an explicit `EAPD` +
`GPIO1` sequence to actually enable the speaker amplifier path. The generic
Linux `snd-hda-intel` / `patch_conexant.c` autoconfig logic does not know
about this — there is currently **no kernel quirk** for this subsystem ID, so
the standard ALSA `Speaker`/`Headphone` mixer switches are not sufficient on
their own: they control DAC gain, not the pin's actual amplifier enable state.

This explains every symptom above: the mixer can show "Speaker: 100%, ON" and
still be silent, headphones can break after a manual port switch (because
switching without the paired GPIO/EAPD sequence leaves the codec in a
half-configured state), and Windows works fine (Huawei's Windows driver knows
the vendor-specific verb sequence; the generic Linux driver does not).

Confirmed hardware on this repo:

| | |
|---|---|
| Model | Huawei MateBook 16s (2023) |
| Codec | Conexant SN6140 |
| Vendor ID | `0x14f11f87` |
| Subsystem ID | `0x19e53291` |
| Relevant NIDs | `0x01` (Audio Function Group / GPIO), `0x16` (headphone jack), `0x17` (internal speaker) |

> Note: another report for the same laptop model documented subsystem ID
> `0x19e53280` (see Credits). This repo confirms the same fix generalizes to
> at least one other subsystem revision (`0x19e53291`), so it likely applies
> broadly across MateBook 16s units regardless of exact SKU/BIOS revision —
> the NIDs may still differ on other units, see **Adapting this fix** below.

## The fix

A small systemd daemon that (re-)applies the correct `hda-verb` register
sequence in a loop. A daemon is necessary because these registers are reset
on reboot, suspend, and codec runtime power management.

This version is **speaker-only by design** (no automatic switch-to-headphones
on jack insert) — that's what this laptop is used for. See
[docs/debug-journal.md](docs/debug-journal.md) for the full diagnostic
process, and **Contributing** below if you want to add jack-aware
auto-switching back.

### Install

```bash
git clone <[https://github.com/geniusinsanity/huawei-matebook16s-speaker-fix.git]>
cd huawei-matebook16s-speaker-fix
sudo bash install.sh
```

`install.sh` installs `alsa-tools` (provides `hda-verb`) via apt/dnf/pacman,
copies `sound-fix.sh` to `/usr/local/sbin/`, installs
`speaker-fix.service`, and enables it.

**Read `install.sh` and `sound-fix.sh` before running them with `sudo`** —
they're both short and plain bash on purpose, so you can audit them in under
a minute.

### Verify

```bash
systemctl status speaker-fix.service     # should be active (running)
pw-play /usr/share/sounds/alsa/Front_Center.wav
```

### Uninstall

```bash
sudo bash uninstall.sh
```

Fully reversible — no kernel modules, driver options, or ALSA state files are
touched. It only writes runtime codec registers that reset on their own at
every reboot.

## Adapting this fix for a different unit / different NIDs

If your subsystem ID doesn't match and the fix doesn't work as-is:

1. `cat /proc/asound/card0/codec#0 | grep -n -A 12 "Pin Complex"` — find the
   `Pin Complex` nodes whose `Pin Default` line mentions `Speaker` and
   `HP Out`/`Headphone`, and note their NIDs.
2. Substitute those NIDs into `sound-fix.sh` in place of `0x16`/`0x17`
   (and `0x01` for the Audio Function Group, usually unchanged).
3. Test manually with `hda-verb` one command at a time before touching the
   daemon — see the verb IDs explained in
   [docs/debug-journal.md](docs/debug-journal.md).

## Known limitations / TODO

- No jack-detection-based auto-switching to headphones (intentional for this
  build — PRs welcome to add it back using `GET_PIN_SENSE` on `0x16`).
- The exact **minimal** set of the 5 `hda-verb` commands hasn't been
  isolated — all 5 were confirmed together, but some may be redundant.
  Narrowing this down is a good first contribution.
- The real long-term fix is a kernel quirk in
  `sound/pci/hda/patch_conexant.c` for this subsystem ID. This repo's
  debug journal has the verb sequence ready to use as the basis for a patch —
  contributions to upstream ALSA/kernel are very welcome.

## Credits

- Inspired by [Smoren/huawei-ubuntu-sound-fix](https://github.com/Smoren/huawei-ubuntu-sound-fix)
  (original fix for the MateBook 14s, `sof-hda-dsp`/PulseAudio variant).
- Routing table cross-checked against
  [huozhicn/huawei-matebook-16s-linux](https://github.com/huozhicn/huawei-matebook-16s-linux)
  (MateBook 16s / CREF-16, subsystem `0x19e53280`).
- Underlying pin-coupling issue first documented publicly in
  [thesofproject/linux#3350](https://github.com/thesofproject/linux/issues/3350)
  (MateBook 14s, CX8070, 2021).

## License

MIT — see [LICENSE](LICENSE).
