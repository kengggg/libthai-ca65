; src/brk/brk_prebreak.asm - Zero-DAWG $1F soft-break scanner (JSL/RTL)
.p816
THAI_BRK_IMPL = 1
.include "thai_ctx.inc"
.include "thai_brk.inc"

.export thai_brk_prebreak_next, thai_brk_prebreak_segment

.segment "THAI_BRK_CODE"

; ---------------------------------------------------------------------------
; thai_brk_prebreak_next:
;   In (.a8 .i16): A = ctx bank, X = ctx ptr; ctx.text_ptr..ctx.text_end set
;   Scans next token ending at $1F, $20 (space), $0A (newline), $00 (NUL), or text_end.
;   Advances ctx.text_ptr past the token (and skips trailing $1F if present).
;   Out: X = visible byte length of token (excluding $1F), Y = start offset in text bank,
;        A = delimiter byte ($1F, $20, $0A, or $00 if EOF), C=0 ok, C=1 at EOF.
; ---------------------------------------------------------------------------
thai_brk_prebreak_next:
        .a8
        .i16
        phb
        stx     thai_ctx_ptr
        sta     thai_ctx_ptr+2

        rep     #$20
        .a16
        ldy     #ThaiCtx::text_ptr
        lda     [thai_ctx_ptr],y
        sta     thai_src_ptr
        sta     thai_tmp2       ; start offset
        ldy     #ThaiCtx::text_end
        lda     [thai_ctx_ptr],y
        sta     thai_tmp0       ; end offset
        lda     thai_src_ptr
        cmp     thai_tmp0
        bcc     @not_eof
        sep     #$20
        .a8
        ldx     #$0000
        lda     #$00
        sec
        plb
        rtl

@not_eof:
        sep     #$20
        .a8
        ldy     #ThaiCtx::text_ptr+2
        lda     [thai_ctx_ptr],y
        sta     thai_src_ptr+2

        ; Skip any leading $1F bytes
        ldy     #$0000
@skip_1f:
        rep     #$20
        .a16
        tya
        clc
        adc     thai_src_ptr
        cmp     thai_tmp0
        sep     #$20
        .a8
        bcs     @hit_eof
        lda     [thai_src_ptr],y
        beq     @hit_eof
        cmp     #THAI_PREBREAK_CHAR
        bne     @tok_start
        iny
        bra     @skip_1f

@hit_eof:
        rep     #$20
        .a16
        lda     thai_tmp0
        ldy     #ThaiCtx::text_ptr
        sta     [thai_ctx_ptr],y
        sep     #$20
        .a8
        ldx     #$0000
        lda     #$00
        sec
        plb
        rtl

@tok_start:
        ; Update thai_tmp2 = actual token start offset
        rep     #$20
        .a16
        tya
        clc
        adc     thai_src_ptr
        sta     thai_tmp2       ; token start
        sta     thai_src_ptr    ; rebase src_ptr at token start
        sep     #$20
        .a8
        ldy     #$0000
        lda     [thai_src_ptr],y
        ; If first byte is newline ($0A) or space ($20), return it as 1-byte token
        cmp     #$0A
        beq     @single_delim
        cmp     #$20
        beq     @single_delim

@scan_loop:
        iny
        rep     #$20
        .a16
        tya
        clc
        adc     thai_src_ptr
        cmp     thai_tmp0
        sep     #$20
        .a8
        bcs     @end_eof
        lda     [thai_src_ptr],y
        beq     @end_eof
        cmp     #THAI_PREBREAK_CHAR
        beq     @end_1f
        cmp     #$20
        beq     @end_delim
        cmp     #$0A
        beq     @end_delim
        bra     @scan_loop

@single_delim:
        sta     thai_b0         ; delimiter byte
        ldx     #$0001          ; len = 1
        rep     #$20
        .a16
        lda     thai_tmp2
        inc     a
        ldy     #ThaiCtx::text_ptr
        sta     [thai_ctx_ptr],y
        sep     #$20
        .a8
        ldy     thai_tmp2
        lda     thai_b0
        clc
        plb
        rtl

@end_1f:
        ; Visible len = Y; advance text_ptr past $1F (Y + 1)
        tyx
        lda     #THAI_PREBREAK_CHAR
        sta     thai_b0
        rep     #$20
        .a16
        tya
        inc     a
        clc
        adc     thai_tmp2
        ldy     #ThaiCtx::text_ptr
        sta     [thai_ctx_ptr],y
        sep     #$20
        .a8
        ldy     thai_tmp2
        lda     thai_b0
        clc
        plb
        rtl

@end_delim:
        sta     thai_b0
        bra     @end_common
@end_eof:
        stz     thai_b0
@end_common:
        tyx                     ; X = token length
        rep     #$20
        .a16
        tya
        clc
        adc     thai_tmp2
        ldy     #ThaiCtx::text_ptr
        sta     [thai_ctx_ptr],y
        sep     #$20
        .a8
        ldy     thai_tmp2
        lda     thai_b0
        clc
        plb
        rtl

; ---------------------------------------------------------------------------
; thai_brk_prebreak_segment:
;   In (.a8 .i16): A = ctx bank, X = ctx ptr, Y = max breaks
;   Populates ctx.brk_out_ptr with u16 start offsets of each $1F/space/newline token,
;   sets ctx.brk_cache_cnt = count, restores ctx.text_ptr.
;   Out: X = break count, C=0
; ---------------------------------------------------------------------------
thai_brk_prebreak_segment:
        .a8
        .i16
        phb
        stx     thai_ctx_ptr
        sta     thai_ctx_ptr+2
        sty     thai_tmp3       ; max breaks

        ; Save original text_ptr
        rep     #$20
        .a16
        ldy     #ThaiCtx::text_ptr
        lda     [thai_ctx_ptr],y
        pha                     ; stack: orig text_ptr
        ; Load brk_out_ptr into thai_dst_ptr
        ldy     #ThaiCtx::brk_out_ptr
        lda     [thai_ctx_ptr],y
        sta     thai_dst_ptr
        sep     #$20
        .a8
        ldy     #ThaiCtx::brk_out_ptr+2
        lda     [thai_ctx_ptr],y
        sta     thai_dst_ptr+2

        ldx     #$0000
        stx     thai_tmp1       ; count = 0

@seg_loop:
        lda     thai_ctx_ptr+2
        ldx     thai_ctx_ptr
        jsl     thai_brk_prebreak_next
        bcs     @seg_done
        ; Y = token start offset; store at brk_out_ptr[count*2]
        rep     #$20
        .a16
        lda     thai_tmp1
        cmp     thai_tmp3
        bcs     @seg_done16
        asl     a
        tax                     ; offset into out buf
        tya                     ; token start offset
        phx
        ply                     ; Y = byte offset
        sta     [thai_dst_ptr],y
        inc     thai_tmp1
        sep     #$20
        .a8
        bra     @seg_loop

@seg_done16:
        sep     #$20
        .a8
@seg_done:
        ; Restore orig text_ptr and store brk_cache_cnt
        rep     #$20
        .a16
        pla
        ldy     #ThaiCtx::text_ptr
        sta     [thai_ctx_ptr],y
        lda     thai_tmp1
        ldy     #ThaiCtx::brk_cache_cnt
        sta     [thai_ctx_ptr],y
        lda     #$0000
        ldy     #ThaiCtx::brk_cache_idx
        sta     [thai_ctx_ptr],y
        ldx     thai_tmp1
        sep     #$20
        .a8
        clc
        plb
        rtl
