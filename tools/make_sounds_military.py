"""Synthesise the sounds of the military supply station (original audio, Python stdlib only):
revolver / pump shotgun / M4 shots, shotgun pump, revolver cylinder, and the metal military box opening.
Usage: python3 tools/make_sounds_military.py <out_dir>        (e.g. assets/audio)
Reuses the helpers of make_sounds.py and make_sounds_wildlife.py.
"""
import random, sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_sounds import SR, save, noise, lowpass, highpass, bandpass, env_exp, mode, mix, mul, scale, fade_out
from make_sounds_wildlife import tanh_sat, echo, metal_click, scrape


def gunshot(seed, crack_hp=1800, boom_lp=260, boom_len=0.3, boom_amp=2.2, thump_f=52, tail_len=0.9, drive=1.6, crack_amp=1.2):
    rnd = random.Random(seed)
    n = int(0.09 * SR)
    crack = mul(highpass(noise(n, rnd), crack_hp), env_exp(n, 0.006, 0.0003))
    nb = int(boom_len * SR)
    boom = mul(lowpass(noise(nb, rnd), boom_lp), env_exp(nb, boom_len * 0.25, 0.001))
    thump = mode(int(0.25 * SR), thump_f + rnd.uniform(-4, 4), 0.06)
    body = mul(bandpass(noise(int(0.15 * SR), rnd), 900, 1.2), env_exp(int(0.15 * SR), 0.025, 0.0005))
    shot = tanh_sat(mix(scale(crack, crack_amp), scale(boom, boom_amp), scale(thump, 1.6), scale(body, 0.9)), drive)
    nt = int(tail_len * SR)
    tail = mul(lowpass(noise(nt, rnd), 700), env_exp(nt, tail_len * 0.25, 0.02))
    shot = mix(shot, scale(tail, 0.35), at=[0, int(0.03 * SR)])
    shot = echo(shot, [(0.16 + rnd.uniform(0, 0.04), 0.28, 1400), (0.37 + rnd.uniform(0, 0.08), 0.16, 900), (0.7, 0.08, 600)])
    fade_out(shot, 0.2)
    return shot


def pump(seed=120):
    rnd = random.Random(seed)
    back = mix(scrape(rnd, 0.11, 1800, 1.5, 0.5), metal_click(rnd, 0.05, (2100, 3500, 5200), 0.012, 1.0), at=[0, int(0.1 * SR)])
    fwd = mix(scrape(rnd, 0.09, 2200, 1.5, 0.4), metal_click(rnd, 0.05, (2600, 4100, 6000), 0.01, 1.2), at=[0, int(0.08 * SR)])
    return mix(back, fwd, at=[0, int(0.22 * SR)])


def cylinder(seed=121):
    rnd = random.Random(seed)
    clicks = [metal_click(rnd, 0.03, (3000 + 200 * k, 5200, 7600), 0.006, 0.8) for k in range(3)]
    return mix(*clicks, at=[0, int(0.12 * SR), int(0.24 * SR)])


def box_open(seed=122):
    rnd = random.Random(seed)
    latch1 = metal_click(rnd, 0.05, (1400, 2600, 4100), 0.02, 1.0)
    latch2 = metal_click(rnd, 0.05, (1500, 2800, 4300), 0.02, 1.0)
    creak = mul(bandpass(noise(int(0.45 * SR), rnd), 700, 6), env_exp(int(0.45 * SR), 0.2, 0.08))
    clang = mix(mode(int(0.6 * SR), 180, 0.18), mode(int(0.6 * SR), 433, 0.12, 0.6), mode(int(0.6 * SR), 911, 0.07, 0.4))
    out = mix(latch1, latch2, scale(creak, 0.5), scale(clang, 0.5), at=[0, int(0.09 * SR), int(0.18 * SR), int(0.55 * SR)])
    fade_out(out, 0.1)
    return out


if __name__ == "__main__":
    for k in range(3):
        save("revolver_fire_%d" % k, gunshot(130 + k, crack_hp=2400, boom_lp=320, boom_len=0.22, boom_amp=1.6, thump_f=70, tail_len=0.7, crack_amp=1.5), -1.0)
        save("shotgun_fire_%d" % k, gunshot(140 + k, crack_hp=1200, boom_lp=200, boom_len=0.45, boom_amp=3.0, thump_f=44, tail_len=1.2, drive=2.2), -0.5)
        save("m4_fire_%d" % k, gunshot(150 + k, crack_hp=2200, boom_lp=300, boom_len=0.26, boom_amp=1.9, thump_f=58, tail_len=0.85), -1.0)
    save("shotgun_pump", pump(), -3.0)
    save("revolver_cylinder", cylinder(), -6.0)
    save("military_box_open", box_open(), -3.0)
