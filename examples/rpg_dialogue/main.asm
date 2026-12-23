; examples/rpg_dialogue/main.asm - 32 KiB LoROM, 4bpp BG1/BG2 RPG Dialogue Box (0 B DAWG)
.p816
.include "snes.inc"
.include "thai_ctx.inc"
.include "thai_core.inc"
.include "thai_vwf.inc"
.include "thai_brk.inc"

BOX_W_TILES     = 28            ; 224 px
BOX_H_LINES     = 3             ; 3 Thai lines = 9 tile rows = 72 px
BOX_BYTES       = BOX_W_TILES * (BOX_H_LINES * 3) * 32  ; 8,064 B
HALF_BYTES      = BOX_BYTES / 2 ; 4,032 B (2 VBlanks DMA, well under 6,123 B/VBlank!)

.segment "ZEROPAGE"
nmi_flag:       .res 1
dma_state:      .res 1          ; 0=idle, 1=upload half 1, 2=upload half 2
joy_cur:        .res 2
joy_prev:       .res 2
joy_trig:       .res 2
theme_id:       .res 1          ; 0=Royal Blue, 1=Emerald
pal_dirty:      .res 1
page_eof:       .res 1

.segment "BSS"
ctx:            .res 64
canvas4bpp:     .res BOX_BYTES  ; 8,064 B caller-supplied 4bpp WRAM tile buffer

.segment "RODATA"
FontBin:
        .incbin "thai_pixel_retro_vwf.bin"
ScriptBin:
        .incbin "rpg_script.bin"
ScriptBin_End:

; 4bpp palette themes (16 colors each = 32 B)
; Index 0=backdrop, 1=box blue/emerald fill, 2=drop shadow, 3=border dark,
;       4=border mid, 5=border gold, 6=backdrop star, 15=crisp white fg
PalTheme0: ; Classic SNES Royal Blue RPG
        .word $1842, $48A2, $2041, $1421, $39CE, $033F, $2CE8, $0000
        .word $0000, $0000, $0000, $0000, $0000, $6318, $039F, $7FFF
PalTheme1: ; Classic Forest Emerald RPG
        .word $0C41, $1583, $08A1, $0461, $39CE, $033F, $19C4, $0000
        .word $0000, $0000, $0000, $0000, $0000, $6318, $039F, $7FFF

; 4bpp BG2 tiles (10 tiles x 32 B = 320 B):
;   Tile 0: transparent/backdrop (color 0)
;   Tile 1: solid box fill (color 1)
;   Tile 2: subtle star backdrop tile (color 0 + 1 pixel color 6)
;   Tile 3: top border (color 5 gold line + color 1 below)
;   Tile 4: bottom border (color 1 above + color 5 gold line)
;   Tile 5: left border (color 5 gold line on left + color 1 right)
;   Tile 6: right border (color 1 left + color 5 gold line on right)
;   Tile 7: top-left corner
;   Tile 8: top-right corner
;   Tile 9: bottom-left corner
;   Tile 10: bottom-right corner
Bg2Tiles:
        ; Tile 0: empty (color 0)
        .res 32, $00
        ; Tile 1: solid color 1 (bp0=$FF, bp1=0, bp2=0, bp3=0)
        .byte $FF,$00, $FF,$00, $FF,$00, $FF,$00, $FF,$00, $FF,$00, $FF,$00, $FF,$00
        .res 16, $00
        ; Tile 2: star dot at (3,3) color 6 (bp1=1, bp2=1)
        .byte $00,$00, $00,$00, $00,$00, $00,$10, $00,$00, $00,$00, $00,$00, $00,$00
        .byte $00,$00, $00,$00, $00,$00, $10,$00, $00,$00, $00,$00, $00,$00, $00,$00
        ; Tile 3: top border (rows 2..3 = color 5 [bp0=1,bp2=1], rows 4..7 = color 1 [bp0=1])
        .byte $00,$00, $00,$00, $FF,$00, $FF,$00, $FF,$00, $FF,$00, $FF,$00, $FF,$00
        .byte $00,$00, $00,$00, $FF,$00, $FF,$00, $00,$00, $00,$00, $00,$00, $00,$00
        ; Tile 4: bottom border (rows 0..3 = color 1, rows 4..5 = color 5)
        .byte $FF,$00, $FF,$00, $FF,$00, $FF,$00, $FF,$00, $FF,$00, $00,$00, $00,$00
        .byte $00,$00, $00,$00, $00,$00, $00,$00, $FF,$00, $FF,$00, $00,$00, $00,$00
        ; Tile 5: left border (cols 2..3 = color 5 [$30], cols 4..7 = color 1 [$0F])
        .byte $3F,$00, $3F,$00, $3F,$00, $3F,$00, $3F,$00, $3F,$00, $3F,$00, $3F,$00
        .byte $30,$00, $30,$00, $30,$00, $30,$00, $30,$00, $30,$00, $30,$00, $30,$00
        ; Tile 6: right border (cols 0..3 = color 1 [$F0], cols 4..5 = color 5 [$0C])
        .byte $FC,$00, $FC,$00, $FC,$00, $FC,$00, $FC,$00, $FC,$00, $FC,$00, $FC,$00
        .byte $0C,$00, $0C,$00, $0C,$00, $0C,$00, $0C,$00, $0C,$00, $0C,$00, $0C,$00
        ; Tile 7: top-left corner
        .byte $00,$00, $00,$00, $3F,$00, $3F,$00, $3F,$00, $3F,$00, $3F,$00, $3F,$00
        .byte $00,$00, $00,$00, $3F,$00, $3F,$00, $30,$00, $30,$00, $30,$00, $30,$00
        ; Tile 8: top-right corner
        .byte $00,$00, $00,$00, $FC,$00, $FC,$00, $FC,$00, $FC,$00, $FC,$00, $FC,$00
        .byte $00,$00, $00,$00, $FC,$00, $FC,$00, $0C,$00, $0C,$00, $0C,$00, $0C,$00
        ; Tile 9: bottom-left corner
        .byte $3F,$00, $3F,$00, $3F,$00, $3F,$00, $3F,$00, $3F,$00, $00,$00, $00,$00
        .byte $30,$00, $30,$00, $30,$00, $30,$00, $3F,$00, $3F,$00, $00,$00, $00,$00
        ; Tile 10: bottom-right corner
        .byte $FC,$00, $FC,$00, $FC,$00, $FC,$00, $FC,$00, $FC,$00, $00,$00, $00,$00
        .byte $0C,$00, $0C,$00, $0C,$00, $0C,$00, $FC,$00, $FC,$00, $00,$00, $00,$00
Bg2Tiles_End:

.segment "SNESHEADER"
        .byte "LIBTHAI RPG 4BPP DEMO" ; 21 B
        .byte $20                     ; LoROM ($20)
        .byte $00                     ; ROM only
        .byte $05                     ; 32 KiB (1024 << 5 = 32768)
        .byte $00                     ; 0 SRAM
        .byte $01                     ; NTSC
        .byte $33                     ; Dev ID
        .byte $00                     ; Version
        .word $0000, $FFFF            ; Checksum fixed by fix_snes_checksum.py
        .word $0000, $0000, IrqStub, IrqStub, IrqStub, NmiHandler, Reset, IrqStub
        .word $0000, $0000, IrqStub, IrqStub, IrqStub, IrqStub, Reset, IrqStub

.segment "CODE"
Reset:
        sei
        clc
        xce
        rep     #$38
        .a16
        .i16
        ldx     #$1FFF
        txs
        lda     #$0000
        tcd
        sep     #$20
        .a8
        lda     #$00
        pha
        plb

        ; Forced blank + clean PPU init
        lda     #$8F
        sta     INIDISP
        stz     NMITIMEN
        stz     HDMAEN
        stz     MDMAEN
        stz     OBSEL
        stz     MOSAIC
        lda     #$01            ; Mode 1 (BG1 4bpp, BG2 4bpp)
        sta     BGMODE
        lda     #$00            ; BG1 tilemap @ VRAM $0000
        sta     BG1SC
        lda     #$04            ; BG2 tilemap @ VRAM $0400
        sta     BG2SC
        stz     BG3SC
        stz     BG4SC
        lda     #$41            ; BG1 tiles @ $1000, BG2 tiles @ $4000
        sta     BG12NBA
        stz     BG34NBA
        stz     BG1HOFS
        stz     BG1HOFS
        lda     #$FF
        sta     BG1VOFS
        stz     BG1VOFS
        stz     BG2HOFS
        stz     BG2HOFS
        lda     #$FF
        sta     BG2VOFS
        stz     BG2VOFS
        stz     $2123
        stz     $2124
        stz     $2125
        stz     $212E
        stz     $212F
        lda     #$30
        sta     CGWSEL
        stz     CGADSUB
        lda     #$E0
        sta     COLDATA
        stz     SETINI
        stz     MEMSEL
        lda     #$03            ; Enable BG1 + BG2
        sta     TM
        stz     TS

        ; Clear VRAM ($0000..$5FFF)
        lda     #$80
        sta     VMAIN
        stz     VMADDL
        stz     VMADDH
        ldx     #$6000
@vclr:  stz     VMDATAL
        stz     VMDATAH
        dex
        bne     @vclr

        ; Upload BG2 4bpp frame tiles to VRAM $4000
        rep     #$20
        .a16
        lda     #$4000
        sta     VMADDL
        sep     #$20
        .a8
        lda     #$01
        sta     DMAP0
        lda     #$18
        sta     BBAD0
        rep     #$20
        .a16
        lda     #.loword(Bg2Tiles)
        sta     A1T0L
        lda     #(Bg2Tiles_End - Bg2Tiles)
        sta     DAS0L
        sep     #$20
        .a8
        lda     #.bankbyte(Bg2Tiles)
        sta     A1B0
        lda     #$01
        sta     MDMAEN

        ; Build BG2 RPG backdrop + golden-bordered dialogue box (rows 15..25, cols 1..30)
        ; Backdrop star pattern on rows 0..14
        rep     #$20
        .a16
        lda     #$0400
        sta     VMADDL
        ldx     #$0000
@bg_st: txa
        and     #$0007
        cmp     #$0003
        beq     @star
        lda     #$0000
        bra     @wbg
@star:  lda     #$0002
@wbg:   sta     VMDATAL
        inx
        cpx     #(15 * 32)
        bne     @bg_st

        ; Row 15: top border (col 1=TL(7), cols 2..29=T(3), col 30=TR(8))
        lda     #$0400 + (15 * 32) + 1
        sta     VMADDL
        lda     #$0007
        sta     VMDATAL
        ldx     #28
        lda     #$0003
@top_l: sta     VMDATAL
        dex
        bne     @top_l
        lda     #$0008
        sta     VMDATAL

        ; Rows 16..24 (9 interior rows): col 1=L(5), cols 2..29=Fill(1), col 30=R(6)
        ldy     #16
@mid_r: tya
        asl     a
        asl     a
        asl     a
        asl     a
        asl     a               ; row * 32
        clc
        adc     #$0401
        sta     VMADDL
        lda     #$0005
        sta     VMDATAL
        ldx     #28
        lda     #$0001
@mid_c: sta     VMDATAL
        dex
        bne     @mid_c
        lda     #$0006
        sta     VMDATAL
        iny
        cpy     #25
        bne     @mid_r

        ; Row 25: bottom border (col 1=BL(9), cols 2..29=B(4), col 30=BR(10))
        lda     #$0400 + (25 * 32) + 1
        sta     VMADDL
        lda     #$0009
        sta     VMDATAL
        ldx     #28
        lda     #$0004
@bot_l: sta     VMDATAL
        dex
        bne     @bot_l
        lda     #$000A
        sta     VMDATAL

        ; Build BG1 tilemap: rows 16..24, cols 2..29 -> tiles 1..252 (tile 0 stays blank)
        ldy     #0              ; row offset 0..8
        ldx     #1              ; tile id 1..252
@bg1_r: tya
        clc
        adc     #16
        asl     a
        asl     a
        asl     a
        asl     a
        asl     a
        clc
        adc     #2
        sta     VMADDL
        stx     thai_tmp0
        ldx     #28
        lda     thai_tmp0
@bg1_c: sta     VMDATAL
        inc     a
        dex
        bne     @bg1_c
        tax
        iny
        cpy     #9
        bne     @bg1_r
        sep     #$20
        .a8

        ; Load initial palette (Theme 0)
        stz     theme_id
        jsr     UploadPalette

        ; Initialize ThaiCtx in WRAM $7E (4bpp, 224 px, 3 lines, bg=1, shadow=2, fg=15, PREBREAK_1F)
        stz     dma_state
        stz     pal_dirty
        stz     page_eof
        stz     joy_cur
        stz     joy_cur+1
        stz     joy_prev
        stz     joy_prev+1

        lda     #$7E
        pha
        plb
        rep     #$20
        .a16
        lda     #.loword(canvas4bpp)
        sta     ctx + ThaiCtx::buf_ptr
        lda     #.loword(FontBin)
        sta     ctx + ThaiCtx::font_ptr
        lda     #224
        sta     ctx + ThaiCtx::box_width_px
        sep     #$20
        .a8
        lda     #.bankbyte(canvas4bpp)
        sta     ctx + ThaiCtx::buf_ptr+2
        lda     #.bankbyte(FontBin)
        sta     ctx + ThaiCtx::font_ptr+2
        lda     #BOX_H_LINES
        sta     ctx + ThaiCtx::max_lines
        lda     #4
        sta     ctx + ThaiCtx::bpp
        lda     #15             ; crisp white fg
        sta     ctx + ThaiCtx::fg_color
        lda     #2              ; dark navy shadow
        sta     ctx + ThaiCtx::shadow_color
        lda     #1              ; royal blue/emerald box bg
        sta     ctx + ThaiCtx::bg_color
        lda     #VWF_FLAG_SHADOW_EN
        sta     ctx + ThaiCtx::vwf_flags
        lda     #BRK_MODE_PREBREAK_1F
        sta     ctx + ThaiCtx::brk_mode

        lda     #$7E
        ldx     #.loword(ctx)
        jsl     thai_vwf_init
        lda     #$7E
        ldx     #.loword(ctx)
        jsl     thai_brk_init

        ; Set script start & render Page 1
        jsr     ResetScriptPtr
        jsr     RenderNextPage

        ; Upload full 8,064 B canvas while still in forced blank
        lda     #$00
        pha
        plb
        lda     #$80
        sta     VMAIN
        rep     #$20
        .a16
        lda     #$1010          ; Tile 1 in 4bpp (tile 0 = 16 words = $10 words)
        sta     VMADDL
        sep     #$20
        .a8
        lda     #$01
        sta     DMAP0
        lda     #$18
        sta     BBAD0
        rep     #$20
        .a16
        lda     #.loword(canvas4bpp)
        sta     A1T0L
        lda     #BOX_BYTES
        sta     DAS0L
        sep     #$20
        .a8
        lda     #.bankbyte(canvas4bpp)
        sta     A1B0
        lda     #$01
        sta     MDMAEN

        ; Enable NMI + auto-joypad & turn screen on
        lda     #$81
        sta     NMITIMEN
        lda     #$0F
        sta     INIDISP

MainLoop:
        stz     nmi_flag
@wait:  wai
        lda     nmi_flag
        beq     @wait

        ; Wait if DMA upload in progress
        lda     dma_state
        bne     MainLoop

        ; Poll joypad edge triggers
        jsr     ReadJoypad

        ; Press A -> advance to next dialogue page (wrap to start on EOF)
        rep     #$20
        .a16
        lda     joy_trig
        and     #JOY_A
        sep     #$20
        .a8
        beq     @chk_b
        lda     page_eof
        beq     :+
        jsr     ResetScriptPtr
:       jsr     RenderNextPage
        lda     #$01            ; trigger 2-VBlank DMA upload (4,032 B x 2)
        sta     dma_state
        bra     MainLoop

@chk_b:
        rep     #$20
        .a16
        lda     joy_trig
        and     #JOY_B
        sep     #$20
        .a8
        beq     MainLoop
        lda     theme_id
        eor     #$01
        sta     theme_id
        lda     #$01
        sta     pal_dirty
        bra     MainLoop

ResetScriptPtr:
        .a8
        .i16
        phb
        lda     #$7E
        pha
        plb
        rep     #$20
        .a16
        lda     #.loword(ScriptBin)
        sta     ctx + ThaiCtx::text_ptr
        sta     ctx + ThaiCtx::text_start
        lda     #.loword(ScriptBin_End)
        sta     ctx + ThaiCtx::text_end
        sep     #$20
        .a8
        lda     #.bankbyte(ScriptBin)
        sta     ctx + ThaiCtx::text_ptr+2
        stz     page_eof
        plb
        rts

RenderNextPage:
        .a8
        .i16
        lda     #$7E
        ldx     #.loword(ctx)
        jsl     thai_vwf_clear
        lda     #$7E
        ldx     #.loword(ctx)
        jsl     thai_vwf_render_box
        lda     #$00
        rol     a               ; bit 0 = Carry (EOF flag)
        sta     page_eof
        rts

UploadPalette:
        .a8
        .i16
        stz     CGADD
        lda     theme_id
        bne     @p1
        ldx     #.loword(PalTheme0)
        bra     @do_p
@p1:    ldx     #.loword(PalTheme1)
@do_p:  lda     #$00
        sta     DMAP0
        lda     #$22            ; CGDATA
        sta     BBAD0
        stx     A1T0L
        lda     #.bankbyte(PalTheme0)
        sta     A1B0
        ldx     #32
        stx     DAS0L
        lda     #$01
        sta     MDMAEN
        rts

ReadJoypad:
        .a8
        .i16
@jw:    lda     HVBJOY
        and     #$01
        bne     @jw
        rep     #$20
        .a16
        lda     joy_cur
        sta     joy_prev
        lda     JOY1L
        sta     joy_cur
        eor     joy_prev
        and     joy_cur
        sta     joy_trig
        sep     #$20
        .a8
        rts

NmiHandler:
        rep     #$30
        .a16
        .i16
        pha
        phx
        phy
        phb
        sep     #$20
        .a8
        lda     #$00
        pha
        plb
        lda     RDNMI

        lda     pal_dirty
        beq     @chk_dma
        stz     pal_dirty
        jsr     UploadPalette

@chk_dma:
        lda     dma_state
        beq     @nmi_done
        cmp     #$01
        beq     @dma_h1
        ; Half 2: 4,032 B -> VRAM $1010 + $07E0 = $17F0
        lda     #$80
        sta     VMAIN
        rep     #$20
        .a16
        lda     #$1010 + (HALF_BYTES / 2)
        sta     VMADDL
        lda     #.loword(canvas4bpp) + HALF_BYTES
        sta     A1T0L
        lda     #HALF_BYTES
        sta     DAS0L
        sep     #$20
        .a8
        lda     #$01
        sta     DMAP0
        lda     #$18
        sta     BBAD0
        lda     #.bankbyte(canvas4bpp)
        sta     A1B0
        lda     #$01
        sta     MDMAEN
        stz     dma_state
        bra     @nmi_done

@dma_h1:
        ; Half 1: 4,032 B -> VRAM $1010
        lda     #$80
        sta     VMAIN
        rep     #$20
        .a16
        lda     #$1010
        sta     VMADDL
        lda     #.loword(canvas4bpp)
        sta     A1T0L
        lda     #HALF_BYTES
        sta     DAS0L
        sep     #$20
        .a8
        lda     #$01
        sta     DMAP0
        lda     #$18
        sta     BBAD0
        lda     #.bankbyte(canvas4bpp)
        sta     A1B0
        lda     #$01
        sta     MDMAEN
        lda     #$02
        sta     dma_state

@nmi_done:
        lda     #$01
        sta     nmi_flag
        plb
        rep     #$30
        .a16
        .i16
        ply
        plx
        pla
IrqStub:
        rti
