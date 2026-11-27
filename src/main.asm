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

; =============================================================================================
;  "480Z" - a demo for the Research Machines LINK 480Z (Z80 at 4 MHz, HRG colour graphics)
;  Runs as a CP/M .COM program and returns to CP/M on any key.
;  Assemble with sjasmplus (see Makefile).
; =============================================================================================

; ---- hardware --------------------------------------------------------------------------------
CTC0    equ 20h
CTC1    equ 21h
CTC2    equ 22h
CTC3    equ 23h
CTL2    equ 1Ah             ; bit 5 speaker, bit 6 alternate characters, bit 7 = 80 columns
SPK_BIT equ 20h
KBD     equ 1Bh             ; key code (bit 7 set on release); reading it acknowledges
HRG_Y   equ 38h
HRG_X   equ 39h
HRG_CTL equ 3Ah
HRG_DAT equ 3Bh

BDOS    equ 5
STACK_TOP equ 0CB00h        ; top of the TPA: CP/M 2.2F 56K has the BDOS at CB06. The CCP below it
                            ; is overwritten; leaving by warm boot reloads it.

        org 100h
start:
        ld (cpm_sp),sp
        ld sp,STACK_TOP
        ld a,(7)            ; the TPA must reach our stack
        cp high(STACK_TOP)
        jr nc,.memok
        ld de,msg_nomem
        ld c,9
        call BDOS
        ld sp,(cpm_sp)
        ret
.memok:
        ld a,8Fh            ; 80 columns, speaker off
        ld (port_ctl2),a
        out (CTL2),a
        call text_clear
        ld a,MODE_OFF
        call hrg_set_mode
        call scroll_reset
        call music_init
        call irq_install

main_loop:
        ld a,(key_hit)
        or a
        jp nz,exit
        ld a,(mt_pos)
        ld e,a
        ld d,0
        ld hl,(scene_map)
        add hl,de
        ld a,(hl)
        ld hl,cur_scene
        cp (hl)
        jr z,.run
        ld (hl),a
        add a,a
        add a,a
        ld e,a
        ld hl,scene_tab
        add hl,de
        ld e,(hl)
        inc hl
        ld d,(hl)
        inc hl
        ld a,(hl)
        inc hl
        ld h,(hl)
        ld l,a
        ld (scene_frame),hl
        ex de,hl
        ld de,main_loop
        push de
        jp (hl)             ; scene init, returns to main_loop
.run:   ld hl,(scene_frame)
        ld de,main_loop
        push de
        jp (hl)

scene_map:  dw scene_of_pos    ; scene for each song position (tools/music.py ORDER)
scene_tab:                  ; init, frame
        dw intro_init, intro_frame
        dw tunnel_init, tunnel_frame
        dw zoom_init, zoom_frame
        dw stars_init, stars_frame
        dw fount_init, fount_frame
        dw dots_init, dots_frame
        dw plasma_init, plasma_frame

; ---- interrupts --------------------------------------------------------------------------------
; CP/M 2.2F runs in IM 2 with the CTC's vectors at I*256 + 0 (channel 0) .. 6 (channel 3); it uses
; channel 0 for the disc link's baud rate and channel 2 for the keyboard. We take over channels 0,
; 1 and 3 and the keyboard vector while the demo runs, and put everything back at the end.
irq_install:
        di
        ld a,i
        ld h,a
        ld l,0
        ld (vec_base),hl
        ld de,vec_save
        ld bc,8
        ldir
        ld hl,(vec_base)
        ld de,isr_v0
        call .put
        ld de,isr_v1
        call .put
        ld de,isr_key
        call .put
        ld de,isr_frame
        call .put
        ld a,03h
        out (CTC0),a
        out (CTC1),a
        out (CTC3),a
        ld a,0D7h           ; channel 3: interrupt, counter, rising edge, constant follows, reset
        out (CTC3),a
        ld a,1              ; one frame-blank pulse per interrupt
        out (CTC3),a
        ei
        ret
.put:   ld (hl),e
        inc hl
        ld (hl),d
        inc hl
        ret

irq_remove:
        di
        ld a,03h
        out (CTC0),a
        out (CTC1),a
        out (CTC3),a
        ld a,47h            ; channel 0 as the BIOS leaves it (link clock)
        out (CTC0),a
        ld a,01h
        out (CTC0),a
        ld hl,vec_save
        ld de,(vec_base)
        ld bc,8
        ldir
        ei
        ret

isr_key:
        push af
        in a,(KBD)
        rla
        jr c,.up
        ld a,1
        ld (key_hit),a
.up:    pop af
        ei
        reti

isr_frame:                  ; 50 Hz: the music, and the frame counter
        push af
        ei                  ; the voices may interrupt the rest
        push bc
        push de
        push hl
        call music_tick
        ld hl,(frame)
        inc hl
        ld (frame),hl
        pop hl
        pop de
        pop bc
        pop af
        reti

; ---- exit ----------------------------------------------------------------------------------------
exit:
        ld a,1
        ld (music_off),a
        ld b,10
.w:     push bc
        call wait_frame
        pop bc
        djnz .w
        call irq_remove
        ld a,0Fh            ; 40 columns, as CP/M had it
        out (CTL2),a
        ld a,MODE_OFF
        call hrg_set_mode
        ld e,0
        xor a
        call fill_page
        ld e,1
        xor a
        call fill_page
        call text_clear
        ld e,0Ch            ; clear screen through the BIOS
        ld c,2
        call BDOS
        jp 0                ; warm boot back to the CCP

msg_nomem: db "This demo needs a 56K CP/M (TPA up to CB00h).$"

        include "video.asm"
        include "music.asm"
        include "scenes.asm"

; ---- variables -----------------------------------------------------------------------------------
cpm_sp:     dw 0
vec_base:   dw 0
vec_save:   ds 8
key_hit:    db 0
frame:      dw 0
last_frame: db 0
flip_req:   db 0
pal_req:    dw 0
hrg_mode:   db MODE_OFF
port_ctl2:  db 8Fh
cur_scene:  db 0FFh
scene_frame: dw 0
scr_on:     db 0
scr_pos:    db 0
scr_left:   db 0
scr_msg:    dw 0
scr_gptr:   dw 0
scr_last:   db 0
q_read:     dw q_empty
q_empty:    db 0FFh

        include "../build/gen.inc"

tex_tile:   incbin "../build/texture.bin"      ; 64 x 32, repeated 4 times across at run time
tunnel_img: incbin "../build/tunnel.bin"
plasma_img: incbin "../build/plasma.bin"

end_of_file:
; ---- uninitialised memory above the file ------------------------------------------------------------
BSS         equ (end_of_file + 255) & 0FF00h
scr_codes   equ BSS             ; 6 pages: the scroller's block codes, left/right for each text row
wob_tab     equ BSS + 1536      ; 256: the zoomer's ripple
fx_buf      equ BSS + 1792      ; scratch for the effects (3712 bytes)
texture     equ fx_buf          ; the zoomer's 256 x 32 texture (8K) shares the scratch area
        assert fx_buf + 3712 <= STACK_TOP - 256
        assert texture + 8192 <= STACK_TOP - 256
