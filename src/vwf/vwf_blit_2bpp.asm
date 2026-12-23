; src/vwf/vwf_blit_2bpp.asm - Arbitrary-color 2bpp planar tile blitter (16 B/tile)
.p816
THAI_VWF_IMPL = 1
.include "thai_ctx.inc"
.include "thai_vwf.inc"

.export vwf_blit_glyph_2bpp

; Internal JSR-compatible (or JSL) entry:
;   In (.a8 .i16):
;     thai_ctx_ptr = 24-bit ptr to ThaiCtx
;     thai_tmp3    = gx (signed 16-bit pixel X)
;     thai_b0      = gy (unsigned 8-bit pixel Y)
;     thai_b1      = height (1..24)
;     thai_b2      = color (2-bit: 0..3)
;     thai_src_ptr = 24-bit ptr to 1bpp glyph bitmap bytes
.segment "THAI_VWF_CODE"

vwf_blit_glyph_2bpp:
        .a8
        .i16
        ; Allocate 10 bytes stack frame:
        ;   1,s = row_idx (0..height-1)
        ;   2,s = shift (gx & 7)
        ;   3,s = col (gx >> 3)
        ;   4,s = tiles_per_row
        ;   5,s = max_y_px (max_lines * 24)
        ;   6,s = color (0..3)
        ;   7,s = mask_L
        ;   8,s = mask_R
        ;   9,s..10,s = row_stride (tiles_per_row * 16)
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

        ; col = gx >> 3, shift = gx & 7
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

        ; row_stride = tiles_per_row * 16
        rep     #$20
        .a16
        and     #$00FF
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
        asl     a               ; * 8
        sta     5,s
        asl     a               ; * 16
        clc
        adc     5,s             ; * 24
        sta     5,s

        lda     thai_b2
        sta     6,s             ; color
        lda     #$00
        sta     1,s             ; row_idx = 0

        ; Load buf_ptr bank into thai_dst_ptr+2
        ldy     #ThaiCtx::buf_ptr+2
        lda     [thai_ctx_ptr],y
        sta     thai_dst_ptr+2

@row_loop:
        lda     1,s
        cmp     thai_b1
        bcc     :+
        jmp     @exit8
:

        ; cur_y = gy + row_idx; clip against max_y_px
        clc
        adc     thai_b0
        cmp     5,s
        bcc     :+
        jmp     @next_row
:
        sta     thai_b3         ; b3 = cur_y

        ; Read 1bpp glyph row byte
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

        ; Shift into 16-bit window: W = (bits << 8) >> shift
        sta     thai_tmp0+1
        stz     thai_tmp0
        lda     2,s             ; shift (0..7)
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

        ; Compute tile byte offset:
        ;   tile_row = cur_y >> 3
        ;   tile_off = tile_row * row_stride + col * 16 + (cur_y & 7) * 2
        lda     thai_b3
        lsr     a
        lsr     a
        lsr     a               ; tile_row (0..26)
        rep     #$20
        .a16
        stz     thai_tmp1       ; acc = tile_row * row_stride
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
        lda     3,s             ; col
        and     #$00FF
        asl     a
        asl     a
        asl     a
        asl     a               ; col * 16
        clc
        adc     thai_tmp1
        sta     thai_tmp1
        lda     thai_b3
        and     #$0007
        asl     a               ; (cur_y & 7) * 2
        clc
        adc     thai_tmp1
        ldy     #ThaiCtx::buf_ptr
        clc
        adc     [thai_ctx_ptr],y
        sta     thai_dst_ptr
        sep     #$20
        .a8

        ; Blit mask_L into left tile at [thai_dst_ptr]
        lda     7,s
        beq     @try_right
        ldy     #$0000
        jsr     @blit_2planes

@try_right:
        lda     8,s
        beq     @next_row
        ; Check col + 1 < tiles_per_row
        lda     3,s
        inc     a
        cmp     4,s
        bcs     @next_row
        ; Right tile is +16 bytes from left tile
        lda     8,s
        ldy     #$0010
        jsr     @blit_2planes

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

; Local JSR: A = mask, Y = byte offset from thai_dst_ptr, color at 6+2,s = 8,s
@blit_2planes:
        .a8
        .i16
        sta     thai_tmp2       ; mask
        eor     #$FF
        sta     thai_tmp2+1     ; ~mask
        ; Plane 0 (at Y)
        lda     8,s             ; color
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
@p1:
        iny                     ; Plane 1 (at Y+1)
        lda     8,s             ; color
        and     #$02
        beq     @p1_clr
        lda     [thai_dst_ptr],y
        ora     thai_tmp2
        sta     [thai_dst_ptr],y
        rts
@p1_clr:
        lda     [thai_dst_ptr],y
        and     thai_tmp2+1
        sta     [thai_dst_ptr],y
        rts
