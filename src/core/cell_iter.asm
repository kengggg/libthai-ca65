; src/core/cell_iter.asm - thai_next_cell & thai_prev_cell (WTT 2.0 + pango-libthai shaping)
.p816
THAI_CORE_IMPL = 1
.include "thai_ctx.inc"
.include "thai_core.inc"

.import WTT_CLASS_TBL, WTT_ROW_OFF16, WTT_IO_OP
.export thai_next_cell, thai_prev_cell

.segment "THAI_CORE_CODE"

; ---------------------------------------------------------------------------
; thai_next_cell:
;   In (.a8 .i16): A = ctx bank, X = ctx ptr
;   Out: C=0 -> populates ctx.cell_* and advances ctx.text_ptr; C=1 -> EOF
; ---------------------------------------------------------------------------
thai_next_cell:
        .a8
        .i16
        phb
        stx     thai_ctx_ptr
        sta     thai_ctx_ptr+2

        ; Load text_ptr (24-bit) into thai_src_ptr, text_end into thai_tmp0
        rep     #$20
        .a16
        ldy     #ThaiCtx::text_ptr
        lda     [thai_ctx_ptr],y
        sta     thai_src_ptr
        ldy     #ThaiCtx::text_end
        lda     [thai_ctx_ptr],y
        sta     thai_tmp0
        ; Check EOF: text_ptr >= text_end
        lda     thai_src_ptr
        cmp     thai_tmp0
        bcc     @not_eof
        sep     #$20
        .a8
        sec
        plb
        rtl

@not_eof:
        ; Save cell_start = text_ptr
        ldy     #ThaiCtx::cell_start
        sta     [thai_ctx_ptr],y
        sep     #$20
        .a8
        ldy     #ThaiCtx::text_ptr+2
        lda     [thai_ctx_ptr],y
        sta     thai_src_ptr+2

        ; Clear cell fields: cell_len=1, base/above/below/tone/flags/base_wtt/px_w = 0
        lda     #$00
        ldy     #ThaiCtx::cell_base
        sta     [thai_ctx_ptr],y
        ldy     #ThaiCtx::cell_above
        sta     [thai_ctx_ptr],y
        ldy     #ThaiCtx::cell_below
        sta     [thai_ctx_ptr],y
        ldy     #ThaiCtx::cell_tone
        sta     [thai_ctx_ptr],y
        ldy     #ThaiCtx::cell_flags
        sta     [thai_ctx_ptr],y
        ldy     #ThaiCtx::cell_px_w
        sta     [thai_ctx_ptr],y

        ; Read first byte at [thai_src_ptr]
        ldy     #$0000
        lda     [thai_src_ptr],y
        sta     thai_b0         ; b0 = first byte
        rep     #$20
        .a16
        and     #$00FF
        tax
        sep     #$20
        .a8
        lda     f:WTT_CLASS_TBL,x
        sta     thai_b1         ; b1 = prev_wtt (class of first byte)
        ldy     #ThaiCtx::cell_base_wtt
        sta     [thai_ctx_ptr],y

        ; Advance offset index in thai_tmp1 = 1 (byte count consumed so far)
        ldx     #$0001
        stx     thai_tmp1

        ; Check if first byte is a combining mark (WTT class >= WTT_BV1 = 7) -> bare mark / invalid!
        lda     thai_b1
        cmp     #WTT_BV1
        bcc     @is_base

        ; Bare combining mark: isolate as 1-byte cell with CELL_FLAG_INVALID
        lda     #CELL_FLAG_INVALID
        ldy     #ThaiCtx::cell_flags
        sta     [thai_ctx_ptr],y
        lda     thai_b1
        cmp     #WTT_TONE
        beq     @bare_tone
        cmp     #WTT_AD1
        beq     @bare_tone
        cmp     #WTT_AD2
        beq     @bare_above
        cmp     #WTT_AD3
        beq     @bare_above
        cmp     #WTT_AV1
        bcs     @bare_above
        ; Else BV1/BV2/BD -> below
        lda     thai_b0
        ldy     #ThaiCtx::cell_below
        sta     [thai_ctx_ptr],y
        jmp     @finish_cell
@bare_tone:
        lda     thai_b0
        cmp     #$ED            ; Nikhahit is above
        beq     @bare_above
        ldy     #ThaiCtx::cell_tone
        sta     [thai_ctx_ptr],y
        jmp     @finish_cell
@bare_above:
        lda     thai_b0
        ldy     #ThaiCtx::cell_above
        sta     [thai_ctx_ptr],y
        jmp     @finish_cell

@is_base:
        lda     thai_b0
        ldy     #ThaiCtx::cell_base
        sta     [thai_ctx_ptr],y

        ; Set base shaping flags (TALL: ป/ฝ/ฟ ONLY - NOT ฬ!; DESC: ฎ/ฏ)
        lda     #$00
        sta     thai_b2         ; b2 = cell_flags accumulator
        lda     thai_b0
        cmp     #$BB            ; ป
        beq     @mark_tall
        cmp     #$BD            ; ฝ
        beq     @mark_tall
        cmp     #$BF            ; ฟ
        beq     @mark_tall
        cmp     #$AE            ; ฎ
        beq     @mark_desc
        cmp     #$AF            ; ฏ
        beq     @mark_desc
        bra     @chk_compose
@mark_tall:
        lda     #CELL_FLAG_TALL
        sta     thai_b2
        bra     @chk_compose
@mark_desc:
        lda     #CELL_FLAG_DESC
        sta     thai_b2

@chk_compose:
        ; Only CONS (class 2) can accept combining marks or Sara Am
        lda     thai_b1
        cmp     #WTT_CONS
        beq     @compose_loop
        jmp     @store_flags_and_finish

@compose_loop:
        ; Check if thai_src_ptr + thai_tmp1 >= thai_tmp0 (text_end)
        rep     #$20
        .a16
        lda     thai_src_ptr
        clc
        adc     thai_tmp1
        cmp     thai_tmp0
        bcc     @have_next
        sep     #$20
        .a8
        jmp     @store_flags_and_finish

@have_next:
        sep     #$20
        .a8
        ldy     thai_tmp1
        lda     [thai_src_ptr],y
        sta     thai_b3         ; b3 = candidate next byte

        ; Special case: Sara Am ($D3) decomposes onto CONS or CONS+TONE (is_decomp_am=1)
        cmp     #$D3
        bne     @not_sara_am
        ; Attach Sara Am if prev_wtt is CONS (2) or TONE (10) AND no above-vowel yet
        ldy     #ThaiCtx::cell_above
        lda     [thai_ctx_ptr],y
        bne     @stop_compose
        lda     thai_b1
        cmp     #WTT_CONS
        beq     @take_sara_am
        cmp     #WTT_TONE
        bne     @stop_compose
@take_sara_am:
        lda     #$ED            ; Nikhahit goes to cell_above
        ldy     #ThaiCtx::cell_above
        sta     [thai_ctx_ptr],y
        lda     thai_b2
        ora     #CELL_FLAG_DECOMP_AM
        sta     thai_b2
        inc     thai_tmp1       ; consume $D3 (low byte; cell_len <= 4)
        jmp     @store_flags_and_finish ; Sara Am always closes the cell

@not_sara_am:
        ; Look up WTT class of candidate byte
        rep     #$20
        .a16
        lda     thai_b3
        and     #$00FF
        tax
        sep     #$20
        .a8
        lda     f:WTT_CLASS_TBL,x
        pha                     ; push cand_wtt

        ; Check WTT_IO_OP[prev_wtt * 17 + cand_wtt] == WTT_CP (0)
        rep     #$20
        .a16
        lda     thai_b1
        and     #$00FF
        asl     a
        tax
        sep     #$20
        .a8
        pla                     ; A = cand_wtt
        pha
        rep     #$20
        .a16
        and     #$00FF
        clc
        adc     f:WTT_ROW_OFF16,x
        tax
        sep     #$20
        .a8
        lda     f:WTT_IO_OP,x
        cmp     #WTT_CP
        beq     @do_attach
        pla                     ; discard cand_wtt
@stop_compose:
        jmp     @store_flags_and_finish

@do_attach:
        pla                     ; A = cand_wtt
        sta     thai_b1         ; prev_wtt = cand_wtt
        inc     thai_tmp1       ; consume byte

        ; Classify into above / below / tone slot
        cmp     #WTT_BV1
        beq     @attach_below
        cmp     #WTT_BV2
        beq     @attach_below
        cmp     #WTT_BD
        beq     @attach_below
        cmp     #WTT_TONE
        beq     @attach_tone
        cmp     #WTT_AD1
        beq     @attach_ad1
        ; AV1/AV2/AV3/AD2/AD3 -> cell_above
        lda     thai_b3
        ldy     #ThaiCtx::cell_above
        sta     [thai_ctx_ptr],y
        jmp     @compose_loop

@attach_ad1:
        ; $EC (Thanthakhat) -> tone; $ED (Nikhahit) -> above
        lda     thai_b3
        cmp     #$ED
        bne     @attach_tone
        ldy     #ThaiCtx::cell_above
        sta     [thai_ctx_ptr],y
        jmp     @compose_loop

@attach_tone:
        lda     thai_b3
        ldy     #ThaiCtx::cell_tone
        sta     [thai_ctx_ptr],y
        jmp     @compose_loop

@attach_below:
        lda     thai_b3
        ldy     #ThaiCtx::cell_below
        sta     [thai_ctx_ptr],y
        ; Footless ญ ($AD) / ฐ ($B0) flag when followed by below vowel/phinthu
        lda     thai_b0
        cmp     #$AD
        beq     @set_footless
        cmp     #$B0
        beq     @set_footless
        jmp     @compose_loop
@set_footless:
        lda     thai_b2
        ora     #CELL_FLAG_FOOTLESS
        sta     thai_b2
        jmp     @compose_loop

@store_flags_and_finish:
        lda     thai_b2
        ldy     #ThaiCtx::cell_flags
        sta     [thai_ctx_ptr],y

@finish_cell:
        lda     thai_tmp1
        ldy     #ThaiCtx::cell_len
        sta     [thai_ctx_ptr],y
        ; Advance ctx.text_ptr += thai_tmp1
        rep     #$20
        .a16
        lda     thai_src_ptr
        clc
        adc     thai_tmp1
        ldy     #ThaiCtx::text_ptr
        sta     [thai_ctx_ptr],y
        sep     #$20
        .a8
        clc
        plb
        rtl

; ---------------------------------------------------------------------------
; thai_prev_cell:
;   In (.a8 .i16): A = ctx bank, X = ctx ptr
;   Out: C=0 -> steps back 1 WTT cell, populates ctx.cell_*, leaves ctx.text_ptr
;               at the start of that previous cell; C=1 -> already at text_start
; ---------------------------------------------------------------------------
thai_prev_cell:
        .a8
        .i16
        phb
        stx     thai_ctx_ptr
        sta     thai_ctx_ptr+2

        ; Check if text_ptr <= text_start
        rep     #$20
        .a16
        ldy     #ThaiCtx::text_ptr
        lda     [thai_ctx_ptr],y
        sta     thai_tmp2       ; target = original text_ptr
        ldy     #ThaiCtx::text_start
        lda     [thai_ctx_ptr],y
        sta     thai_tmp3       ; start = text_start
        cmp     thai_tmp2
        bcc     @can_step_back
        sep     #$20
        .a8
        sec
        plb
        rtl

@can_step_back:
        ; Scan forward from max(text_start, target - 8) so we always stay O(1) and exact!
        lda     thai_tmp2
        sec
        sbc     #$0008
        bcc     @use_start
        cmp     thai_tmp3
        bcs     @set_scan
@use_start:
        lda     thai_tmp3
@set_scan:
        ; Save original text_end and target on stack
        ldy     #ThaiCtx::text_end
        lda     [thai_ctx_ptr],y
        pha                     ; stack: orig_end
        lda     thai_tmp2
        pha                     ; stack: target
        ; Temporarily set text_end = target and text_ptr = scan_start
        sta     [thai_ctx_ptr],y
        lda     thai_tmp2
        sec
        sbc     #$0008
        bcc     @scan_s
        cmp     thai_tmp3
        bcs     @scan_ok
@scan_s:
        lda     thai_tmp3
@scan_ok:
        ldy     #ThaiCtx::text_ptr
        sta     [thai_ctx_ptr],y
        sep     #$20
        .a8

        ; Repeatedly call thai_next_cell until text_ptr == target
@scan_loop:
        lda     thai_ctx_ptr+2
        ldx     thai_ctx_ptr
        jsl     thai_next_cell
        bcs     @scan_done
        rep     #$20
        .a16
        ldy     #ThaiCtx::text_ptr
        lda     [thai_ctx_ptr],y
        cmp     1,s             ; compare with target on stack
        sep     #$20
        .a8
        bcc     @scan_loop

@scan_done:
        ; Restore orig_end and set text_ptr = cell_start
        rep     #$20
        .a16
        pla                     ; pop target
        pla                     ; pop orig_end
        ldy     #ThaiCtx::text_end
        sta     [thai_ctx_ptr],y
        ldy     #ThaiCtx::cell_start
        lda     [thai_ctx_ptr],y
        ldy     #ThaiCtx::text_ptr
        sta     [thai_ctx_ptr],y
        sep     #$20
        .a8
        clc
        plb
        rtl
