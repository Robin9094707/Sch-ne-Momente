"""Komponiert die mitgelieferte Musik rein rechnerisch (keine Samples, keine fremden Werke).
Aufruf: python3 tools/compose.py <Name> <Ausgabe.wav>"""
import sys, numpy as np
from scipy.signal import butter, sosfilt, fftconvolve, lfilter
from scipy.io import wavfile
SR = 44100
N = {n: i for i, n in enumerate(["C","C#","D","Eb","E","F","F#","G","Ab","A","Bb","B"])}
hz = lambda m: 440 * 2 ** ((m - 69) / 12)
QUAL = {"maj9": (0,4,7,11,14), "m9": (0,3,7,10,14), "add9": (0,4,7,12,14), "m7": (0,3,7,10,12), "maj7": (0,4,7,11,12), "sus": (0,5,7,12,14), "6": (0,4,7,9,14)}
# Name: Tempo, Akkorde, Skala, Seed, Charakter
TRACKS = {
 "morgenlicht": (66, ["C:maj9","A:m9","F:maj9","G:6"], [0,2,4,7,9], 11, dict(piano=1, pad=.8, pluck=.25, beat=0)),
 "goldenestunde": (74, ["F:maj9","C:add9","D:m9","Bb:maj9"], [5,7,9,0,2], 23, dict(piano=.8, pad=.9, pluck=.6, beat=.35)),
 "sommertag": (92, ["D:add9","A:add9","B:m7","G:maj7"], [2,4,6,9,11], 37, dict(piano=.6, pad=.6, pluck=1, beat=.8)),
 "fernweh": (80, ["E:m9","C:maj9","G:add9","D:sus"], [4,7,9,11,2], 41, dict(piano=.7, pad=1, pluck=.7, beat=.55)),
 "abendruhe": (58, ["Eb:maj9","C:m9","Ab:maj9","Bb:sus"], [3,5,7,10,0], 53, dict(piano=1, pad=1, pluck=.1, beat=0)),
 "erinnerung": (62, ["A:m9","F:maj9","C:add9","G:sus"], [9,0,2,4,7], 67, dict(piano=1, pad=.7, pluck=.3, beat=0)),
 # Seit 4.0: weitere Klangfarben (arp = Begleitung, lead = Melodie, meter = Schläge je Takt)
 "wiegenlied": (72, ["G:add9","E:m9","C:maj9","D:sus"], [7,9,11,2,4], 71, dict(piano=.7, pad=.6, pluck=0, beat=0, meter=3, arp="harp", lead="bell")),
 "walzer": (98, ["D:add9","B:m7","G:maj9","A:sus"], [2,4,6,9,11], 73, dict(piano=.8, pad=.7, pluck=0, beat=.25, meter=3, arp="piano", lead="strings")),
 "roadtrip": (104, ["E:add9","B:sus","C#:m7","A:maj9"], [4,6,8,11,1], 79, dict(piano=1, pad=.6, pluck=.3, beat=.9, arp="guitar", lead="guitar")),
 "lagerfeuer": (82, ["G:add9","D:add9","E:m7","C:add9"], [7,9,11,2,4], 83, dict(piano=1.1, pad=.5, pluck=0, beat=0, arp="guitar", lead="flute")),
 "sternennacht": (60, ["Ab:maj9","F:m9","Eb:add9","Bb:m9"], [8,10,0,3,5], 89, dict(piano=.5, pad=1.2, pluck=.2, beat=0, arp="harp", lead="bell")),
 "sonntagmorgen": (96, ["F:maj9","D:m9","G:m9","C:6"], [5,7,9,0,2], 97, dict(piano=.9, pad=.4, pluck=.5, beat=.7, arp="marimba", lead="flute")),
 "kindheit": (88, ["C:add9","F:maj9","A:m7","G:6"], [0,2,4,7,9], 101, dict(piano=.8, pad=.5, pluck=.3, beat=.3, arp="marimba", lead="bell")),
 "wintermorgen": (66, ["B:m9","G:maj9","D:add9","A:sus"], [11,2,4,6,9], 103, dict(piano=.9, pad=.9, pluck=0, beat=0, arp="harp", lead="piano")),
 "heimweg": (76, ["D:m9","G:m9","Bb:maj9","C:sus"], [2,5,7,9,0], 107, dict(piano=.8, pad=.9, pluck=.2, beat=1, arp="piano", lead="guitar")),
 "grossertag": (80, ["C:add9","G:add9","A:m9","F:maj9"], [0,2,4,7,9], 109, dict(piano=1, pad=1, pluck=.2, beat=.5, arp="piano", lead="strings")),
 "meeresrauschen": (56, ["D:maj9","B:m9","G:maj9","E:m9"], [2,4,6,9,11], 113, dict(piano=.6, pad=1.2, pluck=0, beat=0, arp="harp", lead="flute", waves=1)),
 "feuerwerk": (112, ["A:add9","E:add9","F#:m7","D:maj9"], [9,11,1,4,6], 127, dict(piano=.9, pad=.7, pluck=.8, beat=1.1, arp="marimba", lead="strings")),
}
def piano(m, dur, v):
    t = np.arange(int(SR * (dur + 2.5))) / SR; f = hz(m); y = np.zeros_like(t)
    for k in range(1, 9):
        fk = f * k * np.sqrt(1 + .0004 * k * k)
        if fk > 9000: break
        y += (.62 ** (k - 1)) * (.6 + .4 * v) ** (k - 1) * np.sin(2*np.pi*fk*t + k) * np.exp(-t * (.7 + .45 * k) * (f / 260) ** .5)
    y *= np.minimum(1, t / .006) * np.where(t < dur, 1, np.exp(-(t - dur) * 3.5))
    return y * v * .33
def pluck(m, v):
    t = np.arange(int(SR * 1.6)) / SR; f = hz(m)
    return (np.sin(2*np.pi*f*t) * np.exp(-t*4) + .25*np.sin(2*np.pi*f*2.99*t) * np.exp(-t*14)) * np.minimum(1, t/.004) * v * .22
def guitar(m, dur, v):
    # Karplus-Strong: angeregte Saite mit sanfter Dämpfung
    n = int(SR * (dur + 1.4)); p = SR / hz(m); d = int(p - .5); r = np.random.default_rng(int(m) * 7 + int(v * 1000))
    x = np.zeros(n); x[:d] = sosfilt(butter(1, 2600, fs=SR, output="sos"), r.uniform(-1, 1, d))
    g = .996 ** (220 / hz(m)) if hz(m) < 440 else .992; frac = p - .5 - d
    a = np.zeros(d + 3); a[0] = 1; w = np.array([(1 - frac), 1, frac]) * .5 * g; a[d:d + 3] -= w
    y = lfilter([1], a, x); t = np.arange(n) / SR
    return sosfilt(butter(1, 70, "hp", fs=SR, output="sos"), y) * np.where(t < dur, 1, np.exp(-(t - dur) * 5)) * v * .42
def marimba(m, dur, v):
    t = np.arange(int(SR * 1.3)) / SR; f = hz(m)
    return (np.sin(2*np.pi*f*t) * np.exp(-t*6) + .3*np.sin(2*np.pi*f*3.93*t) * np.exp(-t*20) + .06*np.sin(2*np.pi*f*9.2*t) * np.exp(-t*45)) * np.minimum(1, t/.003) * v * .4
def bell(m, dur, v):
    t = np.arange(int(SR * 3)) / SR; f = hz(m + 12) if m < 79 else hz(m)
    return sum(a * np.sin(2*np.pi*f*k*t) * np.exp(-t*d) for k, a, d in ((1, 1, 1.9), (2.0, .35, 3), (3.01, .18, 5), (5.4, .06, 9))) * np.minimum(1, t/.003) * v * .15
def harp(m, dur, v):
    t = np.arange(int(SR * 2.6)) / SR; f = hz(m)
    return sum(.55 ** (k-1) * np.sin(2*np.pi*f*k*t + k) * np.exp(-t * (1.3 + .8*k)) for k in range(1, 6)) * np.minimum(1, t/.004) * v * .33
def bowed(m, dur, v, breath=0):
    t = np.arange(int(SR * (dur + .9))) / SR; f = hz(m)
    ph = 2*np.pi*f*t + np.minimum(1, t / .6) * .035 * f / 5.2 * np.sin(2*np.pi*5.2*t) * .35
    y = sum(np.sin(k*ph) / k ** (1.5 if not breath else 2.8) for k in range(1, 9) if f*k < 7000)
    if breath: y += breath * sosfilt(butter(2, [min(f, 5000), min(f*2.2, 9000)], "bp", fs=SR, output="sos"), np.random.default_rng(int(m)).standard_normal(len(t)))
    return y * np.minimum(1, t / (.16 if not breath else .07)) * np.where(t < dur, 1, np.exp(-(t - dur) * 6)) * v * (.13 if not breath else .17)
VOICE = {"piano": piano, "guitar": guitar, "marimba": marimba, "bell": bell, "harp": harp, "strings": bowed, "flute": lambda m, d, v: bowed(m, d, v, .12)}
def pad(notes, dur, rng):
    n = int(SR * (dur + 3)); t = np.arange(n) / SR; out = np.zeros((n, 2))
    for m in notes:
        for d, p in ((-.06, .2), (.0, .5), (.07, .8)):
            f = hz(m + d); ph = rng.random() * 6.28
            y = sum(np.sin(2*np.pi*f*k*t + ph*k) / k**1.9 for k in range(1, 6))
            out += y[:, None] * np.array([np.cos(p*np.pi/2), np.sin(p*np.pi/2)])
    env = np.minimum(1, t / 1.8) * np.where(t < dur, 1, np.clip(1 - (t - dur) / 3, 0, 1) ** 2)
    lfo = 1 + .12 * np.sin(2*np.pi*.11*t + rng.random()*6)
    return out * (env * lfo)[:, None] * .017
def main(name, path):
    bpm, chords, scale, seed, mix = TRACKS[name]; rng = np.random.default_rng(seed)
    beat = 60 / bpm; meter = mix.get('meter', 4); bar = meter * beat; arp = VOICE[mix.get('arp', 'piano')]; lead = VOICE[mix.get('lead', 'piano')]; loops = max(6, round(165 / (bar * 2 * len(chords)))); bars = loops * len(chords) * 2
    L = int(SR * (bars * bar + 8)); dry = np.zeros((L, 2)); wet = np.zeros((L, 2))
    def put(y, t, pan=.5, send=.4):
        i = int(max(0, t) * SR)
        if y.ndim == 1: y = y[:, None] * np.array([np.cos(pan*np.pi/2), np.sin(pan*np.pi/2)]) * 1.2
        y = y[:max(0, L - i)]; dry[i:i+len(y)] += y; wet[i:i+len(y)] += y * send
    # Melodiemotiv: zwei Phrasen, die leicht variiert wiederkehren
    motif = [[(b, int(s)) for b, s in zip(sorted(rng.choice([0,1,1.5,2,3,3.5,4,5,6,6.5] if meter == 4 else [0,1,2,2.5,3,4,5], 5, replace=False)), np.cumsum(rng.choice([-1,-1,0,1,1,2], 5)))] for _ in range(2)]
    ladder = [m for m in range(69, 91) if m % 12 in scale]
    for lp in range(loops):
        frac = lp / (loops - 1); energy = np.interp(frac, [0, .25, .7, .88, 1], [.25, .7, 1, .6, .2])
        for ci, ch in enumerate(chords):
            r, q = ch.split(":"); root = 48 + N[r]; root -= 12 if root > 55 else 0
            iv = QUAL[q]; t0 = (lp * len(chords) + ci) * 2 * bar
            put(pad([root + i + (12 if i < 7 else 0) for i in iv[:4]], 2*bar, rng) * mix["pad"] * (.6 + .5*energy), t0, send=.5)
            put(piano(root - 12, 2*bar, .5) * .9, t0 + .01, .45, .25)
            if energy > .4: put(piano(root - 12 + 7, bar, .32), t0 + bar, .45, .25)
            order = [0,2,3,4,3,2,1,2] if meter == 4 else [0,2,3,4,3,2]
            for s in range(4 * meter):  # sanfte Achtel-Arpeggien
                if energy < .4 and s % 2: continue
                if rng.random() < .1: continue
                v = (.38 + .12 * (s % (4 if meter == 4 else 6) == 0)) * (.65 + .35 * energy) * rng.uniform(.85, 1.1)
                put(arp(root + 12 + iv[order[s % len(order)]], beat * .9, v) * mix["piano"], t0 + s*beat/2 + rng.normal(0, .006), .35 + .3*(s % 3)/2, .4)
                if mix["pluck"] and energy > .55 and s % 2 == 1:
                    put(pluck(root + 24 + iv[order[(s*3) % len(order)]], .55) * mix["pluck"], t0 + s*beat/2 + rng.normal(0, .005), .8 - .5*(s % 4)/3, .6)
            if lp >= 1 and energy > .3:
                mot = motif[(ci // 2 + (lp // 2)) % 2]
                for b, deg in mot:
                    if rng.random() < .12: continue
                    k = int(np.clip(len(ladder)//3 + deg + (ci % 2), 0, len(ladder) - 1)); m = ladder[k]
                    tones = [(root + i) % 12 for i in iv]
                    if b in (0, meter) and m % 12 not in tones: m = min((x for x in ladder if x % 12 in tones), key=lambda x: abs(x - m), default=m)
                    put(lead(m, beat * 1.7, .62 * (.7 + .3*energy)), t0 + b*beat + rng.normal(0, .008), .58, .55)
            if mix["beat"] and energy > .5:
                for s in range(2 * meter):
                    if s % meter == 0 or s == 5 and meter == 4:
                        t = np.arange(int(SR*.35))/SR; put(np.sin(2*np.pi*(48*t + 5*(1-np.exp(-t*30)))) * np.exp(-t*11) * .42 * mix["beat"], t0 + s*beat, .5, .05)
                    for h in (0, .5):
                        t = np.arange(int(SR*.07))/SR; n = sosfilt(butter(2, 6500, "hp", fs=SR, output="sos"), rng.standard_normal(len(t)))
                        put(n * np.exp(-t*70) * (.022 + .018*(h == .5)) * mix["beat"], t0 + (s+h)*beat + rng.normal(0, .003), .62, .2)
    if mix.get("waves"):
        t = np.arange(L) / SR; n = sosfilt(butter(1, [250, 2400], "bp", fs=SR, output="sos"), rng.standard_normal((L, 2)), axis=0)
        dry += n * (.012 + .03 * np.clip(np.sin(2*np.pi*t/9.5), 0, 1) ** 2)[:, None]
    t = np.arange(int(SR*3.2))/SR
    ir = rng.standard_normal((len(t), 2)) * np.exp(-t*2.1)[:, None] * np.minimum(1, t/.012)[:, None]
    ir = sosfilt(butter(2, [180, 4200], "bp", fs=SR, output="sos"), ir, axis=0); ir /= np.sqrt((ir**2).sum(0))
    rev = np.stack([fftconvolve(wet[:, c], ir[:, c])[:L] for c in (0, 1)], 1)
    x = dry + .55 * rev
    x = sosfilt(butter(2, 32, "hp", fs=SR, output="sos"), x, axis=0); x = .85*x + .15*sosfilt(butter(1, 2500, "lp", fs=SR, output="sos"), x, axis=0)
    x *= .12 / np.sqrt((x**2).mean()); x = np.tanh(x * 1.15) / 1.15
    f = int(SR*5); x[-f:] *= np.linspace(1, 0, f)[:, None] ** 1.5; x[:4410] *= np.linspace(0, 1, 4410)[:, None]
    x *= min(1, .89 / np.abs(x).max())
    print(name, f"{L/SR:.0f}s peak {np.abs(x).max():.2f} rms {np.sqrt((x**2).mean()):.3f}")
    wavfile.write(path, SR, (x * 32767).astype(np.int16))
main(*sys.argv[1:3])
