"""Räknar fram Farseers egna ljud i Farseer/Media:

  Received.ogg    en buff från någon annan kom (tre stigande toner)
  ShieldLost.ogg  skölden föll av (två fallande toner)
  Proc.ogg        Clearcasting (kort ljus dubbelton)
  Stack.ogg       ny Maelstrom-stack (mjukt tick)
  Ready.ogg       en stor cooldown är redo igen (två stigande toner)
  ReadyChime.ogg  ...tre stigande klocktoner med efterklang (standard sedan v2.16)
  ReadyBell.ogg   ...ett djupt klockslag
  ReadyPing.ogg   ...ett ekolodspip med eko
  ReadyRise.ogg   ...en snabb löpning uppåt som slutar i en klockton

Spelet spelar ljuden självt när buffen ändras (C_UnitAuras.AddAuraSound), även i strid, och den vägen
tar bara en ljudfil, inte spelets SOUNDKIT. Kör:  python tools/make_sounds.py   (kräver numpy och soundfile)
Med namn efteråt skrivs bara de filerna:  python tools/make_sounds.py ReadyChime ReadyBell
"""
import os
import sys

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


# Klockans deltoner: (förhållande till grundtonen, styrka, hur mycket fortare den klingar av). Deltonerna är
# inte heltalsmultiplar, det är det som gör att det låter som metall och inte som en ren ton.
BELL = [(0.5, 0.30, 0.7), (1.0, 1.00, 1.0), (1.19, 0.55, 1.3), (1.5, 0.40, 1.6), (2.0, 0.65, 1.9),
        (2.51, 0.28, 2.6), (2.66, 0.25, 3.0), (3.01, 0.30, 3.6), (4.1, 0.18, 4.8)]


def bell(freq, seconds, decay):
    """Ett klockslag: deltoner som klingar av olika fort, med ett kort anslag."""
    t = np.arange(int(RATE * seconds)) / RATE
    wave = np.zeros(len(t))
    for ratio, amp, faster in BELL:
        wave += amp * np.sin(2 * np.pi * freq * ratio * t) * np.exp(-t * decay * faster)
    return wave * np.minimum(1.0, t / 0.003)


def place(seconds, notes):
    """Lägger färdiga toner (start, våg) på varandra."""
    total = np.zeros(int(RATE * seconds))
    for start, note in notes:
        at = int(RATE * start)
        n = min(len(note), len(total) - at)
        total[at:at + n] += note[:n]
    return total


def room(wave, wet=0.28):
    """Efterklang: några fördröjda, dämpade kopior med olika långa vägar (ett litet rum)."""
    out = wave.copy()
    for ms, gain in ((23, 0.50), (37, 0.42), (53, 0.34), (71, 0.27), (97, 0.20), (131, 0.14), (173, 0.09)):
        d = int(RATE * ms / 1000)
        out[d:] += wet * gain * wave[:-d]
    return out


def finish(wave, drive=2.2, peak=0.85):
    """Mjuk begränsning (tanh) som lyfter det svaga, sedan full nivå och en kort uttoning i slutet."""
    wave = wave / np.max(np.abs(wave))
    wave = np.tanh(drive * wave) / np.tanh(drive)
    wave *= np.minimum(1.0, (len(wave) - np.arange(len(wave))) / (RATE * 0.06))
    return peak * wave / np.max(np.abs(wave))


def ready_chime():
    """Tre stigande klocktoner (G5, C6, E6): redo."""
    return finish(room(place(1.25, [(0.00, 0.8 * bell(783.99, 0.9, 5.5)), (0.10, 0.9 * bell(1046.50, 0.9, 5.0)),
                                    (0.20, bell(1318.51, 1.0, 4.0))])))


def ready_bell():
    """Ett djupt klockslag (G4 med oktaven ovanför)."""
    return finish(room(place(1.6, [(0.00, bell(392.00, 1.6, 2.6)), (0.00, 0.35 * bell(784.00, 1.2, 4.0))]), 0.35), 2.6)


def ready_ping():
    """Ekolod: ett rent pip som faller något i ton, med tre ekon."""
    t = np.arange(int(RATE * 0.45)) / RATE
    freq = 1420.0 - 160.0 * t / 0.45
    ping = np.sin(2 * np.pi * np.cumsum(freq) / RATE) * np.minimum(1.0, t / 0.002) * np.exp(-t * 9.0)
    return finish(place(1.1, [(0.00, ping), (0.17, 0.45 * ping), (0.34, 0.22 * ping), (0.51, 0.10 * ping)]), 1.8)


def ready_rise():
    """En snabb löpning uppåt (C5 D5 E5 G5) som slutar i en klockton (C6)."""
    def key(freq):
        t = np.arange(int(RATE * 0.22)) / RATE
        return (np.sin(2 * np.pi * freq * t) + 0.3 * np.sin(2 * np.pi * freq * 4 * t) * np.exp(-t * 30)) \
            * np.minimum(1.0, t / 0.002) * np.exp(-t * 16)
    notes = [(i * 0.06, 0.7 * key(f)) for i, f in enumerate((523.25, 587.33, 659.26, 783.99))]
    notes.append((0.24, bell(1046.50, 0.9, 4.5)))
    return finish(room(place(1.2, notes)))


def main():
    os.makedirs(OUT, exist_ok=True)
    sounds = (("Received", received), ("ShieldLost", shield_lost), ("Proc", proc), ("Stack", stack), ("Ready", ready),
              ("ReadyChime", ready_chime), ("ReadyBell", ready_bell), ("ReadyPing", ready_ping), ("ReadyRise", ready_rise))
    only = set(sys.argv[1:])
    for name, make in sounds:
        if only and name not in only:
            continue
        wave = make()
        path = os.path.join(OUT, name + ".ogg")
        sf.write(path, wave.astype(np.float32), RATE, format="OGG", subtype="VORBIS")
        print("%s  %.2f s  peak %.2f  rms %.3f" % (path, len(wave) / RATE, np.max(np.abs(wave)), np.sqrt(np.mean(wave ** 2))))


if __name__ == "__main__":
    main()
