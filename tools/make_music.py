"""Музыка меню (оригинальная): python3 tools/make_music.py"""
import os, wave, subprocess, shutil
import numpy as np

SR = 32000
BPM = 90
BEAT = 60 / BPM
BARS = 8
N = int(round(SR * BEAT * 4 * BARS))
mix = np.zeros((N, 2))
rng = np.random.default_rng(3)
freq = lambda midi: 440 * 2 ** ((midi - 69) / 12)

def add(start_beat, sig, gain, pan=0.0):
    i = int(start_beat * BEAT * SR)
    idx = (np.arange(len(sig)) + i) % N          # хвосты переходят в начало: шов не слышен
    np.add.at(mix[:, 0], idx, sig * gain * (1 - max(pan, 0)))
    np.add.at(mix[:, 1], idx, sig * gain * (1 + min(pan, 0)))

def env(n, attack, release):
    e = np.ones(n)
    a, r = int(attack * SR), int(release * SR)
    e[:a] = np.linspace(0, 1, a)
    e[-r:] *= np.linspace(1, 0, r)
    return e

def tone(midi, seconds, harmonics, detune=0.0):
    t = np.arange(int(seconds * SR)) / SR
    return sum(amp * np.sin(2*np.pi*freq(midi + detune)*k*t) for k, amp in harmonics)

# Ля минор: Am - F - C - G, по два такта
chords = [(45, [57, 60, 64]), (41, [57, 60, 65]), (48, [55, 60, 64]), (43, [55, 59, 62])]
soft = [(1, 1.0), (2, .35), (3, .16), (4, .07)]
for c, (root, notes) in enumerate(chords):
    beat = c * 8
    length = 8 * BEAT + .9
    for k, note in enumerate(notes):           # мягкая подложка
        for d, pan in ((-.07, -.6), (.07, .6)):
            s = tone(note, length, soft, d)
            add(beat, s * env(len(s), .9, .9), .050, pan)
    for b in range(8):                          # бас восьмыми
        for half in (0, .5):
            s = tone(root - 12, BEAT * .45, [(1, 1), (2, .4), (3, .15)])
            add(beat + b + half, s * env(len(s), .006, .12), .16 if half == 0 else .09)
    arp = [notes[0]+12, notes[1]+12, notes[2]+12, notes[1]+24]
    for i in range(32):                         # арпеджио с эхом
        t = np.arange(int(.5 * SR)) / SR
        s = tone(arp[(i * 3) % 4], .5, [(1, 1), (2, .25)]) * np.exp(-t * 11) * env(len(t), .004, .05)
        for echo, g in ((0, .075), (.75, .035), (1.5, .017)):
            add(beat + i * .25 + echo, s, g, .5 if i % 2 else -.5)

for b in range(4 * BARS):                       # ударные
    if b % 4 in (0, 2):
        t = np.arange(int(.35 * SR)) / SR
        add(b, np.sin(2*np.pi*(45*t + 55*(1-np.exp(-t*28))/28)) * np.exp(-t*9) * env(len(t), .002, .05), .42)
    if b % 4 in (1, 3):
        n = int(.22 * SR); t = np.arange(n) / SR
        noise = np.diff(rng.normal(0, 1, n + 1))
        add(b, noise * np.exp(-t * 20) * env(n, .002, .03), .06)
    n = int(.05 * SR)
    add(b + .5, np.diff(rng.normal(0, 1, n + 1)) * np.exp(-np.arange(n) / SR * 90) * env(n, .001, .01), .035, .3)

mix *= .80 / np.abs(mix).max()
out = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'audio')
path = os.path.join(out, 'menu.wav')
with wave.open(path, 'wb') as w:
    w.setnchannels(2); w.setsampwidth(2); w.setframerate(SR)
    w.writeframes((mix * 32767).astype('<i2').tobytes())
if shutil.which('ffmpeg'):
    subprocess.run(['ffmpeg', '-v', 'error', '-y', '-i', path, '-c:a', 'libvorbis', '-q:a', '4', path[:-4] + '.ogg'], check=True)
    os.remove(path)
print('длина %.1f с, шов %.4f' % (N / SR, np.abs(mix[0] - mix[-1]).max()))
