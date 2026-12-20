#!/usr/bin/env python3
"""Rebuild the two original chimes using only the Python standard library."""

import math
import struct
import wave
from pathlib import Path

RESOURCES = Path(__file__).resolve().parents[1] / "InputPause" / "Resources"
RATE = 44_100


def strike(t, hz, decay):
    if t < 0:
        return 0.0
    phase = math.tau * hz * t
    attack = 1 - math.exp(-t / 0.002)
    # A mellow fundamental, a bell overtone and a short wooden knock.
    return attack * (
        math.sin(phase) * math.exp(-t / decay)
        + 0.18 * math.sin(2.01 * phase) * math.exp(-t / 0.048)
        + 0.11 * math.sin(4.05 * phase) * math.exp(-t / 0.022)
        + 0.16 * math.sin(0.5 * phase) * math.exp(-t / 0.016)
    )


def render(name, first, second, interval, decay, duration):
    samples = []
    length = round(RATE * duration)
    for i in range(length):
        t = i / RATE
        note = 0.8 * strike(t, first, 0.060) + strike(t - interval, second, decay)
        remaining = (length - 1 - i) / RATE
        fade = 0.5 - 0.5 * math.cos(math.pi * min(remaining / 0.055, 1))
        samples.append(note * fade)

    scale = 0.35 * 32767 / max(map(abs, samples))
    pcm = struct.pack(f"<{length}h", *(round(x * scale) for x in samples))
    with wave.open(str(RESOURCES / f"{name}.wav"), "wb") as file:
        file.setparams((1, 2, RATE, 0, "NONE", "not compressed"))
        file.writeframes(pcm)


if __name__ == "__main__":
    RESOURCES.mkdir(parents=True, exist_ok=True)
    render("Lock", 587.33, 440.00, 0.110, 0.072, 0.46)  # D5 to A4
    render("Unlock", 440.00, 659.25, 0.135, 0.095, 0.56)  # A4 to E5
