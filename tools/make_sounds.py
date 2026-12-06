"""Räknar fram Farseers egna ljud i Farseer/Media:

  Received.ogg    en buff från någon annan kom (tre stigande toner)
  ShieldLost.ogg  skölden föll av (två fallande toner)
  Proc.ogg        Clearcasting (kort ljus dubbelton)
  Stack.ogg       ny Maelstrom-stack (mjukt tick)
  Ready.ogg       en stor cooldown är redo igen (två stigande toner)

Spelet spelar ljuden självt när buffen ändras (C_UnitAuras.AddAuraSound), även i strid, och den vägen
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


def mix(seconds, notes, level):
    """Lägger toner (start, frekvens, längd, avklingning) på varandra och tonar ut slutet."""
    total = np.zeros(int(RATE * seconds))
    for start, freq, length, decay in notes:
        note = tone(freq, length, decay)
        at = int(RATE * start)
        total[at:at + len(note)] += note[:len(total) - at]
    total *= np.minimum(1.0, (len(total) - np.arange(len(total))) / (RATE * 0.05))
    return level * total / np.max(np.abs(total))


def received():
    """Tre stigande toner (A5, C#6, E6): något gott kom."""
    return mix(0.95, [(0.00, 880.0, 0.7, 6.5), (0.11, 1108.73, 0.7, 6.5), (0.22, 1318.51, 0.7, 6.5)], 0.6)


def shield_lost():
    """Två fallande toner (E5, A4): något föll bort."""
    return mix(0.8, [(0.00, 659.26, 0.5, 7.0), (0.16, 440.0, 0.6, 6.0)], 0.6)


def proc():
    """Kort ljus dubbelton (E6, B6): en proc."""
    return mix(0.45, [(0.00, 1318.51, 0.3, 12.0), (0.07, 1975.53, 0.35, 11.0)], 0.5)


def stack():
    """Ett mjukt tick (A5): ännu en stack."""
    return mix(0.22, [(0.00, 880.0, 0.2, 22.0)], 0.4)


def ready():
    """Två stigande toner (D5, A5): redo igen."""
    return mix(0.7, [(0.00, 587.33, 0.45, 8.0), (0.13, 880.0, 0.55, 7.0)], 0.55)


def main():
    os.makedirs(OUT, exist_ok=True)
    for name, wave in (("Received", received()), ("ShieldLost", shield_lost()), ("Proc", proc()), ("Stack", stack()),
                       ("Ready", ready())):
        path = os.path.join(OUT, name + ".ogg")
        sf.write(path, wave.astype(np.float32), RATE, format="OGG", subtype="VORBIS")
        print(path)


if __name__ == "__main__":
    main()
