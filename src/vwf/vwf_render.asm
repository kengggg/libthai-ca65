; src/vwf/vwf_render.asm - thai_vwf_render_cell, _line, _box (2bpp & 4bpp, JSL/RTL)
.p816
THAI_VWF_IMPL = 1
.include "thai_ctx.inc"
.include "thai_core.inc"
.include "thai_vwf.inc"
.include "thai_brk.inc"

.import vwf_blit_glyph_2bpp, vwf_blit_glyph_4bpp
.import thai_vwf_measure_cell, thai_vwf_measure_word
.export thai_vwf_render_cell, thai_vwf_render_line, thai_vwf_render_box

RC_LINEY    = 1
RC_PDX      = 2
RC_PDY      = 3
RC_PCOL     = 4
RC_BGLYPH   = 5
RC_FLAGS    = 6
RC_BADV     = 7
RC_BPP      = 8
RC_PENX     = 9
RC_ABOVE    = 11
RC_BELOW    = 12
RC_TONE     = 13
RC_GID      = 14
RC_MBELOW   = 15
RC_MLIFT    = 16
RC_SIZE     = 16

.segment "THAI_VWF_CODE"

; ---------------------------------------------------------------------------
; thai_vwf_render_cell:
;   In (.a8 .i16): A = ctx bank, X = ctx ptr; ctx.cell_* populated, pen_x & cur_line set
;   Out: C=0 drawn & ctx.pen_x advanced; C=1 would overflow box_width_px (not drawn)
; ---------------------------------------------------------------------------
thai_vwf_render_cell:
        .a8
        .i16
        phb
        stx     thai_ctx_ptr
        sta     thai_ctx_ptr+2

        jsl     thai_vwf_measure_cell
        rep     #$20
        .a16
        txa
        sta     thai_tmp0
        ldy     #ThaiCtx::pen_x
        lda     [thai_ctx_ptr],y
        clc
        adc     thai_tmp0
        ldy     #ThaiCtx::box_width_px
        cmp     [thai_ctx_ptr],y
        bcc     @fits
        beq     @fits
        sep     #$20
        .a8
        sec
        plb
        rtl

@fits:
        .a16
        tsc
        sec
        sbc     #RC_SIZE
        tcs

        ldy     #ThaiCtx::pen_x
        lda     [thai_ctx_ptr],y
        sta     RC_PENX,s
        sep     #$20
        .a8

        ldy     #ThaiCtx::cur_line
        lda     [thai_ctx_ptr],y
        asl     a
        asl     a
        asl     a
        sta     RC_LINEY,s
        asl     a
        clc
        adc     RC_LINEY,s
        sta     RC_LINEY,s

        ldy     #ThaiCtx::bpp
        lda     [thai_ctx_ptr],y
        sta     RC_BPP,s
        ldy     #ThaiCtx::cell_flags
        lda     [thai_ctx_ptr],y
        sta     RC_FLAGS,s
        ldy     #ThaiCtx::cell_above
        lda     [thai_ctx_ptr],y
        sta     RC_ABOVE,s
        ldy     #ThaiCtx::cell_below
        lda     [thai_ctx_ptr],y
        sta     RC_BELOW,s
        ldy     #ThaiCtx::cell_tone
        lda     [thai_ctx_ptr],y
        sta     RC_TONE,s

        ldy     #ThaiCtx::cell_base
        lda     [thai_ctx_ptr],y
        beq     @set_bglyph
        cmp     #$21
        bcc     @non_drawing
        sta     thai_b0
        lda     RC_FLAGS,s
        and     #CELL_FLAG_FOOTLESS
        beq     @use_b0
        lda     thai_b0
        cmp     #$AD
        bne     @chk_foot_b0
        lda     #TVWF_GLYPH_YO_FOOTLESS
        bra     @set_bglyph
@chk_foot_b0:
        cmp     #$B0
        bne     @use_b0
        lda     #TVWF_GLYPH_THO_FOOTLESS
        bra     @set_bglyph
@use_b0:
        lda     thai_b0
@set_bglyph:
        sta     RC_BGLYPH,s

        lda     #$00
        sta     RC_BADV,s
        lda     RC_BGLYPH,s
        beq     @check_shadow
        jsr     LoadFontMetaPtr
        rep     #$20
        .a16
        lda     RC_BGLYPH,s
        and     #$00FF
        asl     a
        asl     a
        asl     a
        inc     a
        tay
        sep     #$20
        .a8
        lda     [thai_fnt_ptr],y
        sta     RC_BADV,s

@check_shadow:
        ldy     #ThaiCtx::vwf_flags
        lda     [thai_ctx_ptr],y
        and     #VWF_FLAG_SHADOW_EN
        beq     @pass_fg
        ldy     #ThaiCtx::plane_sh_mask
        lda     [thai_ctx_ptr],y
        beq     @pass_fg
        sta     RC_PCOL,s
        lda     #$01
        sta     RC_PDX,s
        sta     RC_PDY,s
        jsr     RenderCellPass

@pass_fg:
        ldy     #ThaiCtx::plane_fg_mask
        lda     [thai_ctx_ptr],y
        sta     RC_PCOL,s
        lda     #$00
        sta     RC_PDX,s
        sta     RC_PDY,s
        jsr     RenderCellPass

@non_drawing:
        ldy     #ThaiCtx::cell_px_w
        lda     [thai_ctx_ptr],y
        rep     #$20
        .a16
        and     #$00FF
        clc
        adc     RC_PENX,s
        ldy     #ThaiCtx::pen_x
        sta     [thai_ctx_ptr],y
        tsc
        clc
        adc     #RC_SIZE
        tcs
        sep     #$20
        .a8
        clc
        plb
        rtl

LoadFontMetaPtr:
        .a8
        .i16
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
        rts

RenderCellPass:
        .a8
        .i16
        lda     RC_BGLYPH+2,s
        beq     @rc_above
        sta     RC_GID+2,s
        jsr     DrawBaseAtPenX

@rc_above:
        lda     RC_ABOVE+2,s
        beq     @rc_below
        sta     RC_GID+2,s
        lda     #$00
        sta     RC_MBELOW+2,s
        sta     RC_MLIFT+2,s
        jsr     DrawMarkGlyph

@rc_below:
        lda     RC_BELOW+2,s
        beq     @rc_tone
        sta     RC_GID+2,s
        lda     #$01
        sta     RC_MBELOW+2,s
        lda     #$00
        sta     RC_MLIFT+2,s
        jsr     DrawMarkGlyph

@rc_tone:
        lda     RC_TONE+2,s
        beq     @rc_am
        sta     RC_GID+2,s
        lda     #$00
        sta     RC_MBELOW+2,s
        lda     RC_ABOVE+2,s
        beq     :+
        lda     #$01
:       sta     RC_MLIFT+2,s
        jsr     DrawMarkGlyph

@rc_am:
        lda     RC_FLAGS+2,s
        and     #CELL_FLAG_DECOMP_AM
        beq     @rc_done
        lda     #$D2
        sta     RC_GID+2,s
        lda     RC_BADV+2,s
        rep     #$20
        .a16
        and     #$00FF
        clc
        adc     RC_PENX+2,s
        sta     thai_tmp3
        sep     #$20
        .a8
        jsr     DrawSpacingAtTmp3
@rc_done:
        rts

DrawBaseAtPenX:
        .a8
        .i16
        rep     #$20
        .a16
        lda     RC_PENX+4,s
        sta     thai_tmp3
        sep     #$20
        .a8
DrawSpacingAtTmp3:
        jsr     LoadFontMetaPtr
        rep     #$20
        .a16
        lda     RC_GID+4,s
        and     #$00FF
        asl     a
        asl     a
        asl     a
        clc
        adc     #4
        tay
        sep     #$20
        .a8
        lda     [thai_fnt_ptr],y ; height
        bne     :+
        rts
:       sta     thai_b1
        iny
        iny
        rep     #$20
        .a16
        lda     [thai_fnt_ptr],y ; bitmap_offset
        ldy     #ThaiCtx::font_ptr
        clc
        adc     [thai_ctx_ptr],y
        clc
        adc     #TVWF_OFF_BITMAP_BLOB
        sta     thai_src_ptr
        sep     #$20
        .a8
        ldy     #ThaiCtx::font_ptr+2
        lda     [thai_ctx_ptr],y
        sta     thai_src_ptr+2

        rep     #$20
        .a16
        lda     RC_GID+4,s
        and     #$00FF
        asl     a
        asl     a
        asl     a
        inc     a
        inc     a
        tay
        sep     #$20
        .a8
        lda     [thai_fnt_ptr],y ; x_offset
        rep     #$20
        .a16
        and     #$00FF
        cmp     #$0080
        bcc     :+
        ora     #$FF00
:       clc
        adc     thai_tmp3
        sta     thai_tmp3
        lda     RC_PDX+4,s
        and     #$00FF
        clc
        adc     thai_tmp3
        sta     thai_tmp3
        sep     #$20
        .a8

        iny                     ; y_offset
        lda     [thai_fnt_ptr],y
        clc
        adc     RC_LINEY+4,s
        clc
        adc     RC_PDY+4,s
        sta     thai_b0

        lda     RC_PCOL+4,s
        sta     thai_b2

        lda     RC_BPP+4,s
        cmp     #4
        beq     @b4
        jsl     vwf_blit_glyph_2bpp
        rts
@b4:    jsl     vwf_blit_glyph_4bpp
        rts

DrawMarkGlyph:
        .a8
        .i16
        jsr     LoadFontMetaPtr
        rep     #$20
        .a16
        lda     RC_GID+4,s
        and     #$00FF
        asl     a
        asl     a
        asl     a
        tay
        sep     #$20
        .a8
        lda     [thai_fnt_ptr],y ; m_width
        sta     thai_b0
        iny
        iny
        lda     [thai_fnt_ptr],y ; m_xoff
        sta     thai_b1
        iny
        lda     [thai_fnt_ptr],y ; m_yoff
        sta     thai_b2
        iny
        iny
        lda     [thai_fnt_ptr],y ; m_tall_alt
        sta     thai_b3

        lda     RC_BGLYPH+4,s
        bne     @lookup_anchor
        lda     #4
        bra     @got_anchor
@lookup_anchor:
        rep     #$20
        .a16
        ldy     #ThaiCtx::font_ptr
        lda     [thai_ctx_ptr],y
        clc
        adc     #TVWF_OFF_ANCHOR_TBL
        sta     thai_fnt_ptr
        lda     RC_BGLYPH+4,s
        and     #$00FF
        tay
        sep     #$20
        .a8
        lda     [thai_fnt_ptr],y
@got_anchor:
        rep     #$20
        .a16
        and     #$00FF
        inc     a
        clc
        adc     RC_PENX+4,s
        sta     thai_tmp3
        lda     thai_b0
        and     #$00FF
        sta     thai_tmp0
        lda     thai_tmp3
        sec
        sbc     thai_tmp0
        sta     thai_tmp3
        lda     thai_b1
        and     #$00FF
        cmp     #$0080
        bcc     :+
        ora     #$FF00
:       clc
        adc     thai_tmp3
        sta     thai_tmp3
        sep     #$20
        .a8

        lda     RC_MBELOW+4,s
        bne     @skip_tall
        lda     RC_FLAGS+4,s
        and     #CELL_FLAG_TALL
        beq     @skip_tall
        lda     thai_b3
        beq     @tall_dx
        sta     RC_GID+4,s
        bra     @skip_tall
@tall_dx:
        rep     #$20
        .a16
        lda     thai_tmp3
        clc
        adc     #$FFFE
        sta     thai_tmp3
        sep     #$20
        .a8
@skip_tall:
        rep     #$20
        .a16
        lda     RC_PDX+4,s
        and     #$00FF
        clc
        adc     thai_tmp3
        sta     thai_tmp3
        sep     #$20
        .a8

        lda     RC_MLIFT+4,s
        beq     @use_myoff
        lda     #TVWF_TONE_LIFT_Y
        bra     @got_my
@use_myoff:
        lda     thai_b2
@got_my:
        clc
        adc     RC_LINEY+4,s
        sta     thai_b0
        lda     RC_MBELOW+4,s
        beq     @no_desc
        lda     RC_FLAGS+4,s
        and     #CELL_FLAG_DESC
        beq     @no_desc
        lda     thai_b0
        clc
        adc     #TVWF_DESC_BELOW_DY
        sta     thai_b0
@no_desc:
        lda     thai_b0
        clc
        adc     RC_PDY+4,s
        sta     thai_b0

        jsr     LoadFontMetaPtr
        rep     #$20
        .a16
        lda     RC_GID+4,s
        and     #$00FF
        asl     a
        asl     a
        asl     a
        clc
        adc     #4
        tay
        sep     #$20
        .a8
        lda     [thai_fnt_ptr],y ; height
        bne     :+
        rts
:       sta     thai_b1
        iny
        iny
        rep     #$20
        .a16
        lda     [thai_fnt_ptr],y ; bitmap_offset
        ldy     #ThaiCtx::font_ptr
        clc
        adc     [thai_ctx_ptr],y
        clc
        adc     #TVWF_OFF_BITMAP_BLOB
        sta     thai_src_ptr
        sep     #$20
        .a8
        ldy     #ThaiCtx::font_ptr+2
        lda     [thai_ctx_ptr],y
        sta     thai_src_ptr+2

        lda     RC_PCOL+4,s
        sta     thai_b2

        lda     RC_BPP+4,s
        cmp     #4
        beq     @mb4
        jsl     vwf_blit_glyph_2bpp
        rts
@mb4:   jsl     vwf_blit_glyph_4bpp
        rts

; ---------------------------------------------------------------------------
; thai_vwf_render_line:
;   In (.a8 .i16): A = ctx bank, X = ctx ptr, Y = byte len at ctx.text_ptr, ctx.cur_line set
; ---------------------------------------------------------------------------
thai_vwf_render_line:
        .a8
        .i16
        phb
        stx     thai_ctx_ptr
        sta     thai_ctx_ptr+2
        sty     thai_tmp3

        rep     #$20
        .a16
        ldy     #ThaiCtx::text_end
        lda     [thai_ctx_ptr],y
        pha
        ldy     #ThaiCtx::text_ptr
        lda     [thai_ctx_ptr],y
        pha
        clc
        adc     thai_tmp3
        ldy     #ThaiCtx::text_end
        sta     [thai_ctx_ptr],y
        lda     #$0000
        ldy     #ThaiCtx::pen_x
        sta     [thai_ctx_ptr],y
        sep     #$20
        .a8
        ldy     #ThaiCtx::last_cells
        sta     [thai_ctx_ptr],y

@rl_loop:
        lda     thai_ctx_ptr+2
        ldx     thai_ctx_ptr
        jsl     thai_next_cell
        bcs     @rl_done
        lda     thai_ctx_ptr+2
        ldx     thai_ctx_ptr
        jsl     thai_vwf_render_cell
        bcs     @rl_done
        ldy     #ThaiCtx::last_cells
        lda     [thai_ctx_ptr],y
        inc     a
        sta     [thai_ctx_ptr],y
        bra     @rl_loop

@rl_done:
        rep     #$20
        .a16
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

; ---------------------------------------------------------------------------
; thai_vwf_render_box:
;   In (.a8 .i16): A = ctx bank, X = ctx ptr; ctx.text_ptr..ctx.text_end set.
;   Word-wraps & renders up to ctx.max_lines lines using $1F soft-breaks (0 B DAWG).
;   Out: A = lines rendered, C=1 if EOF reached, C=0 if more text remains.
; ---------------------------------------------------------------------------
thai_vwf_render_box:
        .a8
        .i16
        phb
        stx     thai_ctx_ptr
        sta     thai_ctx_ptr+2

        rep     #$20
        .a16
        tsc
        sec
        sbc     #12
        tcs
        ldy     #ThaiCtx::text_end
        lda     [thai_ctx_ptr],y
        sta     11,s
        lda     #$0000
        ldy     #ThaiCtx::pen_x
        sta     [thai_ctx_ptr],y
        sep     #$20
        .a8
        ldy     #ThaiCtx::cur_line
        sta     [thai_ctx_ptr],y
        sta     1,s
        sta     10,s
        ldy     #ThaiCtx::max_lines
        lda     [thai_ctx_ptr],y
        sta     2,s

@rb_tok_loop:
        lda     thai_ctx_ptr+2
        ldx     thai_ctx_ptr
        jsl     thai_brk_prebreak_next
        bcc     @rb_got_tok
        lda     #$01
        sta     10,s
        jmp     @rb_finish

@rb_got_tok:
        sta     9,s
        rep     #$20
        .a16
        tya
        sta     3,s
        txa
        sta     5,s
        ldy     #ThaiCtx::text_ptr
        lda     [thai_ctx_ptr],y
        sta     7,s
        sep     #$20
        .a8

        lda     9,s
        cmp     #$0A
        bne     @rb_chk_space
        lda     5,s
        cmp     #$01
        bne     @rb_chk_space
        jmp     @rb_newline

@rb_chk_space:
        lda     9,s
        cmp     #$20
        bne     @rb_measure
        rep     #$20
        .a16
        ldy     #ThaiCtx::pen_x
        lda     [thai_ctx_ptr],y
        sep     #$20
        .a8
        bne     @rb_measure
        lda     5,s
        cmp     #$01
        beq     @rb_tok_loop

@rb_measure:
        rep     #$20
        .a16
        lda     3,s
        ldy     #ThaiCtx::text_ptr
        sta     [thai_ctx_ptr],y
        lda     5,s
        tay
        sep     #$20
        .a8
        lda     thai_ctx_ptr+2
        ldx     thai_ctx_ptr
        jsl     thai_vwf_measure_word
        rep     #$20
        .a16
        ldy     #ThaiCtx::pen_x
        lda     [thai_ctx_ptr],y
        beq     @rb_draw_tok
        txa
        clc
        adc     [thai_ctx_ptr],y
        ldy     #ThaiCtx::box_width_px
        cmp     [thai_ctx_ptr],y
        bcc     @rb_draw_tok
        beq     @rb_draw_tok

        sep     #$20
        .a8
        lda     1,s
        inc     a
        cmp     2,s
        bcc     @rb_wrap_ok
        rep     #$20
        .a16
        lda     3,s
        ldy     #ThaiCtx::text_ptr
        sta     [thai_ctx_ptr],y
        sep     #$20
        .a8
        lda     1,s
        inc     a
        sta     1,s
        jmp     @rb_finish_no_eof

@rb_wrap_ok:
        sta     1,s
        ldy     #ThaiCtx::cur_line
        sta     [thai_ctx_ptr],y
        rep     #$20
        .a16
        lda     #$0000
        ldy     #ThaiCtx::pen_x
        sta     [thai_ctx_ptr],y
        sep     #$20
        .a8
        lda     9,s
        cmp     #$20
        bne     @rb_draw_tok8
        lda     5,s
        cmp     #$01
        bne     @rb_draw_tok8
        rep     #$20
        .a16
        lda     7,s
        ldy     #ThaiCtx::text_ptr
        sta     [thai_ctx_ptr],y
        sep     #$20
        .a8
        jmp     @rb_tok_loop

@rb_draw_tok:
        sep     #$20
        .a8
@rb_draw_tok8:
        rep     #$20
        .a16
        lda     3,s
        ldy     #ThaiCtx::text_ptr
        sta     [thai_ctx_ptr],y
        clc
        adc     5,s
        ldy     #ThaiCtx::text_end
        sta     [thai_ctx_ptr],y
        sep     #$20
        .a8

@rb_cell_loop:
        lda     thai_ctx_ptr+2
        ldx     thai_ctx_ptr
        jsl     thai_next_cell
        bcs     @rb_tok_done
        lda     thai_ctx_ptr+2
        ldx     thai_ctx_ptr
        jsl     thai_vwf_render_cell
        bcc     @rb_cell_loop

@rb_tok_done:
        rep     #$20
        .a16
        lda     11,s
        ldy     #ThaiCtx::text_end
        sta     [thai_ctx_ptr],y
        lda     7,s
        ldy     #ThaiCtx::text_ptr
        sta     [thai_ctx_ptr],y
        sep     #$20
        .a8
        jmp     @rb_tok_loop

@rb_newline:
        rep     #$20
        .a16
        lda     7,s
        ldy     #ThaiCtx::text_ptr
        sta     [thai_ctx_ptr],y
        lda     #$0000
        ldy     #ThaiCtx::pen_x
        sta     [thai_ctx_ptr],y
        sep     #$20
        .a8
        lda     1,s
        inc     a
        sta     1,s
        cmp     2,s
        bcs     @rb_finish_no_eof
        ldy     #ThaiCtx::cur_line
        sta     [thai_ctx_ptr],y
        jmp     @rb_tok_loop

@rb_finish:
        rep     #$20
        .a16
        ldy     #ThaiCtx::pen_x
        lda     [thai_ctx_ptr],y
        sep     #$20
        .a8
        beq     @rb_ret
        lda     1,s
        inc     a
        sta     1,s
        bra     @rb_ret

@rb_finish_no_eof:
        lda     #$00
        sta     10,s

@rb_ret:
        rep     #$20
        .a16
        lda     11,s
        ldy     #ThaiCtx::text_end
        sta     [thai_ctx_ptr],y
        sep     #$20
        .a8
        lda     1,s
        sta     thai_b0         ; lines rendered
        lda     10,s
        sta     thai_b1         ; eof_flag
        rep     #$20
        .a16
        tsc
        clc
        adc     #12
        tcs
        sep     #$20
        .a8
        lda     thai_b1
        lsr     a               ; C = eof_flag
        lda     thai_b0         ; A = lines rendered
        plb
        rtl
