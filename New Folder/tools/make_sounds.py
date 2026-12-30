"""Звуковые эффекты (собственный синтез): python3 tools/make_sounds.py"""
import os, wave
import numpy as np

SR = 32000
rng = np.random.default_rng(11)
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'audio', 'sfx')
T = lambda s: np.arange(int(s * SR)) / SR

def noise(s, low=0, high=SR/2):
    n = int(s * SR)
    f = np.fft.rfft(rng.normal(0, 1, n)); hz = np.fft.rfftfreq(n, 1/SR)
    f[(hz < low) | (hz > high)] = 0
    x = np.fft.irfft(f, n)
    return x / (np.abs(x).max() + 1e-9)

def hit(s, low, high, decay):
    return noise(s, low, high) * np.exp(-T(s)[:int(s*SR)] * decay)

def ring(s, freqs, decay):
    t = T(s)
    return sum(np.sin(2*np.pi*f*t) for f in freqs) / len(freqs) * np.exp(-t*decay)

def put(buf, at, x, g=1.0):
    i = int(at*SR); x = x[:len(buf)-i]; buf[i:i+len(x)] += x*g

def seq(length, *events):
    buf = np.zeros(int(length*SR))
    for at, x, g in events: put(buf, at, x, g)
    return buf

def click(): return hit(.06, 1200, 9000, 90) + .5*ring(.06, [2300, 3700], 80)
def clack(): return hit(.12, 300, 5000, 45) + .6*ring(.12, [620, 1480], 40)

def save(name, x, peak=.85):
    x = x / (np.abs(x).max() + 1e-9) * peak
    x[-200:] *= np.linspace(1, 0, 200)
    with wave.open(os.path.join(OUT, name + '.wav'), 'wb') as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes((x*32767).astype('<i2').tobytes())

t = T(.45)
boom = np.sin(2*np.pi*(55*t + 90*(1-np.exp(-t*30))/30)) * np.exp(-t*14)
save('shot', np.tanh(2.2*(seq(.45, (0, hit(.05, 800, 12000, 70), 1.2), (0, hit(.4, 80, 2500, 13), .8), (.04, hit(.35, 200, 1200, 9), .25)) + boom)), .95)
# щелчки перезарядки совпадают с анимацией (2.2 с)
save('reload', seq(2.2, (.45, click(), .5), (.68, clack(), .9), (1.45, hit(.2, 500, 3000, 20), .25), (1.57, clack(), 1), (1.78, clack(), .7), (1.93, clack(), 1), (1.95, click(), .8)), .7)
save('empty', click(), .5)
save('switch', seq(.45, (0, hit(.25, 300, 2500, 14), .4), (.22, clack(), .8)), .55)
save('inspect', seq(2.4, (.1, hit(.3, 400, 3000, 10), .5), (.55, click(), .7), (1.2, hit(.3, 400, 2500, 11), .4), (1.85, clack(), .5)), .4)
s = noise(.3, 900, 7000) * np.sin(np.pi*T(.3)/.3)**3
save('slash', s, .6)
save('hit', seq(.14, (0, ring(.14, [1900, 2850], 38), 1), (0, click(), .4)), .6)
save('hurt', ring(.3, [110, 165], 14) + .5*hit(.3, 100, 900, 16), .8)
for i in (1, 2):
    save('step_concrete%d' % i, hit(.14, 150, 2200 + 300*i, 42), .5)
    save('step_wood%d' % i, hit(.16, 80, 900, 35) + .7*ring(.16, [150 + 25*i, 265], 35), .6)
    save('step_metal%d' % i, hit(.2, 500, 5000, 30) + .7*ring(.2, [520 + 60*i, 1210, 1890], 22), .55)
save('jump', hit(.2, 150, 1800, 18), .4)
save('land', seq(.25, (0, hit(.2, 60, 1200, 24), 1), (.03, hit(.15, 500, 2500, 35), .4)), .7)
save('click', ring(.07, [880, 1320], 60), .4)
print(len(os.listdir(OUT)), 'звуков')
