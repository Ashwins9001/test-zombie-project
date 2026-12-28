"""The background score: a slow, out-of-tune piano -> assets/sfx/score_piano_loop_0.wav

Built on the music box's falling figure (G E F D Eb C B Bb). Sixteen bars at
52 bpm in C minor: low octaves toll on every bar under a Cm - Ab - Fm - G(b9)
progression, the right hand plays the figure sparsely and slightly late,
now and then a minor-second cluster lands on top, and the last bar winds down
like the music box running out. The loop is seamless: the reverb tail of the
end is wrapped back onto the start.

Piano model (additive): each note is three strings detuned a few cents (so
they beat against each other, an old upright), each with 14 partials whose
frequencies are stretched by string stiffness f_k = k f0 sqrt(1 + B k^2),
higher partials dying faster (a bright attack that mellows), plus a short
felt-hammer thump. Then a long synthetic hall, a gentle low-pass, and faint
tape hiss and crackle. Everything is generated here - free to use.

    python tools/gen_music.py
"""
import os, wave
import numpy as np
from scipy import signal

SR = 22050
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "sfx", "score_piano_loop_0.wav")
rng = np.random.default_rng(1313)

BPM = 52.0
BEAT = 60.0 / BPM
BARS = 16
LENGTH = BARS * 4 * BEAT


def midi(n):
    return 440.0 * 2 ** ((n - 69) / 12.0)


NOTE = {"C": 0, "Db": 1, "D": 2, "Eb": 3, "E": 4, "F": 5, "Gb": 6, "G": 7, "Ab": 8, "A": 9, "Bb": 10, "B": 11}


def n(name, octave):
    return 12 * (octave + 1) + NOTE[name]


def piano_note(f0, vel, dur):
    """One struck note, `dur` seconds long (the string rings into the tail)."""
    L = int(dur * SR)
    t = np.arange(L) / SR
    out = np.zeros(L)
    B = 0.00035 * (440.0 / max(f0, 60)) ** 0.5 # bass strings are stiffer-sounding
    bright = 0.6 + 0.4 * vel
    for s, cents in enumerate((-4.0, 0.5, 5.5)):
        detune = 2 ** ((cents + rng.normal(0, 1.5)) / 1200.0)
        for k in range(1, 15):
            fk = k * f0 * detune * np.sqrt(1 + B * k * k)
            if fk > SR / 2 - 500:
                break
            amp = (1.0 / k ** 1.15) * bright ** (k - 1)
            # Two-stage decay: fast at first (the "prompt sound"), then slow.
            d1 = 2.5 + 0.9 * k
            d2 = 0.35 + 0.12 * k + f0 / 1500.0
            env = 0.6 * np.exp(-t * d1) + 0.4 * np.exp(-t * d2)
            out += amp * env * np.sin(2 * np.pi * fk * t + rng.uniform(0, 6.28))
    out /= 3.0
    # Felt hammer: a short low thump.
    H = int(0.03 * SR)
    th = rng.standard_normal(H) * np.exp(-np.arange(H) / SR * 160)
    out[:H] += signal.lfilter(*signal.butter(2, min(f0 * 3, 3000) / (SR / 2)), th) * 0.25 * vel
    attack = np.clip(t / 0.004, 0, 1)
    return out * attack * vel


def hall(length, seed=5):
    r = np.random.default_rng(seed)
    nlen = int(length * SR)
    t = np.arange(nlen) / SR
    lowd = signal.lfilter(*signal.butter(2, 1800 / (SR / 2)), r.standard_normal(nlen)) * np.exp(-t / 1.1)
    hid = signal.lfilter(*signal.butter(2, 1800 / (SR / 2), "high"), r.standard_normal(nlen)) * np.exp(-t / 0.45) * 0.4
    ir = (lowd + hid) * np.clip(t / 0.03, 0, 1)
    for d, g in ((0.031, 0.5), (0.047, 0.4), (0.071, 0.3), (0.113, 0.25)):
        ir[int(d * SR)] += g * 8
    return ir / np.sqrt(np.sum(ir ** 2))


def main():
    total = int(LENGTH * SR)
    tail = 7.0
    buf = np.zeros(total + int(tail * SR))

    def play(note, beat, vel, dur=6.0, late=0.03):
        at = beat * BEAT + abs(rng.normal(0, late)) # always a little behind the beat
        x = piano_note(midi(note) * rng.uniform(0.997, 1.003), vel, dur)
        i = int(at * SR)
        buf[i:i + len(x)] += x[: len(buf) - i]

    # Left hand: Cm | Ab | Fm | G, four times; octaves toll on beat 1, a fifth on 3.
    prog = [("C", 2, "G"), ("Ab", 1, "Eb"), ("F", 1, "C"), ("G", 1, "D")]
    for bar in range(BARS):
        root, octv, fifth = prog[bar % 4]
        b0 = bar * 4
        play(n(root, octv), b0, 0.75, 7.0, 0.01)
        play(n(root, octv + 1), b0 + 0.02, 0.55, 7.0, 0.01)
        if bar % 2 == 1:
            play(n(fifth, octv + 1), b0 + 2, 0.4, 5.0)
        if root == "G" and bar % 8 == 7:
            play(n("Ab", 3), b0 + 2.5, 0.35, 4.0) # the b9 that never resolves cleanly
    # Right hand: the falling figure, sparse, answering itself an octave down.
    figure = [("G", 5), ("E", 5), ("F", 5), ("D", 5), ("Eb", 5), ("C", 5), ("B", 4), ("Bb", 4)]
    phrases = {0: (5, 0.5), 4: (4, 0.42), 8: (5, 0.5), 12: (4, 0.38)}
    for bar0, (octv, vel) in phrases.items():
        beat = bar0 * 4 + 1.0
        gap = 1.0
        for i, (nm, o) in enumerate(figure):
            if bar0 == 4 and i in (2, 5): # leave holes the second time
                beat += gap
                continue
            play(n(nm, o - (5 - octv)), beat, vel * rng.uniform(0.85, 1.05), 5.0, 0.06)
            beat += gap
            gap *= 1.07 if bar0 == 12 else 1.0 # the last phrase runs down
    # A few high, wrong notes and a minor-second cluster.
    for beat, note, vel in ((22.5, n("Gb", 6), 0.22), (38.0, n("Db", 6), 0.2), (54.5, n("B", 5), 0.2)):
        play(note, beat, vel, 4.0)
    for beat in (30.0, 62.0):
        play(n("C", 4), beat, 0.35, 5.0)
        play(n("Db", 4), beat + 0.01, 0.33, 5.0)
    # Hall, then wrap the tail onto the start so it loops seamlessly.
    wet = signal.fftconvolve(buf, hall(4.5))[: len(buf)]
    mixd = buf * 0.55 + wet * 0.75
    out = mixd[:total].copy()
    out[: len(mixd) - total] += mixd[total:]
    out = signal.lfilter(*signal.butter(2, 6500 / (SR / 2)), out) # old recording
    hiss = signal.lfilter(*signal.butter(2, [2000 / (SR / 2), 8000 / (SR / 2)], "band"), rng.standard_normal(total)) * 0.004
    crackle = np.zeros(total)
    pops = rng.integers(0, total, int(LENGTH * 3))
    crackle[pops] = rng.uniform(-1, 1, len(pops)) * 0.05
    out = out / np.max(np.abs(out)) * 0.8 + hiss + crackle
    out = np.tanh(out * 1.1) / np.tanh(1.1) * 0.85
    pcm = (np.clip(out, -1, 1) * 32767).astype(np.int16)
    with wave.open(OUT, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())
    print("wrote", OUT, "%.1f s" % LENGTH)


if __name__ == "__main__":
    main()
