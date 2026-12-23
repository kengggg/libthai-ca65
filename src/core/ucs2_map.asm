; src/core/ucs2_map.asm - thai_tis620_to_ucs2 (JSL/RTL)
.p816
THAI_CORE_IMPL = 1
.include "thai_ctx.inc"
.include "thai_core.inc"

.export thai_tis620_to_ucs2

.segment "THAI_CORE_CODE"

; ---------------------------------------------------------------------------
; thai_tis620_to_ucs2: In (.a8 .i16) A = TIS-620 byte
;                      Out X = UCS-2 scalar, C=0 valid; C=1 unmapped (X=$FFFD)
; ---------------------------------------------------------------------------
thai_tis620_to_ucs2:
        .a8
        .i16
        phb
        cmp     #$80
        bcc     @ascii
        cmp     #$A1
        bcc     @unmapped
        cmp     #$DB
        bcc     @thai
        cmp     #$DF
        bcc     @unmapped
        cmp     #$FC
        bcs     @unmapped
@thai:
        rep     #$20
        .a16
        and     #$00FF
        clc
        adc     #$0D60          ; (byte - $A0) + $0E00 = byte + $0D60
        tax
        sep     #$20
        .a8
        clc
        plb
        rtl

@ascii:
        rep     #$20
        .a16
        and     #$00FF
        tax
        sep     #$20
        .a8
        clc
        plb
        rtl

@unmapped:
        ldx     #$FFFD
        sec
        plb
        rtl
