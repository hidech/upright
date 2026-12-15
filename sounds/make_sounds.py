"""Generate the two alarm sounds (stdlib only, deterministic).

siren-t3.wav     520 Hz square wave in the T3 temporal pattern (ISO 8201): on 0.5 s, off 0.5 s, on, off, on,
                 then 1.5 s off (4 s cycle).
                 Low-frequency square waves woke deep sleepers at lower volumes than pure tones,
                 "whoops" or white noise (Bruck, Ball, Thomas & Rouillard 2009; Bruck & Thomas 2009).
siren-warble.wav 4 s sweep 200-1600 Hz, 3 sweeps per second (a classic "warble"). It alternates with
                 the T3 tone so the alarm is not one monotonous sound.
The square wave is band-limited (odd harmonics below 11 kHz) so it does not alias.
"""
import math
import os
import struct
import wave

SR = 44100
HERE = os.path.dirname(os.path.abspath(__file__))


def write(path, samples):
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(b"".join(struct.pack("<h", int(max(-1, min(1, s)) * 31000)) for s in samples))


def square(t, f):
    s, k = 0.0, 1
    while k * f < 11000:
        s += math.sin(2 * math.pi * k * f * t) / k
        k += 2
    return s * 4 / math.pi * 0.85


def t3():
    out = []
    for _ in range(3):
        out += [square(i / SR, 520) for i in range(int(0.5 * SR))]
        out += [0.0] * int(0.5 * SR)
    out += [0.0] * int(1.0 * SR)  # last gap: 0.5 s (above) + 1.0 s = 1.5 s
    fade = int(0.004 * SR)        # 4 ms ramps: no clicks
    for b in range(3):
        s0 = b * SR
        for i in range(fade):
            g = i / fade
            out[s0 + i] *= g
            out[s0 + int(0.5 * SR) - 1 - i] *= g
    return out


def warble(seconds=4.0, lo=200.0, hi=1600.0, rate=3.0):
    out, phase = [], 0.0
    mid, dev = (lo + hi) / 2, (hi - lo) / 2
    for i in range(int(seconds * SR)):
        f = mid + dev * math.sin(2 * math.pi * rate * i / SR)
        phase += 2 * math.pi * f / SR  # integrate the phase: a clean sweep, no aliasing
        out.append(0.9 * math.sin(phase))
    return out


if __name__ == "__main__":
    write(os.path.join(HERE, "siren-t3.wav"), t3())
    write(os.path.join(HERE, "siren-warble.wav"), warble())
    print("wrote sounds/siren-t3.wav and sounds/siren-warble.wav")
