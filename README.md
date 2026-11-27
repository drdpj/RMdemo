# 480Z — a demo for the RM LINK 480Z

A demo for the Research Machines LINK 480Z with the HRG colour graphics board. It runs as a CP/M
program (`DEMO.COM`) under CP/M 2.2F 56K and returns to CP/M when you press any key.

Scenes, in time with the music (each lasts two 64-row patterns, about 15 s):

| Song position | Scene |
|---|---|
| 0–1 | Intro: the big block-character logo dissolves in, then lines are typed out |
| 2–3 | Tunnel: a precomputed depth/angle-phase image; the palette flies through it and rotates it, with speeds and directions scripted per bar, a shove and a flash on each kick |
| 4–5 | Zoomer: a 256x32 texture scaled and panned in real time with a vertical ripple and a punch on each kick (about 6 fps) |
| 6–7 | Star warp: 64 stars accelerating out of a focal point that wanders the screen (about 22 fps) |
| 8–9 | Fountain: 36 particles from a moving nozzle, with gravity, bouncing and cooling colours |
| 10–11 | 3D dots: 64 points rotating on two axes and morphing between a sphere, a cube, a torus and a spiral |
| 12–13 | Plasma: colour cycling, with the credits and greetings on top |

After that the demo loops back to the tunnel. A big-font scroller made of 2x3 block characters runs along the
bottom at 50 Hz from the tunnel onwards.

## Building

```
make            # build/DEMO.COM and build/demo.imd (a copy of the CP/M 2.2F system disc with DEMO.COM on it)
./run.sh        # boot it in MAME's rm480z in a window with sound, and type DEMO
```

You need Python 3, [sjasmplus](https://github.com/z00m128/sjasmplus) (`SJASM`, default `sjasmplus` on
the PATH) and [cpmdw](https://github.com/drdpj/DiskWranglerCore). `SYSDISK` must name an RM CP/M 2.2F
system disc image of your own, which is copied, never changed. Either can be set in a `local.mk`.
`tools/gen.py` generates the tables, images and music (`tools/music.py`) into `build/`.

`demo.imd` is a copy of `SYSDISK`. Before `DEMO.COM` goes on,
BASIC.COM, MOVCPM.COM, RELEASE.PRN and LIST.BAS are removed from that copy to make room.

`tools/mametest.py` runs MAME headless (boot, type a command, take snapshots at given times, record a WAV,
print registers and memory by symbol). `tools/harness.lua` is its autoboot script.

## How it works

- **Graphics.** It uses HRG medium resolution: 160x96 pixels, 16 palette entries over the board's 8 colours,
  and square pixels on a 4:3 monitor, with two pages interleaved by row. Every byte goes out through ports 38h
  (row), 39h (column) and 3Bh (data); nothing auto-increments.
- **When writes are allowed.** On the real board the CPU can only reach HRG memory with the memory "open" (mode
  bit 6 clear, which blanks the graphics) or in a line blank. The ROM's own routines do one or the other. MAME
  lets any write through, so this has to be checked separately. The demo works within it like this:
  - Full-screen images are written at scene start with the memory open, while the palette is black.
  - The point scenes build a queue of (row, column, data) writes. `present` sends the queue in the next frame
    blank (port 19h bit 1) with the memory open, and also does page flips and palette changes there.
  - The zoomer renders 8 rows per blank straight into the hidden page, then flips. Each burst may run a little
    into the top of the next frame, where the zoom scene shows only black.
  - Palette entries are written the ROM's way: the entry number goes to 3Ah with bit 7 pulsed high.
  - `DEMO_HRGCHECK=1 tools/mametest.py ...` counts any graphics write MAME sees that the real board would refuse.
- **Sound.** There are two pulse-wave voices on the 1-bit speaker (port 1Ah bit 5):
  - The lead is on CTC channel 0 (prescaler 16) and the bass on channel 1 (prescaler 256).
  - Each voice is one high phase followed by n low phases, so the duty cycle stays narrow at any pitch. That keeps
    the OR-mix of the two voices clean.
  - Each phase restarts its channel, which gives the same timing on a real CTC and in MAME. MAME's CTC reloads a
    new time constant at once, where the real chip waits for the next zero count.
  - The note tables subtract the interrupt latency.
  - Drums: the kick is a pitch sweep on the bass; the snare and hi-hat are bursts of LFSR noise on the lead.
- **Timing.** CTC channel 3 interrupts at 50 Hz to run the sequencer and count frames. The scroller runs from
  the main loop and catches up on missed ticks.
- **Clean exit.** CP/M 2.2F runs in IM 2 with the vector table at I*256 (FCxx) and CTC vector base 0. It uses
  channel 0 for the disc link's baud rate (reprogrammed before every disc access) and channel 2 for the keyboard.
  The demo saves and patches the four CTC vectors, polls the keyboard through its own channel 2 handler, and
  restores everything on exit before a warm boot.
- **Memory.** The file is about 39K at 0100h. The scratch buffers and the stack go up to CB00h, over the CCP,
  which the warm boot reloads.

## Notes for real hardware

- It needs 80-column video (control port 1Ah bit 7) and the HRG board with the RGB option. On a monochrome monitor
  the palette becomes grey levels.
- The first real-hardware run showed that graphics writes need the memory open or a blank; the version above
  works that way. It is otherwise tested in MAME's `rm480z` driver (ROS 2.2).
- The time from loading to running is about 12 s in MAME (39K over the 125 kbaud disc link).

## Licence

GPL-3.0-or-later: see `LICENSE`. No Research Machines software or ROM contents are included;
the system disc and MAME's ROMs are your own.
