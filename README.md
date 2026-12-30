# NES on a PYNQ-Z2, playing NICE PIPES through Super Mario Bros.

An NES in the FPGA fabric of a PYNQ-Z2 (Zynq XC7Z020) that runs an unmodified *Super Mario Bros.* and replays a
recorded stream of button presses into its two controller ports. The presses play the game to World 1-2, trigger the
[memory-corruption bug found by Mikola Lysenko](https://0fps.net/2026/12/30/finding-code-execution-in-world-1-2-of-super-mario-bros/)
and from then on are executed as code: [NICE PIPES](https://nice-pipes-rny88g.voyager.site/) by Jameson Hodge.

[![The board running the glitch: the level breaks up and Mario's head rises from a pipe](docs/demo.gif)](https://github.com/grigosback/nes-pynq-z2/releases/download/v1.0/nice-pipes-pynq-z2.mp4)

*Click the picture for a 50-second clip with sound.*

This project was written with Claude Code. The NES itself is the MiSTer core (see Credits).

**Status:** works on the board. On 2026-12-30 the recording triggered the bug and played the whole song with the default
settings, with picture and sound over HDMI.

## Use from Jupyter

For a PYNQ-Z2 that runs the PYNQ 3.0.1 image.

1. Copy the files in `pynq/` and `nes.bit` from the [latest release](https://github.com/grigosback/nes-pynq-z2/releases/latest)
   (or your own `build/nes.bit`) to a folder `nes` in the board's Jupyter directory.
2. Add your own dump of Super Mario Bros. (World) as `smb.nes`. No ROM is included; the notebook checks that it is the right version.
3. Get the recording of button presses. It is Jameson Hodge's work and not included here; it comes from the
   [NICE PIPES page](https://nice-pipes-rny88g.voyager.site/). `sh host/get_movie.sh` downloads it from there to
   `movies/nice-pipes.r08`; copy that to the same folder.
4. Open `nes.ipynb`, run the cells and click **Play recording**. The song starts about a minute in.

The live picture skips frames and has no sound. **Save video** plays everything back in the browser at 60 fps with sound, and
the HDMI port shows the game directly.

The notebook sends the FPGA a heartbeat. If it stops, for example because the kernel was restarted, the console stops within
about a second, so it can't keep writing into memory that Linux has given to something else.

## Use over JTAG, without Linux

This route has not been tried on a board yet.

1. Set the board's boot jumper to JTAG, connect the PROG/UART USB port and HDMI **OUT**, switch it on.
2. `python3 host/nes.py play roms/smb.nes --movie movies/nice-pipes.r08 --record 3400 4300`

`nes.py status`, `grab` and `video` read back what the FPGA itself recorded.

## Playing by hand

BTN3/BTN2 left/right, BTN1 B, BTN0 A, SW0 Start, SW1 down.
LEDs: 0 clocks locked, 1 console running, 2 blinks with the frames, 3 trouble (recording ran dry or recorder overflow).

If the run goes wrong after the glitch, the console's power-on phase is the first suspect: try the other alignments (0 to 3), and
with `nes.py restart` also `--point 0` to `14`.

## Build and test

    vivado -mode batch -source fpga/build.tcl     # build/nes.bit (Vivado 2026.1)
    make -C sim CXX=clang++                       # Verilator model of the console
    sim/run_tests.sh out rom.nes ...              # runs NROM test ROMs, renders their last screens
    sim/glue/run.sh                               # board logic: registers, DDR streams, video
    python3 pynq/test_nes_pynq.py                 # the notebook's recorder, against a fake board

## How it works

| File | What it does |
|---|---|
| `rtl/nes_system.sv` | the console: core, memories, pads, pixels, audio (also the top of the simulation) |
| `rtl/pad_replay.sv` | both controllers; each strobe of `$4016` takes the next two recorded bytes |
| `rtl/mister_compat.sv` | replacements for the core's Intel, VHDL and unused parts; NROM cartridge |
| `rtl/ddr_stream.sv` | reads the recording from DDR; records frames and audio back to DDR |
| `rtl/video_out.sv` | triple buffer, 720p60, 3x scaling |
| `rtl/axi_regs.sv`, `rtl/top.sv` | registers and ROM loading over JTAG, clocks, HDMI |

The ARM cores take no part in the console. They, or JTAG, only load the ROM and the recording, start it and collect
the recorded frames; the notebook also keeps the watchdog fed.
The NES runs at 21.477273 MHz, the exact NTSC master clock.

## Credits and licence

GPL-3.0-or-later, because of the core.

- `third_party/nes_mister`: [NES_MiSTer](https://github.com/MiSTer-devel/NES_MiSTer) at 1c628ba (GPL-3.0), by Ludvig Strigeus, Kitrinx, Sorgelig
  and others. Only the declaration changes in `third_party/patch.sh` were made.
- `third_party/hdmi`: [hdl-util/hdmi](https://github.com/hdl-util/hdmi) at 517e214 (MIT or Apache-2.0), by Sameer Puri. Its serializer is replaced.
- PS and pin settings: the PYNQ-Z2 base design from [Xilinx/PYNQ](https://github.com/Xilinx/PYNQ).

Not affiliated with Nintendo.
