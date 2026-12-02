"""Synthesise the weapon and wildlife sound effects (original audio, Python stdlib only).
Usage: python3 tools/make_sounds_wildlife.py <out_dir>        (e.g. assets/audio)

Recipes reuse the helpers of make_sounds.py:
  rifle      - supersonic crack + muzzle boom + action click + outdoor slap-back echo; magazine / bolt foley
  bow        - wood creak grains while drawing, string twang modes on release
  impacts    - arrow / spear / bullet into wood, earth and flesh
  wildlife   - voiced calls from a glottal pulse train through formant filters (howl, growl, snarl, yelp, roar),
               breath huffs, soft paw thuds
Variants are written as name_0, name_1 ... and picked at random by the game (Sfx).
"""
import math, random, sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_sounds import SR, save, zeros, noise, lowpass, highpass, bandpass, env_exp, mode, mix, mul, scale, fade_out


def tanh_sat(x, drive=2.0):
    return [math.tanh(s * drive) for s in x]


def echo(x, taps):
    """taps: [(delay_s, gain, lowpass_hz)] - outdoor reflections off trees and terrain."""
    out = list(x) + [0.0] * int(max(t[0] for t in taps) * SR + 1)
    for (d, g, fc) in taps:
        y = lowpass(x, fc)
        o = int(d * SR)
        for i, s in enumerate(y):
            out[o + i] += s * g
    return out


def glide(n, f0, f1, curve=1.0):
    return [f0 + (f1 - f0) * (i / n) ** curve for i in range(n)]


def voice(freqs, rnd, jitter=0.01, shimmer=0.1, breath=0.15):
    """Glottal pulse train following a frequency contour (a list per sample), plus breath noise."""
    out = []
    ph = 0.0
    j = 1.0
    for i, f in enumerate(freqs):
        if i % 400 == 0:
            j = 1.0 + rnd.uniform(-jitter, jitter)
        ph += f * j / SR
        frac = ph - math.floor(ph)
        pulse = (1.0 - frac * 2.0)            # sawtooth: rich harmonics
        amp = 1.0 + rnd.uniform(-shimmer, shimmer)
        out.append(pulse * amp + rnd.uniform(-1, 1) * breath)
    return out


def formants(x, fs, qs=None, gains=None):
    qs = qs or [5.0] * len(fs)
    gains = gains or [1.0] * len(fs)
    parts = [scale(bandpass(x, f, q), g) for f, q, g in zip(fs, qs, gains)]
    return mix(*parts)


def envelope(n, points):
    """Piecewise-linear envelope: points = [(t_frac, gain), ...]."""
    out = []
    k = 0
    for i in range(n):
        t = i / n
        while k < len(points) - 2 and t > points[k + 1][0]:
            k += 1
        (t0, g0), (t1, g1) = points[k], points[k + 1]
        u = 0.0 if t1 == t0 else min(1.0, max(0.0, (t - t0) / (t1 - t0)))
        out.append(g0 + (g1 - g0) * u)
    return out


# ------------------------------------------------------------------ rifle

def ak_fire(seed):
    rnd = random.Random(seed)
    n = int(0.09 * SR)
    crack = mul(highpass(noise(n, rnd), 1800), env_exp(n, 0.006, 0.0003))
    boom = mul(lowpass(noise(int(0.3 * SR), rnd), 260), env_exp(int(0.3 * SR), 0.07, 0.001))
    thump = mode(int(0.25 * SR), 52 + rnd.uniform(-4, 4), 0.06)
    body = mul(bandpass(noise(int(0.15 * SR), rnd), 900, 1.2), env_exp(int(0.15 * SR), 0.025, 0.0005))
    click = mul(bandpass(noise(int(0.02 * SR), rnd), 3800, 4), env_exp(int(0.02 * SR), 0.004))
    shot = mix(scale(crack, 1.2), scale(boom, 2.2), scale(thump, 1.6), scale(body, 0.9), scale(click, 0.25),
               at=[0, 0, 0, 0, int(0.028 * SR)])
    shot = tanh_sat(shot, 1.6)
    tail = mul(lowpass(noise(int(0.9 * SR), rnd), 700), env_exp(int(0.9 * SR), 0.22, 0.02))
    shot = mix(shot, scale(tail, 0.35), at=[0, int(0.03 * SR)])
    shot = echo(shot, [(0.16 + rnd.uniform(0, 0.04), 0.28, 1400), (0.37 + rnd.uniform(0, 0.08), 0.16, 900), (0.7, 0.08, 600)])
    fade_out(shot, 0.2)
    return shot


def metal_click(rnd, dur=0.04, f=(3200, 5100, 7300), decay=0.012, amp=1.0):
    n = int(dur * SR)
    parts = [mode(n, fr * rnd.uniform(0.95, 1.05), decay * rnd.uniform(0.8, 1.2), 1.0 / (k + 1), rnd.uniform(0, 6)) for k, fr in enumerate(f)]
    hit = mul(highpass(noise(n, rnd), 2500), env_exp(n, 0.002))
    return scale(mix(*parts, scale(hit, 0.8)), amp)


def scrape(rnd, dur, fc=2200, q=1.5, amp=0.4):
    n = int(dur * SR)
    e = envelope(n, [(0, 0), (0.15, 1), (0.85, 0.8), (1, 0)])
    return scale(mul(bandpass(noise(n, rnd), fc, q), e), amp)


def ak_dry(seed=40):
    rnd = random.Random(seed)
    return mix(metal_click(rnd, 0.05, (2400, 4100, 6200), 0.01), zeros(0.08))


def ak_mag_out(seed=41):
    rnd = random.Random(seed)
    return mix(metal_click(rnd, 0.05), scrape(rnd, 0.16, 1800), metal_click(rnd, 0.06, (900, 1700, 2600), 0.02, 0.6),
               at=[0, int(0.03 * SR), int(0.2 * SR)])


def ak_mag_in(seed=42):
    rnd = random.Random(seed)
    clunk = mix(mode(int(0.12 * SR), 310, 0.03, 1.0), mode(int(0.12 * SR), 820, 0.02, 0.5), metal_click(rnd, 0.08, (1900, 3300, 5200), 0.02))
    return mix(scrape(rnd, 0.12, 2000, amp=0.3), tanh_sat(clunk, 1.5), at=[0, int(0.1 * SR)])


def ak_bolt(seed=43):
    rnd = random.Random(seed)
    back = mix(metal_click(rnd, 0.05, (2100, 3600, 5600)), scrape(rnd, 0.1, 2600, amp=0.35))
    fwd = tanh_sat(mix(metal_click(rnd, 0.08, (1500, 2900, 4800), 0.025), mode(int(0.08 * SR), 420, 0.02, 0.7)), 1.8)
    return mix(back, fwd, at=[0, int(0.19 * SR)])


def shell_casing(seed):
    rnd = random.Random(seed)
    out = zeros(0.45)
    t = 0
    a = 1.0
    for b in range(3):
        tink = mix(*[mode(int(0.12 * SR), f * rnd.uniform(0.97, 1.03), 0.04, 1 / (k + 1)) for k, f in enumerate((4200, 6900, 9300))])
        out = mix(out, scale(tink, a), at=[0, t])
        t += int(rnd.uniform(0.07, 0.12) * SR / (b + 1))
        a *= 0.45
    return out


def bullet_hit(seed):
    rnd = random.Random(seed)
    n = int(0.25 * SR)
    puff = mul(lowpass(noise(n, rnd), 900), env_exp(n, 0.05, 0.001))
    snap = mul(highpass(noise(int(0.02 * SR), rnd), 2000), env_exp(int(0.02 * SR), 0.004))
    grit = []
    for i in range(n):
        grit.append(rnd.uniform(-1, 1) if rnd.random() < 0.02 * math.exp(-i / (0.05 * SR)) else 0.0)
    return mix(scale(puff, 1.0), scale(snap, 0.6), scale(highpass(grit, 1500), 0.5))


# ------------------------------------------------------------------ bow and spear

def bow_draw(seed=50):
    rnd = random.Random(seed)
    dur = 0.85
    n = int(dur * SR)
    out = [0.0] * n
    t = 0.05
    while t < dur - 0.05:
        i = int(t * SR)
        g = 0.3 + 0.7 * (t / dur)
        grain = mix(mode(int(0.03 * SR), rnd.uniform(700, 1100), 0.006, g), mode(int(0.03 * SR), rnd.uniform(1600, 2400), 0.004, g * 0.5))
        for k, s in enumerate(grain):
            if i + k < n:
                out[i + k] += s
        t += rnd.uniform(0.012, 0.05) * (1.2 - t / dur)
    stretch = mul(bandpass(noise(n, rnd), 1300, 2.0), envelope(n, [(0, 0), (0.3, 0.15), (1, 0.3)]))
    return mix(scale(out, 0.6), stretch)


def bow_release(seed=51):
    rnd = random.Random(seed)
    n = int(0.45 * SR)
    twang = mix(mode(n, 98, 0.09, 1.0), mode(n, 196, 0.06, 0.6), mode(n, 297, 0.04, 0.35), mode(n, 410, 0.03, 0.2))
    thump = mul(lowpass(noise(int(0.06 * SR), rnd), 400), env_exp(int(0.06 * SR), 0.01))
    whoosh = mul(bandpass(noise(int(0.25 * SR), rnd), 1500, 0.8), envelope(int(0.25 * SR), [(0, 0), (0.2, 1), (1, 0)]))
    return mix(scale(twang, 0.8), scale(thump, 1.2), scale(whoosh, 0.35), at=[0, 0, int(0.02 * SR)])


def thrust(seed):
    rnd = random.Random(seed)
    n = int(0.28 * SR)
    sweep_ = [0.0] * n
    src = noise(n, rnd)
    lo = 0.0
    for i in range(n):
        t = i / n
        fc = 500 + 2500 * math.sin(t * math.pi)
        a = math.exp(-2 * math.pi * fc / SR)
        lo = (1 - a) * src[i] + a * lo
        sweep_[i] = lo * math.sin(t * math.pi) ** 1.5
    return sweep_


def arrow_hit_wood(seed):
    rnd = random.Random(seed)
    n = int(0.3 * SR)
    return mix(mode(n, 190 * rnd.uniform(0.9, 1.1), 0.05, 1.0), mode(n, 470, 0.03, 0.5), mode(n, 1250, 0.012, 0.3),
               scale(mul(highpass(noise(int(0.02 * SR), rnd), 1500), env_exp(int(0.02 * SR), 0.003)), 0.8))


def hit_flesh(seed):
    rnd = random.Random(seed)
    n = int(0.22 * SR)
    thud = mul(lowpass(noise(n, rnd), 320), env_exp(n, 0.04, 0.001))
    body = mode(n, 85 * rnd.uniform(0.9, 1.1), 0.05, 0.8)
    wet = mul(bandpass(noise(n, rnd), 1100, 1.0), env_exp(n, 0.02))
    return tanh_sat(mix(scale(thud, 1.5), body, scale(wet, 0.4)), 1.4)


def hit_ground(seed):
    rnd = random.Random(seed)
    n = int(0.2 * SR)
    return mix(mul(lowpass(noise(n, rnd), 600), env_exp(n, 0.03, 0.001)), scale(mode(n, 120, 0.03), 0.4))


# ------------------------------------------------------------------ wildlife

def wolf_howl(seed):
    rnd = random.Random(seed)
    dur = rnd.uniform(2.6, 3.4)
    n = int(dur * SR)
    base = rnd.uniform(360, 420)
    peak = base * rnd.uniform(1.28, 1.42)
    freqs = []
    for i in range(n):
        t = i / n
        if t < 0.22:
            f = base + (peak - base) * math.sin(t / 0.22 * math.pi / 2)
        elif t < 0.75:
            f = peak + 6 * math.sin(i / SR * 2 * math.pi * 5.2)
        else:
            u = (t - 0.75) / 0.25
            f = peak - (peak - base * 0.82) * u ** 1.3
        freqs.append(f)
    src = []
    ph = 0.0
    for i, f in enumerate(freqs):     # howls are nearly pure tones: sum of few harmonics, not a buzzy pulse
        ph += f / SR
        src.append(math.sin(2 * math.pi * ph) + 0.28 * math.sin(4 * math.pi * ph) + 0.1 * math.sin(6 * math.pi * ph))
    breath = scale(bandpass(noise(n, rnd), 900, 1.0), 0.04)
    e = envelope(n, [(0, 0), (0.12, 0.9), (0.6, 1.0), (0.85, 0.7), (1, 0)])
    out = mul(mix(src, breath), e)
    out = echo(out, [(0.21, 0.3, 2000), (0.47, 0.2, 1400), (0.9, 0.12, 900)])
    fade_out(out, 0.4)
    return out


def growl(seed, f0=55, dur=1.3, form=(260, 620, 1500), rough=0.45):
    rnd = random.Random(seed)
    n = int(dur * SR)
    freqs = [f0 * (1 + 0.15 * math.sin(i / SR * 2 * math.pi * 3.1)) for i in range(n)]
    src = voice(freqs, rnd, jitter=0.12, shimmer=0.5, breath=rough)
    out = formants(src, form, [3.0, 4.0, 5.0], [1.0, 0.6, 0.25])
    e = envelope(n, [(0, 0), (0.15, 0.8), (0.5, 1.0), (0.8, 0.9), (1, 0)])
    return tanh_sat(mul(out, e), 2.0)


def snarl(seed):
    rnd = random.Random(seed)
    g = growl(seed, 95, 0.5, (450, 1100, 2400), 0.7)
    n = int(0.06 * SR)
    snap = tanh_sat(mix(mode(n, 900, 0.01), mode(n, 2100, 0.006, 0.6), mul(highpass(noise(n, rnd), 1500), env_exp(n, 0.004))), 2.0)
    return mix(g, scale(snap, 1.2), at=[0, int(0.38 * SR)])


def yelp(seed):
    rnd = random.Random(seed)
    n = int(0.32 * SR)
    src = voice(glide(n, 980, 560, 0.6), rnd, 0.02, 0.1, 0.2)
    return mul(formants(src, (1100, 2500), [3, 4], [1, 0.4]), envelope(n, [(0, 0), (0.05, 1), (0.6, 0.7), (1, 0)]))


def wolf_death(seed=70):
    rnd = random.Random(seed)
    n = int(1.0 * SR)
    src = voice(glide(n, 720, 280, 0.8), rnd, 0.04, 0.2, 0.3)
    return mul(formants(src, (800, 1900), [3, 4], [1, 0.3]), envelope(n, [(0, 0), (0.05, 1), (0.5, 0.5), (1, 0)]))


def bear_roar(seed):
    rnd = random.Random(seed)
    dur = rnd.uniform(1.5, 2.0)
    n = int(dur * SR)
    freqs = [(80 + 45 * math.sin(min(1.0, i / n * 1.6) * math.pi)) * (1 + 0.04 * math.sin(i / SR * 40)) for i in range(n)]
    src = voice(freqs, rnd, jitter=0.18, shimmer=0.6, breath=0.9)
    out = formants(src, (380, 900, 2300), [2.5, 3.0, 4.0], [1.0, 0.7, 0.3])
    low = scale(lowpass(src, 180), 0.6)
    e = envelope(n, [(0, 0), (0.12, 0.7), (0.4, 1.0), (0.85, 0.7), (1, 0)])
    out = tanh_sat(mul(mix(out, low), e), 2.4)
    return echo(out, [(0.25, 0.22, 1200), (0.55, 0.12, 800)])


def bear_huff(seed):
    rnd = random.Random(seed)
    out = zeros(0.1)
    t = 0
    for k in range(3):
        n = int(rnd.uniform(0.14, 0.2) * SR)
        h = mul(lowpass(noise(n, rnd), 700), envelope(n, [(0, 0), (0.1, 1), (1, 0)]))
        h = mix(h, scale(mul(lowpass(voice([70] * n, rnd, 0.2, 0.5, 0.3), 300), envelope(n, [(0, 0), (0.1, 1), (1, 0)])), 0.4))
        out = mix(out, h, at=[0, t])
        t += n + int(rnd.uniform(0.08, 0.16) * SR)
    return out


def bear_hurt(seed):
    rnd = random.Random(seed)
    n = int(0.6 * SR)
    src = voice(glide(n, 140, 90), rnd, 0.2, 0.5, 0.7)
    return tanh_sat(mul(formants(src, (420, 1000), [2.5, 3], [1, 0.5]), envelope(n, [(0, 0), (0.06, 1), (1, 0)])), 2.0)


def bear_death(seed=90):
    rnd = random.Random(seed)
    n = int(1.6 * SR)
    src = voice(glide(n, 120, 55, 0.7), rnd, 0.2, 0.5, 0.8)
    return mul(formants(src, (350, 850), [2.5, 3], [1, 0.4]), envelope(n, [(0, 0), (0.08, 1), (0.6, 0.6), (1, 0)]))


def paw_step(seed, heavy=False):
    rnd = random.Random(seed)
    n = int(0.12 * SR)
    thud = mul(lowpass(noise(n, rnd), 380 if heavy else 650), env_exp(n, 0.025 if heavy else 0.015, 0.002))
    leaves = mul(highpass(noise(n, rnd), 2500), env_exp(n, 0.02))
    return mix(scale(thud, 1.0), scale(leaves, 0.15))


def player_hurt(seed):
    rnd = random.Random(seed)
    n = int(0.28 * SR)
    src = voice(glide(n, 170, 120), rnd, 0.05, 0.2, 0.35)
    return mul(formants(src, (550, 1400, 2600), [4, 5, 6], [1, 0.5, 0.2]), envelope(n, [(0, 0), (0.08, 1), (1, 0)]))


def hitmarker():
    rnd = random.Random(99)
    return metal_click(rnd, 0.03, (2600, 4400), 0.006, 1.0)


if __name__ == "__main__":
    for k in range(3):
        save("ak_fire_%d" % k, ak_fire(10 + k), -1.0)
        save("shell_casing_%d" % k, shell_casing(20 + k), -14.0)
        save("bullet_hit_%d" % k, bullet_hit(30 + k), -6.0)
        save("hit_flesh_%d" % k, hit_flesh(60 + k), -3.0)
        save("arrow_hit_%d" % k, arrow_hit_wood(55 + k), -4.0)
        save("hit_ground_%d" % k, hit_ground(65 + k), -6.0)
        save("thrust_%d" % k, thrust(57 + k), -9.0)
        save("paw_step_%d" % k, paw_step(75 + k), -10.0)
        save("bear_step_%d" % k, paw_step(78 + k, True), -6.0)
    save("ak_dry", ak_dry(), -6.0)
    save("ak_mag_out", ak_mag_out(), -5.0)
    save("ak_mag_in", ak_mag_in(), -3.0)
    save("ak_bolt", ak_bolt(), -3.0)
    save("bow_draw", bow_draw(), -8.0)
    save("bow_release", bow_release(), -3.0)
    for k in range(2):
        save("wolf_howl_%d" % k, wolf_howl(80 + k), -2.0)
        save("wolf_growl_%d" % k, growl(84 + k), -3.0)
        save("wolf_snarl_%d" % k, snarl(86 + k), -2.0)
        save("wolf_yelp_%d" % k, yelp(88 + k), -4.0)
        save("bear_roar_%d" % k, bear_roar(92 + k), -1.0)
        save("bear_huff_%d" % k, bear_huff(94 + k), -4.0)
        save("bear_hurt_%d" % k, bear_hurt(96 + k), -2.0)
        save("player_hurt_%d" % k, player_hurt(98 + k), -6.0)
    save("wolf_death", wolf_death(), -3.0)
    save("bear_death", bear_death(), -2.0)
    save("hitmarker", hitmarker(), -12.0)
