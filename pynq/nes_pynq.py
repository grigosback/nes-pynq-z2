# SPDX-License-Identifier: GPL-3.0-or-later
"""Runs the NES from Jupyter on the PYNQ-Z2: loads the bitstream, the ROM and a recording of button presses,
shows the picture live, and saves every frame and the sound to replay them in the browser.

The FPGA writes frames and sound into two ring buffers in Linux's contiguous memory; a thread empties them."""
import atexit, base64, hashlib, json, os, struct, threading, time, zlib
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
SMB_MD5 = "8e3630186e35d477231bf8fd50e54cdd"     # PRG + CHR of Super Mario Bros. (World)
FPS, RATE = 39375000 / 655171, 945e6 / 44 / 448   # frames and sound samples per second
SLOT, FRAME, GROUP = 65536, 61440, 64             # bytes per frame in DDR, bytes used, frames per saved block
PAL = bytes.fromhex(
 "66666601247b1b1489390 87c5202575c0725571300 4723002d33000e4000004500004124003456000000000000000000"
 "adadad2759c94845db6f34ca922b9ba1305a9b401888540068 67003e7a001b82130d7c57136c99000000000000000000"
 "ffffff78abff9897ffc086ffe27deff281afed916ddba43bbdb82592cb336dd4635ecea865beea525252000000000000"
 "ffffffcadbffd8d2ffe7ccfff4c9f9facbdff7d2c4eedaafe1e3a5d0ebabc2eebfbdebdbc0e4f7b8b8b8000000000000".replace(" ", ""))
assert len(PAL) == 192


def png(frame):
    """A 256x240 frame of colour numbers as a PNG, quickly."""
    raw = np.zeros((240, 257), np.uint8)
    raw[:, 1:] = frame.reshape(240, 256) & 63
    ch = lambda t, d: struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
    return (b"\x89PNG\r\n\x1a\n" + ch(b"IHDR", struct.pack(">IIBBBBB", 256, 240, 8, 3, 0, 0, 0)) + ch(b"PLTE", PAL)
            + ch(b"IDAT", zlib.compress(raw.tobytes(), 1)) + ch(b"IEND", b""))


def read_rom(path):
    d = open(path, "rb").read()
    if d[:4] != b"NES\x1a":
        raise ValueError("not an iNES file")
    mapper, prg, off = d[6] >> 4 | d[7] & 0xF0, d[4] * 16384, 16 + (512 if d[6] & 4 else 0)
    if mapper or d[5] != 1 or prg not in (16384, 32768):
        raise ValueError(f"only NROM games are supported (this is mapper {mapper})")
    p, c = d[off:off + prg], d[off + prg:off + prg + 8192]
    if len(p) != prg or len(c) != 8192:
        raise ValueError("the file is cut short")
    return p * (32768 // prg), c, d[6] & 1, hashlib.md5(p + c).hexdigest()


class Recording:
    """Frames (each block starts with a whole frame, the rest are differences) and sound."""
    def __init__(self):
        self.blocks, self.audio, self.frames, self.lost = [], [], 0, 0

    def add(self, frames):
        d = frames.copy()
        d[1:] ^= frames[:-1]
        self.blocks.append(zlib.compress(d.tobytes(), 1))
        self.frames += len(frames)

    def save(self, path):
        """Writes a web page that plays the recording."""
        head = json.dumps(dict(frames=self.frames, group=GROUP, fps=FPS, rate=RATE, pal=base64.b64encode(PAL).decode()))
        with open(os.path.join(HERE, "player.html")) as f:
            page = f.read()
        a, b = page.split("/*DATA*/")
        with open(path, "w") as f:
            f.write(a + f"const M={head};const V=[")
            for x in self.blocks:
                f.write('"' + base64.b64encode(x).decode() + '",\n')
            snd = zlib.compress(b"".join(self.audio), 6)
            f.write('];const A="' + base64.b64encode(snd).decode() + '";' + b)
        return path


class NES:
    _current = None

    def __init__(self, bitfile=os.path.join(HERE, "nes.bit"), ring_frames=512):
        import pynq
        if NES._current:                           # this notebook's own earlier console
            NES._current.stop()
        time.sleep(1.5)                            # one left by a dead notebook stops itself within a second
        pynq.Clocks.fclk0_mhz = 100                # the design makes all its clocks from this one
        pynq.Bitstream(bitfile).download()
        pynq.Clocks.fclk0_mhz = 100
        for a in (0xF8008000, 0xF8008014):         # HP0 read and write channels: 64 bits wide
            r = pynq.MMIO(a, 4)
            r.write(0, r.read(0) & ~1)
        time.sleep(0.1)
        self._setup(pynq.MMIO(0x40000000, 0x40000), pynq.allocate, ring_frames)
        NES._current = self
        atexit.register(self.stop)

    def _setup(self, io, allocate, ring_frames):
        self.io, self.ring, self.aring = io, ring_frames, 1 << 20
        if io.read(0x40) != 0x4E455331:
            raise RuntimeError("the design does not answer")
        self.video = allocate((ring_frames, SLOT), np.uint8)
        self.sound = allocate((self.aring,), np.uint8)
        self.movie = allocate((1 << 20,), np.uint8)
        self.rec, self.vmirror, self._thread, self._stop = None, 0, None, threading.Event()
        self._beat = None

    # ---- console
    def load_rom(self, path):
        self.stop()
        prg, chr_, self.vmirror, md5 = read_rom(path)
        for base, d in ((0x10000, prg), (0x20000, chr_)):
            for i, w in enumerate(struct.unpack(f"<{len(d) // 4}I", d)):
                self.io.write(base + 4 * i, w)
        print("Super Mario Bros. (World), the right dump" if md5 == SMB_MD5 else f"PRG+CHR MD5 {md5} (not Super Mario Bros. (World))")

    def start(self, movie=None, record=True, align=3, point=4, nes_wiring=0, fill=0, oam_corrupt=1):
        """Powers the console on; movie: a .r08 file with two bytes per controller strobe."""
        self.stop()
        length = 0
        if movie:
            d = np.fromfile(movie, np.uint8)
            length = len(d)
            if length > len(self.movie):
                raise ValueError("the recording is too long")
            self.movie[:] = 0
            self.movie[:length] = d
            self.movie.flush()
        ctl = bool(movie) << 1 | nes_wiring << 2 | 1 << 3 | oam_corrupt << 4 | self.vmirror << 5 | align << 8 | point << 12 | fill << 16
        regs = [ctl, self.movie.device_address, (length + 7) & ~7, 0, 0, 0xFFFFFFFF, self.video.device_address,
                self.sound.device_address, 0, self.ring - 1, self.aring - 1, 100_000_000, 0]   # the last two: watchdog, 1 s
        for i, v in enumerate(regs):
            self.io.write(4 * i, v)
        time.sleep(0.02)
        self.rec = Recording() if record else None
        self._stop.clear()
        self.io.write(0, ctl | 1)
        self._beating = True
        self._beat = threading.Thread(target=self._heartbeat, daemon=True)
        self._beat.start()
        time.sleep(0.05)                           # the counters of the last run are gone after this
        if record:
            self._thread = threading.Thread(target=self._record, args=(self.rec,), daemon=True)
            self._thread.start()

    def stop(self):
        """Ends the recording and switches the console off."""
        self._stop.set()
        if self._thread:
            self._thread.join()
            self._thread = None
        if self._beat:
            self._beating = False
            self._beat.join()
            self._beat = None
        self.io.write(0, 0)
        time.sleep(0.02)

    def _heartbeat(self):
        n = 0
        while self._beating:                       # also while the last frames are being saved
            n += 1
            self.io.write(0x30, n)
            time.sleep(0.1)

    def pads(self, one=0, two=0):
        """Holds buttons down (A 80, B 40, Select 20, Start 10, up 8, down 4, left 2, right 1) when no movie plays."""
        self.io.write(0x20, one | two << 8)

    @property
    def status(self):
        s = self.io.read(0x4C)
        return dict(frames=self.io.read(0x44), strobes=self.io.read(0x48), locked=s & 1, starved=s >> 1 & 1, overflow=s >> 2 & 1, abandoned=s >> 4 & 1,
                    audio_bytes=self.io.read(0x50))

    def ram(self):
        return struct.pack("<512I", *(self.io.read(0x30000 + 4 * i) for i in range(512)))

    # ---- picture
    def frame(self, n=None):
        """Frame n, or the newest complete one."""
        if n is None:
            n = max(self.io.read(0x44) - 1, 0)
        return np.array(self.video[n % self.ring, :FRAME])

    def _record(self, rec):
        nf = na = 0
        while True:
            last = self._stop.is_set()
            have, snd = self.io.read(0x44) - 1, self.io.read(0x50) - 64
            if have - nf > self.ring - 8:          # the ring overtook us: skip whole blocks, keep picture and sound in step
                skip = (have - nf) // GROUP * GROUP
                rec.lost += skip
                for _ in range(skip // GROUP):
                    rec.add(np.zeros((GROUP, FRAME), np.uint8))
                nf += skip
            while have - nf >= GROUP or (last and have > nf):
                k = min(GROUP, have - nf)
                s = nf % self.ring
                rec.add(np.array(self.video[s:s + k, :FRAME]))
                nf += k
            snd &= ~7
            if snd - na > self.aring - 4096:
                rec.audio.append(bytes(snd - na - 65536))
                na = snd - 65536
            while na < snd:
                o = na % self.aring
                k = min(snd - na, self.aring - o)
                rec.audio.append(self.sound[o:o + k].tobytes())
                na += k
            if last:
                return
            self._stop.wait(0.2)


# -------------------------------------------------------------------- notebook panel
def panel(nes, movie=None, fps=20):
    """Live picture with buttons, for a notebook cell."""
    import ipywidgets as w
    from IPython.display import HTML, display
    pic = w.Image(format="png", value=png(np.full(FRAME, 15, np.uint8)), layout=w.Layout(width="768px", height="720px"))
    pic.add_class("nespic")
    text = w.HTML()
    align = w.Dropdown(options=[0, 1, 2, 3, 4], value=3, description="Alignment")
    song, hand, stop, save = (w.Button(description=d) for d in ("Play recording", "Play by hand", "Stop", "Save video"))
    song.disabled = not (movie and os.path.exists(movie))
    out, alive = w.Output(), {"on": False}

    def loop():
        t = time.time()
        while alive["on"]:
            pic.value = png(nes.frame())
            s = nes.status
            text.value = (f"frame {s['frames']} ({s['frames'] / FPS:.0f} s), {s['strobes']} controller reads"
                          + (", <b>recording ran out</b>" if s["starved"] else "") + (", <b>recorder overflow</b>" if s["overflow"] else ""))
            t = max(t + 1 / fps, time.time() + 0.005)
            time.sleep(t - time.time())

    def halt(*_):
        alive["on"] = False
        if alive.get("t"):
            alive.pop("t").join()
        nes.stop()

    def go(m):
        halt()
        nes.start(m, align=align.value)
        alive.update(on=True, t=threading.Thread(target=loop, daemon=True))
        alive["t"].start()

    def keep(*_):
        halt()
        if nes.rec and nes.rec.frames:
            with out:
                out.clear_output()
                show(nes.rec)

    song.on_click(lambda *_: go(movie))
    hand.on_click(lambda *_: go(None))
    stop.on_click(halt)
    save.on_click(keep)
    display(HTML("<style>.nespic{image-rendering:pixelated}</style>"),
            w.VBox([w.HBox([song, hand, stop, save, align]), text, pic, out]))


def show(rec, name="recording.html", root="/home/xilinx/jupyter_notebooks"):
    """Saves a recording next to this file and shows its player."""
    from IPython.display import HTML, display
    path = rec.save(os.path.join(HERE, name))
    url = "/files/" + os.path.relpath(path, os.path.realpath(root)) + f"?t={time.time():.0f}"
    print(f"{rec.frames} frames, {os.path.getsize(path) / 1e6:.1f} MB" + (f", {rec.lost} frames lost" if rec.lost else ""))
    display(HTML(f'<iframe src="{url}" width="800" height="800" allow="autoplay" style="border:0"></iframe>'
                 f'<br><a href="{url}" target="_blank">open in its own tab</a>'))
