"""Generate original, deterministic UI and ambience effects for Winter Rescue Agency."""
from pathlib import Path
import math
import random
import struct
import wave

ROOT = Path(__file__).resolve().parents[1] / "assets/audio/sfx"
RATE = 22050


def render(name, duration, mode):
    rng = random.Random(144 + sum(map(ord, name)))
    samples = bytearray()
    low = 0.0
    phase = 0.0
    for i in range(round(duration * RATE)):
        t = i / RATE
        u = t / duration
        noise = rng.uniform(-1, 1)
        low += 0.12 * (noise - low)
        if mode == "engine":
            # Integer cycles make the tonal portion loop cleanly.
            value = (0.20 * math.sin(math.tau * 52 * t)
                     + 0.09 * math.sin(math.tau * 104 * t)
                     + 0.04 * math.sin(math.tau * 156 * t) + 0.08 * low)
        elif mode == "accel":
            phase += math.tau * (60 + 90 * u) / RATE
            value = (0.22 * math.sin(phase) + 0.08 * math.sin(2 * phase)
                     + 0.12 * low) * math.sin(math.pi * u) ** 0.6
        else:
            env = math.sin(math.pi * u) ** (0.6 if mode == "snow" else 2.0)
            if mode == "snow":
                value = (0.52 * low + 0.08 * noise) * env
            elif mode == "brake":
                value = (0.35 * noise + 0.10 * math.sin(math.tau * (350*t-90*t*t))) * env
            elif mode == "clunk":
                value = (0.26 * low + 0.18 * math.sin(math.tau * 95*t)) * env
            else:
                hz = 740 if mode == "hover" else 480
                value = 0.22 * math.sin(math.tau * (hz*t+120*t*t)) * env
        samples.extend(struct.pack("<h", round(max(-1, min(1, value)) * 32767)))
    with wave.open(str(ROOT / (name + ".wav")), "wb") as output:
        output.setparams((1, 2, RATE, 0, "NONE", "not compressed"))
        output.writeframes(samples)


if __name__ == "__main__":
    ROOT.mkdir(parents=True, exist_ok=True)
    for item in (
        ("ui_hover", 0.07, "hover"), ("ui_click", 0.12, "click"),
        ("footsteps_snow", 0.28, "snow"), ("car_engine_idle", 1.0, "engine"),
        ("car_accelerate", 1.4, "accel"), ("car_brake", 0.65, "brake"),
        ("car_get_in", 0.25, "clunk"),
    ):
        render(*item)
