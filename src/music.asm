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
; Music: two 1-bit voices on the speaker, each driven by its own CTC channel's interrupts.
;
; A voice is a pulse wave: one high phase (tcH) then n low phases (tcL each), so the duty can be
; narrow even for low notes (a CTC count is at most 256). Narrow pulses ORed together mix two
; voices with little cross-modulation. Each phase is started by resetting the channel and
; writing its count, so the timing is the same on a real CTC and in MAME; the note tables
; (tools/gen.py) subtract the interrupt latency.
;   voice 0 = lead, CTC channel 0, prescaler 16  (250 kHz ticks)
;   voice 1 = bass, CTC channel 1, prescaler 256 (15.625 kHz ticks)
; Channel 3 counts frame-blank pulses and interrupts at 50 Hz: that runs the sequencer.
; ---------------------------------------------------------------------------------------------

V_TONE  equ 0
V_NOISE equ 1
V_STOP  equ 2

SPEED   equ 6               ; frames per row

; ---- voice 0 (lead) interrupt ---------------------------------------------------------------
isr_v0:
        push af
        ld a,87h            ; interrupt on, timer, prescale 16, constant follows, reset
        out (CTC0),a
        ld a,(v0_next)
        out (CTC0),a        ; the new phase starts counting now
        push hl
        ld hl,spk
        ld a,(v0_lvl)
        xor (hl)
        and 1
        xor (hl)            ; spk with bit 0 replaced by this phase's level
        ld (hl),a
        or a
        ld a,(port_ctl2)
        jr z,.q
        or SPK_BIT
.q:     out (CTL2),a
        ld a,(v0_mode)
        or a
        jr nz,.special
        ld hl,v0_cnt
        ld a,(hl)
        or a
        jr z,.hi
        dec (hl)
        ld a,(v0_tcl)
        ld (v0_next),a
        xor a
        ld (v0_lvl),a
        pop hl
        pop af
        ei
        reti
.hi:    ld a,(v0_n)
        ld (hl),a
        ld a,(v0_tch)
        ld (v0_next),a
        ld a,1
        ld (v0_lvl),a
        pop hl
        pop af
        ei
        reti
.special:
        dec a
        jr nz,.stop
        ld a,(noise_seed)   ; 8-bit LFSR
        add a,a
        jr nc,.nx
        xor 1Dh
.nx:    ld (noise_seed),a
        ld l,a
        and 3Fh             ; 16..63 ticks (256..1008 T): never faster than the handler can keep up with
        or 10h
        ld (v0_next),a
        ld a,l
        rlca
        and 1
        ld (v0_lvl),a
        pop hl
        pop af
        ei
        reti
.stop:  ld a,03h            ; reset, no interrupt: the voice is silent until restarted
        out (CTC0),a
        xor a
        ld (v0_run),a
        ld (v0_lvl),a
        ld hl,spk
        res 0,(hl)
        pop hl
        pop af
        ei
        reti

; ---- voice 1 (bass) interrupt ----------------------------------------------------------------
isr_v1:
        push af
        ld a,0A7h           ; interrupt on, timer, prescale 256, constant follows, reset
        out (CTC1),a
        ld a,(v1_next)
        out (CTC1),a
        push hl
        ld hl,spk
        ld a,(v1_lvl)
        xor (hl)
        and 2
        xor (hl)
        ld (hl),a
        or a
        ld a,(port_ctl2)
        jr z,.q
        or SPK_BIT
.q:     out (CTL2),a
        ld a,(v1_mode)
        or a
        jr nz,.stop
        ld hl,v1_cnt
        ld a,(hl)
        or a
        jr z,.hi
        dec (hl)
        ld a,(v1_tcl)
        ld (v1_next),a
        xor a
        ld (v1_lvl),a
        pop hl
        pop af
        ei
        reti
.hi:    ld a,(v1_n)
        ld (hl),a
        ld a,(v1_tch)
        ld (v1_next),a
        ld a,2
        ld (v1_lvl),a
        pop hl
        pop af
        ei
        reti
.stop:  ld a,03h
        out (CTC1),a
        xor a
        ld (v1_run),a
        ld (v1_lvl),a
        ld hl,spk
        res 1,(hl)
        pop hl
        pop af
        ei
        reti

; ---- start a stopped voice (called with interrupts enabled) --------------------------------------
v0_start:
        di
        ld a,87h
        out (CTC0),a
        ld a,40
        out (CTC0),a
        ld a,(v0_tch)
        ld (v0_next),a
        xor a
        ld (v0_cnt),a
        ld (v0_lvl),a
        inc a
        ld (v0_run),a
        ei
        ret

v1_start:
        di
        ld a,0A7h
        out (CTC1),a
        ld a,4
        out (CTC1),a
        ld a,(v1_tch)
        ld (v1_next),a
        xor a
        ld (v1_cnt),a
        ld (v1_lvl),a
        inc a
        ld (v1_run),a
        ei
        ret

; ---- sequencer -----------------------------------------------------------------------------------
music_init:
        xor a
        ld (mt_pos),a
        ld (mt_row),a
        ld (lead_on),a
        ld (bass_on),a
        ld (kick_frames),a
        ld (noise_frames),a
        ld (lead_arp),a
        ld (mt_pats),a
        ld a,V_STOP
        ld (v0_mode),a
        ld (v1_mode),a
        ld a,1
        ld (mt_wait),a
        ; fall through
set_pattern:                ; mt_ptr = start of the pattern at song position mt_pos
        ld a,(mt_pos)
        ld e,a
        ld d,0
        ld hl,(mt_order)
        add hl,de
        ld a,(hl)
        add a,a
        ld e,a
        ld hl,song_pats
        add hl,de
        ld a,(hl)
        inc hl
        ld h,(hl)
        ld l,a
        ld (mt_ptr),hl
        ret

music_tick:                 ; once per frame
        ld a,(music_off)
        or a
        jr nz,music_silence
        ld hl,mt_arpctr
        inc (hl)
        ld hl,mt_wait
        dec (hl)
        call z,next_row
        call update_lead
        jp update_bass

music_silence:
        ld a,V_STOP
        ld (v0_mode),a
        ld (v1_mode),a
        ret

next_row:
        ld (hl),SPEED
        ld hl,(mt_ptr)
        ld a,(hl)           ; bass
        inc hl
        or a
        jr z,.nb
        dec a
        jr z,.boff
        inc a
        ld (bass_note),a
        ld a,1
.boff:  ld (bass_on),a
.nb:    ld a,(hl)           ; lead
        inc hl
        or a
        jr z,.nl
        dec a
        jr z,.loff
        inc a
        ld (lead_note),a
        xor a
        ld (lead_env),a
        inc a
.loff:  ld (lead_on),a
.nl:    ld a,(hl)           ; fx
        inc hl
        ld (mt_ptr),hl
        ld b,a
        and 3
        jr z,.nd
        dec a
        jr nz,.notkick
        ld a,4
        ld (kick_frames),a
        jr .nd
.notkick:
        dec a
        ld a,3              ; snare: 3 frames of noise
        jr z,.setn
        ld a,1              ; hat: 1 frame
.setn:  ld (noise_frames),a
.nd:    ld a,b
        rrca
        rrca
        and 3Fh
        ld (lead_arp),a
        ld hl,mt_row
        inc (hl)
        ld a,(hl)
        cp 64
        ret nz
        ld (hl),0
        ld hl,mt_pats
        inc (hl)
        ld a,(mt_pos)
        inc a
        ld hl,mt_len
        cp (hl)
        jr c,.pos
        ld a,SONG_LOOP
.pos:   ld (mt_pos),a
        jp set_pattern

update_lead:
        ld a,(noise_frames)
        or a
        jr z,.tone
        dec a
        ld (noise_frames),a
        ld a,V_NOISE
        jr .mode
.tone:  ld a,(lead_on)
        or a
        ld a,V_STOP
        jr z,.mode
        ; note = lead_note + arp offset
        ld a,(lead_arp)
        add a,a
        add a,a
        ld e,a
        ld a,(mt_arpctr)
        and 3
        add a,e
        ld e,a
        ld d,0
        ld hl,arp_tab
        add hl,de
        ld a,(lead_note)
        add a,(hl)
        cp 108
        jr c,.nok
        ld a,107
.nok:   ld e,a              ; e = note (d = 0)
        ; duty from the envelope
        ld a,(lead_env)
        cp 15
        jr nc,.envx
        inc a
        ld (lead_env),a
.envx:  ld c,a
        ld b,0
        ld hl,env_tab
        add hl,bc
        ld a,(hl)           ; duty 0..3: table offset duty*384
        ld hl,lead_tab
        add hl,de
        or a
        jr z,.d0
        ld bc,384
.dl:    add hl,bc
        dec a
        jr nz,.dl
.d0:    ld a,(hl)
        ld (v0_n),a
        ld bc,128
        add hl,bc
        ld a,(hl)
        ld (v0_tch),a
        add hl,bc
        ld a,(hl)
        ld (v0_tcl),a
        xor a               ; V_TONE
.mode:  ld (v0_mode),a
        cp V_STOP
        ret z
        ld a,(v0_run)
        or a
        ret nz
        jp v0_start

update_bass:
        ld a,(kick_frames)
        or a
        jr z,.nokick
        dec a
        ld (kick_frames),a
        ld e,a
        ld d,0
        ld hl,kick_tab
        add hl,de
        ld a,(bass_note)
        add a,(hl)
        jr .play
.nokick:
        ld a,(bass_on)
        or a
        ld a,V_STOP
        jr z,.mode
        ld a,(bass_note)
.play:  ld e,a
        ld d,0
        ld hl,bass_tab
        add hl,de
        ld a,(hl)
        ld (v1_n),a
        ld bc,128
        add hl,bc
        ld a,(hl)
        ld (v1_tch),a
        add hl,bc
        ld a,(hl)
        ld (v1_tcl),a
        xor a
.mode:  ld (v1_mode),a
        cp V_STOP
        ret z
        ld a,(v1_run)
        or a
        ret nz
        jp v1_start

env_tab:   db 0,0,1,1,1,2,2,2,2,2,3,3,3,3,3,3
kick_tab:  db 5,12,24,36       ; indexed by frames left: the sweep runs 36, 24, 12, 5 semitones up

; ---- state ---------------------------------------------------------------------------------------
v0_next:   db 40
v0_lvl:    db 0
v0_cnt:    db 0
v0_n:      db 1
v0_tch:    db 100
v0_tcl:    db 100
v0_mode:   db V_STOP
v0_run:    db 0
v1_next:   db 4
v1_lvl:    db 0
v1_cnt:    db 0
v1_n:      db 1
v1_tch:    db 20
v1_tcl:    db 20
v1_mode:   db V_STOP
v1_run:    db 0
spk:       db 0
noise_seed: db 0ACh
music_off: db 0
mt_ptr:    dw 0
mt_order:  dw song_order    ; the song order
mt_len:    db SONG_LEN
mt_pos:    db 0
mt_row:    db 0
mt_pats:   db 0             ; patterns played since the start (for timing the scenes)
mt_wait:   db 1
mt_arpctr: db 0
lead_note: db 0
lead_on:   db 0
lead_env:  db 0
lead_arp:  db 0
bass_note: db 0
bass_on:   db 0
kick_frames:  db 0
noise_frames: db 0
