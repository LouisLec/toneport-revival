#!/usr/bin/env python3
"""Inspect an experimental capture locally without playing or uploading it."""
import array
import math
import sys
import wave


def main():
    if len(sys.argv) != 2:
        raise SystemExit("Usage: python3 tools/check-wav.py recording.wav")
    with wave.open(sys.argv[1], "rb") as wav:
        if wav.getnchannels() != 2 or wav.getsampwidth() != 2:
            raise SystemExit("Expected stereo PCM16 WAV")
        rate = wav.getframerate()
        frames = wav.getnframes()
        samples = array.array("h", wav.readframes(frames))
    if sys.byteorder != "little":
        samples.byteswap()
    if len(samples) != frames * 2:
        raise SystemExit("Truncated WAV data")
    if not frames:
        raise SystemExit("Empty capture: no audio frames")
    print(f"{rate} Hz, stereo PCM16, {frames} frames, {frames / rate:.3f} seconds")
    for channel, label in enumerate(("Left", "Right")):
        data = samples[channel::2]
        peak = max(abs(value) for value in data)
        rms = math.sqrt(sum(value * value for value in data) / frames)
        db = lambda value: 20 * math.log10(value / 32768) if value else -math.inf
        clipped = sum(value in (-32768, 32767) for value in data)
        print(f"{label}: peak {db(peak):.1f} dBFS, RMS {db(rms):.1f} dBFS, "
              f"rail samples {clipped}, nonzero {sum(value != 0 for value in data)}/{frames}")
    print("Statistics alone do not prove correct packet decoding or uninterrupted audio.")


if __name__ == "__main__":
    main()
