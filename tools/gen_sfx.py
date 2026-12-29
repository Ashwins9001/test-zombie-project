"""Offline sound design for Dark Matter -> assets/sfx/<name>_<n>.wav

Everything here is synthesised from maths (noise, oscillators, filters and a
generated impulse response), so the results are ours and free to use. The
game's Sfx autoload still synthesises its quick placeholder set at startup;
any file in assets/sfx overrides the sound with the same name (the "_<n>"
suffix numbers the variants it picks between at random).

    python tools/gen_sfx.py            # writes every sound
    python tools/gen_sfx.py shot_rifle # just the ones whose names start so

Gunshots are layered the way real recordings are:
  blast   - the muzzle blast: a 1-2 ms broadband impulse whose energy is
            shaped by a falling band-pass (bright snap -> low boom)
  boom    - expanding gas: a damped sine sweeping down (50-140 Hz)
  crack   - supersonic rounds: an N-wave (a 0.3 ms linear ramp +1 -> -1)
  mech    - the action cycling: modal synthesis (a few inharmonic damped
            sines, like a struck steel part) 20-70 ms after the shot
  space   - an urban impulse response: discrete early reflections off
            buildings, a slap-back, and a diffuse tail whose high
            frequencies die first (separate decay per band)
Then soft clipping (tanh) and a peak normalise.

Zombie voices are a small source-filter vocal tract:
  source  - a glottal pulse train with jitter (period noise), shimmer
            (amplitude noise) and period doubling (alternate pulses weak) -
            at low pitch that's the creaking "vocal fry" of a growl
  breath  - aspiration noise gated by the glottal cycle
  tract   - a cascade of formant resonators gliding between vowels
  wet     - bubbles (fast upward chirps) and an irregular 8-20 Hz rattle
  rasp    - asymmetric wave shaping
Shrieks stack detuned voices high up, wave-fold them and ring-modulate at
a low rate so they don't sound like any human throat.
"""
import os, sys, wave
import numpy as np
from scipy import signal

SR = 44100
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "sfx")
rng = np.random.default_rng(2077)


# ---------------------------------------------------------------- helpers
def t_axis(dur):
    return np.arange(int(dur * SR)) / SR


def noise(n):
    return rng.standard_normal(n)


def bp(x, lo, hi, order=2):
    sos = signal.butter(order, [max(lo, 10), min(hi, SR / 2 - 100)], "bandpass", fs=SR, output="sos")
    return signal.sosfilt(sos, x)


def lp(x, f, order=2):
    sos = signal.butter(order, min(f, SR / 2 - 100), "lowpass", fs=SR, output="sos")
    return signal.sosfilt(sos, x)


def hp(x, f, order=2):
    sos = signal.butter(order, f, "highpass", fs=SR, output="sos")
    return signal.sosfilt(sos, x)


def sweep_bp(x, f0, f1, rate, q=0.7):
    """State-variable band-pass whose centre falls exponentially f0 -> f1."""
    out = np.zeros_like(x)
    low = band = 0.0
    n = len(x)
    t = np.arange(n) / SR
    fc = f1 + (f0 - f1) * np.exp(-t * rate)
    fcoef = 2.0 * np.sin(np.pi * fc / SR)
    for i in range(n):
        f = fcoef[i]
        low += f * band
        high = x[i] - low - q * band
        band += f * high
        out[i] = band
    return out


def resonator(x, freq, bw):
    """Two-pole resonator (one formant). freq/bw may be arrays."""
    freq = np.broadcast_to(freq, x.shape)
    bw = np.broadcast_to(bw, x.shape)
    y = np.zeros_like(x)
    y1 = y2 = 0.0
    r = np.exp(-np.pi * bw / SR)
    c = 2 * r * np.cos(2 * np.pi * freq / SR)
    d = -r * r
    g = 1 - r
    for i in range(len(x)):
        v = g[i] * x[i] + c[i] * y1 + d[i] * y2
        y2, y1 = y1, v
        y[i] = v
    return y


def modal(dur, modes, amp=1.0):
    """Struck metal: sum of damped sines [(freq, decay_per_s, gain)]."""
    t = t_axis(dur)
    s = np.zeros_like(t)
    for f, d, g in modes:
        s += g * np.sin(2 * np.pi * f * t + rng.uniform(0, 6.28)) * np.exp(-t * d)
    return s * amp


def mix(*xs):
    """Sum signals of different lengths."""
    out = np.zeros(max(len(x) for x in xs))
    for x in xs:
        out[: len(x)] += x
    return out


def place(buf, x, at):
    i = int(at * SR)
    j = min(len(buf), i + len(x))
    if i < len(buf):
        buf[i:j] += x[: j - i]


def env_ad(n, attack, decay):
    t = np.arange(n) / SR
    a = np.clip(t / max(attack, 1e-4), 0, 1)
    return a * np.exp(-np.maximum(t - attack, 0) * decay)


def urban_ir(length, size=1.0, wet_hi=0.35, seed=0):
    """Impulse response of a street: early reflections, slap-back, tail."""
    r = np.random.default_rng(seed)
    n = int(length * SR)
    ir = np.zeros(n)
    ir[0] = 1.0
    # Early reflections: ground and the building faces either side.
    for k in range(14):
        d = r.uniform(0.006, 0.09) * size
        ir[int(d * SR)] += r.uniform(0.15, 0.45) * (1 - d / (0.1 * size + 0.01)) * r.choice([-1, 1])
    # Slap-back off the far end of the street.
    for d, g in ((0.21 * size, 0.32), (0.37 * size, 0.18), (0.58 * size, 0.1)):
        if d < length:
            ir[int(d * SR)] += g
    # Diffuse tail: low frequencies ring longest.
    t = np.arange(n) / SR
    tail = (lp(r.standard_normal(n), 700) * np.exp(-t / (0.55 * size)) * 1.4
        + bp(r.standard_normal(n), 700, 3000) * np.exp(-t / (0.28 * size)) * 0.8
        + hp(r.standard_normal(n), 3000) * np.exp(-t / (0.09 * size)) * wet_hi)
    tail *= np.clip(t / 0.02, 0, 1) # tail builds up after the direct sound
    # Energy-normalise so the reverb sits well under the direct sound.
    ir[1:] *= 0.45 / (np.sqrt(np.sum(ir[1:] ** 2)) + 1e-9)
    ir[1:] += tail[1:] * 0.55 / (np.sqrt(np.sum(tail ** 2)) + 1e-9)
    ir[0] = 0.0 # the dry signal is added separately
    return ir


def space(x, ir, wet=0.5):
    """Dry signal plus its reverb (`wet` scales the reverb)."""
    w = signal.fftconvolve(x, ir)
    dry = np.concatenate([x, np.zeros(len(w) - len(x))])
    return dry + w * wet


def finish(x, peak=0.92, drive=1.0, fade=0.02):
    x = np.tanh(x * drive) if drive != 1.0 else x
    x = x - np.mean(x)
    m = np.max(np.abs(x)) + 1e-9
    x = x / m * peak
    n = int(fade * SR)
    if n and len(x) > n:
        x[-n:] *= np.linspace(1, 0, n)
    # Trim trailing silence.
    idx = np.where(np.abs(x) > 0.0015)[0]
    if len(idx):
        x = x[: min(len(x), idx[-1] + int(0.05 * SR))]
    return x


def write(name, idx, x):
    os.makedirs(OUT, exist_ok=True)
    path = os.path.join(OUT, "%s_%d.wav" % (name, idx))
    pcm = (np.clip(x, -1, 1) * 32767).astype(np.int16)
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())
    return path


# ---------------------------------------------------------------- guns
def gunshot(p, seed):
    """p: dict of the gun's character (see GUNS)."""
    global rng
    rng = np.random.default_rng(seed)
    dur = p["dur"]
    n = int(dur * SR)
    buf = np.zeros(n)
    t = t_axis(dur)
    # Muzzle blast: impulse-shaped noise through a falling band-pass.
    burst = noise(n) * env_ad(n, 0.0004, p["blast_decay"])
    blast = sweep_bp(burst, p["blast_f0"], p["blast_f1"], p["blast_rate"], q=0.55) * 3.0
    blast += hp(burst, 2500) * p["air"] # high "pssh" of gas
    buf += blast
    # Transient: a few ms of full-scale broadband noise - the "snap" that
    # makes a shot hit hard - and the chest punch: 120-600 Hz noise body.
    T = int(0.006 * SR)
    buf[:T] += noise(T) * np.linspace(1.6, 0.2, T) * p.get("snap", 1.0)
    buf += bp(noise(n), 120, 600) * env_ad(n, 0.0008, p.get("body_decay", 30)) * p.get("body", 2.0)
    # Boom: a damped falling sine plus its octave.
    f = p["boom_hz"] * (0.45 + 0.55 * np.exp(-t * 18))
    ph = 2 * np.pi * np.cumsum(f) / SR
    buf += (np.sin(ph) + 0.3 * np.sin(2 * ph)) * np.exp(-t * p["boom_decay"]) * p["boom"]
    if p.get("boom2", 0) > 0: # a second, sub-bass slam (the heavy rifle's chest hit)
        f2 = 42 * (0.5 + 0.5 * np.exp(-t * 10))
        buf += np.sin(2 * np.pi * np.cumsum(f2) / SR) * np.exp(-t * 7) * p["boom2"]
    # Supersonic crack: N-wave right at the start.
    if p.get("crack", 0) > 0:
        L = int(0.00035 * SR)
        nw = np.linspace(1, -1, L) * p["crack"]
        buf[:L] += nw
        buf += hp(noise(n) * env_ad(n, 0.0001, 900), 4000) * p["crack"] * 0.4
    # The action cycling (pistol slide, rifle bolt).
    for at, modes, g in p.get("mech", []):
        jitter = [(fr * rng.uniform(0.97, 1.03), d, gg) for fr, d, gg in modes]
        place(buf, modal(0.08, jitter) * g, at + rng.uniform(-0.003, 0.003))
    # Saturate the dry shot (loud and punchy), then put it in the street.
    buf = np.tanh(buf / (np.max(np.abs(buf)) + 1e-9) * p["drive"])
    ir = urban_ir(p["tail"], p["size"], seed=seed + 11)
    out = space(buf, ir, p["wet"])
    # Final glue: a fast compressor (gain follows a smoothed envelope) so the
    # first 100 ms stay loud and dense instead of a single spike.
    env = np.maximum(signal.lfilter([1 - 0.995], [1, -0.995], np.abs(out)), 1e-4)
    gain = np.minimum(1.0, (0.18 / env) ** 0.45)
    hot = np.tanh(out * gain * 3.0)
    tt = np.arange(len(out)) / SR
    m = np.clip((0.26 - tt) / 0.14, 0, 1) # only the attack is squeezed; the echo decays naturally
    out = hot * m + out * (1 - m) * 0.8
    return finish(out, peak=0.98)


BOLT = [(2300, 60, 1.0), (3700, 80, 0.7), (5200, 120, 0.5), (8100, 200, 0.3)]
SLIDE = [(2900, 90, 1.0), (4600, 140, 0.6), (6900, 220, 0.35)]
GUNS = {
    # 9 mm handgun: sharp and bright, the slide clacks back.
    "shot_pistol": dict(dur=0.32, blast_decay=34, blast_f0=6500, blast_f1=800, blast_rate=40, air=0.6,
        boom_hz=120, boom_decay=26, boom=1.0, body=1.8, body_decay=32, crack=0.3, mech=[(0.02, SLIDE, 0.3)],
        tail=1.2, size=0.85, wet=0.5, drive=4.5, variants=4),
    # .44 magnum: a huge blast and boom, long roll-off.
    "shot_magnum": dict(dur=0.5, blast_decay=18, blast_f0=5500, blast_f1=320, blast_rate=22, air=0.9,
        boom_hz=82, boom_decay=15, boom=1.8, body=2.6, body_decay=18, crack=0.9, mech=[],
        tail=1.9, size=1.15, wet=0.55, drive=6.0, variants=3),
    # PDW: tight and snappy so it reads in fast bursts.
    "shot_smg": dict(dur=0.2, blast_decay=50, blast_f0=6200, blast_f1=1000, blast_rate=60, air=0.5,
        boom_hz=130, boom_decay=40, boom=0.8, body=1.6, body_decay=45, crack=0.2, mech=[(0.014, BOLT, 0.2)],
        tail=0.9, size=0.7, wet=0.4, drive=4.0, variants=5),
    # 5.56 carbine: whip-crack of the round, hard blast, chest thump, bolt clank.
    "shot_rifle": dict(dur=0.38, blast_decay=26, blast_f0=7500, blast_f1=520, blast_rate=32, air=0.8,
        boom_hz=95, boom_decay=17, boom=1.5, body=2.4, body_decay=24, crack=1.5, snap=1.4, mech=[(0.028, BOLT, 0.22)],
        tail=1.6, size=1.05, wet=0.5, drive=6.0, variants=5),
    # 12 gauge: an enormous low thump, long rolling echo.
    "shot_shotgun": dict(dur=0.6, blast_decay=13, blast_f0=4200, blast_f1=160, blast_rate=16, air=1.0,
        boom_hz=60, boom_decay=15, boom=2.0, body=3.2, body_decay=14, crack=0.0, snap=1.3, mech=[],
        tail=2.3, size=1.3, wet=0.6, drive=7.0, variants=3),
    # Rail rifle: savage crack, deep boom, very long echo down the street.
    "shot_sniper": dict(dur=0.75, blast_decay=14, blast_f0=8500, blast_f1=280, blast_rate=18, air=1.1,
        boom_hz=68, boom_decay=12, boom=2.0, body=3.0, body_decay=13, crack=2.0, snap=1.6, mech=[],
        tail=3.4, size=1.7, wet=0.65, drive=7.5, variants=3, boom2=1.4),
    # AK-47: heavier 7.62 thump than the carbine, a lower clatter of the bolt.
    "shot_ak": dict(dur=0.42, blast_decay=22, blast_f0=6200, blast_f1=380, blast_rate=26, air=0.9,
        boom_hz=78, boom_decay=15, boom=1.8, body=2.8, body_decay=20, crack=1.3, snap=1.5, mech=[(0.03, BOLT, 0.3)],
        tail=1.7, size=1.1, wet=0.5, drive=6.5, variants=5),
    # Suppressed: no crack or boom, a dull "thup" and the action cycling.
    "shot_suppressed": dict(dur=0.18, blast_decay=70, blast_f0=1800, blast_f1=500, blast_rate=50, air=0.15,
        boom_hz=140, boom_decay=55, boom=0.35, body=1.2, body_decay=60, crack=0.0, snap=0.25, mech=[(0.012, BOLT, 0.5)],
        tail=0.35, size=0.4, wet=0.15, drive=2.5, variants=4),
    # 40 mm launcher: a hollow "thoonk".
    "shot_launcher": dict(dur=0.4, blast_decay=30, blast_f0=1400, blast_f1=200, blast_rate=20, air=0.3,
        boom_hz=95, boom_decay=20, boom=2.2, body=1.5, body_decay=25, crack=0.0, snap=0.4, mech=[(0.05, SLIDE, 0.4)],
        tail=0.9, size=0.8, wet=0.35, drive=3.0, variants=2),
}


# ---------------------------------------------------------------- gun handling foley
def friction(dur, lo, hi, g=1.0):
    n = int(dur * SR)
    e = np.sin(np.pi * np.linspace(0, 1, n)) ** 0.7
    return bp(noise(n), lo, hi) * e * g


def click(f0=3200, g=1.0, dur=0.05):
    return modal(dur, [(f0, 160, 1.0), (f0 * 1.63, 230, 0.6), (f0 * 2.7, 330, 0.3)], g)


def thud(f=140, dur=0.08, g=1.0):
    t = t_axis(dur)
    return np.sin(2 * np.pi * f * t) * np.exp(-t * 60) * g + lp(noise(len(t)), 900) * np.exp(-t * 90) * 0.4 * g


def foley(name, seed):
    global rng
    rng = np.random.default_rng(seed)
    b = np.zeros(int(0.7 * SR))
    if name == "mag_out":
        place(b, click(2600, 0.8), 0.0)
        place(b, friction(0.09, 1500, 6000, 0.25), 0.01)
    elif name == "mag_in":
        place(b, friction(0.06, 1200, 5000, 0.2), 0.0)
        place(b, mix(click(2100, 1.0), thud(160, 0.08, 0.8)), 0.06)
    elif name == "slide_back":
        place(b, friction(0.07, 2000, 8000, 0.35), 0.0)
        place(b, click(3300, 0.7), 0.065)
    elif name == "slide_fwd":
        place(b, mix(click(2700, 1.0, 0.09), thud(220, 0.05, 0.5)), 0.0)
    elif name == "pump_back":
        place(b, friction(0.08, 900, 4500, 0.4), 0.0)
        place(b, mix(click(1900, 0.9), thud(120, 0.07, 0.6)), 0.07)
    elif name == "pump_fwd":
        place(b, friction(0.07, 900, 4500, 0.35), 0.0)
        place(b, mix(click(2200, 1.0), thud(140, 0.07, 0.7)), 0.065)
    elif name == "pump":
        place(b, friction(0.07, 900, 4500, 0.4), 0.0)
        place(b, mix(click(1900, 0.9), thud(120, 0.07, 0.6)), 0.07)
        place(b, friction(0.06, 900, 4500, 0.35), 0.16)
        place(b, mix(click(2200, 1.0), thud(140, 0.07, 0.7)), 0.22)
    elif name == "shell_in": # a shell thumbed into the tube: plastic slide, latch click
        place(b, friction(0.05, 700, 3500, 0.3), 0.0)
        place(b, mix(click(1700, 0.7, 0.05), thud(180, 0.05, 0.4)), 0.045)
    elif name == "rocket_load": # a fresh warhead slid into the tube
        place(b, friction(0.22, 300, 2500, 0.35), 0.0)
        place(b, mix(click(1200, 1.0, 0.1), thud(90, 0.12, 1.0)), 0.22)
    elif name == "bolt_up":
        place(b, click(2400, 0.8, 0.06), 0.0)
        place(b, friction(0.05, 1500, 5000, 0.2), 0.005)
    elif name == "cyl_open":
        place(b, click(3000, 0.6), 0.0)
        place(b, friction(0.05, 2500, 7000, 0.15), 0.02)
        place(b, click(2200, 0.5), 0.07)
    elif name == "cyl_close":
        place(b, mix(click(2500, 1.0, 0.08), thud(200, 0.05, 0.5)), 0.0)
    elif name == "cyl_spin":
        b = np.zeros(int(1.0 * SR))
        at = 0.0
        gap = 0.018
        while at < 0.9:
            place(b, click(4200 + rng.uniform(-200, 200), 0.25 * (1 - at), 0.02), at)
            at += gap
            gap *= 1.045
    elif name == "shells_out":
        for k in range(6):
            f = rng.uniform(3500, 6500)
            place(b, modal(0.25, [(f, 18, 1.0), (f * 2.76, 30, 0.5), (f * 5.4, 45, 0.25)], 0.3), 0.05 + k * rng.uniform(0.02, 0.05))
    elif name == "cloth":
        n = int(0.45 * SR)
        e = np.abs(lp(noise(n), 12)) * np.sin(np.pi * np.linspace(0, 1, n))
        b[:n] += bp(noise(n), 400, 3500) * e * 3.0
    elif name == "helmet_click":
        place(b, click(1800, 0.9, 0.04), 0.0) # plastic switch
        t = t_axis(0.12)
        beep = np.sin(2 * np.pi * (1400 + 1200 * t / 0.12) * t) * np.sin(np.pi * t / 0.12) * 0.25
        place(b, beep, 0.05)
        t = t_axis(0.2)
        place(b, hp(noise(len(t)), 2000) * np.exp(-t * 18) * 0.06, 0.05) # electronic hiss
    elif name == "reload":
        place(b, friction(0.06, 1500, 6000, 0.2), 0.0)
        place(b, click(2600, 0.8), 0.05)
        place(b, mix(click(2100, 1.0), thud(160, 0.08, 0.6)), 0.35)
    elif name == "dry_fire":
        place(b, click(3500, 0.8, 0.04), 0.0)
    space_ir = urban_ir(0.25, 0.25, seed=seed)
    return finish(space(b, space_ir, 0.15), peak=0.7)


FOLEY = {"mag_out": 3, "mag_in": 3, "slide_back": 2, "slide_fwd": 3, "pump_back": 2, "pump_fwd": 2,
    "pump": 2, "bolt_up": 2, "shell_in": 3, "rocket_load": 1, "cyl_open": 1, "cyl_close": 2, "cyl_spin": 1, "shells_out": 2,
    "cloth": 3, "helmet_click": 1, "reload": 2, "dry_fire": 2}


# ---------------------------------------------------------------- zombie voices
VOWELS = { # (F1, F2, F3) for a large, wrecked throat
    "aa": (680, 1100, 2400), "uh": (520, 950, 2300), "oo": (330, 760, 2200),
    "eh": (520, 1600, 2500), "ee": (300, 2000, 2900), "ah_hi": (900, 1500, 3000),
}


def glottal(f0, dur, jitter=0.04, shimmer=0.25, doubling=0.0, open_q=0.6):
    """Pulse train following the pitch curve f0 (array, Hz)."""
    n = int(dur * SR)
    f0 = np.broadcast_to(f0, (n,)) if np.ndim(f0) == 0 else np.interp(np.arange(n), np.linspace(0, n, len(f0)), f0)
    out = np.zeros(n)
    gate = np.zeros(n)
    i = 0
    k = 0
    while i < n:
        per = int(SR / max(f0[min(i, n - 1)], 15) * (1 + rng.normal(0, jitter)))
        per = max(per, 8)
        amp = max(0.05, 1 + rng.normal(0, shimmer))
        if doubling > 0 and k % 2:
            amp *= 1 - doubling
        o = int(per * open_q)
        # Rosenberg pulse: opening (rising cosine) then a sharp closing.
        L = min(o, n - i)
        if L > 0:
            ph = np.arange(L) / max(o, 1)
            pulse = np.where(ph < 0.8, 0.5 * (1 - np.cos(np.pi * ph / 0.8)), np.cos(np.pi * (ph - 0.8) / 0.4))
            out[i:i + L] += pulse * amp
            gate[i:i + L] = 1
        i += per
        k += 1
    d = np.diff(out, prepend=0) * 20 # derivative ~ radiated flow
    return d, gate


def tract(src, vowel_path, n, widths=(90, 120, 180), gains=(1.0, 0.7, 0.35)):
    """Run src through three formants gliding along vowel_path (list of names)."""
    pts = np.linspace(0, n, len(vowel_path))
    out = np.zeros(n)
    for fi in range(3):
        fr = np.interp(np.arange(n), pts, [VOWELS[v][fi] for v in vowel_path])
        out += resonator(src, fr, widths[fi]) * gains[fi]
    return out


def bubbles(dur, rate, g=1.0):
    n = int(dur * SR)
    b = np.zeros(n)
    count = int(dur * rate)
    for _ in range(count):
        L = rng.uniform(0.01, 0.035)
        t = t_axis(L)
        f = rng.uniform(250, 700) * (1 + 2.5 * t / L)
        x = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * rng.uniform(60, 150))
        place(b, x * rng.uniform(0.3, 1.0), rng.uniform(0, dur - L))
    return b * g


def rattle(n, lo=8, hi=20):
    """Irregular wet rattle: amplitude modulation at a wandering 8-20 Hz."""
    f = lo + (hi - lo) * (0.5 + 0.5 * lp(noise(n), 3) / 0.05).clip(0, 1)
    ph = 2 * np.pi * np.cumsum(f) / SR
    return 0.55 + 0.45 * np.sign(np.sin(ph)) * np.abs(np.sin(ph)) ** 0.5


def norm(x):
    return x / (np.max(np.abs(x)) + 1e-9)


def shape(x, drive, asym=0.3):
    return np.tanh(x * drive + asym) - np.tanh(asym)


def wavefold(x, g):
    return np.sin(x * g)


def growl(seed, big=False):
    global rng
    rng = np.random.default_rng(seed)
    dur = rng.uniform(1.1, 2.0) * (1.4 if big else 1.0)
    n = int(dur * SR)
    t = t_axis(dur)
    base = rng.uniform(55, 85) * (0.55 if big else 1.0)
    # Pitch: a lurching contour with creaky drops.
    f0 = base * (1 + 0.25 * np.sin(2 * np.pi * rng.uniform(0.5, 1.4) * t + rng.uniform(0, 6))
        + 0.12 * lp(noise(n), 6) / 0.03)
    f0 = np.clip(f0, 25, 200)
    src, gate = glottal(f0, dur, jitter=0.09, shimmer=0.45, doubling=0.55)
    breath = bp(noise(n), 300, 4000) * (0.35 + 0.65 * gate) * 0.6
    vowels = list(rng.choice(["aa", "uh", "oo", "eh"], size=4))
    v = tract(src + breath, vowels, n, widths=(110, 150, 220))
    v *= rattle(n, 6, 18)
    v = shape(norm(v) * 1.2, 1.6, 0.4)
    v += bubbles(dur, 28 if not big else 18, 0.25)
    v += norm(lp(noise(n), 160)) * 0.35 * (1.6 if big else 1.0) # chest rumble
    env = np.sin(np.pi * np.clip(t / dur, 0, 1)) ** 0.6 * (0.6 + 0.4 * lp(np.abs(noise(n)), 4) / 0.4).clip(0.2, 1.2)
    v *= env
    if big:
        lowv = signal.resample(v, int(len(v) * 1.35))[:n] # an octave-ish lower layer
        v = v * 0.6 + lowv * 0.8
    return finish(space(v, urban_ir(0.9, 0.6, seed=seed), 0.25))


def shriek(seed, dur=None, base=None, inhale=False):
    global rng
    rng = np.random.default_rng(seed)
    dur = dur or rng.uniform(0.7, 1.3)
    n = int(dur * SR)
    t = t_axis(dur)
    base = base or rng.uniform(650, 1000)
    # Fast glide up, a wavering hold, a choked fall at the end.
    contour = np.interp(t / dur, [0, 0.12, 0.7, 1.0], [0.55, 1.15, 1.0, 0.6])
    f0 = base * contour * (1 + 0.04 * np.sin(2 * np.pi * rng.uniform(9, 15) * t) + 0.05 * lp(noise(n), 20) / 0.03)
    v = np.zeros(n)
    for det, g in ((1.0, 1.0), (1.012, 0.7), (0.988, 0.7), (0.5, 0.5), (1.5, 0.3)):
        src, gate = glottal(f0 * det, dur, jitter=0.02, shimmer=0.2, doubling=0.25, open_q=0.45)
        v += src * g
    breath = hp(noise(n), 1500) * 0.9
    vt = tract(v + breath, ["ah_hi", "ee", "ah_hi", "eh"], n, widths=(200, 260, 300), gains=(1.0, 0.9, 0.6))
    vt = wavefold(norm(vt) * 1.6, 1.8) # harsh, inhuman partials
    ring = np.sin(2 * np.pi * rng.uniform(35, 80) * t)
    vt = vt * (0.65 + 0.35 * ring)
    if inhale: # a rasping in-breath first: noisy rising whistle
        L = int(0.35 * SR)
        tt = np.arange(L) / SR
        whistle = bp(noise(L), 1500, 5000) * (tt / tt[-1]) ** 2
        whistle += np.sin(2 * np.pi * np.cumsum(900 + 2500 * tt / tt[-1]) / SR) * 0.3 * (tt / tt[-1])
        vt = np.concatenate([whistle * 0.8, vt])
        n = len(vt)
        t = t_axis(n / SR)
    env = np.clip(t / 0.03, 0, 1) * np.clip((t[-1] - t) / 0.12, 0, 1)
    vt *= env
    return finish(space(vt, urban_ir(1.4, 0.9, seed=seed + 3), 0.4))


def death(seed):
    global rng
    rng = np.random.default_rng(seed)
    dur = rng.uniform(0.9, 1.4)
    n = int(dur * SR)
    t = t_axis(dur)
    f0 = rng.uniform(140, 200) * np.exp(-t * 1.6) + 30
    src, gate = glottal(f0, dur, jitter=0.12, shimmer=0.6, doubling=0.7)
    v = tract(src + bp(noise(n), 400, 3000) * 0.5 * gate, ["aa", "uh", "oo"], n)
    v = shape(norm(v) * 1.2, 1.4) * rattle(n, 10, 24)
    v += bubbles(dur, 60, 0.5) * np.linspace(0.3, 1.2, n)
    v *= np.exp(-t * 1.2) * np.clip(t / 0.02, 0, 1)
    return finish(space(v, urban_ir(0.7, 0.5, seed=seed), 0.2))


def snarl(seed):
    global rng
    rng = np.random.default_rng(seed)
    dur = rng.uniform(0.35, 0.55)
    n = int(dur * SR)
    t = t_axis(dur)
    f0 = rng.uniform(140, 230) * (1 + 0.3 * np.sin(np.pi * t / dur))
    src, gate = glottal(f0, dur, jitter=0.06, shimmer=0.35, doubling=0.4)
    v = tract(src + hp(noise(n), 1200) * 0.8, ["eh", "aa"], n, widths=(150, 200, 260))
    v = shape(norm(v) * 1.4, 1.8, 0.5)
    v *= np.clip(t / 0.015, 0, 1) * np.exp(-t * 3)
    return finish(space(v, urban_ir(0.6, 0.5, seed=seed), 0.2))


def scream_human(seed, dur=1.8):
    """Far-off survivor scream: clean vibrato, heavily distanced."""
    global rng
    rng = np.random.default_rng(seed)
    n = int(dur * SR)
    t = t_axis(dur)
    f0 = rng.uniform(420, 560) * np.interp(t / dur, [0, 0.15, 0.8, 1], [0.8, 1.1, 1.0, 0.7]) * (1 + 0.025 * np.sin(2 * np.pi * 6 * t))
    src, gate = glottal(f0, dur, jitter=0.01, shimmer=0.1)
    v = tract(src + hp(noise(n), 2000) * 0.2, ["aa", "ah_hi", "aa"], n)
    v *= np.sin(np.pi * t / dur) ** 0.5
    v = lp(v, 2500) # distance eats the highs
    return finish(space(v, urban_ir(2.5, 1.8, seed=seed), 0.9), peak=0.6)


def swarm(seed):
    global rng
    rng = np.random.default_rng(seed)
    dur = 4.0
    b = np.zeros(int(dur * SR))
    for k in range(26):
        s = shriek(seed * 100 + k, dur=rng.uniform(0.5, 1.1), base=rng.uniform(500, 1100))
        d = rng.uniform(0.3, 1.0) # distance: further = duller, quieter
        s = lp(s, 6000 * (1 - d) + 1200) * (1.1 - d)
        place(b, s, rng.uniform(0, dur - 1.2))
    for k in range(10):
        g = growl(seed * 50 + k)
        place(b, g * 0.5, rng.uniform(0, dur - 1.5))
    t = t_axis(dur)
    b *= np.clip(t / 0.6, 0, 1) * np.clip((dur - t) / 1.0, 0, 1)
    return finish(space(b, urban_ir(2.0, 1.4, seed=seed), 0.5))


def roar(seed):
    global rng
    rng = np.random.default_rng(seed)
    dur = 2.6
    n = int(dur * SR)
    t = t_axis(dur)
    f0 = rng.uniform(42, 60) * np.interp(t / dur, [0, 0.15, 0.7, 1], [0.7, 1.3, 1.1, 0.6])
    src, gate = glottal(f0, dur, jitter=0.07, shimmer=0.4, doubling=0.6)
    v = tract(src + bp(noise(n), 200, 3000) * gate * 0.8, ["uh", "aa", "aa", "oo"], n, widths=(140, 180, 260))
    v = shape(norm(v) * 1.5, 2.0, 0.3)
    hi = shriek(seed + 9, dur=dur * 0.8, base=380)
    hi = np.concatenate([np.zeros(int(0.25 * SR)), hi])[:n]
    hi = np.pad(hi, (0, max(0, n - len(hi))))
    v = v * 1.0 + hi * 0.35 + norm(lp(noise(n), 90)) * 0.5 * np.sin(np.pi * t / dur)
    v *= np.clip(t / 0.08, 0, 1) * np.clip((dur - t) / 0.5, 0, 1)
    return finish(space(v, urban_ir(2.4, 1.6, seed=seed), 0.55))


# ---------------------------------------------------------------- chainsaw
def engine(freq, dur, rattle_amt=1.0, misfire=0.0):
    """Two-stroke engine: one firing pulse per revolution (freq may be an
    array), each a thump plus a burst of exhaust noise, through a muffler
    resonance; chain rattle on top (noise gated at the tooth rate)."""
    n = int(dur * SR)
    freq = np.broadcast_to(freq, (n,)) if np.ndim(freq) == 0 else np.interp(np.arange(n), np.linspace(0, n, len(freq)), freq)
    out = np.zeros(n)
    i = 0
    while i < n:
        f = freq[min(i, n - 1)] * (1 + rng.normal(0, 0.03))
        per = int(SR / max(f, 10))
        if rng.random() > misfire:
            L = min(per * 2, n - i)
            tt = np.arange(L) / SR
            pulse = np.exp(-tt * 260) * (np.sin(2 * np.pi * 95 * tt) * 0.8 + rng.standard_normal(L) * 0.6)
            out[i:i + L] += pulse * rng.uniform(0.75, 1.1)
        i += per
    exhaust = resonator(out, 520, 220) * 1.2 + resonator(out, 1400, 500) * 0.5 + lp(out, 300) * 0.8
    ph = 2 * np.pi * np.cumsum(freq * 6.0) / SR # chain teeth pass ~6x per revolution
    chain = bp(noise(n), 2200, 7000) * (0.5 + 0.5 * np.sign(np.sin(ph))) * 0.25 * rattle_amt
    whine = np.sin(2 * np.pi * np.cumsum(freq * 2.0) / SR) * 0.06
    return exhaust + chain + whine


def loopify(x, fade=0.15):
    """Crossfade the tail into the head so the sound loops without a click."""
    n = int(fade * SR)
    head, body, tail = x[:n], x[n:-n], x[-n:]
    w = np.linspace(0, 1, n)
    return np.concatenate([body, tail * (1 - w) + head * w])


def saw_sound(kind, seed):
    global rng
    rng = np.random.default_rng(seed)
    if kind == "saw_loop": # revving hard
        t = t_axis(2.3)
        x = engine(150 + 6 * np.sin(2 * np.pi * 1.3 * t), 2.3)
        return finish(loopify(shape(norm(x) * 1.2, 1.4, 0.1)), peak=0.85, fade=0)
    if kind == "saw_idle": # lumpy idle with the odd misfire
        x = engine(46.0, 2.3, rattle_amt=0.15, misfire=0.08)
        return finish(loopify(norm(x)), peak=0.6, fade=0)
    if kind == "saw_grind": # biting into flesh and bone: the engine bogs, wet crunch
        dur = 0.75
        t = t_axis(dur)
        f = 150 - 45 * np.sin(np.pi * np.clip(t / 0.5, 0, 1)) ** 2
        x = norm(engine(f, dur, rattle_amt=1.6)) * 0.8
        for k in range(7):
            L = int(rng.uniform(0.03, 0.08) * SR)
            sq = lp(noise(L), rng.uniform(500, 1200)) * np.exp(-np.arange(L) / SR * 40) * 1.4
            place(x, sq, rng.uniform(0, dur - 0.1))
        for k in range(4):
            place(x, modal(0.05, [(rng.uniform(900, 1800), 90, 1.0), (rng.uniform(2500, 3500), 140, 0.5)], 0.6), rng.uniform(0.05, 0.6))
        x *= np.clip(t / 0.01, 0, 1) * np.clip((dur - t) / 0.12, 0, 1)
        return finish(space(shape(x, 1.5, 0.15), urban_ir(0.5, 0.4, seed=seed), 0.15), peak=0.9)
    if kind == "chainsword_swing": # whoosh plus a rev burst
        dur = 0.6
        t = t_axis(dur)
        x = norm(engine(80 + 90 * np.clip(t / 0.3, 0, 1), dur)) * 0.7
        whoosh = bp(noise(len(t)), 300, 2500) * np.sin(np.pi * np.clip(t / 0.35, 0, 1)) ** 2 * 0.9
        x = (x + whoosh) * np.clip((dur - t) / 0.2, 0, 1)
        return finish(x, peak=0.85)


SAWS = {"saw_loop": 1, "saw_idle": 1, "saw_grind": 3, "chainsword_swing": 3}


VOICES = {
    "growl": (8, lambda s: growl(s)),
    "growl_big": (3, lambda s: growl(s, big=True)),
    "zombie_shriek": (6, lambda s: shriek(s, inhale=s % 2 == 0)),
    "scream": (3, lambda s: shriek(s, dur=1.5, base=560, inhale=True)),
    "leaper_shriek": (3, lambda s: shriek(s, dur=1.2, base=1050)),
    "zombie_death": (5, death),
    "zombie_attack": (5, snarl),
    "distant_scream": (3, scream_human),
    "swarm_roar": (2, swarm),
    "boss_roar": (3, roar),
}


# ---------------------------------------------------------------- vehicles
def _seamless(x, fade):
    """Crossfade the tail into the head so the sample loops without a click."""
    n = int(fade * SR)
    head, tail = x[:n].copy(), x[-n:]
    w = np.linspace(0, 1, n)
    out = x[:-n].copy()
    out[:n] = head * w + tail * (1 - w)
    return out


def engine_loop(seed):
    """A big V8 at idle-ish revs (the game pitches it up with the rpm):
    a lumpy firing pulse train, a saw body and some intake noise."""
    global rng
    rng = np.random.default_rng(seed)
    dur = 2.25
    n = int(dur * SR)
    t = np.arange(n) / SR
    f0 = 48.0
    ph = 2 * np.pi * f0 * t
    saw = 2 * ((f0 * t) % 1.0) - 1
    body = lp(saw, 700) * 0.6 + np.sin(ph) * 0.5 + np.sin(2 * ph + 0.4) * 0.3
    # Firing pulses: 4 per cycle, uneven (the cross-plane lope).
    pulse = np.zeros(n)
    k = 0
    tt = 0.0
    while tt < dur:
        i = int(tt * SR)
        L = min(int(0.012 * SR), n - i)
        if L > 0:
            pulse[i:i + L] += np.exp(-np.arange(L) / (0.003 * SR)) * (1.0 if k % 4 != 2 else 0.65)
        k += 1
        tt += 1.0 / (f0 * 4) * (1.0 + (0.08 if k % 2 else -0.08))
    pulse = bp(pulse * 4.0 + noise(n) * 0.05, 60, 900)
    intake = bp(noise(n), 300, 1800) * 0.08
    x = body * 0.6 + pulse * 1.3 + intake
    x *= 1.0 + 0.12 * np.sin(2 * np.pi * 3.0 * t)
    x = np.tanh(x * 1.8)
    return finish(_seamless(x, 0.25), peak=0.8)


def skid_loop(seed):
    """Tyre squeal: a wavering resonant whine over a hiss of rubber."""
    global rng
    rng = np.random.default_rng(seed)
    dur = 1.6
    n = int(dur * SR)
    t = np.arange(n) / SR
    f = 1350 + 120 * np.sin(2 * np.pi * 5.5 * t) + 60 * np.sin(2 * np.pi * 13 * t)
    whine = np.sin(2 * np.pi * np.cumsum(f) / SR) * 0.5 + np.sin(2 * np.pi * np.cumsum(f * 2.02) / SR) * 0.18
    hiss = bp(noise(n), 900, 4200) * 0.6
    x = resonator(hiss, 1400, 220) * 0.6 + whine * (0.7 + 0.3 * np.sin(2 * np.pi * 2.1 * t)) + hiss * 0.4
    return finish(_seamless(np.tanh(x * 1.5), 0.2), peak=0.7)


# ---------------------------------------------------------------- main
def main():
    want = sys.argv[1:]
    jobs = []
    for name, p in GUNS.items():
        for i in range(p["variants"]):
            jobs.append((name, i, lambda s, p=p: gunshot(p, s)))
    for name, count in FOLEY.items():
        for i in range(count):
            jobs.append((name, i, lambda s, name=name: foley(name, s)))
    for name, count in SAWS.items():
        for i in range(count):
            jobs.append((name, i, lambda s, name=name: saw_sound(name, s)))
    for name, fn in (("engine_loop", engine_loop), ("skid_loop", skid_loop)):
        jobs.append((name, 0, fn))
    for name, (count, fn) in VOICES.items():
        for i in range(count):
            jobs.append((name, i, fn))
    done = 0
    for k, (name, i, fn) in enumerate(jobs):
        if want and not any(name.startswith(w) for w in want):
            continue
        seed = abs(hash(name)) % 10000 * 0 + sum(map(ord, name)) * 31 + i * 977
        x = fn(seed)
        write(name, i, x)
        done += 1
        print("%-16s %d  %.2fs" % (name, i, len(x) / SR))
    print("wrote", done, "files to", OUT)


if __name__ == "__main__":
    main()
