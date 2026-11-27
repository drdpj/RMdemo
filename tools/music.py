# RMdemo - a demo for the Research Machines LINK 480Z
# Copyright (C) 2026 Daniel Jameson
#
# This program is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program.  If not, see <https://www.gnu.org/licenses/>.

"""The demo tune: an original piece in A minor, ~125 BPM (6 frames per row, 16 rows per bar, 4 bars per pattern).

Row format, 3 bytes: bass, lead, fx.
  bass/lead: 0 = carry on, 1 = note off, otherwise a MIDI note number.
  fx: bits 0-1 drum (0 none, 1 kick on the bass voice, 2 snare and 3 hat on the lead voice),
      bits 2-7 arpeggio number for the lead (0 = none; the arp runs while rows carry it).
"""

NOTE = {"C": 0, "C#": 1, "D": 2, "D#": 3, "E": 4, "F": 5, "F#": 6, "G": 7, "G#": 8, "A": 9, "A#": 10, "B": 11}
ARPS = [[0, 0, 0, 0], [0, 3, 7, 12], [0, 4, 7, 12], [0, 7, 12, 7], [0, 3, 7, 10]]  # index = arp number
ARP_MIN, ARP_MAJ, ARP_OCT, ARP_MIN7 = 1, 2, 3, 4
ROWS = 64


def n(name):
    """'A4' -> MIDI 69."""
    if name in (None, "-"):
        return None
    letter = name[:-1]
    return 12 * (int(name[-1]) + 1) + NOTE[letter]


CHORDS = {  # root (bass octave 2), arp type
    "Am": ("A1", ARP_MIN), "F": ("F1", ARP_MAJ), "C": ("C2", ARP_MAJ), "G": ("G1", ARP_MAJ),
    "E": ("E1", ARP_MAJ), "Dm": ("D2", ARP_MIN), "Em": ("E1", ARP_MIN),
}


class Pattern:
    def __init__(self):
        self.bass = [0] * ROWS
        self.lead = [0] * ROWS
        self.drum = [0] * ROWS
        self.arp = [0] * ROWS

    def bass_bounce(self, chords, gap=False):
        """Octave-bouncing eighth notes on each bar's root."""
        for bar, ch in enumerate(chords):
            root = n(CHORDS[ch][0])
            for i in range(8):
                r = bar * 16 + i * 2
                self.bass[r] = root + (12 if i & 1 else 0)
                if gap:
                    self.bass[r + 1] = 1
        return self

    def bass_long(self, chords):
        for bar, ch in enumerate(chords):
            root = n(CHORDS[ch][0])
            for beat in range(4):
                self.bass[bar * 16 + beat * 4] = root + (12 if beat == 2 else 0)
        return self

    def melody(self, bars):
        r = 0
        for bar in bars:
            for name, length in bar:
                v = n(name)
                self.lead[r] = 1 if v is None else v
                r += length
        assert r == ROWS, r
        return self

    def arps(self, chords, octave=4, bars=None):
        for bar, ch in enumerate(chords):
            root = n(CHORDS[ch][0]) + 12 * (octave - 1)
            for i in range(16):
                r = bar * 16 + i
                self.arp[r] = CHORDS[ch][1]
            self.lead[bar * 16] = root
        return self

    def drums(self, bar_pattern):
        code = {".": 0, "k": 1, "s": 2, "h": 3}
        for bar in range(4):
            for i, ch in enumerate(bar_pattern):
                if code[ch]:
                    self.drum[bar * 16 + i] = code[ch]
        return self

    def bytes(self):
        out = []
        for r in range(ROWS):
            out += [self.bass[r], self.lead[r], self.drum[r] | self.arp[r] << 2]
        return out


P1 = ["Am", "F", "C", "G"]
P2 = ["Am", "F", "G", "E"]
P3 = ["Dm", "Am", "F", "E"]

A1 = [[("A4", 4), ("C5", 2), ("E5", 2), ("A5", 4), ("G5", 2), ("E5", 2)],
      [("F5", 4), ("E5", 2), ("C5", 2), ("A4", 6), ("C5", 2)],
      [("G4", 2), ("C5", 2), ("E5", 2), ("G5", 4), ("E5", 2), ("D5", 2), ("C5", 2)],
      [("D5", 6), ("B4", 2), ("G4", 4), ("B4", 2), ("D5", 2)]]
A2 = [[("E5", 2), ("A5", 2), ("B5", 2), ("C6", 4), ("B5", 2), ("A5", 2), ("E5", 2)],
      [("F5", 2), ("A5", 2), ("C6", 2), ("A5", 4), ("F5", 2), ("E5", 2), ("F5", 2)],
      [("G5", 4), ("D5", 2), ("G5", 2), ("B5", 4), ("A5", 2), ("G5", 2)],
      [("G#5", 6), ("E5", 2), ("B4", 4), ("G#4", 2), ("B4", 2)]]
B1 = [[("D5", 4), ("F5", 4), ("A5", 6), ("G5", 2)],
      [("E5", 4), ("C5", 4), ("A4", 6), ("B4", 2)],
      [("C5", 4), ("F5", 2), ("A5", 2), ("C6", 6), ("B5", 2)],
      [("B5", 6), ("G#5", 2), ("E5", 4), ("D5", 2), ("B4", 2)]]
B2 = [[("D5", 2), ("E5", 2), ("F5", 4), ("A5", 2), ("G5", 2), ("F5", 2), ("E5", 2)],
      [("C5", 2), ("E5", 2), ("A5", 8), ("G5", 2), ("E5", 2)],
      [("F5", 4), ("E5", 4), ("D5", 4), ("C5", 4)],
      [("B4", 8), ("G#4", 4), ("E4", 4)]]
BEAT = "k...s...k...s..."
BEAT_HAT = "k.h.s.h.k.h.s.hh"

PATTERNS = {
    "intro1": Pattern().bass_bounce(P1).drums("k...h...k...h.h."),
    "intro2": Pattern().bass_bounce(P2).arps(P2).drums(BEAT),
    "a1": Pattern().bass_bounce(P1).melody(A1).drums(BEAT),
    "a2": Pattern().bass_bounce(P2).melody(A2).drums(BEAT),
    "b1": Pattern().bass_bounce(P3, gap=True).melody(B1).drums(BEAT),
    "b2": Pattern().bass_bounce(P3, gap=True).melody(B2).drums(BEAT),
    "brk": Pattern().bass_long(P1).arps(P1, octave=5).drums("k..............."),
    "brk2": Pattern().bass_long(P2).arps(P2, octave=5).drums("k.......k......."),
    "outro": Pattern().bass_bounce(P2).arps(P2, octave=5).drums(BEAT_HAT),
}
# (pattern, scene) for each song position. Scenes: 0 intro, 1 tunnel, 2 zoom, 3 stars, 4 fountain, 5 dots,
# 6 plasma.
ORDER = [("intro1", 0), ("intro2", 0), ("a1", 1), ("a2", 1), ("b1", 2), ("b2", 2), ("brk", 3), ("brk2", 3),
         ("a1", 4), ("a2", 4), ("b1", 5), ("b2", 5), ("outro", 6), ("outro", 6)]
LOOP_TO = 2


def emit():
    names = list(PATTERNS)
    lines = []
    for tag, order in (("", ORDER),):
        lines.append(f"SONG_LEN{tag.upper()} equ {len(order)}")
        lines.append(f"song_order{tag}:")
        lines.append("        db " + ",".join(str(names.index(p)) for p, _ in order))
        lines.append(f"scene_of_pos{tag}:")
        lines.append("        db " + ",".join(str(sc) for _, sc in order))
    lines.append(f"SONG_LOOP equ {LOOP_TO}")
    lines.append("song_pats:")
    for nm in names:
        lines.append(f"        dw pat_{nm}")
    for nm in names:
        lines.append(f"pat_{nm}:")
        data = PATTERNS[nm].bytes()
        for i in range(0, len(data), 24):
            lines.append("        db " + ",".join(str(v) for v in data[i:i + 24]))
    lines.append("arp_tab:")
    for a in ARPS:
        lines.append("        db " + ",".join(str(v) for v in a))
    return lines
