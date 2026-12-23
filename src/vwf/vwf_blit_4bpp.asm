; src/vwf/vwf_blit_4bpp.asm - Arbitrary-color 4bpp planar tile blitter (32 B/tile)
.p816
THAI_VWF_IMPL = 1
.include "thai_ctx.inc"
.include "thai_vwf.inc"

.export vwf_blit_glyph_4bpp

; Same JSL entry as vwf_blit_glyph_2bpp:
;   thai_ctx_ptr = 24-bit ptr to ThaiCtx
;   thai_tmp3    = gx (signed 16-bit)
;   thai_b0      = gy (unsigned 8-bit)
;   thai_b1      = height (1..24)
;   thai_b2      = color (4-bit: 0..15)
;   thai_src_ptr = 24-bit ptr to 1bpp glyph bitmap bytes
.segment "THAI_VWF_CODE"

vwf_blit_glyph_4bpp:
        .a8
        .i16
        rep     #$20
        .a16
        tsc
        sec
        sbc     #11
        tcs
        sep     #$20
        .a8
        lda     #$00
        sta     11,s            ; left_clip = 0
        rep     #$20
        .a16

        ; Clip check: gx >= box_width_px -> done.
        ; gx in -7..-1: draw at x=0 with the leftmost -gx glyph columns dropped
        ; (marks anchored right of a base can start left of pen_x = 0).
        ; gx <= -8: fully off the left edge -> done.
        lda     thai_tmp3
        bpl     @gx_nonneg
        clc
        adc     #8
        beq     @j_ex16
        bmi     @j_ex16
        sep     #$20
        .a8
        eor     #$FF
        inc     a
        clc
        adc     #8              ; left_clip = -gx (1..7)
        sta     11,s
        rep     #$20
        .a16
        lda     #$0000
        sta     thai_tmp3       ; draw from x = 0
@gx_nonneg:
        ldy     #ThaiCtx::box_width_px
        cmp     [thai_ctx_ptr],y
        bcc     :+
@j_ex16: jmp    @exit16
:

        sep     #$20
        .a8
        lda     thai_tmp3
        and     #$07
        sta     2,s             ; shift
        lda     thai_tmp3
        lsr     a
        lsr     a
        lsr     a
        sta     3,s             ; col

        ldy     #ThaiCtx::tiles_per_row
        lda     [thai_ctx_ptr],y
        sta     4,s             ; tiles_per_row

        ; row_stride = tiles_per_row * 32
        rep     #$20
        .a16
        and     #$00FF
        asl     a
        asl     a
        asl     a
        asl     a
        asl     a
        sta     9,s             ; row_stride
        sep     #$20
        .a8

        ; max_y_px = max_lines * 24
        ldy     #ThaiCtx::max_lines
        lda     [thai_ctx_ptr],y
        asl     a
        asl     a
        asl     a
        sta     5,s
        asl     a
        clc
        adc     5,s
        sta     5,s

        lda     thai_b2
        sta     6,s             ; color (0..15)
        lda     #$00
        sta     1,s             ; row_idx = 0

        ldy     #ThaiCtx::buf_ptr+2
        lda     [thai_ctx_ptr],y
        sta     thai_dst_ptr+2

@row_loop:
        lda     1,s
        cmp     thai_b1
        bcc     :+
        jmp     @exit8
:

        clc
        adc     thai_b0
        cmp     5,s
        bcc     :+
        jmp     @next_row
:
        sta     thai_b3         ; cur_y

        rep     #$20
        .a16
        lda     1,s
        and     #$00FF
        tay
        sep     #$20
        .a8
        lda     [thai_src_ptr],y
        bne     :+
        jmp     @next_row
:
        pha
        lda     12,s            ; drop left_clip columns (high bits) when gx < 0 (row byte pushed)
        sta     thai_tmp2
        pla
        ldy     #$0000
        sep     #$10
        .i8
        ldy     thai_tmp2
        beq     @noclip8
@clip_loop:
        asl     a
        dey
        bne     @clip_loop
@noclip8:
        rep     #$10
        .i16
        cmp     #$00
        bne     :+
        jmp     @next_row
:
@noclip:

        sta     thai_tmp0+1
        stz     thai_tmp0
        lda     2,s
        beq     @shifted
        rep     #$20
        .a16
        and     #$00FF
        tax
        lda     thai_tmp0
@sh_loop:
        lsr     a
        dex
        bne     @sh_loop
        sta     thai_tmp0
        sep     #$20
        .a8
@shifted:
        lda     thai_tmp0+1
        sta     7,s             ; mask_L
        lda     thai_tmp0
        sta     8,s             ; mask_R

        ; tile_off = tile_row * row_stride + col * 32 + (cur_y & 7) * 2
        lda     thai_b3
        lsr     a
        lsr     a
        lsr     a
        rep     #$20
        .a16
        stz     thai_tmp1
        and     #$00FF
        beq     @got_tr
        tax
        lda     #$0000
@tr_mul:
        clc
        adc     9,s
        dex
        bne     @tr_mul
        sta     thai_tmp1
@got_tr:
        lda     3,s
        and     #$00FF
        asl     a
        asl     a
        asl     a
        asl     a
        asl     a               ; col * 32
        clc
        adc     thai_tmp1
        sta     thai_tmp1
        lda     thai_b3
        and     #$0007
        asl     a
        clc
        adc     thai_tmp1
        ldy     #ThaiCtx::buf_ptr
        clc
        adc     [thai_ctx_ptr],y
        sta     thai_dst_ptr
        sep     #$20
        .a8

        lda     7,s
        beq     @try_right
        ldy     #$0000
        jsr     @blit_4planes

@try_right:
        lda     8,s
        beq     @next_row
        lda     3,s
        inc     a
        cmp     4,s
        bcs     @next_row
        lda     8,s
        ldy     #$0020          ; right tile is +32 bytes
        jsr     @blit_4planes

@next_row:
        lda     1,s
        inc     a
        sta     1,s
        jmp     @row_loop

@exit16:
        sep     #$20
        .a8
@exit8:
        rep     #$20
        .a16
        tsc
        clc
        adc     #11
        tcs
        sep     #$20
        .a8
        rtl

; Local JSR: A = mask, Y = tile offset (0 or $20), color at 8,s
@blit_4planes:
        .a8
        .i16
        sta     thai_tmp2       ; mask
        eor     #$FF
        sta     thai_tmp2+1     ; ~mask
        ; Plane 0 (+0)
        lda     8,s
        and     #$01
        beq     @p0_clr
        lda     [thai_dst_ptr],y
        ora     thai_tmp2
        sta     [thai_dst_ptr],y
        bra     @p1
@p0_clr:
        lda     [thai_dst_ptr],y
        and     thai_tmp2+1
        sta     [thai_dst_ptr],y
@p1:    iny                     ; Plane 1 (+1)
        lda     8,s
        and     #$02
        beq     @p1_clr
        lda     [thai_dst_ptr],y
        ora     thai_tmp2
        sta     [thai_dst_ptr],y
        bra     @p2
@p1_clr:
        lda     [thai_dst_ptr],y
        and     thai_tmp2+1
        sta     [thai_dst_ptr],y
@p2:    tya                     ; Plane 2 (+16 from plane 0 -> +15 from plane 1)
        rep     #$20
        .a16
        tya
        clc
        adc     #15
        tay
        sep     #$20
        .a8
        lda     8,s
        and     #$04
        beq     @p2_clr
        lda     [thai_dst_ptr],y
        ora     thai_tmp2
        sta     [thai_dst_ptr],y
        bra     @p3
@p2_clr:
        lda     [thai_dst_ptr],y
        and     thai_tmp2+1
        sta     [thai_dst_ptr],y
@p3:    iny                     ; Plane 3 (+17)
        lda     8,s
        and     #$08
        beq     @p3_clr
        lda     [thai_dst_ptr],y
        ora     thai_tmp2
        sta     [thai_dst_ptr],y
        rts
@p3_clr:
        lda     [thai_dst_ptr],y
        and     thai_tmp2+1
        sta     [thai_dst_ptr],y
        rts
