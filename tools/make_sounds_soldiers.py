"""Synthesise the sounds of the monument's military soldiers (original audio, Python stdlib only):
bullet near-miss crack, radio squelch when a soldier spots you, and a body falling with its gear.
Usage: python3 tools/make_sounds_soldiers.py <out_dir>        (e.g. assets/audio)
"""
import random, sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_sounds import SR, save, noise, lowpass, highpass, bandpass, env_exp, mode, mix, mul, scale, fade_out
from make_sounds_wildlife import metal_click


def whiz(seed):
    """Supersonic crack + a short airy whoosh: a round passing close by."""
    rnd = random.Random(seed)
    n = int(0.03 * SR)
    crack = mul(highpass(noise(n, rnd), 3000), env_exp(n, 0.004, 0.0002))
    nw = int(0.22 * SR)
    whoosh = mul(bandpass(noise(nw, rnd), 2600 + rnd.uniform(-300, 300), 2.5), env_exp(nw, 0.06, 0.03))
    out = mix(scale(crack, 1.3), scale(whoosh, 0.7), at=[0, int(0.004 * SR)])
    fade_out(out, 0.05)
    return out


def squelch(seed=301):
    """Radio squelch: click, a burst of band-limited static, click."""
    rnd = random.Random(seed)
    n = int(0.34 * SR)
    static = mul(bandpass(noise(n, rnd), 1700, 0.9), env_exp(n, 0.5, 0.004))
    static = [x * (0.6 + 0.4 * rnd.random()) for x in static]
    c1 = metal_click(rnd, 0.02, (2400, 3900, 5600), 0.004, 1.0)
    c2 = metal_click(rnd, 0.02, (2200, 3600, 5100), 0.004, 0.8)
    out = mix(c1, scale(static, 0.55), c2, at=[0, int(0.01 * SR), int(0.34 * SR)])
    fade_out(out, 0.02)
    return out


def body_fall(seed=310):
    """Heavy thud on the ground and a rattle of gear."""
    rnd = random.Random(seed)
    nt = int(0.4 * SR)
    thud = mix(mode(nt, 62, 0.09), scale(mul(lowpass(noise(nt, rnd), 220), env_exp(nt, 0.07, 0.002)), 1.4))
    rattle = mix(*[metal_click(rnd, 0.05, (1600 + 300 * k, 2900, 4400), 0.015, 0.5) for k in range(3)],
                 at=[0, int(0.05 * SR), int(0.13 * SR)])
    out = mix(thud, scale(rattle, 0.35), scale(thud, 0.4), at=[0, int(0.02 * SR), int(0.24 * SR)])
    fade_out(out, 0.08)
    return out


if __name__ == "__main__":
    for k in range(3):
        save("bullet_whiz_%d" % k, whiz(290 + k), -4.0)
    save("radio_squelch", squelch(), -8.0)
    save("body_fall", body_fall(), -3.0)
