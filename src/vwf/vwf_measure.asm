; src/vwf/vwf_measure.asm - thai_vwf_measure_cell & thai_vwf_measure_word (JSL/RTL)
.p816
THAI_VWF_IMPL = 1
.include "thai_ctx.inc"
.include "thai_core.inc"
.include "thai_vwf.inc"

.export thai_vwf_measure_cell, thai_vwf_measure_word

.segment "THAI_VWF_CODE"

; ---------------------------------------------------------------------------
; thai_vwf_measure_cell:
;   In (.a8 .i16): A = ctx bank, X = ctx ptr; ctx.cell_* populated
;   Out: X = pixel advance width of cell, stored in ctx.cell_px_w, C=0
; ---------------------------------------------------------------------------
thai_vwf_measure_cell:
        .a8
        .i16
        phb
        stx     thai_ctx_ptr
        sta     thai_ctx_ptr+2

        ; Load font_ptr into thai_fnt_ptr (point to GLYPH_META = font_ptr + TVWF_OFF_GLYPH_META)
        rep     #$20
        .a16
        ldy     #ThaiCtx::font_ptr
        lda     [thai_ctx_ptr],y
        clc
        adc     #TVWF_OFF_GLYPH_META
        sta     thai_fnt_ptr
        sep     #$20
        .a8
        ldy     #ThaiCtx::font_ptr+2
        lda     [thai_ctx_ptr],y
        sta     thai_fnt_ptr+2

        ; Check cell_base
        ldy     #ThaiCtx::cell_base
        lda     [thai_ctx_ptr],y
        bne     @has_base

        ; Bare combining mark: 6 px fallback advance
        lda     #TVWF_BARE_MARK_ADV
        ldy     #ThaiCtx::cell_px_w
        sta     [thai_ctx_ptr],y
        ldx     #TVWF_BARE_MARK_ADV
        clc
        plb
        rtl

@has_base:
        ; Non-printing control chars ($00, $0A, $1F) -> 0 px
        cmp     #$20
        beq     @is_space
        bcc     @zero_px

        ; Check footless swap ($AD -> $FC, $B0 -> $FD)
        sta     thai_b0
        ldy     #ThaiCtx::cell_flags
        lda     [thai_ctx_ptr],y
        sta     thai_b1         ; b1 = cell_flags
        and     #CELL_FLAG_FOOTLESS
        beq     @lookup_base
        lda     thai_b0
        cmp     #$AD
        bne     @chk_b0
        lda     #TVWF_GLYPH_YO_FOOTLESS
        sta     thai_b0
        bra     @lookup_base
@chk_b0:
        cmp     #$B0
        bne     @lookup_base
        lda     #TVWF_GLYPH_THO_FOOTLESS
        sta     thai_b0

@lookup_base:
        ; Read GLYPH_META[b0].x_advance (offset +1)
        rep     #$20
        .a16
        lda     thai_b0
        and     #$00FF
        asl     a
        asl     a
        asl     a
        inc     a               ; +1 = x_advance
        tay
        sep     #$20
        .a8
        lda     [thai_fnt_ptr],y
        sta     thai_b2         ; advance

        ; If CELL_FLAG_DECOMP_AM set, add GLYPH_META[$D2].x_advance
        lda     thai_b1
        and     #CELL_FLAG_DECOMP_AM
        beq     @store_adv
        ldy     #($D2 * 8) + 1
        lda     [thai_fnt_ptr],y
        clc
        adc     thai_b2
        sta     thai_b2

@store_adv:
        lda     thai_b2
        ldy     #ThaiCtx::cell_px_w
        sta     [thai_ctx_ptr],y
        rep     #$20
        .a16
        and     #$00FF
        tax
        sep     #$20
        .a8
        clc
        plb
        rtl

@is_space:
        lda     #TVWF_SPACE_ADV
        ldy     #ThaiCtx::cell_px_w
        sta     [thai_ctx_ptr],y
        ldx     #TVWF_SPACE_ADV
        clc
        plb
        rtl

@zero_px:
        lda     #$00
        ldy     #ThaiCtx::cell_px_w
        sta     [thai_ctx_ptr],y
        ldx     #$0000
        clc
        plb
        rtl

; ---------------------------------------------------------------------------
; thai_vwf_measure_word:
;   In (.a8 .i16): A = ctx bank, X = ctx ptr, Y = byte length of slice at ctx.text_ptr
;   Does NOT mutate ctx.text_ptr or ctx.text_end.
;   Out: X = total pixel width of slice, C=0
; ---------------------------------------------------------------------------
thai_vwf_measure_word:
        .a8
        .i16
        phb
        stx     thai_ctx_ptr
        sta     thai_ctx_ptr+2

        sty     thai_tmp3       ; byte length
        rep     #$20
        .a16
        ldy     #ThaiCtx::text_end
        lda     [thai_ctx_ptr],y
        pha                     ; 5,s = orig text_end
        ldy     #ThaiCtx::text_ptr
        lda     [thai_ctx_ptr],y
        pha                     ; 3,s = orig text_ptr
        clc
        adc     thai_tmp3
        ldy     #ThaiCtx::text_end
        sta     [thai_ctx_ptr],y
        lda     #$0000
        pha                     ; 1,s = total_px
        sep     #$20
        .a8

@mw_loop:
        lda     thai_ctx_ptr+2
        ldx     thai_ctx_ptr
        jsl     thai_next_cell
        bcs     @mw_done
        lda     thai_ctx_ptr+2
        ldx     thai_ctx_ptr
        jsl     thai_vwf_measure_cell
        rep     #$20
        .a16
        txa
        clc
        adc     1,s
        sta     1,s
        sep     #$20
        .a8
        bra     @mw_loop

@mw_done:
        rep     #$20
        .a16
        pla
        tax                     ; X = total_px
        pla
        ldy     #ThaiCtx::text_ptr
        sta     [thai_ctx_ptr],y
        pla
        ldy     #ThaiCtx::text_end
        sta     [thai_ctx_ptr],y
        sep     #$20
        .a8
        clc
        plb
        rtl
