"""Generate an original 24-second instrumental fixture; no third-party recording."""
import math
import struct
import wave
from pathlib import Path

destination = Path(__file__).resolve().parents[1] / 'ios/Volna/Resources/volna-demo.wav'
sample_rate = 22050
notes = [220.0, 261.63, 329.63, 392.0, 261.63, 329.63, 440.0, 392.0]
with wave.open(str(destination), 'wb') as audio:
    audio.setparams((1, 2, sample_rate, 0, 'NONE', 'not compressed'))
    for frame in range(24 * sample_rate):
        t = frame / sample_rate
        note_time = t % 1.5
        pitch = notes[int(t / 1.5) % len(notes)]
        envelope = min(1.0, note_time / 0.02) * math.exp(-note_time * 2.2)
        tone = (math.sin(2 * math.pi * pitch * t) + 0.3 * math.sin(4 * math.pi * pitch * t)) * envelope
        pad = 0.15 * sum(math.sin(2 * math.pi * frequency * t) for frequency in [110, 164.81, 220])
        fade = min(1.0, t / 1.5, (24 - t) / 2)
        sample = int(max(-1, min(1, (tone * 0.22 + pad * 0.12) * fade)) * 32767)
        audio.writeframesraw(struct.pack('<h', sample))
print(destination)
