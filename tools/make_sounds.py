"""Synthesise the game's original sound effects (no recorded samples, Python stdlib only).
Usage: python3 tools/make_sounds.py <out_dir>          (e.g. assets/audio)

Physical-ish recipes: filtered noise bursts for contact, decaying resonant modes for wood / stone bodies,
granular crackle for splintering and crumbling, slowly modulated filtered noise for surf and wind.
"""
import math, os, random, struct, sys, wave

SR = 44100
out_dir = sys.argv[1] if len(sys.argv) > 1 else "assets/audio"


def save(name, data, gain_db=-1.0):
    os.makedirs(out_dir, exist_ok=True)
    peak = max(1e-9, max(abs(x) for x in data))
    g = (10 ** (gain_db / 20.0)) / peak
    with wave.open(os.path.join(out_dir, name + ".wav"), "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes(b"".join(struct.pack("<h", int(max(-1.0, min(1.0, x * g)) * 32767)) for x in data))
    print("wrote", name, "%.2fs" % (len(data) / SR))


def zeros(sec):
    return [0.0] * int(sec * SR)


def noise(n, rnd):
    return [rnd.uniform(-1, 1) for _ in range(n)]


def lowpass(x, fc):
    a = math.exp(-2 * math.pi * fc / SR)
    y = 0.0; out = []
    for s in x:
        y = (1 - a) * s + a * y
        out.append(y)
    return out


def highpass(x, fc):
    lp = lowpass(x, fc)
    return [a - b for a, b in zip(x, lp)]


def bandpass(x, f0, q):
    """RBJ biquad band-pass (constant 0 dB peak)."""
    w0 = 2 * math.pi * f0 / SR
    alpha = math.sin(w0) / (2 * q)
    b0, b1, b2 = alpha, 0.0, -alpha
    a0, a1, a2 = 1 + alpha, -2 * math.cos(w0), 1 - alpha
    b0 /= a0; b1 /= a0; b2 /= a0; a1 /= a0; a2 /= a0
    x1 = x2 = y1 = y2 = 0.0; out = []
    for s in x:
        y = b0 * s + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        x2, x1 = x1, s; y2, y1 = y1, y
        out.append(y)
    return out


def env_exp(n, decay, attack=0.002):
    na = max(1, int(attack * SR))
    return [(i / na if i < na else 1.0) * math.exp(-max(0, i - na) / (decay * SR)) for i in range(n)]


def mode(n, f, decay, amp=1.0, phase=0.0, drift=0.0):
    return [amp * math.sin(2 * math.pi * f * (1 + drift * i / SR) * i / SR + phase) * math.exp(-i / (decay * SR)) for i in range(n)]


def mix(*tracks, at=None):
    n = max(len(t) + (at[k] if at else 0) for k, t in enumerate(tracks))
    out = [0.0] * n
    for k, t in enumerate(tracks):
        o = at[k] if at else 0
        for i, s in enumerate(t):
            out[o + i] += s
    return out


def mul(a, b):
    return [x * y for x, y in zip(a, b)]


def scale(a, g):
    return [x * g for x in a]


def fade_out(a, sec):
    n = int(sec * SR)
    for i in range(n):
        a[-n + i] *= 1 - i / n
    return a


# ------------------------------------------------------------------ gathering

def axe_hit(seed):
    rnd = random.Random(seed)
    n = int(0.45 * SR)
    click = mul(highpass(noise(n, rnd), 2500), env_exp(n, 0.004, 0.0005))
    body = mul(bandpass(noise(n, rnd), rnd.uniform(650, 900), 1.6), env_exp(n, 0.035, 0.001))
    thud = mix(mode(n, rnd.uniform(105, 130), 0.09, 1.0), mode(n, rnd.uniform(220, 260), 0.06, 0.6),
               mode(n, rnd.uniform(430, 520), 0.035, 0.45))
    thud = mul(thud, env_exp(n, 1.0, 0.001))
    chips = [0.0] * n
    for k in range(rnd.randint(4, 7)):  # little splinters flying off
        t = int(rnd.uniform(0.01, 0.12) * SR)
        g = rnd.uniform(0.1, 0.3)
        for i in range(int(0.006 * SR)):
            if t + i < n:
                chips[t + i] += g * rnd.uniform(-1, 1) * math.exp(-i / (0.0015 * SR))
    chips = highpass(chips, 1800)
    return mix(scale(click, 0.5), scale(body, 1.2), scale(thud, 0.9), chips)


def pick_hit(seed):
    rnd = random.Random(seed)
    n = int(0.6 * SR)
    click = mul(highpass(noise(n, rnd), 3500), env_exp(n, 0.003, 0.0003))
    ring = mix(*[mode(n, f * rnd.uniform(0.97, 1.03), d, a) for f, d, a in
                 ((1720, 0.09, 0.5), (2630, 0.07, 0.4), (3980, 0.05, 0.3), (5400, 0.03, 0.2))])
    grit = mul(bandpass(noise(n, rnd), 2600, 0.9), env_exp(n, 0.05, 0.001))
    thud = mul(mode(n, rnd.uniform(140, 170), 0.06), env_exp(n, 1.0))
    debris = [0.0] * n
    for k in range(rnd.randint(6, 10)):  # gravel bouncing
        t = int(rnd.uniform(0.04, 0.35) * SR)
        g = rnd.uniform(0.05, 0.18)
        f = rnd.uniform(2500, 5000)
        for i in range(int(0.012 * SR)):
            if t + i < n:
                debris[t + i] += g * math.sin(2 * math.pi * f * i / SR) * math.exp(-i / (0.002 * SR))
    return mix(scale(click, 0.7), scale(ring, 0.35), scale(grit, 1.0), scale(thud, 0.8), debris)


def tree_crack():
    rnd = random.Random(3)
    n = int(1.6 * SR)
    out = [0.0] * n
    # creak: a slowly rising, rough friction tone
    ph = 0.0
    for i in range(n):
        t = i / SR
        f = 70 + 60 * t + 12 * math.sin(t * 23)
        ph += 2 * math.pi * f / SR
        rough = 1.0 if (math.sin(ph) > 0.2 * math.sin(t * 310)) else -0.6
        amp = min(1.0, t / 0.3) * (0.4 + 0.6 * rnd.random() ** 3)
        out[i] = rough * amp * 0.25
    out = bandpass(out, 420, 0.8)
    # splintering cracks accelerating toward the end
    cr = [0.0] * n
    t = 0.15
    while t < 1.55:
        s = int(t * SR)
        g = rnd.uniform(0.3, 1.0) * (0.4 + t / 1.6)
        for i in range(int(0.02 * SR)):
            if s + i < n:
                cr[s + i] += g * rnd.uniform(-1, 1) * math.exp(-i / (0.004 * SR))
        t += rnd.uniform(0.02, 0.16) * (1.6 - t)
    cr = bandpass(cr, 1500, 0.7)
    return fade_out(mix(scale(out, 1.0), scale(cr, 1.3)), 0.2)


def tree_fall():
    rnd = random.Random(4)
    n = int(2.6 * SR)
    # swish of branches through the air, then the heavy impact and branches crunching
    swish = mul(bandpass(noise(n, rnd), 900, 0.5), [min(1, i / (0.6 * SR)) * (1.0 if i < 0.75 * SR else math.exp(-(i - 0.75 * SR) / (0.08 * SR))) for i in range(n)])
    imp_at = int(0.75 * SR)
    m = n - imp_at
    boom = mix(mode(m, 48, 0.45, 1.0), mode(m, 72, 0.3, 0.7), mode(m, 115, 0.18, 0.4))
    boom = mul(boom, env_exp(m, 1.0, 0.004))
    thump = mul(lowpass(noise(m, rnd), 300), env_exp(m, 0.12, 0.002))
    crunch = [0.0] * m
    for k in range(140):
        s = int(abs(rnd.gauss(0, 0.35)) * SR)
        g = rnd.uniform(0.05, 0.4) * math.exp(-s / (0.6 * SR))
        for i in range(int(0.015 * SR)):
            if s + i < m:
                crunch[s + i] += g * rnd.uniform(-1, 1) * math.exp(-i / (0.003 * SR))
    crunch = bandpass(crunch, 1800, 0.6)
    leaves = mul(highpass(noise(m, rnd), 3000), env_exp(m, 0.5, 0.01))
    tail = mix(scale(boom, 1.2), scale(thump, 1.4), scale(crunch, 1.0), scale(leaves, 0.12))
    return fade_out(mix(scale(swish, 0.35), tail, at=[0, imp_at]), 0.3)


def rock_break():
    rnd = random.Random(5)
    n = int(1.4 * SR)
    crack = mul(highpass(noise(n, rnd), 1200), env_exp(n, 0.02, 0.0005))
    rumble = mul(lowpass(noise(n, rnd), 180), env_exp(n, 0.35, 0.01))
    grains = [0.0] * n
    for k in range(260):
        s = int(abs(rnd.gauss(0.05, 0.3)) * SR)
        g = rnd.uniform(0.03, 0.3) * math.exp(-s / (0.5 * SR))
        f = rnd.uniform(1500, 6000)
        for i in range(int(0.01 * SR)):
            if s + i < n:
                grains[s + i] += g * math.sin(2 * math.pi * f * i / SR) * math.exp(-i / (0.0025 * SR))
    thud = mul(mode(n, 85, 0.2), env_exp(n, 1.0, 0.002))
    return fade_out(mix(scale(crack, 1.0), scale(rumble, 2.5), grains, scale(thud, 1.0)), 0.25)


def swing():
    rnd = random.Random(6)
    n = int(0.3 * SR)
    src = noise(n, rnd)
    out = []
    # swept band-pass whoosh
    x1 = x2 = y1 = y2 = 0.0
    for i in range(n):
        t = i / n
        f0 = 300 + 1400 * math.sin(t * math.pi)
        w0 = 2 * math.pi * f0 / SR; alpha = math.sin(w0) / (2 * 1.2)
        b0, b2 = alpha, -alpha; a0, a1, a2 = 1 + alpha, -2 * math.cos(w0), 1 - alpha
        y = (b0 * src[i] + b2 * x2 - a1 * y1 - a2 * y2) / a0
        x2, x1 = x1, src[i]; y2, y1 = y1, y
        out.append(y * math.sin(t * math.pi) ** 2)
    return out


def wrong_tool():
    rnd = random.Random(7)
    n = int(0.25 * SR)
    return mix(mul(bandpass(noise(n, rnd), 1100, 2.0), env_exp(n, 0.02)), mul(mode(n, 190, 0.05), env_exp(n, 1.0)))


# ------------------------------------------------------------------ pickups / loot

def pickup_wood():
    rnd = random.Random(8)
    n = int(0.4 * SR)
    a = mix(mode(n, 310, 0.05, 1.0), mode(n, 690, 0.03, 0.5), mul(bandpass(noise(n, rnd), 900, 1.5), env_exp(n, 0.02)))
    b = mix(mode(n, 260, 0.05, 0.8), mode(n, 600, 0.03, 0.4), mul(bandpass(noise(n, rnd), 800, 1.5), env_exp(n, 0.02)))
    return mix(a, scale(b, 0.8), at=[0, int(0.07 * SR)])


def pickup_stone():
    rnd = random.Random(9)
    n = int(0.35 * SR)
    clacks = []
    for k, t in enumerate((0.0, 0.05, 0.09)):
        f = rnd.uniform(1800, 3200)
        c = mix(mode(n, f, 0.02, 0.6), mul(highpass(noise(n, rnd), 2000), env_exp(n, 0.006)), mode(n, 220, 0.03, 0.4))
        clacks.append(scale(c, 1.0 - k * 0.25))
    return mix(*clacks, at=[0, int(0.05 * SR), int(0.09 * SR)])


def cloth_rustle(seed=10, dur=0.45):
    rnd = random.Random(seed)
    n = int(dur * SR)
    src = bandpass(noise(n, rnd), 2400, 0.6)
    env = []
    for i in range(n):
        t = i / n
        env.append(math.sin(t * math.pi) ** 1.5 * (0.6 + 0.4 * math.sin(t * 37 + rnd.random() * 0.3)))
    crinkle = [0.0] * n
    for k in range(25):
        s = rnd.randint(0, n - 400)
        for i in range(300):
            crinkle[s + i] += rnd.uniform(-0.3, 0.3) * math.exp(-i / 60)
    return mix(mul(src, env), highpass(crinkle, 3000))


def crate_open():
    rnd = random.Random(11)
    n = int(1.1 * SR)
    out = [0.0] * n
    ph = 0.0
    for i in range(int(0.55 * SR)):   # hinge / wood creak
        t = i / SR
        f = 180 + 260 * t + 25 * math.sin(t * 40)
        ph += 2 * math.pi * f / SR
        stick = 1.0 if rnd.random() < 0.6 else 0.3
        out[i] = math.sin(ph) * (math.sin(ph * 2.01) * 0.5 + 0.5) * stick * min(1, t / 0.05) * (1 - t / 0.55)
    out = bandpass(out, 700, 0.9)
    m = n - int(0.55 * SR)
    knock = mix(mode(m, 150, 0.08), mode(m, 340, 0.05, 0.5), mul(bandpass(noise(m, rnd), 600, 1.0), env_exp(m, 0.03)))
    return fade_out(mix(scale(out, 0.6), scale(knock, 0.8), at=[0, int(0.55 * SR)]), 0.1)


def wake_breath():
    """A slow waking inhale / exhale, filtered noise shaped like breath."""
    rnd = random.Random(12)
    n = int(2.4 * SR)
    src = noise(n, rnd)
    a = bandpass(src, 1300, 0.7)
    b = bandpass(src, 650, 0.9)
    env = []
    for i in range(n):
        t = i / SR
        inhale = math.exp(-((t - 0.55) / 0.32) ** 2)
        exhale = 0.75 * math.exp(-((t - 1.55) / 0.42) ** 2)
        env.append(inhale + exhale)
    return mul(mix(a, scale(b, 0.6)), env)


# ------------------------------------------------------------------ ambience (seamless loops)

def loop_crossfade(x, sec):
    n = int(sec * SR)
    body = x[:-n]
    for i in range(n):
        t = i / n
        body[i] = body[i] * t + x[len(x) - n + i] * (1 - t)
    return body


def surf_loop():
    rnd = random.Random(13)
    dur = 24.0 + 3.0
    n = int(dur * SR)
    src = noise(n, rnd)
    low = lowpass(src, 500)
    hiss = bandpass(src, 2200, 0.5)
    out = [0.0] * n
    # waves: each a swell then a hissing wash
    t = 0.0
    waves = []
    while t < dur:
        waves.append((t, rnd.uniform(0.6, 1.0), rnd.uniform(4.5, 7.5)))
        t += rnd.uniform(5.0, 8.0)
    for i in range(n):
        tt = i / SR
        e1 = 0.12; e2 = 0.02
        for (t0, g, L) in waves:
            u = (tt - t0) / L
            if 0 <= u <= 1:
                e1 += g * (math.sin(u * math.pi) ** 2) * (1 - u * 0.3)
                if u > 0.35:
                    e2 += g * math.exp(-(u - 0.35) * 5) * (u - 0.35) * 6
        out[i] = low[i] * e1 * 2.2 + hiss[i] * e2 * 0.5
    return loop_crossfade(out, 3.0)


def wind_loop():
    rnd = random.Random(14)
    dur = 20.0 + 3.0
    n = int(dur * SR)
    src = noise(n, rnd)
    a = bandpass(src, 380, 0.7)
    b = bandpass(src, 900, 1.2)
    out = []
    for i in range(n):
        t = i / SR
        g = 0.55 + 0.25 * math.sin(t * 0.41) + 0.15 * math.sin(t * 1.13 + 1) + 0.08 * math.sin(t * 2.9)
        out.append(a[i] * g + b[i] * g * g * 0.4)
    return loop_crossfade(out, 3.0)



def satchel_fuse():
    rnd = random.Random(298)
    n = int(0.62 * SR)
    hiss = bandpass(noise(n, rnd), 3650, 0.65)
    dry = bandpass(noise(n, rnd), 1740, 1.6)
    crackle = [sample * (0.2 + 0.8 * rnd.random() ** 8) for sample in dry]
    signal = mix(scale(hiss, 0.31), scale(crackle, 0.69))
    return fade_out(mul(signal, env_exp(n, 0.85, 0.012)), 0.035)


def satchel_blast():
    rnd = random.Random(596)
    n = int(1.62 * SR)
    snap = mul(bandpass(noise(n, rnd), 980, 0.75), env_exp(n, 0.07, 0.003))
    tail = mul(lowpass(noise(n, rnd), 390), env_exp(n, 0.32, 0.009))
    bass = mode(n, 66, 0.15, 0.62, drift=-0.33)
    bounce = mix(scale(snap[:6200], 0.17), scale(tail[:14000], 0.24), at=[7300, 10300])
    return fade_out(mix(scale(snap, 1.4), scale(tail, 1.6), bass, bounce), 0.12)


if __name__ == "__main__":   # tools/make_sounds_wildlife.py imports the helpers above
    os.makedirs(out_dir, exist_ok=True)
    for k in range(3):
        save("axe_hit_%d" % k, axe_hit(100 + k))
        save("pick_hit_%d" % k, pick_hit(200 + k))
    save("tree_crack", tree_crack())
    save("tree_fall", tree_fall())
    save("rock_break", rock_break())
    save("swing", swing(), -8.0)
    save("wrong_tool", wrong_tool(), -4.0)
    save("pickup_wood", pickup_wood(), -3.0)
    save("pickup_stone", pickup_stone(), -3.0)
    save("cloth", cloth_rustle(), -5.0)
    save("crate_open", crate_open(), -2.0)
    save("wake_breath", wake_breath(), -9.0)
    save("surf_loop", surf_loop(), -3.0)
    save("wind_loop", wind_loop(), -3.0)
    save("satchel_fuse", satchel_fuse(), -5.0)
    save("satchel_blast", satchel_blast(), -0.8)
