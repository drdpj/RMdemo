; RMdemo - a demo for the Research Machines LINK 480Z
; Copyright (C) 2026 Daniel Jameson
;
; This program is free software: you can redistribute it and/or modify
; it under the terms of the GNU General Public License as published by
; the Free Software Foundation, either version 3 of the License, or
; (at your option) any later version.
;
; This program is distributed in the hope that it will be useful,
; but WITHOUT ANY WARRANTY; without even the implied warranty of
; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
; GNU General Public License for more details.
;
; You should have received a copy of the GNU General Public License
; along with this program.  If not, see <https://www.gnu.org/licenses/>.

; ---------------------------------------------------------------------------------------------
; Video helpers: text screen, scroller, HRG pages and palettes.
;
; Text: OUT (C) with C = row 0..23 and B = column 0..79 (the column is on the top address byte).
; HRG medium resolution: 160x96, 4 bits a pixel, two pages interleaved by row (page p uses HRG
; rows 2r+p). A byte holds 2 pixels: left = bits 5,4,1,0, right = bits 7,6,3,2. Port 38h = HRG
; row, 39h = byte column, 3Bh = data; nothing auto-increments.
; ---------------------------------------------------------------------------------------------

; ---- text --------------------------------------------------------------------------------------
text_clear:                 ; fill the whole text screen with spaces
        ld c,0
.r:     ld b,80
        ld a,' '
.c:     dec b
        out (c),a
        jr nz,.c
        inc c
        ld a,c
        cp 24
        jr nz,.r
        ret

text_clear_rows:            ; clear rows C .. D-1
.r:     ld b,80
        ld a,' '
.c:     dec b
        out (c),a
        jr nz,.c
        inc c
        ld a,c
        cp d
        jr nz,.r
        ret

text_print:                 ; HL -> row, col, text..., 0. Returns HL after the 0.
        ld c,(hl)
        inc hl
        ld b,(hl)
        inc hl
.l:     ld a,(hl)
        inc hl
        or a
        ret z
        out (c),a
        inc b
        jr .l

; ---- scroller --------------------------------------------------------------------------------
; Run from the main loop once a frame (present calls it). It catches up by however many 50 Hz
; ticks have passed, so its speed doesn't depend on the scene's frame rate.
SCR_ROW equ 20              ; text rows 20..22

scroll_frame:
        ld a,(scr_on)
        or a
        ret z
        ld a,(frame)
        ld hl,scr_last
        ld b,(hl)
        ld (hl),a
        sub b
        ret z
        cp 5
        jr c,.n
        ld a,4
.n:     ld b,a
.st:    push bc
        call scroll_step
        pop bc
        djnz .st
        ; draw the three rows
        ld a,(scr_pos)
        ld l,a
        ld h,high(scr_codes)
        ld bc,SCR_ROW
        push hl
        call scr_row
        pop hl
        inc h
        inc h
        ld bc,SCR_ROW+1
        push hl
        call scr_row
        pop hl
        inc h
        inc h
        ld bc,SCR_ROW+2
        jp scr_row

scroll_step:                ; move on one column
        ld a,(scr_left)
        or a
        jr nz,.have
        ld hl,(scr_msg)
        ld a,(hl)
        or a
        jr nz,.ch
        ld hl,scroll_text
        ld a,(hl)
.ch:    inc hl
        ld (scr_msg),hl
        cp 96
        jr c,.up
        sub 32
.up:    sub 32
        jr nc,.ok
        xor a
.ok:    add a,a
        ld e,a
        ld d,0
        ld hl,font_ptrs
        add hl,de
        ld a,(hl)
        inc hl
        ld h,(hl)
        ld l,a
        ld a,(hl)           ; glyph width (incl. the gap column)
        inc hl
        ld (scr_gptr),hl
.have:  dec a
        ld (scr_left),a
        ld hl,(scr_gptr)
        ld b,(hl)
        inc hl
        ld (scr_gptr),hl
        ld hl,scr_pos
        inc (hl)
        ld a,(hl)
        add a,159           ; the column coming into view on the right: store its codes for each
        ld l,a              ; text row, as the left and as the right half of a character cell
        ld e,b
        ld d,high(scr_tl0)
        ld h,high(scr_codes)
        ld c,6
.cod:   ld a,(de)
        ld (hl),a
        inc d
        inc h
        dec c
        jr nz,.cod
        ret

scr_row:                    ; HL -> left codes at the first column (right codes one page up), C = row, B = 0
        rept 80
        ld a,(hl)
        inc l
        inc h
        or (hl)
        dec h
        inc l
        out (c),a
        inc b
        endr
        ret

scroll_reset:
        ld hl,scroll_text
        ld (scr_msg),hl
        xor a
        ld (scr_left),a
        ld hl,scr_codes     ; blank: left codes 0C0h (an empty block), right codes 0
        ld c,3
.p:     ld b,0
.z:     ld (hl),0C0h
        inc hl
        djnz .z
.y:     ld (hl),0
        inc hl
        djnz .y
        dec c
        jr nz,.p
        ret

; ---- HRG -----------------------------------------------------------------------------------------
; On the real board the CPU can only reach HRG memory while the memory is "open" (mode bit 6 = 0,
; which blanks the graphics) or in the line blanks: the ROM's own routines do one or the other. So
; the demo writes graphics only in the frame blank with the memory open, or in bulk with the
; display blanked. The scenes build a queue of writes; present() sends it in the next frame blank.
MODE_MED0 equ 76h           ; medium res page 0, graphics + text shown, memory closed
MODE_MED1 equ 7Eh
MODE_OFF  equ 66h           ; no graphics, text shown
STATUS  equ 19h             ; bit 1 = frame blank

hrg_set_mode:               ; A = mode byte
        ld (hrg_mode),a
        out (HRG_CTL),a
        ret

hrg_open:                   ; open HRG memory (graphics blanked)
        ld a,(hrg_mode)
        and 0BFh
        out (HRG_CTL),a
        ret

hrg_close:
        ld a,(hrg_mode)
        out (HRG_CTL),a
        ret

vsync:                      ; wait for the start of the next frame blank
.a:     in a,(STATUS)
        and 2
        jr nz,.a
.b:     in a,(STATUS)
        and 2
        jr z,.b
        ret

; Wait for a frame blank and do the pending work in it: page flip, palette, the write queue (as much
; as fits; the rest goes in the following blanks). Then move the scroller on. Returns when the
; queue is empty.
present:
        call vsync
        ld a,(flip_req)
        or a
        jr z,.nf
        call hrg_set_mode
        xor a
        ld (flip_req),a
.nf:    ld hl,(pal_req)
        ld a,h
        or l
        jr z,.np
        call set_palette
        ld hl,0
        ld (pal_req),hl
.np:    ld hl,(q_read)
        ld a,(hl)
        cp 0FFh
        jr z,.nq
        call hrg_open
        call flush
        ld (q_read),hl
        call hrg_close
.nq:    call blank_hook         ; a scene's background work for the rest of the blank
        call scroll_frame
        ld hl,(q_read)
        ld a,(hl)
        cp 0FFh
        jr nz,present
        ret

blank_hook:
        ld hl,(blank_work)
        jp (hl)
blank_none:
        ret

flush:                      ; HL -> (row, column, data) entries, 0FFh at the end. Stops at the end
.chunk: in a,(STATUS)       ; of the frame blank; returns HL at the first entry not sent.
        and 2
        ret z
        ld b,6
.l:     ld a,(hl)
        cp 0FFh
        ret z
        out (HRG_Y),a
        inc hl
        ld a,(hl)
        out (HRG_X),a
        inc hl
        ld a,(hl)
        out (HRG_DAT),a
        inc hl
        djnz .l
        jr .chunk

; Write 16 palette entries (in a frame blank). HL -> 16 colour numbers (0 black, 1 blue, 2 red,
; 3 magenta, 4 green, 5 cyan, 6 yellow, 7 white). As the ROM does it: colour (inverted) to port 38h,
; then the entry number to 3Ah with bit 7 pulsed high.
set_palette:
        ld c,0
.l:     ld a,(hl)
        inc hl
        push hl
        and 7
        ld e,a
        ld d,0
        ld hl,coltab
        add hl,de
        ld a,(hl)
        cpl
        out (HRG_Y),a
        ld a,c
        out (HRG_CTL),a
        or 80h
        out (HRG_CTL),a
        and 7Fh
        out (HRG_CTL),a
        pop hl
        inc c
        ld a,c
        cp 16
        jr nz,.l
        jp hrg_close        ; put the mode back

coltab: db 00h,10h,40h,50h,80h,90h,0C0h,0D0h

pal_black: ds 16,0

; Fill page E (0/1) with byte A, with the memory open (graphics blanked meanwhile).
fill_page:
        push af
        call hrg_open
        pop af
        ld d,e
        ld e,a
        ld c,HRG_DAT
.r:     ld a,d
        out (HRG_Y),a
        call row_fill
        inc d
        inc d
        ld a,d
        cp 192
        jr c,.r
        jp hrg_close

row_fill:                   ; E = byte, C = HRG_DAT; whole row
        rept 80, col
        ld a,col
        out (HRG_X),a
        out (c),e
        endr
        ret

; Copy a 160x96 image (7680 bytes at HL) to page E, with the memory open.
blit_image:
        call hrg_open
        ld d,e
        ld c,HRG_DAT
.r:     ld a,d
        out (HRG_Y),a
        call row_copy
        inc d
        inc d
        ld a,d
        cp 192
        jr c,.r
        jp hrg_close

row_copy:                   ; HL -> 80 bytes, C = HRG_DAT
        rept 80, col
        ld a,col
        out (HRG_X),a
        outi
        endr
        ret

; Fill page E with byte A, or copy an image (HL) to page E, a few rows in each frame blank, so the
; music, the scroller and the display carry on meanwhile (about 20 frames for a whole page).
pace_fill:
        ld (pace_byte),a
        xor a
        jr pace
pace_blit:
        ld a,1
pace:   ld (pace_copy),a
        ld d,e              ; HRG row
        ld b,96
        call vsync
        call hrg_open
.row:   in a,(STATUS)
        and 2
        jr nz,.go
        call hrg_close
        push bc
        push de
        push hl
        call scroll_frame
        pop hl
        pop de
        pop bc
        call vsync
        call hrg_open
.go:    ld a,d
        out (HRG_Y),a
        push bc
        push de
        ld c,HRG_DAT
        ld a,(pace_copy)
        or a
        jr nz,.cp
        ld a,(pace_byte)
        ld e,a
        call row_fill
        jr .nx
.cp:    call row_copy
.nx:    pop de
        pop bc
        inc d
        inc d
        djnz .row
        jp hrg_close

pace_byte:  db 0
pace_copy:  db 0
blank_work: dw blank_none

flips:  dw 0                ; frames presented by the double-buffered scenes (for measuring)

; Frame wait for the text-only intro: return once the frame counter has moved on.
wait_frame:
        ld hl,last_frame
.w:     ld a,(frame)
        cp (hl)
        jr z,.w
        ld (hl),a
        ret
