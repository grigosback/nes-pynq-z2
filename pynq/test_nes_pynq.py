# SPDX-License-Identifier: GPL-3.0-or-later
"""Runs the recorder against a fake board. python3 test_nes_pynq.py [player.html to write]"""
import sys, threading, time, numpy as np, nes_pynq as n
class Buf(np.ndarray):
    device_address = 0x10000000
    def flush(self): pass
def allocate(shape, dtype): return np.zeros(shape, dtype).view(Buf)
def picture(f):
    y, x = np.mgrid[0:240, 0:256]
    p = ((x // 16 + y // 16 + f // 8) % 13 + 0x11).astype(np.uint8); p[:, f % 256] = 0x30
    return p.ravel()
def sample(i): return (8000 * np.sin(i * 2 * np.pi * 440 / n.RATE)).astype("<i2")
class IO:
    def __init__(s): s.r = {0x40: 0x4E455331}
    def read(s, a): return s.r.get(a, 0)
    def write(s, a, v): s.r[a] = v
b = n.NES.__new__(n.NES); io = IO(); b._setup(io, allocate, 256); b.start(None)
total, spf = 700, n.RATE / n.FPS
for f in range(total):
    b.video[f % 256, :n.FRAME] = picture(f)
    i = np.arange(int(f * spf), int((f + 1) * spf)); by = sample(i).tobytes()
    for k, o in enumerate(range(i[0] * 2, i[0] * 2 + len(by))): b.sound[o % b.aring] = by[k]
    io.r[0x50] = (i[-1] + 1) * 2; io.r[0x44] = f + 1; time.sleep(0.004)
b.stop(); import zlib
got = []
for x in b.rec.blocks:
    d = np.frombuffer(zlib.decompress(x), np.uint8).reshape(-1, n.FRAME).copy()
    for k in range(1, len(d)): d[k] ^= d[k - 1]
    got += list(d)
assert len(got) == total - 1 and b.rec.lost == 0, (len(got), b.rec.lost)
assert all((g == picture(f)).all() for f, g in enumerate(got))
a = np.frombuffer(b"".join(b.rec.audio), "<i2"); assert (a == sample(np.arange(len(a)))).all() and len(a) > total * spf - 100
if len(sys.argv) > 1: b.rec.save(sys.argv[1])
print("RECORDER PASSED", len(got), "frames", len(a), "samples")
