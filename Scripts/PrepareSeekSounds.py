"""Prepare the bundled, recorded HDD clicks. Requires ffmpeg for asset creation only.

Usage: python3 Scripts/PrepareSeekSounds.py /path/to/493891_3544425-hq.mp3
Source and license: HDDHaptic/Audio/README.md
"""

import array
import hashlib
import math
from pathlib import Path
import subprocess
import sys
import tempfile
import wave


def main():
    source = Path(sys.argv[1])
    expected = "d9982edb0b8ca10a5256609b071a5b8e0ca8da0e102b9a3d4b788d1a69841363"
    if hashlib.sha256(source.read_bytes()).hexdigest() != expected:
        raise SystemExit("Expected the documented Freesound HQ preview; source checksum differs.")

    destination = Path(__file__).resolve().parents[1] / "HDDHaptic" / "Audio"
    destination.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as directory:
        decoded = Path(directory) / "filtered.wav"
        subprocess.run([
            "ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-i", str(source),
            "-ac", "1", "-ar", "44100", "-af",
            # Retain the casing's low-mid body and roll off the bright hiss.
            # Two low-pass stages give a 24 dB/octave treble roll-off.
            "highpass=f=140:p=2,equalizer=f=650:t=q:w=0.9:g=2,"
            "lowpass=f=2200:p=2,lowpass=f=2200:p=2",
            "-c:a", "pcm_s16le", str(decoded),
        ], check=True)
        with wave.open(str(decoded), "rb") as recording:
            rate = recording.getframerate()
            samples = array.array("h", recording.readframes(recording.getnframes()))
        if sys.byteorder != "little":
            samples.byteswap()

    # Each excerpt starts just before a recorded head impact, ending before the
    # next one. Short fades remove cut-edge clicks and fade the background whir.
    for index, onset in enumerate([1.052, 2.048, 2.968], start=1):
        start = round(onset * rate)
        clip = samples[start:start + round(0.032 * rate)]
        peak = max(abs(value) for value in clip)
        gain = (32767 * 0.7) / max(1, peak)
        for frame in range(len(clip)):
            fade = min(1, frame / (0.0015 * rate), (len(clip) - 1 - frame) / (0.010 * rate))
            clip[frame] = round(clip[frame] * gain * math.sin(fade * math.pi / 2) ** 2)
        if sys.byteorder != "little":
            clip.byteswap()
        with wave.open(str(destination / f"HDDSeek-{index}.wav"), "wb") as output:
            output.setparams((1, 2, rate, 0, "NONE", "not compressed"))
            output.writeframes(clip.tobytes())


if __name__ == "__main__":
    main()
