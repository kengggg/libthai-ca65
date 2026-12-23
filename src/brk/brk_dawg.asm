; src/brk/brk_dawg.asm - LoROM ($20) & HiROM ($21) far-bank DAWG prefix matcher
.p816
THAI_BRK_IMPL = 1
.include "thai_ctx.inc"
.include "thai_brk.inc"

.export thai_brk_dawg_match

.segment "THAI_BRK_CODE"

; ---------------------------------------------------------------------------
; thai_brk_dawg_match:
;   In (.a8 .i16): A = ctx bank, X = ctx ptr, Y = max len (<= 20)
;   Walks Root LUT (288 B at ctx.dawg_root_ptr) + DAWG edges (LoROM or HiROM).
;   Writes valid word lengths (u8, ascending) into ctx.match_buf_ptr.
;   Out: A = match count (0..20), C=0 if >=1, C=1 if 0 matches.
; ---------------------------------------------------------------------------
thai_brk_dawg_match:
        .a8
        .i16
        phb
        stx     thai_ctx_ptr
        sta     thai_ctx_ptr+2

        ; Clamp Y (max_len) to THAI_DAWG_MAX_WORD (20) and <= (text_end - text_ptr)
        cpy     #THAI_DAWG_MAX_WORD+1
        bcc     :+
        ldy     #THAI_DAWG_MAX_WORD
:       sty     thai_tmp3       ; max_len

        rep     #$20
        .a16
        ldy     #ThaiCtx::text_ptr
        lda     [thai_ctx_ptr],y
        sta     thai_src_ptr
        ldy     #ThaiCtx::text_end
        lda     [thai_ctx_ptr],y
        sec
        sbc     thai_src_ptr
        bcc     @j_nm16
        bne     :+ 
@j_nm16: jmp    @no_matches16
:
        cmp     thai_tmp3
        bcs     :+
        sta     thai_tmp3
:       ; Load match_buf_ptr into thai_dst_ptr
        ldy     #ThaiCtx::match_buf_ptr
        lda     [thai_ctx_ptr],y
        sta     thai_dst_ptr
        sep     #$20
        .a8
        ldy     #ThaiCtx::text_ptr+2
        lda     [thai_ctx_ptr],y
        sta     thai_src_ptr+2
        ldy     #ThaiCtx::match_buf_ptr+2
        lda     [thai_ctx_ptr],y
        sta     thai_dst_ptr+2

        ; Read first byte c0 = text[0]
        ldy     #$0000
        lda     [thai_src_ptr],y
        cmp     #THAI_DAWG_ROOT_BASE
        bcc     @j_nm8
        sec
        sbc     #THAI_DAWG_ROOT_BASE
        cmp     #96
        bcc     :+
@j_nm8: jmp     @no_matches
:

        ; Compute Root LUT entry address: dawg_root_ptr + (c0 - $A0) * 3 -> thai_fnt_ptr
        rep     #$20
        .a16
        and     #$00FF
        sta     thai_tmp0
        asl     a
        clc
        adc     thai_tmp0       ; * 3
        ldy     #ThaiCtx::dawg_root_ptr
        clc
        adc     [thai_ctx_ptr],y
        sta     thai_fnt_ptr
        sep     #$20
        .a8
        ldy     #ThaiCtx::dawg_root_ptr+2
        lda     [thai_ctx_ptr],y
        sta     thai_fnt_ptr+2

        ; Read Root entry: lo16 at +0..+1, flags at +2
        ldy     #$0002
        lda     [thai_fnt_ptr],y
        sta     thai_b1         ; edge_flags
        rep     #$20
        .a16
        ldy     #$0000
        lda     [thai_fnt_ptr],y
        sta     thai_tmp0       ; child edge_idx lo16
        sep     #$20
        .a8

        stz     thai_b2         ; match_count = 0
        ; Check if 1-byte word (flags bit 7)
        lda     thai_b1
        bpl     @not_1byte
        lda     #$01
        ldy     #$0000
        sta     [thai_dst_ptr],y
        inc     thai_b2
@not_1byte:
        ; Check if child exists (edge_idx != $FFFF)
        rep     #$20
        .a16
        lda     thai_tmp0
        cmp     #$FFFF
        sep     #$20
        .a8
        bne     :+
        jmp     @done_scan
:       ; Loop ci = 1 .. max_len - 1 (stored in thai_tmp1)
        ldx     #$0001
        stx     thai_tmp1

@char_loop:
        rep     #$20
        .a16
        lda     thai_tmp1
        cmp     thai_tmp3
        sep     #$20
        .a8
        bcc     :+
        jmp     @done_scan
:       ; Load target byte = text[ci]
        ldy     thai_tmp1
        lda     [thai_src_ptr],y
        sta     thai_b0         ; target_ch

        ; Convert (thai_b1 bit0, thai_tmp0) -> 24-bit DAWG pointer in thai_fnt_ptr
        ; Check brk_mode: 1 = LoROM, 2 = HiROM
        ldy     #ThaiCtx::brk_mode
        lda     [thai_ctx_ptr],y
        cmp     #BRK_MODE_DAWG_HIROM
        beq     @addr_hirom

        ; --- LoROM ($20): 8192 edges/bank @ $8000 ---
        ; bank_off = (hi(lo16) >> 5) | ((flags & 1) << 3)
        lda     thai_tmp0+1
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        sta     thai_b3
        lda     thai_b1
        and     #$01
        asl     a
        asl     a
        asl     a
        ora     thai_b3
        ldy     #ThaiCtx::dawg_base_bank
        clc
        adc     [thai_ctx_ptr],y
        sta     thai_fnt_ptr+2
        ; addr = ((lo16 << 2) & $7FFC) | $8000
        rep     #$20
        .a16
        lda     thai_tmp0
        asl     a
        asl     a
        and     #$7FFC
        ora     #$8000
        sta     thai_fnt_ptr
        sep     #$20
        .a8
        bra     @sib_loop

@addr_hirom:
        ; --- HiROM ($21): 16384 edges/bank @ $0000 ---
        ; bank_off = (hi(lo16) >> 6) | ((flags & 1) << 2)
        lda     thai_tmp0+1
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        lsr     a
        sta     thai_b3
        lda     thai_b1
        and     #$01
        asl     a
        asl     a
        ora     thai_b3
        ldy     #ThaiCtx::dawg_base_bank
        clc
        adc     [thai_ctx_ptr],y
        sta     thai_fnt_ptr+2
        ; addr = (lo16 << 2) & $FFFC
        rep     #$20
        .a16
        lda     thai_tmp0
        asl     a
        asl     a
        and     #$FFFC
        sta     thai_fnt_ptr
        sep     #$20
        .a8

        ; Scan sorted sibling list (guaranteed never to cross bank boundary)
@sib_loop:
        ldy     #$0000
        lda     [thai_fnt_ptr],y
        cmp     thai_b0
        beq     @sib_match
        bcs     @done_scan      ; sorted ascending: edge.ch > target -> miss
        ; Check LAST_SIBLING (bit 6)
        ldy     #$0001
        lda     [thai_fnt_ptr],y
        and     #$40
        bne     @done_scan
        ; Advance +4 bytes
        rep     #$20
        .a16
        lda     thai_fnt_ptr
        clc
        adc     #$0004
        sta     thai_fnt_ptr
        sep     #$20
        .a8
        bra     @sib_loop

@sib_match:
        ldy     #$0001
        lda     [thai_fnt_ptr],y
        sta     thai_b1         ; new flags
        ; If IS_WORD_END (bit 7), record len = ci + 1
        bpl     @not_end
        lda     thai_tmp1       ; ci (lo byte, <= 19)
        inc     a               ; ci + 1
        pha
        rep     #$20
        .a16
        lda     thai_b2
        and     #$00FF
        tay
        sep     #$20
        .a8
        pla
        sta     [thai_dst_ptr],y
        inc     thai_b2
@not_end:
        ; Read child edge_idx lo16 at +2..+3
        rep     #$20
        .a16
        ldy     #$0002
        lda     [thai_fnt_ptr],y
        cmp     #$FFFF
        beq     @done_scan16
        sta     thai_tmp0
        inc     thai_tmp1       ; ci++
        sep     #$20
        .a8
        jmp     @char_loop

@done_scan16:
        sep     #$20
        .a8
@done_scan:
        lda     thai_b2
        beq     @no_matches
        clc
        plb
        rtl

@no_matches16:
        sep     #$20
        .a8
@no_matches:
        lda     #$00
        sec
        plb
        rtl
