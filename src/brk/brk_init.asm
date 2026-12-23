; src/brk/brk_init.asm - thai_brk_init (JSL/RTL)
.p816
THAI_BRK_IMPL = 1
.include "thai_ctx.inc"
.include "thai_brk.inc"

.export thai_brk_init

.segment "THAI_BRK_CODE"

; ---------------------------------------------------------------------------
; thai_brk_init: In (.a8 .i16) A = ctx bank, X = ctx ptr
;   Validates brk_mode (0..2) and resets brk_cache_cnt / brk_cache_idx.
;   Out: C=0 ok, C=1 invalid mode.
; ---------------------------------------------------------------------------
thai_brk_init:
        .a8
        .i16
        phb
        stx     thai_ctx_ptr
        sta     thai_ctx_ptr+2

        ldy     #ThaiCtx::brk_mode
        lda     [thai_ctx_ptr],y
        cmp     #3
        bcc     @ok
        sec
        plb
        rtl
@ok:
        rep     #$20
        .a16
        lda     #$0000
        ldy     #ThaiCtx::brk_cache_cnt
        sta     [thai_ctx_ptr],y
        ldy     #ThaiCtx::brk_cache_idx
        sta     [thai_ctx_ptr],y
        sep     #$20
        .a8
        clc
        plb
        rtl
