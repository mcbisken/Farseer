"""Räknar fram Farseers egna ljud: Farseer/Media/Received.ogg (en buff från någon annan kom).

Spelet spelar ljudet självt när buffen kommer (C_UnitAuras.AddAuraSound), även i strid, och den vägen
tar bara en ljudfil, inte spelets SOUNDKIT. Kör:  python tools/make_sounds.py   (kräver numpy och soundfile)
"""
import os

import numpy as np
import soundfile as sf

RATE = 44100
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Farseer", "Media")


def tone(freq, seconds, decay):
    """En klockton: grundton + två övertoner som klingar av."""
    t = np.arange(int(RATE * seconds)) / RATE
    wave = np.sin(2 * np.pi * freq * t) + 0.35 * np.sin(2 * np.pi * freq * 2 * t) + 0.12 * np.sin(2 * np.pi * freq * 3 * t)
    attack = np.minimum(1.0, t / 0.006)   # mjuk start (inget klick)
    return wave * attack * np.exp(-t * decay)


def received():
    """Tre stigande toner (A5, C#6, E6): något gott kom."""
    total = np.zeros(int(RATE * 0.95))
    for start, freq in ((0.00, 880.0), (0.11, 1108.73), (0.22, 1318.51)):
        note = tone(freq, 0.7, 6.5)
        at = int(RATE * start)
        total[at:at + len(note)] += note[:len(total) - at]
    total *= np.minimum(1.0, (len(total) - np.arange(len(total))) / (RATE * 0.05))   # tona ut slutet
    return 0.6 * total / np.max(np.abs(total))


def main():
    os.makedirs(OUT, exist_ok=True)
    path = os.path.join(OUT, "Received.ogg")
    sf.write(path, received().astype(np.float32), RATE, format="OGG", subtype="VORBIS")
    print(path)


if __name__ == "__main__":
    main()
