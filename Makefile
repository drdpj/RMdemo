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

# Build the 480Z demo: build/DEMO.COM and a bootable CP/M disc build/demo.imd
PY      ?= python3
SJASM   ?= sjasmplus
# SYSDISK: an RM CP/M 2.2F system disc image (IMD) of your own; it is copied, never changed.
SYSDISK ?=
-include local.mk

all: build/DEMO.COM build/demo.imd

build/gen.inc: tools/gen.py tools/music.py tools/font.py
	$(PY) tools/gen.py build

build/DEMO.COM: src/*.asm build/gen.inc
	$(SJASM) --nologo --msg=war --raw=$@ --sym=build/demo.sym --lst=build/demo.lst src/main.asm

build/demo.imd: build/DEMO.COM
	@test -n "$(SYSDISK)" || { echo "set SYSDISK to a CP/M 2.2F system disc image (or put it in local.mk)"; exit 1; }
	cp $(SYSDISK) $@
	chmod u+w $@
	cpmdw -q rm --force $@ 0:BASIC.COM 0:MOVCPM.COM 0:RELEASE.PRN 0:LIST.BAS
	cpmdw -q put $@ build/DEMO.COM 0:

clean:
	rm -f build/*

.PHONY: all clean
