; examples/stress_viewer/hud.asm - BG1 2-row 8x8 Live HUD + OAM cursor highlight
.p816
.include "snes.inc"
.include "thai_ctx.inc"
.include "thai_core.inc"

.export HudInitTiles, HudRender, HudUploadVram, HudUpdateOam
.export hud_row0, hud_row1, oam_buf
.importzp viewer_mode, scroll_line, total_lines, cur_idx, cur_cnt
.importzp cur_tis, cur_wtt, cur_flags, cur_x, cur_y, cur_w

.segment "BSS"
hud_row0:       .res 32         ; 32 ASCII chars for BG1 row 26
hud_row1:       .res 32         ; 32 ASCII chars for BG1 row 27
oam_buf:        .res 544        ; 512 B low + 32 B high OAM

.segment "RODATA"
HudFontTiles:
        .incbin "hud_font_4bpp.bin"
HudFontTiles_End:

; Simple 8x8 4bpp OAM underline/highlight bar tile (color 3 = bright yellow/gold)
OamCursorTile:
        .byte $00,$00, $00,$00, $00,$00, $00,$00, $00,$00, $00,$00, $FF,$FF, $FF,$FF
        .res 16, $00

HexDigits:
        .byte "0123456789ABCDEF"

ModeNames:
        .byte "CELL"
        .byte "WORD"
        .byte "PAGE"

.segment "CODE"

; Upload HUD 4bpp 8x8 font to VRAM $4000 and OAM cursor tile to VRAM $6000 (in forced blank)
HudInitTiles:
        .a8
        .i16
        lda     #$80
        sta     VMAIN
        rep     #$20
        .a16
        lda     #$4000
        sta     VMADDL
        lda     #.loword(HudFontTiles)
        sta     A1T0L
        lda     #(HudFontTiles_End - HudFontTiles)
        sta     DAS0L
        sep     #$20
        .a8
        lda     #$01
        sta     DMAP0
        lda     #$18
        sta     BBAD0
        lda     #.bankbyte(HudFontTiles)
        sta     A1B0
        lda     #$01
        sta     MDMAEN

        ; Upload OAM cursor tile to VRAM $6000 (tile 0 of OBJ)
        rep     #$20
        .a16
        lda     #$6000
        sta     VMADDL
        lda     #.loword(OamCursorTile)
        sta     A1T0L
        lda     #32
        sta     DAS0L
        sep     #$20
        .a8
        lda     #.bankbyte(OamCursorTile)
        sta     A1B0
        lda     #$01
        sta     MDMAEN
        rts

; Format live HUD strings into hud_row0 & hud_row1:
; Row 0: "MODE:CELL U+0E40 $E0 LV   OK    "  (or "RJ! " if CELL_FLAG_INVALID)
; Row 1: "LN:01/12  POS:001/032  L/R:MODE "
HudRender:
        .a8
        .i16
        phb
        lda     #$7E
        pha
        plb

        ; Clear both rows with spaces
        ldx     #31
        lda     #$20
@clr:   sta     hud_row0,x
        sta     hud_row1,x
        dex
        bpl     @clr

        ; Row 0: "MODE:"
        lda     #'M'
        sta     hud_row0+0
        lda     #'O'
        sta     hud_row0+1
        lda     #'D'
        sta     hud_row0+2
        lda     #'E'
        sta     hud_row0+3
        lda     #':'
        sta     hud_row0+4

        ; Mode name (4 chars at +5..+8)
        lda     viewer_mode
        asl     a
        asl     a
        rep     #$20
        .a16
        and     #$00FF
        tax
        sep     #$20
        .a8
        lda     f:ModeNames+0,x
        sta     hud_row0+5
        lda     f:ModeNames+1,x
        sta     hud_row0+6
        lda     f:ModeNames+2,x
        sta     hud_row0+7
        lda     f:ModeNames+3,x
        sta     hud_row0+8

        ; "U+XXXX" at +10..+15
        lda     #'U'
        sta     hud_row0+10
        lda     #'+'
        sta     hud_row0+11
        lda     cur_tis
        jsl     thai_tis620_to_ucs2 ; X = UCS-2
        txa                     ; lo byte in A? Save X in thai_tmp0!
        stx     thai_tmp0
        lda     thai_tmp0+1
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        jsr     PutHexNib
        sta     hud_row0+12
        lda     thai_tmp0+1
        and     #$0F
        jsr     PutHexNib
        sta     hud_row0+13
        lda     thai_tmp0
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        jsr     PutHexNib
        sta     hud_row0+14
        lda     thai_tmp0
        and     #$0F
        jsr     PutHexNib
        sta     hud_row0+15

        ; "$XX" at +17..+19
        lda     #'$'
        sta     hud_row0+17
        lda     cur_tis
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        jsr     PutHexNib
        sta     hud_row0+18
        lda     cur_tis
        and     #$0F
        jsr     PutHexNib
        sta     hud_row0+19

        ; WTT class name (4 chars at +21..+24)
        lda     cur_wtt
        asl     a
        asl     a
        rep     #$20
        .a16
        and     #$00FF
        tax
        sep     #$20
        .a8
        lda     f:WTT_CLASS_NAMES+0,x
        sta     hud_row0+21
        lda     f:WTT_CLASS_NAMES+1,x
        sta     hud_row0+22
        lda     f:WTT_CLASS_NAMES+2,x
        sta     hud_row0+23
        lda     f:WTT_CLASS_NAMES+3,x
        sta     hud_row0+24

        ; WTT status at +26..+31: "WTT:RJ" if CELL_FLAG_INVALID else "WTT:OK"
        lda     #'W'
        sta     hud_row0+26
        lda     #'T'
        sta     hud_row0+27
        lda     #'T'
        sta     hud_row0+28
        lda     #':'
        sta     hud_row0+29
        lda     cur_flags
        and     #CELL_FLAG_INVALID
        bne     @is_rj
        lda     #'O'
        sta     hud_row0+30
        lda     #'K'
        sta     hud_row0+31
        bra     @do_row1
@is_rj: lda     #'R'
        sta     hud_row0+30
        lda     #'J'
        sta     hud_row0+31

@do_row1:
        ; Row 1: "LN:XX/XX  IDX:XX/XX  L/R:MODE"
        lda     #'L'
        sta     hud_row1+0
        lda     #'N'
        sta     hud_row1+1
        lda     #':'
        sta     hud_row1+2
        lda     scroll_line
        inc     a
        ldx     #.loword(hud_row1+3)
        jsr     PutDec2
        lda     #'/'
        sta     hud_row1+5
        lda     total_lines
        ldx     #.loword(hud_row1+6)
        jsr     PutDec2

        lda     #'I'
        sta     hud_row1+10
        lda     #'D'
        sta     hud_row1+11
        lda     #'X'
        sta     hud_row1+12
        lda     #':'
        sta     hud_row1+13
        lda     cur_idx
        inc     a
        ldx     #.loword(hud_row1+14)
        jsr     PutDec2
        lda     #'/'
        sta     hud_row1+16
        lda     cur_cnt
        ldx     #.loword(hud_row1+17)
        jsr     PutDec2

        lda     #'L'
        sta     hud_row1+21
        lda     #'/'
        sta     hud_row1+22
        lda     #'R'
        sta     hud_row1+23
        lda     #':'
        sta     hud_row1+24
        lda     #'M'
        sta     hud_row1+25
        lda     #'O'
        sta     hud_row1+26
        lda     #'D'
        sta     hud_row1+27
        lda     #'E'
        sta     hud_row1+28

        plb
        rts

PutHexNib:
        .a8
        .i16
        rep     #$20
        .a16
        and     #$000F
        tax
        sep     #$20
        .a8
        lda     f:HexDigits,x
        rts

; Write 2-digit decimal (00..99) of A into $7E:X and $7E:X+1
PutDec2:
        .a8
        .i16
        stz     thai_b0         ; tens
@tloop: cmp     #10
        bcc     @tdone
        sec
        sbc     #10
        inc     thai_b0
        bra     @tloop
@tdone: clc
        adc     #'0'
        sta     a:$0001,x
        lda     thai_b0
        clc
        adc     #'0'
        sta     a:$0000,x
        rts

; Upload hud_row0 & hud_row1 to BG1 tilemap VRAM $0400 + (26*32) = $0740
HudUploadVram:
        .a8
        .i16
        phb
        lda     #$00
        pha
        plb
        lda     #$80
        sta     VMAIN
        rep     #$20
        .a16
        lda     #$0400 + (26 * 32)
        sta     VMADDL
        sep     #$20
        .a8
        ldx     #$0000
@u0:    lda     f:hud_row0,x
        sec
        sbc     #$1F
        bcs     :+
        lda     #$01
:       sta     VMDATAL
        lda     #$24            ; priority=1, palette 1 (HUD palette)
        sta     VMDATAH
        inx
        cpx     #32
        bne     @u0

        ldx     #$0000
@u1:    lda     f:hud_row1,x
        sec
        sbc     #$1F
        bcs     :+
        lda     #$01
:       sta     VMDATAL
        lda     #$24
        sta     VMDATAH
        inx
        cpx     #32
        bne     @u1
        plb
        rts

; Build OAM buffer: up to 4 x 8px underline sprites covering [cur_x .. cur_x + cur_w] at cur_y
HudUpdateOam:
        .a8
        .i16
        phb
        lda     #$7E
        pha
        plb
        ; Hide all 128 sprites off-screen (y = $E8)
        ldx     #$0000
        lda     #$E8
@hide:  sta     oam_buf+1,x
        inx
        inx
        inx
        inx
        cpx     #512
        bne     @hide
        ; Clear high OAM table (32 bytes = all 8x8, x_msb=0)
        ldx     #31
        lda     #$00
@hi:    sta     oam_buf+512,x
        dex
        bpl     @hi

        ; Place ceil(cur_w / 8) underline sprites (1..6 sprites) at (cur_x + 8, cur_y + 15)
        lda     cur_w
        bne     :+
        lda     #6
:       sta     thai_b0         ; remaining width
        lda     cur_x
        clc
        adc     #8              ; 8px left margin
        sta     thai_b1         ; sprite x
        lda     cur_y
        clc
        adc     #15             ; underline beneath baseline
        sta     thai_b2         ; sprite y
        ldx     #$0000          ; oam offset
@sp_lp: lda     thai_b1
        sta     oam_buf+0,x
        lda     thai_b2
        sta     oam_buf+1,x
        lda     #$00            ; tile 0 (OamCursorTile)
        sta     oam_buf+2,x
        lda     #$30            ; priority 3, palette 0
        sta     oam_buf+3,x
        inx
        inx
        inx
        inx
        cpx     #32             ; max 8 sprites (64 px)
        bcs     @sp_done
        lda     thai_b0
        cmp     #9
        bcc     @sp_done
        sec
        sbc     #8
        sta     thai_b0
        lda     thai_b1
        clc
        adc     #8
        sta     thai_b1
        bra     @sp_lp

@sp_done:
        ; DMA OAM buffer to OAMDATA ($2104)
        lda     #$00
        pha
        plb
        stz     OAMADDL
        stz     OAMADDH
        lda     #$00
        sta     DMAP0
        lda     #$04
        sta     BBAD0
        rep     #$20
        .a16
        lda     #.loword(oam_buf)
        sta     A1T0L
        lda     #544
        sta     DAS0L
        sep     #$20
        .a8
        lda     #.bankbyte(oam_buf)
        sta     A1B0
        lda     #$01
        sta     MDMAEN
        plb
        rts
