"""BLACKSITE menü müziği: karanlık, atmosferik, kesintisiz döngü (32 sn)."""
import numpy as np, wave
SR = 44100; D = 32; N = SR * D
t = np.arange(N) / SR
rng = np.random.default_rng(7)

def q(f):  # döngüde tam sayıda periyot
    return round(f * D) / D

def swell(period, phase=0.0, depth=0.8):
    return (1 - depth) + depth * (0.5 - 0.5 * np.cos(2 * np.pi * (t / period + phase)))

sig = np.zeros(N)
# derin drone
for f, a, ph in ((q(55.0), 0.30, 0.0), (q(55.25), 0.22, 0.3), (q(82.4), 0.12, 0.6), (q(27.5), 0.18, 0.1)):
    sig += a * np.sin(2 * np.pi * f * t + ph) * swell(16, ph, 0.35)
# pad akoru (La minör, açık dizilim)
notes = [(220.0, 0.9), (261.6, 0.5), (329.6, 0.7), (392.0, 0.35), (440.0, 0.4)]
for i, (f, a) in enumerate(notes):
    env = swell(32 if i % 2 == 0 else 16, i * 0.17, 0.95)
    for det in (-0.35, 0.0, 0.4):
        ff = q(f + det)
        w = np.sin(2 * np.pi * ff * t) + 0.35 * np.sin(2 * np.pi * 2 * ff * t + 0.5) + 0.12 * np.sin(2 * np.pi * 3 * ff * t)
        sig += 0.045 * a * w * env
# seyrek alçak nabız
pulse = np.zeros(N)
for k in range(D // 4):
    s0 = int(k * 4 * SR + 0.5 * SR)
    L = int(0.9 * SR)
    tt = np.arange(L) / SR
    pulse[s0:s0 + L] += 0.35 * np.sin(2 * np.pi * (46 - 8 * tt) * tt) * np.exp(-tt * 5)
sig += pulse
# uzak metalik/rüzgâr tınısı: döngüsel filtrelenmiş gürültü
nz = rng.standard_normal(N)
F = np.fft.rfft(nz)
fr = np.fft.rfftfreq(N, 1 / SR)
band = np.exp(-((np.log(np.maximum(fr, 1) / 1800)) ** 2) / 0.5)
sh = np.fft.irfft(F * band, N)
sh /= np.abs(sh).max()
sig += 0.10 * sh * swell(16, 0.5, 0.9) ** 2

def reverb(x, seed):
    r = np.random.default_rng(seed)
    L = int(3.2 * SR)
    ir = np.zeros(N); tt = np.arange(L) / SR
    ir[:L] = r.standard_normal(L) * np.exp(-tt * 1.6)
    ir[:L] *= 1 - np.exp(-tt * 60)
    ir /= np.abs(ir).sum() ** 0.5 * 18
    return np.fft.irfft(np.fft.rfft(x) * np.fft.rfft(ir), N)

wetL, wetR = reverb(sig, 1), reverb(sig, 2)
left = 0.55 * sig + 1.0 * wetL
right = 0.55 * sig + 1.0 * wetR
out = np.stack([left, right], 1)
out -= out.mean(0)
out *= 0.55 / np.abs(out).max()
pcm = (out * 32767).astype('<i2')
with wave.open('assets/sfx/music_loop.wav', 'wb') as w:
    w.setnchannels(2); w.setsampwidth(2); w.setframerate(SR); w.writeframes(pcm.tobytes())
print('ok', out.shape)
