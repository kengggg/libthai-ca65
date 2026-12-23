; examples/stress_viewer/main.asm - 256 KiB LoROM, 2bpp BG3 + BG1 HUD + OAM Stress-Test Viewer
.p816
.include "snes.inc"
.include "thai_ctx.inc"
.include "thai_core.inc"
.include "thai_vwf.inc"
.include "thai_brk.inc"

CANVAS_W_TILES  = 30            ; 240 px (8 px left/right CRT safe margins)
CANVAS_LINES    = 8             ; 8 lines x 24 px = 192 px (rows 1..24)
CANVAS_BYTES    = CANVAS_W_TILES * (CANVAS_LINES * 3) * 16  ; 11,520 B (2bpp)
MAX_DOC_LINES   = 64
MAX_LINE_ITEMS  = 64

.import HudInitTiles, HudRender, HudUploadVram, HudUpdateOam
.exportzp viewer_mode, scroll_line, total_lines, cur_idx, cur_cnt
.exportzp cur_tis, cur_wtt, cur_flags, cur_x, cur_y, cur_w

.segment "ZEROPAGE"
nmi_flag:       .res 1
joy_cur:        .res 2
joy_prev:       .res 2
joy_trig:       .res 2
viewer_mode:    .res 1          ; 0=CELL, 1=WORD, 2=PAGE
scroll_line:    .res 1          ; top visible line index
cur_row:        .res 1          ; active row 0..7 on screen
total_lines:    .res 1          ; total wrapped lines in corpus
cur_idx:        .res 1          ; active cell/word index on current line
cur_cnt:        .res 1          ; total cells/words on current line
cur_tis:        .res 1          ; TIS-620 byte under cursor
cur_wtt:        .res 1          ; WTT class under cursor
cur_flags:      .res 1          ; cell_flags under cursor
cur_x:          .res 1          ; pixel X of cursor item (0..239)
cur_y:          .res 1          ; pixel Y of cursor line
cur_w:          .res 1          ; pixel width of cursor item
theme_id:       .res 1          ; 0=Dark RPG Blue, 1=Parchment
shadow_en:      .res 1          ; 1=on, 0=off
dirty_flags:    .res 1          ; bit0=canvas, bit1=hud/oam, bit2=pal
; WrapCorpus temps
para_pos:       .res 2
para_end:       .res 2
seg_cnt:        .res 2
seg_i:          .res 2
ln_start:       .res 2
ln_end:         .res 2
ln_px:          .res 2
w_start:        .res 2
w_end:          .res 2
w_px:           .res 2
vis_i:          .res 1

.segment "BSS"
ctx:            .res 64
canvas2bpp:     .res CANVAS_BYTES ; 11,520 B (2bpp BG3)
dp_work:        .res 2600         ; Forward-DP scratch
brk_out:        .res 512          ; up to 256 u16 offsets
match_buf:      .res 24
line_start:     .res MAX_DOC_LINES * 2
line_end:       .res MAX_DOC_LINES * 2
item_x:         .res MAX_LINE_ITEMS
item_w:         .res MAX_LINE_ITEMS
item_tis:       .res MAX_LINE_ITEMS
item_wtt:       .res MAX_LINE_ITEMS
item_flags:     .res MAX_LINE_ITEMS

.segment "RODATA"
FontBin:
        .incbin "thai_pixel_retro_vwf.bin"
DawgRoot:
        .incbin "dawg_lo/dawg_root_lut.bin"

; Theme 0 (Dark RPG Blue): BG3 CGRAM 0..3 = dark blue, white, navy shadow, gold
PalTheme0_BG3:
        .word $2440, $7FFF, $1020, $03FF
; Theme 1 (Warm Parchment): BG3 CGRAM 0..3 = cream, dark ink, warm tan shadow, crimson
PalTheme1_BG3:
        .word $679E, $0842, $4EB7, $0018

; BG1 HUD Palette 1 (CGRAM 16..31): 0=transp, 1=HUD dark bar, 2=shadow, 3=crisp cyan/white
PalHud:
        .word $0000, $14A5, $7FFF, $03FF, $03FF, $7FE0, $0000, $0000
        .word $0000, $0000, $0000, $0000, $0000, $0000, $0000, $0000

; OBJ Palette 0 (CGRAM 128..131): 0=transp, 3=bright gold highlight underline
PalObj:
        .word $0000, $03FF, $03FF, $03FF

.segment "CORPUS"
CorpusBin:
        .incbin "corpus_stress.bin"
CorpusBin_End:

.segment "THAI_DAWG0"
        .incbin "dawg_lo/dawg_bank0.bin"
.segment "THAI_DAWG1"
        .incbin "dawg_lo/dawg_bank1.bin"
.segment "THAI_DAWG2"
        .incbin "dawg_lo/dawg_bank2.bin"
.segment "THAI_DAWG3"
        .incbin "dawg_lo/dawg_bank3.bin"
.segment "THAI_DAWG4"
        .incbin "dawg_lo/dawg_bank4.bin"

.segment "SNESHEADER"
        .byte "LIBTHAI STRESS VIEWER" ; 21 B
        .byte $20                     ; LoROM ($20)
        .byte $00                     ; ROM only
        .byte $08                     ; 256 KiB (1024 << 8 = 262144)
        .byte $00                     ; 0 SRAM
        .byte $01                     ; NTSC
        .byte $33                     ; Dev ID
        .byte $00                     ; Version
        .word $0000, $FFFF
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

        ; Forced blank + clean PPU init (Mode 1: BG3 2bpp text, BG1 4bpp HUD, OBJ cursor)
        lda     #$8F
        sta     INIDISP
        stz     NMITIMEN
        stz     HDMAEN
        stz     MDMAEN
        lda     #$03            ; OBJ tiles @ VRAM $6000, 8x8/16x16
        sta     OBSEL
        stz     MOSAIC
        lda     #$09            ; Mode 1 + BG3 priority bit (bit 3 = 1 -> BG3 above BG2, HUD on BG1 hi-pri)
        sta     BGMODE
        lda     #$04            ; BG1 tilemap @ VRAM $0400
        sta     BG1SC
        stz     BG2SC
        lda     #$00            ; BG3 tilemap @ VRAM $0000
        sta     BG3SC
        stz     BG4SC
        lda     #$04            ; BG1 tiles @ VRAM $4000
        sta     BG12NBA
        lda     #$01            ; BG3 tiles @ VRAM $1000
        sta     BG34NBA
        stz     BG1HOFS
        stz     BG1HOFS
        lda     #$FF
        sta     BG1VOFS
        stz     BG1VOFS
        stz     BG3HOFS
        stz     BG3HOFS
        lda     #$FF
        sta     BG3VOFS
        stz     BG3VOFS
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
        lda     #$15            ; Enable BG1 + BG3 + OBJ ($01 | $04 | $10)
        sta     TM
        stz     TS

        ; Clear VRAM ($0000..$6FFF)
        lda     #$80
        sta     VMAIN
        stz     VMADDL
        stz     VMADDH
        ldx     #$7000
@vclr:  stz     VMDATAL
        stz     VMDATAH
        dex
        bne     @vclr

        ; Build BG3 30x24 tilemap at rows 1..24, cols 1..30 -> tiles 1..720 (tile 0 stays blank)
        rep     #$20
        .a16
        ldy     #0              ; row 0..23
        ldx     #1              ; tile id 1..720
@bg3_r: tya
        inc     a               ; screen row 1..24 (y = 8..199)
        asl     a
        asl     a
        asl     a
        asl     a
        asl     a
        inc     a               ; col 1 (x = 8..247)
        sta     VMADDL
        stx     thai_tmp0
        ldx     #CANVAS_W_TILES
        lda     thai_tmp0
@bg3_c: sta     VMDATAL
        inc     a
        dex
        bne     @bg3_c
        tax
        iny
        cpy     #(CANVAS_LINES * 3)
        bne     @bg3_r
        sep     #$20
        .a8

        ; Upload HUD 4bpp font + OAM cursor tile + palettes
        jsr     HudInitTiles
        stz     theme_id
        lda     #$01
        sta     shadow_en
        jsr     UploadPalettes

        ; Init viewer state
        stz     viewer_mode
        stz     scroll_line
        stz     cur_row
        stz     cur_idx
        stz     joy_cur
        stz     joy_cur+1
        stz     joy_prev
        stz     joy_prev+1

        ; Initialize ThaiCtx in WRAM $7E (2bpp, 240 px, 8 lines, DAWG_LOROM @ bank $02)
        lda     #$7E
        pha
        plb
        rep     #$20
        .a16
        lda     #.loword(canvas2bpp)
        sta     ctx + ThaiCtx::buf_ptr
        lda     #.loword(FontBin)
        sta     ctx + ThaiCtx::font_ptr
        lda     #240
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
        lda     #.bankbyte(canvas2bpp)
        sta     ctx + ThaiCtx::buf_ptr+2
        lda     #.bankbyte(FontBin)
        sta     ctx + ThaiCtx::font_ptr+2
        lda     #CANVAS_LINES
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
        lda     #BRK_MODE_DAWG_LOROM
        sta     ctx + ThaiCtx::brk_mode
        lda     #$02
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
        jsl     thai_brk_init

        ; Run 65816 Forward-DP DAWG word-wrapping over entire corpus in Bank $01!
        jsr     WrapCorpus

        ; Render Page 1 + inspect cursor + upload VRAM/HUD/OAM while in forced blank
        jsr     RenderVisiblePage
        jsr     InspectCursorLine
        jsr     HudRender
        jsr     UploadCanvasForcedBlank
        jsr     HudUploadVram
        jsr     HudUpdateOam

        ; Turn display on & enable NMI + auto-joypad
        lda     #$00
        pha
        plb
        lda     #$81
        sta     NMITIMEN
        lda     #$0F
        sta     INIDISP

MainLoop:
        stz     nmi_flag
@wait:  wai
        lda     nmi_flag
        beq     @wait

        jsr     ReadJoypad
        stz     dirty_flags

        ; --- R: next mode (CELL -> WORD -> PAGE -> CELL) ---
        rep     #$20
        .a16
        lda     joy_trig
        and     #JOY_R
        sep     #$20
        .a8
        beq     @chk_l
        lda     viewer_mode
        inc     a
        cmp     #3
        bcc     :+
        lda     #$00
:       sta     viewer_mode
        stz     cur_idx
        lda     #$02
        sta     dirty_flags
        jmp     @apply_dirty

@chk_l:
        rep     #$20
        .a16
        lda     joy_trig
        and     #JOY_L
        sep     #$20
        .a8
        beq     @chk_right
        lda     viewer_mode
        dec     a
        bpl     :+
        lda     #2
:       sta     viewer_mode
        stz     cur_idx
        lda     #$02
        sta     dirty_flags
        jmp     @apply_dirty

@chk_right:
        rep     #$20
        .a16
        lda     joy_trig
        and     #JOY_RIGHT
        sep     #$20
        .a8
        beq     @chk_left
        lda     viewer_mode
        cmp     #2
        beq     @page_next
        ; CELL or WORD: cur_idx++
        lda     cur_idx
        inc     a
        cmp     cur_cnt
        bcs     @chk_left
        sta     cur_idx
        lda     #$02
        sta     dirty_flags
        jmp     @apply_dirty
@page_next:
        lda     scroll_line
        clc
        adc     #CANVAS_LINES
        cmp     total_lines
        bcs     @chk_left
        sta     scroll_line
        stz     cur_row
        stz     cur_idx
        lda     #$03
        sta     dirty_flags
        jmp     @apply_dirty

@chk_left:
        rep     #$20
        .a16
        lda     joy_trig
        and     #JOY_LEFT
        sep     #$20
        .a8
        beq     @chk_down
        lda     viewer_mode
        cmp     #2
        beq     @page_prev
        lda     cur_idx
        beq     @chk_down
        dec     a
        sta     cur_idx
        lda     #$02
        sta     dirty_flags
        jmp     @apply_dirty
@page_prev:
        lda     scroll_line
        sec
        sbc     #CANVAS_LINES
        bcs     :+
        lda     #$00
:       sta     scroll_line
        stz     cur_row
        stz     cur_idx
        lda     #$03
        sta     dirty_flags
        jmp     @apply_dirty

@chk_down:
        rep     #$20
        .a16
        lda     joy_trig
        and     #JOY_DOWN
        sep     #$20
        .a8
        beq     @chk_up
        ; abs_line = scroll_line + cur_row; if abs_line + 1 < total_lines
        lda     scroll_line
        clc
        adc     cur_row
        inc     a
        cmp     total_lines
        bcs     @chk_up
        lda     cur_row
        cmp     #(CANVAS_LINES - 1)
        bcs     @scroll_dn
        inc     cur_row
        stz     cur_idx
        lda     #$02
        sta     dirty_flags
        jmp     @apply_dirty
@scroll_dn:
        inc     scroll_line
        stz     cur_idx
        lda     #$03
        sta     dirty_flags
        jmp     @apply_dirty

@chk_up:
        rep     #$20
        .a16
        lda     joy_trig
        and     #JOY_UP
        sep     #$20
        .a8
        beq     @chk_a
        lda     cur_row
        beq     @scroll_up
        dec     cur_row
        stz     cur_idx
        lda     #$02
        sta     dirty_flags
        jmp     @apply_dirty
@scroll_up:
        lda     scroll_line
        beq     @chk_a
        dec     scroll_line
        stz     cur_idx
        lda     #$03
        sta     dirty_flags
        jmp     @apply_dirty

@chk_a:
        rep     #$20
        .a16
        lda     joy_trig
        and     #JOY_A
        sep     #$20
        .a8
        beq     @chk_b
        lda     theme_id
        eor     #$01
        sta     theme_id
        lda     #$04
        sta     dirty_flags
        jmp     @apply_dirty

@chk_b:
        rep     #$20
        .a16
        lda     joy_trig
        and     #JOY_B
        sep     #$20
        .a8
        beq     @chk_select
        lda     shadow_en
        eor     #$01
        sta     shadow_en
        phb
        lda     #$7E
        pha
        plb
        lda     shadow_en
        sta     ctx + ThaiCtx::vwf_flags
        plb
        lda     #$03
        sta     dirty_flags
        jmp     @apply_dirty

@chk_select:
        rep     #$20
        .a16
        lda     joy_trig
        and     #JOY_SELECT
        sep     #$20
        .a8
        beq     @chk_start
        ; Select: next page (next 8-line page boundary), wrapping to page 0 after the last
        lda     scroll_line
        and     #$F8
        clc
        adc     #CANVAS_LINES
        cmp     total_lines
        bcc     @sel_set
        lda     #$00
@sel_set:
        sta     scroll_line
        stz     cur_row
        stz     cur_idx
        lda     #$03
        sta     dirty_flags
        bra     @apply_dirty

@chk_start:
        rep     #$20
        .a16
        lda     joy_trig
        and     #JOY_START
        sep     #$20
        .a8
        beq     @apply_dirty
        stz     viewer_mode
        stz     scroll_line
        stz     cur_row
        stz     cur_idx
        lda     #$03
        sta     dirty_flags

@apply_dirty:
        lda     dirty_flags
        bne     :+
        jmp     MainLoop
:       and     #$01
        beq     @no_canvas
        jsr     RenderVisiblePage
        jsr     InspectCursorLine
        jsr     HudRender
        ; Brief forced blank during VBlank for clean 11.5 KiB BG3 upload
        stz     nmi_flag
@wvb1:  wai
        lda     nmi_flag
        beq     @wvb1
        lda     #$8F
        sta     INIDISP
        jsr     UploadCanvasForcedBlank
        jsr     HudUploadVram
        jsr     HudUpdateOam
        lda     #$0F
        sta     INIDISP
        jmp     MainLoop

@no_canvas:
        lda     dirty_flags
        and     #$04
        beq     @only_hud
        stz     nmi_flag
@wvb2:  wai
        lda     nmi_flag
        beq     @wvb2
        jsr     UploadPalettes
        jmp     MainLoop

@only_hud:
        jsr     InspectCursorLine
        jsr     HudRender
        stz     nmi_flag
@wvb3:  wai
        lda     nmi_flag
        beq     @wvb3
        jsr     HudUploadVram
        jsr     HudUpdateOam
        jmp     MainLoop

; ---------------------------------------------------------------------------
; WrapCorpus: Segment every paragraph in Bank $01 via 65816 Forward-DP ICU DAWG
;   and wrap into <= 240 px lines stored in line_start[] / line_end[].
; ---------------------------------------------------------------------------
WrapCorpus:
        .a8
        .i16
        phb
        lda     #$7E
        pha
        plb

        stz     total_lines
        rep     #$20
        .a16
        lda     #.loword(CorpusBin)
        sta     para_pos
        sep     #$20
        .a8

@para_loop:
        rep     #$20
        .a16
        lda     para_pos
        cmp     #.loword(CorpusBin_End)
        bcc     :+
        sep     #$20
        .a8
        plb
        rts
:
        ; Find end of paragraph ($0A or CorpusBin_End)
        sta     thai_src_ptr
        sep     #$20
        .a8
        lda     #.bankbyte(CorpusBin)
        sta     thai_src_ptr+2
        ldy     #$0000
@find_nl:
        rep     #$20
        .a16
        tya
        clc
        adc     para_pos
        cmp     #.loword(CorpusBin_End)
        sep     #$20
        .a8
        bcs     @got_para_end
        lda     [thai_src_ptr],y
        cmp     #$0A
        beq     @got_para_end
        iny
        cpy     #500            ; cap single DP chunk <= 500 B
        bcc     @find_nl
@got_para_end:
        rep     #$20
        .a16
        tya
        clc
        adc     para_pos
        sta     para_end
        ; If empty line (para_end == para_pos), skip $0A
        cmp     para_pos
        bne     @chk_pagebreak
        inc     a
        sta     para_pos
        sep     #$20
        .a8
        bra     @para_loop

@chk_pagebreak:
        ; Page break paragraph (single $0C): pad line table with blank lines to the
        ; next 8-line page boundary so each section starts at the top of a page.
        sec
        sbc     para_pos
        cmp     #$0001
        bne     @seg_para
        lda     para_pos
        sta     thai_src_ptr
        sep     #$20
        .a8
        ldy     #$0000
        lda     [thai_src_ptr],y
        cmp     #$0C
        bne     @seg_para8
@pad_loop:
        lda     total_lines
        and     #(CANVAS_LINES - 1)
        beq     @pad_done
        lda     total_lines
        cmp     #MAX_DOC_LINES
        bcs     @pad_done
        rep     #$20
        .a16
        lda     para_pos
        sta     ln_start
        sta     ln_end
        sep     #$20
        .a8
        jsr     EmitWrappedLine         ; blank line (start == end)
        bra     @pad_loop
@pad_done:
        rep     #$20
        .a16
        lda     para_end
        inc     a                       ; skip $0C
        sta     para_pos
        sep     #$20
        .a8
        jmp     @advance_para_from_pos
@seg_para8:
        rep     #$20
        .a16
@seg_para:
        ; Run 65816 Forward-DP DAWG segmentation on [para_pos .. para_end]
        lda     para_pos
        sta     ctx + ThaiCtx::text_ptr
        sta     ctx + ThaiCtx::text_start
        lda     para_end
        sta     ctx + ThaiCtx::text_end
        sep     #$20
        .a8
        lda     #.bankbyte(CorpusBin)
        sta     ctx + ThaiCtx::text_ptr+2
        ldy     #255
        lda     #$7E
        ldx     #.loword(ctx)
        jsl     thai_brk_segment
        stx     seg_cnt
        cpx     #$0000
        bne     @pack_lines
        jmp     @advance_para

@pack_lines:
        rep     #$20
        .a16
        stz     seg_i
        lda     brk_out
        sta     ln_start
        sta     ln_end
        stz     ln_px
        sep     #$20
        .a8

@word_loop:
        rep     #$20
        .a16
        lda     seg_i
        cmp     seg_cnt
        bcc     :+
        jmp     @flush_last_line
:       asl     a
        tax
        lda     brk_out,x
        sta     w_start
        lda     seg_i
        inc     a
        cmp     seg_cnt
        bcs     @use_pend
        asl     a
        tax
        lda     brk_out,x
        bra     @got_wend
@use_pend:
        lda     para_end
@got_wend:
        sta     w_end
        ; Measure pixel width of [w_start .. w_end]
        lda     w_start
        sta     ctx + ThaiCtx::text_ptr
        lda     w_end
        sec
        sbc     w_start
        tay
        sep     #$20
        .a8
        lda     #$7E
        ldx     #.loword(ctx)
        jsl     thai_vwf_measure_word
        stx     w_px

        ; Check if ln_px > 0 and ln_px + w_px > 240 -> emit current line & start new line
        rep     #$20
        .a16
        lda     ln_px
        beq     @append_word
        clc
        adc     w_px
        cmp     #241
        bcc     @append_word

        ; Emit line [ln_start .. ln_end]
        sep     #$20
        .a8
        jsr     EmitWrappedLine
        ; Skip leading space on new wrapped line if w_end - w_start == 1 && byte == $20
        rep     #$20
        .a16
        lda     w_end
        sec
        sbc     w_start
        cmp     #$0001
        bne     @start_new_ln
        lda     w_start
        sta     thai_src_ptr
        sep     #$20
        .a8
        lda     #.bankbyte(CorpusBin)
        sta     thai_src_ptr+2
        ldy     #$0000
        lda     [thai_src_ptr],y
        cmp     #$20
        rep     #$20
        .a16
        bne     @start_new_ln
        ; Skip space
        lda     w_end
        sta     ln_start
        sta     ln_end
        stz     ln_px
        bra     @next_word

@start_new_ln:
        lda     w_start
        sta     ln_start
        lda     w_end
        sta     ln_end
        lda     w_px
        sta     ln_px
        bra     @next_word

@append_word:
        lda     w_end
        sta     ln_end
        lda     ln_px
        clc
        adc     w_px
        sta     ln_px

@next_word:
        inc     seg_i
        sep     #$20
        .a8
        jmp     @word_loop

@flush_last_line:
        .a16
        lda     ln_end
        cmp     ln_start
        beq     @advance_para16
        sep     #$20
        .a8
        jsr     EmitWrappedLine
        bra     @advance_para

@advance_para16:
        sep     #$20
        .a8
@advance_para_from_pos:
        rep     #$20
        .a16
        lda     para_pos
        sta     para_end
@advance_para:
        rep     #$20
        .a16
        lda     para_end
        cmp     #.loword(CorpusBin_End)
        bcs     @wrap_done16
        ; Skip $0A if sitting on one
        sta     thai_src_ptr
        sep     #$20
        .a8
        lda     #.bankbyte(CorpusBin)
        sta     thai_src_ptr+2
        ldy     #$0000
        lda     [thai_src_ptr],y
        cmp     #$0A
        rep     #$20
        .a16
        bne     :+
        inc     para_end
:       lda     para_end
        sta     para_pos
        sep     #$20
        .a8
        jmp     @para_loop

@wrap_done16:
        sep     #$20
        .a8
        plb
        rts

EmitWrappedLine:
        .a8
        .i16
        lda     total_lines
        cmp     #MAX_DOC_LINES
        bcs     @ew_done
        rep     #$20
        .a16
        and     #$00FF
        asl     a
        tax
        lda     ln_start
        sta     line_start,x
        lda     ln_end
        sta     line_end,x
        sep     #$20
        .a8
        inc     total_lines
@ew_done:
        rts

; ---------------------------------------------------------------------------
; RenderVisiblePage: clear 2bpp canvas and render 8 visible lines from scroll_line
; ---------------------------------------------------------------------------
RenderVisiblePage:
        .a8
        .i16
        phb
        lda     #$7E
        pha
        plb

        lda     #$7E
        ldx     #.loword(ctx)
        jsl     thai_vwf_clear

        stz     vis_i
@rv_loop:
        lda     vis_i
        cmp     #CANVAS_LINES
        bcs     @rv_done
        clc
        adc     scroll_line
        cmp     total_lines
        bcs     @rv_done
        ; Load line_start[abs] & line_end[abs]
        rep     #$20
        .a16
        and     #$00FF
        asl     a
        tax
        lda     line_start,x
        sta     ctx + ThaiCtx::text_ptr
        lda     line_end,x
        sta     ctx + ThaiCtx::text_end
        sec
        sbc     line_start,x
        tay
        sep     #$20
        .a8
        lda     #.bankbyte(CorpusBin)
        sta     ctx + ThaiCtx::text_ptr+2
        lda     vis_i
        sta     ctx + ThaiCtx::cur_line
        lda     #$7E
        ldx     #.loword(ctx)
        jsl     thai_vwf_render_line
        inc     vis_i
        bra     @rv_loop

@rv_done:
        plb
        rts

; ---------------------------------------------------------------------------
; InspectCursorLine: populate item_*[] for active line (CELL or WORD mode)
;   and set cur_tis, cur_wtt, cur_flags, cur_x, cur_y, cur_w for HUD + OAM.
; ---------------------------------------------------------------------------
InspectCursorLine:
        .a8
        .i16
        phb
        lda     #$7E
        pha
        plb

        ; Compute screen Y of active row = 8 + cur_row * 24
        lda     cur_row
        asl     a
        asl     a
        asl     a
        sta     cur_y
        asl     a
        clc
        adc     cur_y
        clc
        adc     #8
        sta     cur_y

        ; abs_line = scroll_line + cur_row
        lda     scroll_line
        clc
        adc     cur_row
        cmp     total_lines
        bcc     @valid_line
        stz     cur_cnt
        stz     cur_idx
        stz     cur_tis
        stz     cur_wtt
        stz     cur_flags
        stz     cur_x
        lda     #8
        sta     cur_w
        plb
        rts

@valid_line:
        rep     #$20
        .a16
        and     #$00FF
        asl     a
        tax
        lda     line_start,x
        sta     ctx + ThaiCtx::text_ptr
        sta     ctx + ThaiCtx::text_start
        sta     ln_start
        lda     line_end,x
        sta     ctx + ThaiCtx::text_end
        sta     ln_end
        sep     #$20
        .a8
        lda     #.bankbyte(CorpusBin)
        sta     ctx + ThaiCtx::text_ptr+2

        lda     viewer_mode
        cmp     #1
        beq     @mode_word
        jmp     @mode_cell

@mode_word:
        ; Segment active line with runtime DAWG!
        ldy     #MAX_LINE_ITEMS
        lda     #$7E
        ldx     #.loword(ctx)
        jsl     thai_brk_segment
        stx     seg_cnt
        stz     cur_cnt
        rep     #$20
        .a16
        stz     seg_i
        stz     ln_px
        sep     #$20
        .a8
@mw_loop:
        rep     #$20
        .a16
        lda     seg_i
        cmp     seg_cnt
        bcc     :+
        jmp     @select_item16
:
        asl     a
        tax
        lda     brk_out,x
        sta     w_start
        lda     seg_i
        inc     a
        cmp     seg_cnt
        bcs     @mw_end
        asl     a
        tax
        lda     brk_out,x
        bra     @mw_got
@mw_end:
        lda     ln_end
@mw_got:
        sta     w_end
        lda     w_start
        sta     ctx + ThaiCtx::text_ptr
        lda     w_end
        sec
        sbc     w_start
        tay
        sep     #$20
        .a8
        lda     #$7E
        ldx     #.loword(ctx)
        jsl     thai_vwf_measure_word
        stx     w_px

        ; Record item[cur_cnt]
        lda     cur_cnt
        cmp     #MAX_LINE_ITEMS
        bcs     @mw_next
        rep     #$20
        .a16
        and     #$00FF
        tax
        sep     #$20
        .a8
        lda     ln_px
        sta     item_x,x
        lda     w_px
        sta     item_w,x
        ; Read first byte of word for HUD U+XXXX / $XX / WTT
        rep     #$20
        .a16
        lda     w_start
        sta     thai_src_ptr
        sep     #$20
        .a8
        lda     #.bankbyte(CorpusBin)
        sta     thai_src_ptr+2
        ldy     #$0000
        lda     [thai_src_ptr],y
        sta     item_tis,x
        phx
        jsl     thai_wtt_class
        plx
        sta     item_wtt,x
        lda     #$00
        sta     item_flags,x
        inc     cur_cnt

@mw_next:
        rep     #$20
        .a16
        lda     ln_px
        clc
        adc     w_px
        sta     ln_px
        inc     seg_i
        sep     #$20
        .a8
        jmp     @mw_loop

@mode_cell:
        stz     cur_cnt
        rep     #$20
        .a16
        stz     ln_px
        sep     #$20
        .a8
@mc_loop:
        lda     #$7E
        ldx     #.loword(ctx)
        jsl     thai_next_cell
        bcs     @select_item
        lda     #$7E
        ldx     #.loword(ctx)
        jsl     thai_vwf_measure_cell
        stx     w_px
        lda     cur_cnt
        cmp     #MAX_LINE_ITEMS
        bcs     @select_item
        rep     #$20
        .a16
        and     #$00FF
        tax
        sep     #$20
        .a8
        lda     ln_px
        sta     item_x,x
        lda     w_px
        sta     item_w,x
        ; Primary byte: cell_base if != 0 else cell_above/below/tone
        lda     ctx + ThaiCtx::cell_base
        bne     :+
        lda     ctx + ThaiCtx::cell_tone
        bne     :+
        lda     ctx + ThaiCtx::cell_above
        bne     :+
        lda     ctx + ThaiCtx::cell_below
:       sta     item_tis,x
        lda     ctx + ThaiCtx::cell_base_wtt
        sta     item_wtt,x
        lda     ctx + ThaiCtx::cell_flags
        sta     item_flags,x
        inc     cur_cnt
        rep     #$20
        .a16
        lda     ln_px
        clc
        adc     w_px
        sta     ln_px
        sep     #$20
        .a8
        bra     @mc_loop

@select_item16:
        sep     #$20
        .a8
@select_item:
        lda     cur_cnt
        bne     @has_items
        stz     cur_idx
        stz     cur_x
        lda     #8
        sta     cur_w
        plb
        rts
@has_items:
        lda     cur_idx
        cmp     cur_cnt
        bcc     :+
        lda     cur_cnt
        dec     a
        sta     cur_idx
:       rep     #$20
        .a16
        and     #$00FF
        tax
        sep     #$20
        .a8
        lda     item_x,x
        sta     cur_x
        lda     item_w,x
        sta     cur_w
        lda     item_tis,x
        sta     cur_tis
        lda     item_wtt,x
        sta     cur_wtt
        lda     item_flags,x
        sta     cur_flags
        plb
        rts

; ---------------------------------------------------------------------------
; UploadCanvasForcedBlank: DMA 11,520 B 2bpp canvas to VRAM $1008 (tile 1..720)
; ---------------------------------------------------------------------------
UploadCanvasForcedBlank:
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
        lda     #$1008
        sta     VMADDL
        lda     #.loword(canvas2bpp)
        sta     A1T0L
        lda     #CANVAS_BYTES
        sta     DAS0L
        sep     #$20
        .a8
        lda     #$01
        sta     DMAP0
        lda     #$18
        sta     BBAD0
        lda     #.bankbyte(canvas2bpp)
        sta     A1B0
        lda     #$01
        sta     MDMAEN
        plb
        rts

UploadPalettes:
        .a8
        .i16
        phb
        lda     #$00
        pha
        plb
        ; BG3 palette (CGRAM 0..3)
        stz     CGADD
        lda     theme_id
        bne     @t1
        ldx     #.loword(PalTheme0_BG3)
        bra     @do_bg3
@t1:    ldx     #.loword(PalTheme1_BG3)
@do_bg3:
        lda     #$00
        sta     DMAP0
        lda     #$22
        sta     BBAD0
        stx     A1T0L
        lda     #.bankbyte(PalTheme0_BG3)
        sta     A1B0
        ldx     #8
        stx     DAS0L
        lda     #$01
        sta     MDMAEN

        ; BG1 HUD palette 1 (CGRAM 16..31)
        lda     #16
        sta     CGADD
        ldx     #.loword(PalHud)
        stx     A1T0L
        ldx     #32
        stx     DAS0L
        lda     #$01
        sta     MDMAEN

        ; OBJ palette 0 (CGRAM 128..131)
        lda     #128
        sta     CGADD
        ldx     #.loword(PalObj)
        stx     A1T0L
        ldx     #8
        stx     DAS0L
        lda     #$01
        sta     MDMAEN
        plb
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
        pha
        lda     f:$004210       ; RDNMI
        lda     #$01
        sta     nmi_flag
        pla
IrqStub:
        rti
