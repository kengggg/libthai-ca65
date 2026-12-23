; tests/test_hirom_main.asm - Genuine 256 KiB HiROM ($21) boot & DAWG/VWF test ROM
.p816
.include "snes.inc"
.include "thai_ctx.inc"
.include "thai_core.inc"
.include "thai_vwf.inc"
.include "thai_brk.inc"

.segment "ZEROPAGE"
vblank_flag:    .res 1
seg_cnt:        .res 2
seg_idx:        .res 2
cur_wstart:     .res 2
cur_wend:       .res 2

.segment "BSS"
ctx:            .res 64
canvas:         .res 32 * 3 * 3 * 16   ; 3 lines x 32 tiles x 3 rows x 16 B = 4,608 B (2bpp)
dp_work:        .res 2600
brk_out:        .res 256               ; up to 128 u16 offsets
match_buf:      .res 24

.segment "RODATA"
FontBin:
        .incbin "thai_pixel_retro_vwf.bin"
DawgRoot:
        .incbin "dawg_hi/dawg_root_lut.bin"

TitleLine:
        .byte "HIROM 21 LIBTHAI-CA65 OK"
TitleLine_End:

; "เศรษฐีเฒ่าคู่บัณฑิตเพ็ญ" in TIS-620 (23 bytes)
ThaiTestStr:
        .byte $E0, $C8, $C3, $C9, $B0, $D5, $E0, $B2, $E8, $D2, $A4, $D9, $E8
        .byte $BA, $D1, $B3, $B1, $D4, $B5, $E0, $BE, $E7, $AD
ThaiTestStr_End:

SlashSep:
        .byte " / "
SlashSep_End:

.segment "THAI_DAWG0"
        .incbin "dawg_hi/dawg_bank0.bin"
.segment "THAI_DAWG1"
        .incbin "dawg_hi/dawg_bank1.bin"
.segment "THAI_DAWG2"
        .incbin "dawg_hi/dawg_bank2.bin"

.segment "SNESHEADER"
        .byte "LIBTHAI HIROM TEST   " ; 21 B title
        .byte $21                     ; HiROM ($21)
        .byte $00                     ; ROM only
        .byte $08                     ; 256 KiB (1 << 8 = 256 KiB)
        .byte $00                     ; 0 SRAM
        .byte $01                     ; NTSC
        .byte $33                     ; Dev ID
        .byte $00                     ; Version
        .word $0000, $FFFF            ; Checksum placeholders (fixed by fix_snes_checksum.py)
        ; Native vectors ($FFE0..$FFEF)
        .word $0000, $0000, .loword(IrqEmpty), .loword(IrqEmpty), .loword(IrqEmpty), .loword(NmiHandler), .loword(Reset), .loword(IrqEmpty)
        ; Emulation vectors ($FFF0..$FFFF)
        .word $0000, $0000, .loword(IrqEmpty), .loword(IrqEmpty), .loword(IrqEmpty), .loword(IrqEmpty), .loword(Reset), .loword(IrqEmpty)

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
        ; Jump to HiROM bank $C0 explicitly
        jml     @hi_entry
@hi_entry:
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
        stz     BG1SC
        stz     BG2SC
        stz     BG4SC
        stz     BG12NBA
        stz     $2123           ; W12SEL
        stz     $2124           ; W34SEL
        stz     $2125           ; WOBJSEL
        stz     $212E           ; TMW
        stz     $212F           ; TSW
        lda     #$30
        sta     CGWSEL
        stz     CGADSUB
        lda     #$E0
        sta     COLDATA
        stz     SETINI
        stz     MEMSEL
        lda     #$01            ; Mode 1 (BG3 2bpp)
        sta     BGMODE
        lda     #$00            ; BG3 tilemap @ VRAM $0000 (32x32)
        sta     BG3SC
        lda     #$01            ; BG3 tiles @ VRAM $1000
        sta     BG34NBA
        stz     BG3HOFS
        stz     BG3HOFS
        lda     #$FF
        sta     BG3VOFS
        stz     BG3VOFS
        lda     #$04            ; Enable BG3 on main screen
        sta     TM
        stz     TS

        ; Palette (BG3 uses CGRAM 0..3): 0=dark blue, 1=white fg, 2=shadow navy, 3=gold
        stz     CGADD
        lda     #$00
        sta     CGDATA
        lda     #$28            ; dark RPG blue ($2800)
        sta     CGDATA
        lda     #$FF
        sta     CGDATA
        lda     #$7F            ; white ($7FFF)
        sta     CGDATA
        lda     #$00
        sta     CGDATA
        lda     #$14            ; darker blue shadow ($1400)
        sta     CGDATA
        lda     #$FF
        sta     CGDATA
        lda     #$03            ; gold ($03FF)
        sta     CGDATA

        ; Clear VRAM ($0000..$3FFF)
        lda     #$80
        sta     VMAIN
        stz     VMADDL
        stz     VMADDH
        ldx     #$4000
@vclr:  stz     VMDATAL
        stz     VMDATAH
        dex
        bne     @vclr

        ; Build BG3 32x9 tilemap at VRAM $0000 starting at row 6 (y=48)
        rep     #$20
        .a16
        lda     #(6 * 32)
        sta     VMADDL
        ldx     #$0001
@tmap:  txa
        sta     VMDATAL
        inx
        cpx     #(32 * 9 + 1)
        bne     @tmap
        sep     #$20
        .a8

        ; Configure ThaiCtx in $7E
        lda     #$7E
        pha
        plb

        rep     #$20
        .a16
        lda     #.loword(canvas)
        sta     ctx + ThaiCtx::buf_ptr
        lda     #.loword(FontBin)
        sta     ctx + ThaiCtx::font_ptr
        lda     #256
        sta     ctx + ThaiCtx::box_width_px
        lda     #.loword(DawgRoot)
        sta     ctx + ThaiCtx::dawg_root_ptr
        lda     #.loword(dp_work)
        sta     ctx + ThaiCtx::brk_work_ptr
        lda     #.loword(brk_out)
        sta     ctx + ThaiCtx::brk_out_ptr
        lda     #.loword(match_buf)
        sta     ctx + ThaiCtx::match_buf_ptr
        sep     #$20
        .a8
        lda     #.bankbyte(canvas)
        sta     ctx + ThaiCtx::buf_ptr+2
        lda     #.bankbyte(FontBin)
        sta     ctx + ThaiCtx::font_ptr+2
        lda     #3
        sta     ctx + ThaiCtx::max_lines
        lda     #2
        sta     ctx + ThaiCtx::bpp
        lda     #1
        sta     ctx + ThaiCtx::fg_color
        lda     #2
        sta     ctx + ThaiCtx::shadow_color
        lda     #0
        sta     ctx + ThaiCtx::bg_color
        lda     #VWF_FLAG_SHADOW_EN
        sta     ctx + ThaiCtx::vwf_flags
        lda     #BRK_MODE_DAWG_HIROM
        sta     ctx + ThaiCtx::brk_mode
        lda     #$C1
        sta     ctx + ThaiCtx::dawg_base_bank
        lda     #.bankbyte(DawgRoot)
        sta     ctx + ThaiCtx::dawg_root_ptr+2
        lda     #.bankbyte(dp_work)
        sta     ctx + ThaiCtx::brk_work_ptr+2
        lda     #.bankbyte(brk_out)
        sta     ctx + ThaiCtx::brk_out_ptr+2
        lda     #.bankbyte(match_buf)
        sta     ctx + ThaiCtx::match_buf_ptr+2

        lda     #$7E
        ldx     #.loword(ctx)
        jsl     thai_vwf_init
        lda     #$7E
        ldx     #.loword(ctx)
        jsl     thai_vwf_clear
        lda     #$7E
        ldx     #.loword(ctx)
        jsl     thai_brk_init

        ; Line 0: ASCII title
        rep     #$20
        .a16
        lda     #.loword(TitleLine)
        sta     ctx + ThaiCtx::text_ptr
        lda     #.loword(TitleLine_End)
        sta     ctx + ThaiCtx::text_end
        sep     #$20
        .a8
        lda     #.bankbyte(TitleLine)
        sta     ctx + ThaiCtx::text_ptr+2
        lda     #0
        sta     ctx + ThaiCtx::cur_line
        ldy     #(TitleLine_End - TitleLine)
        lda     #$7E
        ldx     #.loword(ctx)
        jsl     thai_vwf_render_line

        ; Run HiROM DAWG forward-DP segmentation on ThaiTestStr!
        rep     #$20
        .a16
        lda     #.loword(ThaiTestStr)
        sta     ctx + ThaiCtx::text_ptr
        sta     ctx + ThaiCtx::text_start
        lda     #.loword(ThaiTestStr_End)
        sta     ctx + ThaiCtx::text_end
        sep     #$20
        .a8
        lda     #.bankbyte(ThaiTestStr)
        sta     ctx + ThaiCtx::text_ptr+2
        ldy     #64
        lda     #$7E
        ldx     #.loword(ctx)
        jsl     thai_brk_segment
        stx     seg_cnt

        ; Line 1: Render original unsegmented ThaiTestStr
        lda     #1
        sta     ctx + ThaiCtx::cur_line
        ldy     #(ThaiTestStr_End - ThaiTestStr)
        lda     #$7E
        ldx     #.loword(ctx)
        jsl     thai_vwf_render_line

        ; Line 2: Render HiROM DAWG segmented words separated by " / "
        lda     #2
        sta     ctx + ThaiCtx::cur_line
        rep     #$20
        .a16
        stz     ctx + ThaiCtx::pen_x
        stz     seg_idx
        sep     #$20
        .a8

@wloop:
        rep     #$20
        .a16
        lda     seg_idx
        cmp     seg_cnt
        bcs     @wdone
        asl     a
        tax
        lda     brk_out,x
        sta     cur_wstart
        lda     seg_idx
        inc     a
        cmp     seg_cnt
        bcs     @use_tend
        asl     a
        tax
        lda     brk_out,x
        bra     @got_wend
@use_tend:
        lda     #.loword(ThaiTestStr_End)
@got_wend:
        sta     cur_wend
        lda     cur_wstart
        sta     ctx + ThaiCtx::text_ptr
        lda     cur_wend
        sta     ctx + ThaiCtx::text_end
        sep     #$20
        .a8
        lda     #.bankbyte(ThaiTestStr)
        sta     ctx + ThaiCtx::text_ptr+2

@cloop:
        lda     #$7E
        ldx     #.loword(ctx)
        jsl     thai_next_cell
        bcs     @word_sep
        lda     #$7E
        ldx     #.loword(ctx)
        jsl     thai_vwf_render_cell
        bcc     @cloop

@word_sep:
        rep     #$20
        .a16
        inc     seg_idx
        lda     seg_idx
        cmp     seg_cnt
        bcs     @wdone
        ; Render " / " separator
        lda     #.loword(SlashSep)
        sta     ctx + ThaiCtx::text_ptr
        lda     #.loword(SlashSep_End)
        sta     ctx + ThaiCtx::text_end
        sep     #$20
        .a8
        lda     #.bankbyte(SlashSep)
        sta     ctx + ThaiCtx::text_ptr+2
@sloop:
        lda     #$7E
        ldx     #.loword(ctx)
        jsl     thai_next_cell
        bcs     @wloop
        lda     #$7E
        ldx     #.loword(ctx)
        jsl     thai_vwf_render_cell
        bcc     @sloop
        bra     @wloop

@wdone:
        sep     #$20
        .a8
        ; Upload 4,608 B canvas to VRAM $1000 via DMA0 (in forced blank)
        lda     #$00
        pha
        plb
        lda     #$80
        sta     VMAIN
        rep     #$20
        .a16
        lda     #$1008          ; Tile 1 (tile 0 stays blank!)
        sta     VMADDL
        sep     #$20
        .a8
        lda     #$01
        sta     DMAP0
        lda     #$18
        sta     BBAD0
        rep     #$20
        .a16
        lda     #.loword(canvas)
        sta     A1T0L
        lda     #(32 * 9 * 16)
        sta     DAS0L
        sep     #$20
        .a8
        lda     #.bankbyte(canvas)
        sta     A1B0
        lda     #$01
        sta     MDMAEN

        ; Turn screen on
        lda     #$0F
        sta     INIDISP
        lda     #$81
        sta     NMITIMEN

@forever:
        wai
        bra     @forever

NmiHandler:
        pha
        lda     RDNMI
        pla
IrqEmpty:
        rti
