; src/core/wtt_core.asm - THAI_ZP owner + thai_wtt_class & thai_wtt_compose (JSL/RTL)
.p816
THAI_ZP_OWNER = 1
THAI_CORE_IMPL = 1
.include "thai_ctx.inc"
.include "thai_core.inc"

.import WTT_CLASS_TBL, WTT_ROW_OFF16, WTT_IO_OP
.export thai_wtt_class, thai_wtt_compose
.exportzp thai_ctx_ptr, thai_src_ptr, thai_dst_ptr, thai_fnt_ptr
.exportzp thai_tmp0, thai_tmp1, thai_tmp2, thai_tmp3
.exportzp thai_b0, thai_b1, thai_b2, thai_b3

.segment "THAI_ZP": zeropage
thai_ctx_ptr:   .res 3   ; $00..$02
thai_src_ptr:   .res 3   ; $03..$05
thai_dst_ptr:   .res 3   ; $06..$08
thai_fnt_ptr:   .res 3   ; $09..$0B
thai_tmp0:      .res 2   ; $0C..$0D
thai_tmp1:      .res 2   ; $0E..$0F
thai_tmp2:      .res 2   ; $10..$11
thai_tmp3:      .res 2   ; $12..$13
thai_b0:        .res 1   ; $14
thai_b1:        .res 1   ; $15
thai_b2:        .res 1   ; $16
thai_b3:        .res 1   ; $17

.segment "THAI_CORE_CODE"

; ---------------------------------------------------------------------------
; thai_wtt_class: In (.a8 .i16) A = TIS-620 byte -> Out A = WTT class (0..16), C=0
; ---------------------------------------------------------------------------
thai_wtt_class:
        .a8
        .i16
        phb
        rep     #$20
        .a16
        and     #$00FF
        tax
        sep     #$20
        .a8
        lda     f:WTT_CLASS_TBL,x
        clc
        plb
        rtl

; ---------------------------------------------------------------------------
; thai_wtt_compose: In (.a8 .i16) A = prev_class (0..16), Y (lo) = curr_class (0..16)
;                   Out A = op (0=CP, 1=XC, 2=AC, 3=RJ, 4=SR), C=0
; ---------------------------------------------------------------------------
thai_wtt_compose:
        .a8
        .i16
        phb
        rep     #$20
        .a16
        and     #$00FF
        asl     a
        tax
        tya
        and     #$00FF
        clc
        adc     f:WTT_ROW_OFF16,x
        tax
        sep     #$20
        .a8
        lda     f:WTT_IO_OP,x
        clc
        plb
        rtl
