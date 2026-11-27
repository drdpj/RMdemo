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
; The scenes. Each has an init (called once when its song position comes round) and a frame
; routine (called repeatedly from the main loop until the song moves on).
; ---------------------------------------------------------------------------------------------

; ---- memory above the file (see main.asm) -------------------------------------------------------
queue0      equ fx_buf          ; two write queues (row, column, data), used in turn: 1K each
queue1      equ fx_buf + 1024
rot_tabs    equ fx_buf + 2048   ; 4 pages: x*cos(ay), x*sin(ay), x*cos(ax), x*sin(ax)
TCY         equ high(rot_tabs)
TSY         equ TCY + 1
TCX         equ TCY + 2
TSX         equ TCY + 3
parts       equ fx_buf + 3072   ; particles / stars
pts_cur     equ fx_buf + 4352   ; 64 points x 3
pts_tgt     equ fx_buf + 4544
MAX_PLOTS   equ 80             ; a frame's points: with their erasures, about what one frame blank holds

; ---- shared helpers -----------------------------------------------------------------------------
rnd:                        ; 16-bit xorshift; returns A (and HL)
        ld hl,0ACE1h
        ld a,h
        rra
        ld a,l
        rra
        xor h
        ld h,a
        ld a,l
        rra
        ld a,h
        rra
        xor l
        ld l,a
        xor h
        ld h,a
        ld (rnd+1),hl
        ret

; Start a graphics scene: text and scroller up, black palette, show page 0. Then, unless A is
; non-zero (the scene writes the whole of page 0 itself), clear page 0 a few rows a blank, and
; set palette HL. Page 1 is left alone: only the zoomer uses it.
gfx_begin:
        push af
        push hl
        call text_for_gfx
        ld hl,blank_none
        ld (blank_work),hl
        call vsync
        ld hl,pal_black
        call set_palette
        ld a,MODE_MED0
        call hrg_set_mode
        xor a
        ld (front_page),a
        ld (back_page),a
        ld (flip_req),a
        ld hl,q_empty
        ld (q_read),hl
        ld (q_prev),hl
        pop hl
        pop af
        or a
        ret nz
        push hl
        ld e,0
        xor a
        call pace_fill
        call vsync
        pop hl
        jp set_palette

; Text: clear rows 0..19 and put up the info line (row 23). The scroller owns rows 20..22.
text_for_gfx:
        ld c,0
        ld d,20
        call text_clear_rows
        ld c,23
        ld d,24
        call text_clear_rows
        ld hl,info_line
        call text_print
        ld a,(scr_on)
        or a
        ret nz
        call scroll_reset
        ld a,1
        ld (scr_on),a
        ret

info_line:  db 23,4,"LINK 480Z  ",0CCh,"  Z80 4 MHz  ",0CCh,"  HRG 160x96x16  ",0CCh,"  2 CTC voices  ",0CCh,"  any key: CP/M",0
        assert $ - info_line - 3 <= 76

; ---- point drawing: a frame's points go out in the frame blank, after last frame's are erased ----
; Points are drawn on page 0, which is shown throughout: every write happens in a frame blank, so
; nothing tears. The queues alternate: this frame's starts with erasures of last frame's points.
db_begin:
        ld a,(q_sel)
        xor 1
        ld (q_sel),a
        ld iy,queue0
        jr z,.q
        ld iy,queue1
.q:     ld (q_start),iy
        ld hl,(q_prev)      ; last frame's points, as erasures
.c:     ld a,(hl)
        cp 0FFh
        jr z,.e
        ld (iy+0),a
        inc hl
        ld a,(hl)
        ld (iy+1),a
        inc hl
        inc hl
        ld (iy+2),0
        inc iy
        inc iy
        inc iy
        jr .c
.e:     ld (q_draw),iy
        ld a,MAX_PLOTS+1
        ld (plot_left),a
        ret

db_end:                     ; send the queue in the next frame blank(s)
        ld (iy+0),0FFh
        ld hl,(q_draw)
        ld (q_prev),hl
        ld hl,(q_start)
        ld (q_read),hl
        ld hl,(flips)
        inc hl
        ld (flips),hl
        jp present

; Plot one pixel. D = x (0..159), E = y (0..95), A = colour. Adds a queue entry at IY.
; Off-screen points are skipped. Keeps BC, DE, IX.
plot:
        ld l,a
        ld a,e
        cp 96
        ret nc
        ld a,d
        cp 160
        ret nc
        ld a,(plot_left)
        dec a
        ret z               ; queue full
        ld (plot_left),a
        ld a,e
        add a,a
        ld (iy+0),a         ; HRG row (page 0)
        ld a,d
        srl a
        ld (iy+1),a
        ld a,l
        jr nc,.left
        add a,16
.left:  ld l,a
        ld h,high(encl_tab)
        ld a,(hl)
        ld (iy+2),a
        inc iy
        inc iy
        inc iy
        ret

; The same, but the whole byte (2 pixels wide).
plot_fat:
        ld l,a
        ld a,e
        cp 96
        ret nc
        ld a,d
        cp 160
        ret nc
        ld a,(plot_left)
        dec a
        ret z
        ld (plot_left),a
        ld a,e
        add a,a
        ld (iy+0),a
        ld a,d
        srl a
        ld (iy+1),a
        ld a,l
        add a,32
        ld l,a
        ld h,high(encl_tab)
        ld a,(hl)
        ld (iy+2),a
        inc iy
        inc iy
        inc iy
        ret

pal_std:    db 0,1,2,3,4,5,6,7, 0,1,2,3,4,5,6,7

; =============================================================================================
; INTRO: the logo dissolves in on the text screen, then lines are typed out
; =============================================================================================
intro_init:
        xor a
        ld (scr_on),a
        ld (intro_phase),a
        ld a,MODE_OFF
        call hrg_set_mode
        call text_clear
        ld hl,1
        ld (lfsr),hl
        ld hl,intro_type
        ld (type_ptr),hl
        ld a,1
        ld (type_new),a
        ret

intro_frame:
        call wait_frame
        ld a,(intro_phase)
        or a
        jr nz,intro_type_frame
        ld b,90             ; LFSR steps a frame: 4095 cells of a 32 x 128 grid, 24 x 80 of them real
.d:     push bc
        ld hl,(lfsr)
        srl h
        rr l
        jr nc,.n
        ld a,h
        xor 08h
        ld h,a
        ld a,l
        xor 29h
        ld l,a
.n:     ld (lfsr),hl
        ld a,h
        or a
        jr nz,.go
        ld a,l
        dec a
        jr nz,.go
        ld (intro_phase),a  ; back to 1: every cell done (A = 0 here, so set 1 below)
        inc a
        ld (intro_phase),a
.go:    dec hl
        ld a,l
        and 7Fh
        cp 80
        jr nc,.skip
        ld b,a              ; column
        add hl,hl
        ld a,h
        cp 24
        jr nc,.skip
        ld c,a              ; row
        ld l,a
        ld h,0
        add hl,hl
        add hl,hl
        add hl,hl
        add hl,hl
        ld d,h
        ld e,l
        add hl,hl
        add hl,hl
        add hl,de           ; row * 80
        ld e,b
        ld d,0
        add hl,de
        ld de,intro_screen
        add hl,de
        ld a,(hl)
        out (c),a
.skip:  pop bc
        djnz .d
        ret

intro_type_frame:
        ld hl,(type_ptr)
        ld a,(hl)
        cp 0FFh
        ret z
        ld a,(type_new)
        or a
        jr z,.ch
        xor a
        ld (type_new),a
        ld a,(hl)
        inc hl
        ld (type_row),a
        ld a,(hl)
        inc hl
        ld (type_col),a
.ch:    ld a,(type_row)
        ld c,a
        ld a,(type_col)
        ld b,a
        ld a,(hl)
        inc hl
        ld (type_ptr),hl
        or a
        jr nz,.put
        ld a,1
        ld (type_new),a
        ld a,' '
        out (c),a           ; remove the cursor
        ret
.put:   out (c),a
        inc b
        ld a,b
        ld (type_col),a
        ld a,0FFh           ; block cursor
        out (c),a
        ret

; =============================================================================================
; TUNNEL: a precomputed depth/angle image; all the motion is palette cycling
; =============================================================================================
tunnel_init:
        ld a,1
        call gfx_begin
        ld hl,tunnel_img
        ld e,0
        call pace_blit
        xor a               ; get the zoomer ready in the background (see zoom_prep)
        ld (zp_tex),a
        ld a,1
        ld (zp_row),a
        ld hl,zoom_prep_blank
        ld (blank_work),hl
        xor a
        ld (scene_t),a
        ret

tunnel_frame:
        call zoom_prep_tex
        ; target speeds for this bar (depth, angle; 8.8 phases a frame), a different script each pattern
        ld a,(mt_pos)
        and 1
        add a,a
        add a,a
        ld c,a
        ld a,(mt_row)
        rrca
        rrca
        rrca
        rrca
        and 3
        add a,c
        add a,a
        add a,a             ; * 4 bytes
        ld e,a
        ld d,0
        ld ix,tun_script
        add ix,de
        ld hl,(tun_vz)
        ld e,(ix+0)
        ld d,(ix+1)
        call ease
        ld a,(kick_frames)  ; a shove forward on every kick
        cp 4
        jr c,.nk
        ld de,0C0h
        add hl,de
.nk:    ld (tun_vz),hl
        ld hl,(tun_va)
        ld e,(ix+2)
        ld d,(ix+3)
        call ease
        ld (tun_va),hl
        ld hl,(tun_z)
        ld de,(tun_vz)
        add hl,de
        ld (tun_z),hl
        ld hl,(tun_a)
        ld de,(tun_va)
        add hl,de
        ld (tun_a),hl
        ; colour pair for this bar (flash on the kick)
        ld a,(mt_row)
        and 30h
        rrca
        rrca
        rrca                ; bar * 2
        ld e,a
        ld d,0
        ld hl,tun_cols
        add hl,de
        ld a,(kick_frames)
        cp 3
        jr c,.nf
        ld hl,tun_flash
.nf:    ld a,(tun_z+1)
        ld c,a              ; depth phase offset
        ld a,(tun_a+1)
        ld b,a              ; angle phase offset
        ld ix,palbuf
        ld e,0              ; index: angle phase << 2 | depth phase
.l:     ld a,e
        add a,c
        and 2               ; ((depth phase + tz) >> 1) & 1, in bit 1
        ld d,a
        ld a,e
        rrca
        rrca
        add a,b
        and 2
        xor d
        rrca                ; checker 0/1
        push hl
        add a,l
        ld l,a
        jr nc,.c
        inc h
.c:     ld a,(hl)
        pop hl
        ld (ix+0),a
        inc ix
        inc e
        ld a,e
        cp 16
        jr nz,.l
        ld hl,palbuf
        ld (pal_req),hl
        jp present

ease:                       ; HL += (DE - HL) / 8, signed
        push hl
        ex de,hl
        pop de
        push de
        or a
        sbc hl,de           ; target - current
        sra h
        rr l
        sra h
        rr l
        sra h
        rr l
        pop de
        add hl,de
        ret

; per bar: depth speed, angle speed (8.8 phases a frame; negative = backwards / the other way)
tun_script:
        dw 100h,0,     100h,60h,    180h,0C0h,   80h,-80h
        dw -0C0h,40h,  200h,0,      100h,-0C0h,  300h,100h
; colour pairs, one per bar (0 black 1 blue 2 red 3 magenta 4 green 5 cyan 6 yellow 7 white)
tun_cols:   db 1,7, 2,6, 1,5, 3,7
tun_flash:  db 6,7

; =============================================================================================
; ZOOM: a texture scaled and panned in real time into the back page, with a sine wobble
; =============================================================================================
ZW      equ 56              ; window width in bytes (2 pixels each)
ZH      equ 48              ; window height in rows
ZX0     equ 12
ZY0     equ 24
ZB      equ 8               ; at most this many rows per frame blank. A row is only started while the
                            ; blank lasts; the last may run on into the black above the zoom window.

zoom_init:
        ld a,1
        call gfx_begin      ; (pal_black stays until page 1 is up)
.tex:   ld a,(zp_tex)       ; finish whatever the tunnel didn't get done
        cp 32
        jr nc,.td
        call zoom_prep_tex
        jr .tex
.td:    ld a,(zp_row)
        or a
        jr z,.pd
        ld e,1
        xor a
        call pace_fill
        call vsync
        call hrg_open
        ld e,1
        call zoom_frame_border
        call hrg_close
        xor a
        ld (zp_row),a
.pd:    call vsync          ; show the ready page 1 at once
        ld a,MODE_MED1
        call hrg_set_mode
        ld a,1
        ld (front_page),a
        ld hl,pal_std
        call set_palette
        ld e,0              ; clear the tunnel off page 0 in the blanks, then its border
        xor a
        call pace_fill
        call vsync
        call hrg_open
        ld e,0
        call zoom_frame_border
        jp hrg_close

; Background preparation during the tunnel: the texture a row a frame, page 1 in the blanks.
zoom_prep_tex:
        ld a,(zp_tex)
        cp 32
        ret nc
        inc a
        ld (zp_tex),a
        dec a
        ld l,a              ; row: tex_tile + row*64 -> texture + row*256, 4 times
        ld h,0
        add hl,hl
        add hl,hl
        add hl,hl
        add hl,hl
        add hl,hl
        add hl,hl
        ld de,tex_tile
        add hl,de
        ld d,a
        ld a,d
        add a,high(texture)
        ld d,a
        ld e,0
        ld b,4
.c:     push bc
        push hl
        ld bc,64
        ldir
        pop hl
        pop bc
        djnz .c
        ret

zoom_prep_blank:            ; clear page 1 a row at a time while the blank lasts; then its border
        ld a,(zp_row)
        or a
        ret z
        call hrg_open
.l:     in a,(STATUS)
        and 2
        jr z,.x
        ld a,(zp_row)
        cp 193
        jr nc,.done
        out (HRG_Y),a
        add a,2
        ld (zp_row),a
        ld e,0
        ld c,HRG_DAT
        call row_fill
        jr .l
.done:  ld e,1
        call zoom_frame_border
        xor a
        ld (zp_row),a
.x:     jp hrg_close

zoom_frame_border:          ; E = page: lines above and below the window, in magenta
        ld a,2*(ZY0-2)
        or e
        out (HRG_Y),a
        ld d,ZX0-1
        call .line
        ld a,2*(ZY0+ZH+1)
        or e
        out (HRG_Y),a
        ld d,ZX0-1
.line:  ld b,ZW+2
.l:     ld a,d
        out (HRG_X),a
        ld a,3Fh            ; colour 3 in both pixels
        out (HRG_DAT),a
        inc d
        djnz .l
        ret

zoom_frame:
        ld a,(front_page)
        xor 1
        ld (back_page),a
        ld a,(frame)
        ld (zt),a
        ; s = 0.25 + 2 * usin(t) / 256 texels per byte (8.8)
        ld e,a
        ld d,high(usin_tab)
        ld a,(de)
        ld l,a
        ld h,0
        add hl,hl
        ld de,96
        add hl,de
        ld a,(kick_frames)  ; a punch on every kick drum
        cp 2
        jr c,.nk
        ld de,-40
        add hl,de
.nk:    ld (zs),hl
        ; u start = centre of the first logo, swaying +-8 texels, - 32 * s
        ld a,(zt)
        srl a
        ld e,a
        ld d,high(sin_tab)
        ld a,(de)
        ld l,a
        add a,a
        sbc a,a
        ld h,a
        add hl,hl
        add hl,hl
        add hl,hl
        add hl,hl
        ld de,32*256
        add hl,de
        ex de,hl
        ld hl,(zs)
        add hl,hl
        add hl,hl
        push hl             ; 4 s
        add hl,hl
        add hl,hl
        add hl,hl           ; 32 s
        pop bc
        or a
        sbc hl,bc           ; 28 s = ZW/2 s
        ex de,hl
        or a
        sbc hl,de
        ; patch the row routine's 'ld l,n'
        ld ix,zoom_row+ZU_OFS
        ld de,(zs)
        ld b,ZW
.pu:    ld (ix+0),h
        add hl,de
        push de
        ld de,9
        add ix,de
        pop de
        djnz .pu
        ; v start = 16 + 8 sin(t) - 36 * s (8.8)
        ld a,(zt)
        add a,a
        add a,a
        ld e,a
        ld d,high(sin_tab)
        ld a,(de)
        sra a
        sra a
        sra a
        sra a
        sra a
        sra a               ; -2..1
        add a,15
        ld h,a
        ld l,80h
        ld de,(zs)
        ld b,ZH/2
.vs:    or a
        sbc hl,de
        djnz .vs
        ld (zv),hl
        ld hl,(zs)          ; ripple table: W[v] = v * (s / 64) / 128, about the same on screen at any zoom
        add hl,hl
        add hl,hl
        ld a,h              ; s / 64 (1..9)
        ld b,high(wob_tab)
        call mktab
        ld a,ZY0*2
        ld (zrow),a
        call vsync
        call hrg_open
        ld a,ZB
        ld (zbud),a
        ld b,ZH
.row:   push bc
        ld a,(zbud)
        or a
        jr z,.wait
        in a,(STATUS)       ; only start a row while the frame blank lasts
        and 2
        jr nz,.go
.wait:  call hrg_close      ; this blank is used up: move the scroller on, wait for the next
        call scroll_frame
        call vsync
        call hrg_open
        ld a,ZB
        ld (zbud),a
.go:    ld hl,zbud
        dec (hl)
        ld a,(zrow)
        ld c,a
        ld a,(back_page)
        or c
        out (HRG_Y),a
        ; ripple: texture row = v + W[sin(row * 4 + t * 4)]
        ld a,c
        add a,a
        ld c,a
        ld a,(zt)
        add a,a
        add a,a
        add a,c
        ld e,a
        ld d,high(sin_tab)
        ld a,(de)
        ld l,a
        ld h,high(wob_tab)
        ld c,(hl)
        ld hl,(zv)
        ld a,h
        add a,c
        and 31
        add a,high(texture)
        ld h,a
        call zoom_row
        ld hl,(zv)
        ld de,(zs)
        add hl,de
        ld (zv),hl
        ld hl,zrow
        inc (hl)
        inc (hl)
        pop bc
        dec b
        jp nz,.row
        call hrg_close
        ld a,(back_page)    ; show the new page from the next frame blank
        ld (front_page),a
        or a
        ld a,MODE_MED0
        jr z,.p
        ld a,MODE_MED1
.p:     ld (flip_req),a
        ld hl,(flips)
        inc hl
        ld (flips),hl
        jp present

ZU_OFS  equ 5               ; the 'ld l,n' immediate in each 9-byte block of zoom_row
zoom_row:                   ; H = texture row page; the 'ld l,n' immediates are patched every frame
        rept ZW, col
        ld a,ZX0+col
        out (HRG_X),a
        ld l,0
        ld a,(hl)
        out (HRG_DAT),a
        endr
        ret
        assert $ - zoom_row == 9 * ZW + 1

; =============================================================================================
; STARS: warp-speed starfield, stars accelerate out from the centre
; =============================================================================================
NSTARS  equ 64

stars_init:
        ld hl,pal_std
        xor a
        call gfx_begin
        call star_focus
        ld ix,parts
        ld b,NSTARS
.l:     push bc
        call star_spawn
        ld b,8              ; spread them out: a random number of moves already made
        call rnd
        and 31
        jr z,.s
        ld b,a
.adv:   push bc
        call star_move
        pop bc
        djnz .adv
.s:     ld de,10
        add ix,de
        call scroll_frame   ; this takes a few frames: keep the scroller going
        pop bc
        djnz .l
        ret

; The warp's focal point wanders on a Lissajous path: x = 80 +- 40, y = 48 +- 22.
star_focus:
        ld hl,(frame)
        srl h
        rr l
        ld a,l              ; t / 2
        ld e,a
        ld d,high(sin_tab)
        ld a,(de)
        sra a
        ld c,a
        sra a
        sra a
        add a,c             ; 5/8 of 127 / 2: +-40
        add a,80
        ld (star_cx),a
        ld a,e
        add a,e
        add a,e             ; 3t / 2
        ld e,a
        ld a,(de)
        sra a
        sra a
        ld c,a
        sra a
        sra a
        sra a
        add a,c             ; +-22
        add a,48
        ld (star_cy),a
        ret

star_spawn:                 ; IX -> star: x, y (8.8, screen pixels), dx, dy, age
        call rnd
        ld e,a              ; angle
        ld d,high(sin_tab)
        ld a,(de)
        ld (ix+6),a
        add a,a
        sbc a,a
        ld (ix+7),a         ; dy = sin (8.8: up to 1/2 pixel a frame)
        ld a,e
        add a,64
        ld e,a
        ld a,(de)
        ld (ix+4),a
        add a,a
        sbc a,a
        ld (ix+5),a         ; dx = cos
        ld (ix+0),80h
        ld a,(star_cx)
        ld (ix+1),a
        ld (ix+2),80h
        ld a,(star_cy)
        ld (ix+3),a
        ld (ix+8),0
        call rnd            ; a few start slower
        and 3
        ret z
.sh:    sra (ix+5)
        rr (ix+4)
        sra (ix+7)
        rr (ix+6)
        dec a
        jr nz,.sh
        ret

star_move:                  ; x += dx, dx += dx/16 (same for y); respawn off screen
        ld l,(ix+0)
        ld h,(ix+1)
        ld e,(ix+4)
        ld d,(ix+5)
        add hl,de
        ld (ix+0),l
        ld (ix+1),h
        ld a,h
        cp 160
        jp nc,star_spawn
        inc (ix+8)          ; age
        jr nz,.age
        dec (ix+8)
.age:
        ld l,e
        ld h,d
        sra h
        rr l
        sra h
        rr l
        sra h
        rr l
        sra h
        rr l
        add hl,de
        ld (ix+4),l
        ld (ix+5),h
        ld l,(ix+2)
        ld h,(ix+3)
        ld e,(ix+6)
        ld d,(ix+7)
        add hl,de
        ld (ix+2),l
        ld (ix+3),h
        ld a,h
        cp 96
        jp nc,star_spawn
        ld l,e
        ld h,d
        sra h
        rr l
        sra h
        rr l
        sra h
        rr l
        sra h
        rr l
        add hl,de
        ld (ix+6),l
        ld (ix+7),h
        ret

stars_frame:
        call db_begin
        call star_focus
        ld ix,parts
        ld b,NSTARS
.l:     push bc
        call star_move
        ; colour by age: stars speed up as they go, so older = nearer = brighter
        ld a,(ix+8)
        ld c,1              ; blue
        cp 14
        jr c,.col
        ld c,5              ; cyan
        cp 26
        jr c,.col
        ld c,7              ; white
.col:   ld d,(ix+1)
        ld e,(ix+3)
        ld a,c
        cp 7
        jr z,.fat
        call plot
        jr .nx
.fat:   call plot_fat
.nx:
        ld de,10
        add ix,de
        pop bc
        djnz .l
        jp db_end

; =============================================================================================
; FOUNTAIN: particles thrown up from a moving nozzle, falling under gravity, bouncing, cooling
; =============================================================================================
NFOUNT  equ 36
GRAV    equ 10              ; 8.8 pixels a frame per frame

fount_init:
        ld hl,pal_std
        xor a
        call gfx_begin
        ld ix,parts
        ld b,NFOUNT
.l:     ld (ix+8),1         ; all spawn on the first frame: a burst
        ld (ix+1),80
        ld (ix+3),95
        xor a
        ld (ix+4),a
        ld (ix+5),a
        ld (ix+6),a
        ld (ix+7),a
        ld de,10
        add ix,de
        djnz .l
        ret

fount_frame:
        call db_begin
        ld a,(frame)        ; nozzle x = 80 + 40 sin(t)
        add a,a
        ld e,a
        ld d,high(sin_tab)
        ld a,(de)
        sra a
        sra a
        ld c,a
        sra a
        add a,c             ; 3/8 amplitude: +-47
        add a,80
        ld (nozzle),a
        ld ix,parts
        ld b,NFOUNT
.l:     push bc
        dec (ix+8)
        jr nz,.alive
        ; respawn at the nozzle
        call rnd
        and 63
        add a,70
        ld (ix+8),a         ; life
        ld a,(nozzle)
        ld (ix+1),a
        ld (ix+0),80h
        ld (ix+3),94
        ld (ix+2),0
        call rnd            ; vx = -0.75 .. +0.75
        ld e,a
        add a,a
        sbc a,a
        ld d,a
        ld l,e
        ld h,d
        sra h
        rr l
        add hl,de
        ld (ix+4),l
        ld (ix+5),h
        call rnd            ; vy = -(1.6 .. 2.6)
        ld l,a
        ld h,1
        ld de,150
        add hl,de
        ex de,hl
        ld hl,0
        or a
        sbc hl,de
        ld (ix+6),l
        ld (ix+7),h
.alive: ; vy += g
        ld l,(ix+6)
        ld h,(ix+7)
        ld de,GRAV
        add hl,de
        ld (ix+6),l
        ld (ix+7),h
        ex de,hl            ; DE = vy
        ld l,(ix+2)
        ld h,(ix+3)
        add hl,de
        ld a,h
        cp 95
        jr c,.ny
        cp 200
        jr nc,.ny           ; (above the top: leave it)
        ; bounce: y = 95, vy = -vy / 2
        ld hl,95*256
        ld a,(ix+6)
        ld e,a
        ld a,(ix+7)
        ld d,a
        sra d
        rr e
        ld a,e
        cpl
        ld e,a
        ld a,d
        cpl
        ld d,a
        inc de
        ld (ix+6),e
        ld (ix+7),d
.ny:    ld (ix+2),l
        ld (ix+3),h
        ; x += vx
        ld l,(ix+0)
        ld h,(ix+1)
        ld e,(ix+4)
        ld d,(ix+5)
        add hl,de
        ld (ix+0),l
        ld (ix+1),h
        ld a,h
        cp 160
        jr c,.nx
        ld (ix+8),1         ; gone off the side: respawn next frame
.nx:    ; colour by life
        ld a,(ix+8)
        ld c,7
        cp 110
        jr nc,.c
        ld c,6
        cp 85
        jr nc,.c
        ld c,2
        cp 50
        jr nc,.c
        ld c,3
        cp 25
        jr nc,.c
        ld c,1
.c:     ld d,(ix+1)
        ld e,(ix+3)
        ld a,c
        push de
        call plot_fat
        pop de
        inc e
        ld a,c
        call plot_fat
        ld de,10
        add ix,de
        pop bc
        dec b
        jp nz,.l
        jp db_end

; =============================================================================================
; DOTS: a 64-point 3D object rotating on two axes, morphing between shapes
; =============================================================================================
dots_init:
        ld hl,pal_std
        xor a
        call gfx_begin
        ld hl,shapes
        ld de,pts_cur
        ld bc,NPTS*3
        ldir
        ld hl,shapes+NPTS*3
        ld de,pts_tgt
        ld bc,NPTS*3
        ldir
        ld a,1
        ld (shape_no),a
        ld hl,(frame)
        ld (shape_time),hl
        ret

; Build the table at page B: T[v] = (v * A) / 128 for v = -128..127 (index v & 255)
mktab:
        ld e,a
        neg
        ld h,a
        ld l,0              ; HL = -128 * 2f = -256 f
        ld a,e
        add a,a
        sbc a,a
        ld d,a
        sla e
        rl d                ; DE = 2f
        ld c,80h
        rept 256
        ld a,h
        ld (bc),a
        add hl,de
        inc c
        endr
        ret

dots_frame:
        call db_begin
        ; next shape every 5 seconds
        ld hl,(frame)
        ld de,(shape_time)
        or a
        sbc hl,de
        ld de,250
        or a
        sbc hl,de
        jr c,.nomorph
        ld hl,(frame)
        ld (shape_time),hl
        ld a,(shape_no)
        inc a
        and 3
        ld (shape_no),a
        ld l,a
        ld h,0
        ld e,l
        ld d,h
        add hl,hl
        add hl,de           ; *3
        ld e,l
        ld d,h
        add hl,hl
        add hl,hl
        add hl,hl
        add hl,hl
        add hl,hl
        add hl,hl           ; *192
        ld de,shapes
        add hl,de
        ld de,pts_tgt
        ld bc,NPTS*3
        ldir
.nomorph:
        ; morph: move every coordinate 2 steps towards its target
        ld hl,pts_cur
        ld de,pts_tgt
        ld b,NPTS*3
.m:     ld a,(de)
        xor 80h
        ld c,a
        ld a,(hl)
        xor 80h
        cp c
        jr z,.mn
        jr c,.up
        dec (hl)
        dec a
        cp c
        jr z,.mn
        dec (hl)
        jr .mn
.up:    inc (hl)
        inc a
        cp c
        jr z,.mn
        inc (hl)
.mn:    inc hl
        inc de
        djnz .m
        ; rotation factor tables
        ld a,(frame)
        add a,a
        ld (rot_ay),a
        ld a,(frame)
        ld c,a
        srl a
        add a,c             ; ax = 1.5 t
        ld (rot_ax),a
        ld a,(rot_ay)
        add a,64
        ld e,a
        ld d,high(sin_tab)
        ld a,(de)
        ld (mk_f),a
        ld b,TCY
        call mktab
        ld a,(rot_ay)
        ld e,a
        ld d,high(sin_tab)
        ld a,(de)
        ld (mk_f),a
        ld b,TSY
        call mktab
        ld a,(rot_ax)
        add a,64
        ld e,a
        ld d,high(sin_tab)
        ld a,(de)
        ld (mk_f),a
        ld b,TCX
        call mktab
        ld a,(rot_ax)
        ld e,a
        ld d,high(sin_tab)
        ld a,(de)
        ld (mk_f),a
        ld b,TSX
        call mktab
        ; transform and plot
        ld ix,pts_cur
        ld b,NPTS
.p:     push bc
        ld c,(ix+0)         ; x
        ld e,(ix+2)         ; z
        ld h,TCY
        ld l,c
        ld a,(hl)           ; x cy
        inc h
        ld l,e
        sub (hl)            ; - z sy
        ld b,a              ; x1
        ld l,c
        ld a,(hl)           ; x sy
        dec h
        ld l,e
        add a,(hl)          ; + z cy
        ld e,a              ; z1
        ld c,(ix+1)         ; y
        ld h,TCX
        ld l,c
        ld a,(hl)           ; y cx
        inc h
        ld l,e
        sub (hl)            ; - z1 sx
        ld d,a              ; y1
        ld l,c
        ld a,(hl)           ; y sx
        dec h
        ld l,e
        add a,(hl)          ; + z1 cx = z2
        xor 80h
        rlca
        rlca
        rlca
        and 07h             ; depth band 0 (near) .. 7 (far)
        ld c,a
        add a,high(projq)
        ld h,a
        ld l,b
        ld a,(hl)
        add a,80
        ld b,a              ; screen x
        ld l,d
        ld a,(hl)
        add a,48
        ld e,a              ; screen y
        ld d,b
        ld b,0
        ld hl,depth_col
        add hl,bc
        ld a,(hl)
        call plot
        ld de,3
        add ix,de
        pop bc
        djnz .p
        jp db_end

; =============================================================================================
; PLASMA: a colour-cycled interference pattern with the credits on top
; =============================================================================================
plasma_init:
        ld a,1
        call gfx_begin
        ld hl,plasma_img
        ld e,0
        call pace_blit
        ld hl,credits
.l:     ld a,(hl)
        cp 0FFh
        jr z,.d
        call text_print
        jr .l
.d:     xor a
        ld (scene_t),a
        ret

plasma_frame:
        call present
        ld a,(frame)
        and 1
        ret nz
        ld hl,scene_t
        inc (hl)
        ld c,(hl)
        ld ix,palbuf
        ld b,16
        ld d,0
        ld (ix+0),d         ; index 0: the black panel behind the credits
        inc ix
        dec b
.l:     ld a,c
        and 15
        ld e,a
        ld hl,plasma_grad
        add hl,de
        ld a,(hl)
        ld (ix+0),a
        inc ix
        inc c
        djnz .l
        ld hl,palbuf
        ld (pal_req),hl
        ret

plasma_grad: db 0,1,1,3,2,2,6,6,7,7,5,5,4,1,1,0

credits:
        db 3,26,"   THANKS FOR WATCHING   ",0
        db 6,22,"CODE, MUSIC AND PIXELS: CLAUDE",0
        db 8,28,"ASSEMBLED WITH SJASMPLUS",0
        db 10,19,"TESTED IN MAME, MEANT FOR THE REAL THING",0
        db 13,19,"GREETZ TO BITSHIFTERS, STARDOT AND JAUT-76",0
        db 15,22,"AND TO EVERY 480Z STILL SWITCHED ON",0
        db 0FFh

; ---- scene variables --------------------------------------------------------------------------
front_page: db 0
back_page:  db 1
q_sel:      db 0
q_start:    dw 0
q_draw:     dw 0
q_prev:     dw q_empty
plot_left:  db 255
scene_t:    db 0
palbuf:     ds 16
intro_phase: db 0
lfsr:       dw 1
type_ptr:   dw 0
type_new:   db 1
type_row:   db 0
type_col:   db 0
zt:         db 0
zs:         dw 0
zv:         dw 0
zrow:       db 0
zbud:       db 0
zp_tex:     db 0                ; texture rows built (32 = done)
zp_row:     db 0                ; next page-1 row to clear (odd HRG rows), 0 = done
tun_z:      dw 0
tun_a:      dw 0
tun_vz:     dw 0
tun_va:     dw 0
star_cx:    db 80
star_cy:    db 48
nozzle:     db 80
shape_no:   db 0
shape_time: dw 0
rot_ax:     db 0
rot_ay:     db 0
mk_f:       db 0

; ---- the scroller's message (upper case; the font has A-Z 0-9 and . , ! ? - ' : / + ( ) * = &) ----
scroll_text:
        db "     HELLO 480Z OWNERS!   THIS IS A DEMO FOR THE RESEARCH MACHINES LINK 480Z WITH THE "
        db "HIGH RESOLUTION GRAPHICS BOARD ...   EVERYTHING YOU SEE IS PUSHED THROUGH FOUR I/O PORTS "
        db "BY A 4 MHZ Z80, AND THE MUSIC IS TWO PULSE VOICES MADE BY THE CTC TIMERS INTERRUPTING "
        db "THE DRAWING A FEW THOUSAND TIMES A SECOND ...   THIS SCROLLER IS MADE OF TELETEXT-STYLE "
        db "BLOCK CHARACTERS, 2 X 3 PIXELS EACH, AND MOVES ON 50 TIMES A SECOND ...   "
        db "THE HRG BOARD ONLY LETS THE CPU IN WHILE THE PICTURE IS BLANKED, SO EVERY PIXEL IN THIS DEMO "
        db "IS WRITTEN IN THE GAP BETWEEN FRAMES - ABOUT 400 BYTES A FRAME ...   "
        db "GREETZ GO OUT TO ...  BITSHIFTERS  ...  STARDOT  ...  JAUT-76  ...  "
        db "AND EVERYONE KEEPING THESE MACHINES ALIVE ...   "
        db "PRESS ANY KEY AT ANY TIME TO GO BACK TO CP/M ...          ",0
