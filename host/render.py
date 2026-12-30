#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Turn raw 256x240 frames of NES colour numbers into a contact sheet (PNG) or a video (via ffmpeg)."""
import argparse, struct, subprocess, zlib
PAL = bytes.fromhex(
 "6666660124" "7b1b148939" "087c520257" "5c07255713" "004723002d" "33000e4000" "0045000041" "2400345600" "0000000000" "000000"
 "adadad2759" "c94845db6f" "34ca922b9b" "a1305a9b40" "1888540068" "67003e7a00" "1b82130d7c" "57136c9900" "0000000000" "000000"
 "ffffff78ab" "ff9897ffc0" "86ffe27def" "f281afed91" "6ddba43bbd" "b82592cb33" "6dd4635ece" "a865beea52" "5252000000" "000000"
 "ffffffcadb" "ffd8d2ffe7" "ccfff4c9f9" "facbdff7d2" "c4eedaafe1" "e3a5d0ebab" "c2eebfbdeb" "dbc0e4f7b8" "b8b8000000" "000000")
assert len(PAL) == 192
def png(path, w, h, idx):
    raw = b"".join(b"\0" + idx[y * w:(y + 1) * w] for y in range(h))
    ch = lambda t, d: struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
    open(path, "wb").write(b"\x89PNG\r\n\x1a\n" + ch(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 3, 0, 0, 0))
        + ch(b"PLTE", PAL) + ch(b"IDAT", zlib.compress(raw, 6)) + ch(b"IEND", b""))
def sheet(frames, cols, path):
    rows = (len(frames) + cols - 1) // cols
    out = bytearray(b"\x0f" * (cols * 256 * rows * 240))
    for n, f in enumerate(frames):
        ox, oy = (n % cols) * 256, (n // cols) * 240
        for y in range(240):
            o = (oy + y) * cols * 256 + ox
            out[o:o + 256] = bytes(b & 63 for b in f[y * 256:(y + 1) * 256])
    png(path, cols * 256, rows * 240, bytes(out))
if __name__ == "__main__":
    a = argparse.ArgumentParser(); a.add_argument("frames"); a.add_argument("out")
    a.add_argument("--cols", type=int, default=6); a.add_argument("--last", type=int, default=0)
    a.add_argument("--fps", default="39375000/655171"); a.add_argument("--audio")
    o = a.parse_args(); d = open(o.frames, "rb").read()
    fr = [d[i:i + 61440] for i in range(0, len(d) - 61439, 61440)]
    if o.last: fr = fr[-o.last:]
    if o.out.endswith(".png"): sheet(fr, o.cols, o.out)
    else:
        cmd = ["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", "256x240", "-r", o.fps, "-i", "-"]
        if o.audio: cmd += ["-f", "s16le", "-ar", "47940.34", "-ac", "1", "-i", o.audio, "-c:a", "aac", "-b:a", "192k"]
        cmd += ["-vf", "scale=1024:960:flags=neighbor", "-c:v", "libx264", "-crf", "18", "-pix_fmt", "yuv420p", "-shortest", o.out]
        p = subprocess.Popen(cmd, stdin=subprocess.PIPE)
        lut = [PAL[i * 3:i * 3 + 3] for i in range(64)] * 4
        for f in fr: p.stdin.write(b"".join(map(lut.__getitem__, f)))
        p.stdin.close(); p.wait()
