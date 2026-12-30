#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Drive the NES on the PYNQ-Z2 over its USB-JTAG port (needs xsdb from Vivado/Vitis on the PATH).

  nes.py play rom.nes [--movie song.r08] [--record FIRST COUNT]    program the board and power the console on
  nes.py restart [--movie ...] [--align N] [--point N]             power-cycle the console, ROM stays loaded
  nes.py status                                                    counters and flags
  nes.py grab out.png --frames 3600 3700 ...                       recorded frames as a contact sheet
  nes.py video out.mp4 --first F --count N                         recorded frames and sound as a video
  nes.py ram out.bin                                               CPU RAM (2 KiB)
"""
import argparse, hashlib, json, os, subprocess, sys, tempfile
HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE); import render
REG, PRG, CHR, RAM = 0x40000000, 0x40010000, 0x40020000, 0x40030000
MOVIE, AUDIO, VIDEO, SLOTS = 0x01000000, 0x02000000, 0x08000000, 6144
STATE = os.path.join(ROOT, "build", "session.json")
SMB_MD5 = "8e3630186e35d477231bf8fd50e54cdd"     # PRG + CHR of Super Mario Bros. (World)

def xsdb(body, connect=True, timeout=600):
    pre = "connect\nconfigparams force-mem-access 1\ntargets -set -nocase -filter {name =~ \"APU*\"}\n" if connect else ""
    with tempfile.NamedTemporaryFile("w", suffix=".tcl", delete=False) as f:
        f.write(pre + body + "\nexit\n")
    try:
        p = subprocess.run(["xsdb", f.name], capture_output=True, text=True, timeout=timeout)
    finally:
        os.unlink(f.name)
    if "no targets found" in p.stdout + p.stderr:
        sys.exit("No board on USB-JTAG. Check the PROG/UART cable and the power switch, and that the user may open the USB device.")
    if p.returncode or "error" in p.stderr.lower():
        sys.exit(f"xsdb failed:\n{p.stdout[-1500:]}\n{p.stderr[-1500:]}")
    return p.stdout

def load_rom(path):
    d = open(path, "rb").read()
    if d[:4] != b"NES\x1a": sys.exit("not an iNES file")
    mapper = d[6] >> 4 | d[7] & 0xF0
    prg, off = d[4] * 16384, 16 + (512 if d[6] & 4 else 0)
    if mapper or d[5] != 1 or prg not in (16384, 32768): sys.exit(f"only NROM games are supported (this is mapper {mapper})")
    p, c = d[off:off + prg], d[off + prg:off + prg + 8192]
    if len(p) != prg or len(c) != 8192: sys.exit("the file is cut short")
    md5 = hashlib.md5(p + c).hexdigest()
    print("ROM:", "Super Mario Bros. (World), the right dump" if md5 == SMB_MD5 else f"PRG+CHR MD5 {md5} (not Super Mario Bros. (World))")
    return p * (32768 // prg), c, d[6] & 1

def start(a, vmirror, tmp):
    t, length = "", 0
    if a.movie:
        d = open(a.movie, "rb").read(); length = len(d); d += bytes(-len(d) % 128)
        f = os.path.join(tmp, "movie.bin"); open(f, "wb").write(d)
        t += f"mwr -size w -bin -file {{{f}}} {MOVIE:#x} {len(d) // 4}\n"
        print(f"movie: {length // 2} controller reads")
    first, count = a.record or (0, 0)
    if count > SLOTS: sys.exit(f"at most {SLOTS} frames can be recorded")
    ctl = 1 | bool(a.movie) << 1 | a.nes_wiring << 2 | bool(count) << 3 | 1 << 4 | vmirror << 5 | a.align << 8 | a.point << 12 | a.fill << 16
    regs = [ctl & ~1, MOVIE, (length + 7) & ~7, a.pause, first, count, VIDEO, AUDIO, 0]
    t += f"mwr {REG:#x} 0\nafter 20\n" + "".join(f"mwr {REG + 4 * i:#x} {v:#x}\n" for i, v in enumerate(regs)) + f"after 20\nmwr {REG:#x} {ctl:#x}\n"
    json.dump({"vmirror": vmirror, "first": first, "count": count}, open(STATE, "w"))
    return t

def status():
    out = xsdb(f"puts \"R [mrd -value {REG + 0x40:#x} 5]\"")
    v = [int(x, 0) for x in [l for l in out.splitlines() if l.startswith("R ")][0].split()[1:]]
    if v[0] != 0x4E455331: sys.exit(f"the design does not answer (ID {v[0]:#x})")
    return dict(frames=v[1], strobes=v[2], locked=v[3] & 1, starved=v[3] >> 1 & 1, overflow=v[3] >> 2 & 1, paused=v[3] >> 3 & 1, audio_bytes=v[4])

def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    s = p.add_subparsers(dest="cmd", required=True)
    for n in ("play", "restart"):
        q = s.add_parser(n)
        if n == "play": q.add_argument("rom")
        q.add_argument("--movie", help=".r08: two bytes per controller strobe"); q.add_argument("--record", nargs=2, type=int, metavar=("FIRST", "COUNT"))
        q.add_argument("--align", type=int, default=3, help="CPU/PPU alignment 0-4"); q.add_argument("--point", type=int, default=4, help="/RES release point 0-14")
        q.add_argument("--nes-wiring", type=int, default=0, help="1: reset reaches the PPU (NES-001)"); q.add_argument("--fill", type=lambda x: int(x, 0), default=0)
        q.add_argument("--pause", type=int, default=0, metavar="FRAME")
    s.add_parser("status")
    q = s.add_parser("grab"); q.add_argument("out"); q.add_argument("--frames", nargs="+", type=int, required=True); q.add_argument("--cols", type=int, default=6)
    q = s.add_parser("video"); q.add_argument("out"); q.add_argument("--first", type=int, required=True); q.add_argument("--count", type=int, required=True)
    q = s.add_parser("ram"); q.add_argument("out")
    a = p.parse_args(); B = os.path.join(ROOT, "build")
    with tempfile.TemporaryDirectory() as tmp:
        if a.cmd == "play":
            prg, chr_, vm = load_rom(a.rom)
            for n, d in (("prg", prg), ("chr", chr_)): open(os.path.join(tmp, n), "wb").write(d)
            print("programming the board...")
            xsdb(f"""connect
targets -set -nocase -filter {{name =~ "APU*"}}
rst -system
after 1000
catch {{targets -set -nocase -filter {{name =~ "*A9*#0"}}; stop}}
catch {{targets -set -nocase -filter {{name =~ "*A9*#1"}}; stop}}
targets -set -nocase -filter {{name =~ "xc7z020*"}}
fpga -file {{{B}/nes.bit}}
configparams force-mem-access 1
targets -set -nocase -filter {{name =~ "APU*"}}
source {{{B}/ps7_init.tcl}}
ps7_init
ps7_post_config
after 100
mwr {REG:#x} 0
mwr -size w -bin -file {{{tmp}/prg}} {PRG:#x} 8192
mwr -size w -bin -file {{{tmp}/chr}} {CHR:#x} 2048
""" + start(a, vm, tmp), connect=False)
            print(status())
        elif a.cmd == "restart":
            xsdb(start(a, json.load(open(STATE))["vmirror"], tmp)); print(status())
        elif a.cmd == "status": print(status())
        elif a.cmd == "ram": xsdb(f"mrd -size w -bin -file {{{os.path.abspath(a.out)}}} {RAM:#x} 512")
        else:
            ses, st = json.load(open(STATE)), status()
            fr = a.frames if a.cmd == "grab" else [a.first, a.first + a.count - 1]
            for f in fr:
                if not ses["first"] <= f < min(ses["first"] + ses["count"], st["frames"]): sys.exit(f"frame {f} was not recorded (yet)")
            at = lambda f: VIDEO + (f - ses["first"]) * 65536
            if a.cmd == "grab":
                xsdb("".join(f"mrd -size w -bin -file {{{tmp}/{i}}} {at(f):#x} 15360\n" for i, f in enumerate(fr)))
                render.sheet([open(f"{tmp}/{i}", "rb").read() for i in range(len(fr))], min(a.cols, len(fr)), a.out)
            else:
                skip = int((a.first - ses["first"]) * 1364 * 262 / 448) * 2 & ~3; n = int(a.count * 1364 * 262 / 448) * 2 & ~3
                t = "".join(f"mrd -size w -bin -file {{{tmp}/v{i}}} {at(a.first + i):#x} {min(64, a.count - i) * 16384}\n" for i in range(0, a.count, 64))
                xsdb(t + f"mrd -size w -bin -file {{{tmp}/a}} {AUDIO + skip:#x} {n // 4}\n", timeout=3600)
                with open(f"{tmp}/frames", "wb") as o:
                    for i in range(0, a.count, 64):
                        d = open(f"{tmp}/v{i}", "rb").read()
                        for k in range(0, len(d), 65536): o.write(d[k:k + 61440])
                subprocess.run([sys.executable, os.path.join(HERE, "render.py"), f"{tmp}/frames", a.out, "--audio", f"{tmp}/a"], check=True)
            print("wrote", a.out)
main()
