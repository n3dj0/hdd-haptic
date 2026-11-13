# Recorded HDD seek audio

`HDDSeek-1.wav`, `HDDSeek-2.wav`, and `HDDSeek-3.wav` are edited excerpts of
**Vintage Hard Drive Read and Idle** by **Crinkem**, published November 14, 2019.
These are recordings of a real vintage hard drive, rather than synthesized clicks.

- Source: https://freesound.org/people/Crinkem/sounds/493891/
- License: **CC0 1.0 Universal / Public Domain Dedication**
- License text: https://creativecommons.org/publicdomain/zero/1.0/
- Download used: https://cdn.freesound.org/previews/493/493891_3544425-hq.mp3
- Download SHA-256: `d9982edb0b8ca10a5256609b071a5b8e0ca8da0e102b9a3d4b788d1a69841363`

The edits downmix to mono, filter below 140 Hz, add 2 dB around 650 Hz, and
apply two 2.2 kHz low-pass stages (24 dB/octave) to retain the casing's low-mid
body while reducing bright, hi-hat-like hiss. They extract 32 ms impacts at
1.052, 2.048, and 2.968 seconds, normalize peak amplitude to 0.7, and apply
softer 1.5 ms attack / 10 ms tail fades.
The output is 44.1 kHz, 16-bit PCM WAV, bundled for offline playback.

To reproduce with ffmpeg installed:

```sh
python3 Scripts/PrepareSeekSounds.py /path/to/493891_3544425-hq.mp3
```

Each recorded impact is scheduled with its corresponding haptic impact on the
Core Haptics clock. The app varies samples within each chunk and scales audio
volume by the original seek weight; the vibration-strength slider affects only
haptics. Audio defaults to off. Registered resources are reloaded after an
engine reset, and disabling sound mutes queued audio immediately.
