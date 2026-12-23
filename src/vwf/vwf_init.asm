; src/vwf/vwf_init.asm - thai_vwf_init & thai_vwf_clear (JSL/RTL)
.p816
THAI_VWF_IMPL = 1
.include "thai_ctx.inc"
.include "thai_vwf.inc"

.export thai_vwf_init, thai_vwf_clear

.segment "THAI_VWF_CODE"

; ---------------------------------------------------------------------------
; thai_vwf_init:
;   In (.a8 .i16): A = ctx bank, X = ctx ptr
;   Computes tiles_per_row, buf_bytes, plane_fg_mask, plane_sh_mask; resets cur_line, pen_x.
;   Out: C=0 ok, C=1 invalid bpp or box_width_px.
; ---------------------------------------------------------------------------
thai_vwf_init:
        .a8
        .i16
        phb
        stx     thai_ctx_ptr
        sta     thai_ctx_ptr+2

        ; Validate bpp (must be 2 or 4)
        ldy     #ThaiCtx::bpp
        lda     [thai_ctx_ptr],y
        cmp     #2
        beq     @bpp_ok
        cmp     #4
        beq     @bpp_ok
@invalid:
        sec
        plb
        rtl

@bpp_ok:
        sta     thai_b0         ; b0 = bpp (2 or 4)

        ; Validate box_width_px (1..256) and compute tiles_per_row = (box_width_px + 7) >> 3
        rep     #$20
        .a16
        ldy     #ThaiCtx::box_width_px
        lda     [thai_ctx_ptr],y
        beq     @j_inv16
        cmp     #257
        bcc     :+
@j_inv16: jmp   @invalid16
:
        clc
        adc     #$0007
        lsr     a
        lsr     a
        lsr     a
        sta     thai_tmp0       ; tiles_per_row (1..32)
        sep     #$20
        .a8
        ldy     #ThaiCtx::tiles_per_row
        sta     [thai_ctx_ptr],y

        ; Compute total_tiles = tiles_per_row * max_lines * 3
        ; Multiply tiles_per_row * max_lines via small loop (max_lines <= 9)
        ldy     #ThaiCtx::max_lines
        lda     [thai_ctx_ptr],y
        beq     @invalid
        rep     #$20
        .a16
        and     #$00FF
        tax                     ; X = max_lines (16-bit counter)
        stz     thai_tmp1       ; acc = 0
@mul_loop:
        lda     thai_tmp1
        clc
        adc     thai_tmp0
        sta     thai_tmp1
        dex
        bne     @mul_loop

        ; Multiply by 3 (3 tile rows per 24-px Thai line)
        lda     thai_tmp1
        asl     a
        clc
        adc     thai_tmp1       ; total_tiles = tiles_per_row * max_lines * 3

        ; Multiply by 16 (2bpp) or 32 (4bpp)
        asl     a
        asl     a
        asl     a
        asl     a               ; * 16
        sta     thai_tmp1
        sep     #$20
        .a8
        lda     thai_b0
        cmp     #4
        bne     :+
        rep     #$20
        .a16
        lda     thai_tmp1
        asl     a               ; * 32 for 4bpp
        bra     @got_bb
:       rep     #$20
        .a16
        lda     thai_tmp1
@got_bb:
        ldy     #ThaiCtx::buf_bytes
        sta     [thai_ctx_ptr],y

        ; Reset cur_line = 0, pen_x = 0
        lda     #$0000
        ldy     #ThaiCtx::pen_x
        sta     [thai_ctx_ptr],y
        sep     #$20
        .a8
        ldy     #ThaiCtx::cur_line
        sta     [thai_ctx_ptr],y

        ; Compute plane_fg_mask & plane_sh_mask
        lda     #$03
        ldx     thai_b0         ; check bpp
        lda     thai_b0
        cmp     #4
        bne     :+
        lda     #$0F
        bra     @mask_ready
:       lda     #$03
@mask_ready:
        sta     thai_b1         ; mask = $03 or $0F
        ldy     #ThaiCtx::fg_color
        lda     [thai_ctx_ptr],y
        and     thai_b1
        ldy     #ThaiCtx::plane_fg_mask
        sta     [thai_ctx_ptr],y
        ldy     #ThaiCtx::shadow_color
        lda     [thai_ctx_ptr],y
        and     thai_b1
        ldy     #ThaiCtx::plane_sh_mask
        sta     [thai_ctx_ptr],y

        clc
        plb
        rtl

@invalid16:
        sep     #$20
        .a8
        sec
        plb
        rtl

; ---------------------------------------------------------------------------
; thai_vwf_clear:
;   In (.a8 .i16): A = ctx bank, X = ctx ptr
;   Fills ctx.buf_ptr[0..buf_bytes-1] with planar pattern for ctx.bg_color.
;   Out: C=0
; ---------------------------------------------------------------------------
thai_vwf_clear:
        .a8
        .i16
        phb
        stx     thai_ctx_ptr
        sta     thai_ctx_ptr+2

        rep     #$20
        .a16
        ldy     #ThaiCtx::buf_ptr
        lda     [thai_ctx_ptr],y
        sta     thai_dst_ptr
        ldy     #ThaiCtx::buf_bytes
        lda     [thai_ctx_ptr],y
        sta     thai_tmp0       ; remaining bytes
        sep     #$20
        .a8
        ldy     #ThaiCtx::buf_ptr+2
        lda     [thai_ctx_ptr],y
        sta     thai_dst_ptr+2

        ldy     #ThaiCtx::bg_color
        lda     [thai_ctx_ptr],y
        sta     thai_b0         ; bg_color
        bne     @bg_nonzero

        ; Fast path: bg_color == 0 -> fill all words with $0000
        rep     #$20
        .a16
        ldy     thai_tmp0
        beq     @done16
        dey
        dey
        lda     #$0000
@zero_loop:
        sta     [thai_dst_ptr],y
        dey
        dey
        bpl     @zero_loop
@done16:
        sep     #$20
        .a8
        clc
        plb
        rtl

@bg_nonzero:
        ; Build plane fill words:
        ;   thai_tmp1 = (bp1_fill << 8) | bp0_fill
        ;   thai_tmp2 = (bp3_fill << 8) | bp2_fill
        lda     #$00
        lsr     thai_b0         ; bit 0 -> C
        bcc     :+
        lda     #$FF
:       sta     thai_tmp1
        lda     #$00
        lsr     thai_b0         ; bit 1 -> C
        bcc     :+
        lda     #$FF
:       sta     thai_tmp1+1
        lda     #$00
        lsr     thai_b0         ; bit 2 -> C
        bcc     :+
        lda     #$FF
:       sta     thai_tmp2
        lda     #$00
        lsr     thai_b0         ; bit 3 -> C
        bcc     :+
        lda     #$FF
:       sta     thai_tmp2+1

        ldy     #ThaiCtx::bpp
        lda     [thai_ctx_ptr],y
        cmp     #4
        beq     @fill_4bpp

        ; 2bpp non-zero fill: every 2-byte word = thai_tmp1
        rep     #$20
        .a16
        ldy     thai_tmp0
        beq     @done16
        dey
        dey
        lda     thai_tmp1
@f2_loop:
        sta     [thai_dst_ptr],y
        dey
        dey
        bpl     @f2_loop
        sep     #$20
        .a8
        clc
        plb
        rtl

@fill_4bpp:
        ; 4bpp non-zero fill: per 32-byte tile, bytes 0..15 = thai_tmp1, bytes 16..31 = thai_tmp2
        rep     #$20
        .a16
        ldy     #$0000
@f4_tile:
        cpy     thai_tmp0
        bcs     @f4_done
        lda     thai_tmp1
        sta     [thai_dst_ptr],y
        iny
        iny
        sta     [thai_dst_ptr],y
        iny
        iny
        sta     [thai_dst_ptr],y
        iny
        iny
        sta     [thai_dst_ptr],y
        iny
        iny
        sta     [thai_dst_ptr],y
        iny
        iny
        sta     [thai_dst_ptr],y
        iny
        iny
        sta     [thai_dst_ptr],y
        iny
        iny
        sta     [thai_dst_ptr],y
        iny
        iny
        lda     thai_tmp2
        sta     [thai_dst_ptr],y
        iny
        iny
        sta     [thai_dst_ptr],y
        iny
        iny
        sta     [thai_dst_ptr],y
        iny
        iny
        sta     [thai_dst_ptr],y
        iny
        iny
        sta     [thai_dst_ptr],y
        iny
        iny
        sta     [thai_dst_ptr],y
        iny
        iny
        sta     [thai_dst_ptr],y
        iny
        iny
        sta     [thai_dst_ptr],y
        iny
        iny
        bra     @f4_tile
@f4_done:
        sep     #$20
        .a8
        clc
        plb
        rtl
