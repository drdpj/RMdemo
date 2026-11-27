#!/bin/sh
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

# Boot the demo disc in MAME's rm480z (in a window, with sound) and type DEMO at the A> prompt.
#   RM480Z_MAME  the MAME binary with the rm480z driver (default: mame on the PATH)
#   RM480Z_ROMS  its rompath, with rm480z.zip (default: roms); both may go in local.env
cd "$(dirname "$0")" && make -s && exec python3 tools/mametest.py build/demo.imd build/mame-run --cmd demo --window
