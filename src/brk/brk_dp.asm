; src/brk/brk_dp.asm - Runtime 65816 Forward-DP thbrk + next/prev word (JSL/RTL)
.p816
THAI_BRK_IMPL = 1
.include "thai_ctx.inc"
.include "thai_brk.inc"

.import thai_brk_prebreak_segment, thai_brk_dawg_match
.export thai_brk_segment, thai_brk_next_word, thai_brk_prev_word

; Offsets within caller-supplied 2,600 B brk_work_ptr WRAM scratch (max chunk = 512 B):
DP_OFF_PEN      = 0       ; 514 B (u8[514])
DP_OFF_WCNT     = 514     ; 514 B (u8[514])
DP_OFF_PREV     = 1028    ; 1028 B (u16[514])
DP_OFF_MATCH    = 2056    ; 24 B (u8[24] match lengths)
DP_OFF_REV      = 2080    ; 512 B (u16[256] reversed break offsets)

; Stack frame layout for thai_brk_segment (24 bytes):
;   1,s..2,s   = chunk_start (orig text_ptr)
;   3,s..4,s   = chunk_len (<= 512)
;   5,s..6,s   = max_breaks
;   7,s..8,s   = dp_i
;   9,s..10,s  = dp_j
;  11,s        = base_pen
;  12,s        = base_wcnt
;  13,s        = match_cnt
;  14,s        = match_idx
;  15,s..16,s  = work_base (lo16 of brk_work_ptr)
;  17,s        = work_bank (bank of brk_work_ptr)
;  18,s..19,s  = text_bank_and_pad
;  20,s..21,s  = orig_match_buf_lo
;  22,s        = orig_match_buf_bank
;  23,s..24,s  = out_cnt
SF_START     = 1
SF_LEN       = 3
SF_MAXBRK    = 5
SF_I         = 7
SF_J         = 9
SF_BPEN      = 11
SF_BWCNT     = 12
SF_MCNT      = 13
SF_MIDX      = 14
SF_WBASE     = 15
SF_WBANK     = 17
SF_TBANK     = 18
SF_OMBUF_LO  = 20
SF_OMBUF_BK  = 22
SF_OUTCNT    = 23
SF_SIZE      = 24

.segment "THAI_BRK_CODE"

; Helper: IsCombining(A = byte) -> C=1 if Thai combining mark ($D1,$D4-$DA,$E7-$EE), else C=0
IsCombining:
        .a8
        .i16
        cmp     #$D1
        beq     @yes
        cmp     #$D4
        bcc     @no
        cmp     #$DB
        bcc     @yes
        cmp     #$E7
        bcc     @no
        cmp     #$EF
        bcc     @yes
@no:    clc
        rts
@yes:   sec
        rts

; Helper: IsThaiWordByte(A = byte) -> C=1 if ($A1..$DA) or ($E0..$EE)
IsThaiWordByte:
        .a8
        .i16
        cmp     #$A1
        bcc     @no
        cmp     #$DB
        bcc     @yes
        cmp     #$E0
        bcc     @no
        cmp     #$EF
        bcc     @yes
@no:    clc
        rts
@yes:   sec
        rts

; ---------------------------------------------------------------------------
; thai_brk_segment:
;   In (.a8 .i16): A = ctx bank, X = ctx ptr, Y = max breaks
;   In PREBREAK_1F: delegates to thai_brk_prebreak_segment.
;   In DAWG_LOROM/HIROM: runs Forward-DP word segmentation over ctx.text_ptr..ctx.text_end
;     (capped at 512 B), writes u16 word-start offsets (absolute in text bank) into
;     ctx.brk_out_ptr[0..cnt-1], sets ctx.brk_cache_cnt = cnt.
;   Out: X = break count written, C=0
; ---------------------------------------------------------------------------
thai_brk_segment:
        .a8
        .i16
        phb
        sty     thai_tmp3       ; save max_breaks before Y is reused below
        stx     thai_ctx_ptr
        sta     thai_ctx_ptr+2

        ; Check brk_mode
        ldy     #ThaiCtx::brk_mode
        lda     [thai_ctx_ptr],y
        bne     @do_dawg
        plb
        jml     thai_brk_prebreak_segment

@do_dawg:
        ; Allocate stack frame
        rep     #$20
        .a16
        tsc
        sec
        sbc     #SF_SIZE
        tcs

        ; Save max_breaks (saved from Y at entry; Y now holds ThaiCtx::brk_mode = $2A)
        lda     thai_tmp3
        sta     SF_MAXBRK,s

        ; Compute chunk_start & chunk_len = min(512, text_end - text_ptr)
        ldy     #ThaiCtx::text_ptr
        lda     [thai_ctx_ptr],y
        sta     SF_START,s
        ldy     #ThaiCtx::text_end
        lda     [thai_ctx_ptr],y
        sec
        sbc     SF_START,s
        bcc     @j_zlen
        bne     :+
@j_zlen: jmp    @zero_len
:
        cmp     #513
        bcc     :+
        lda     #512
:       sta     SF_LEN,s

        ; Save brk_work_ptr & orig match_buf_ptr
        ldy     #ThaiCtx::brk_work_ptr
        lda     [thai_ctx_ptr],y
        sta     SF_WBASE,s
        ldy     #ThaiCtx::match_buf_ptr
        lda     [thai_ctx_ptr],y
        sta     SF_OMBUF_LO,s

        ; Point ctx.match_buf_ptr to work_base + DP_OFF_MATCH
        lda     SF_WBASE,s
        clc
        adc     #DP_OFF_MATCH
        sta     [thai_ctx_ptr],y

        sep     #$20
        .a8
        ldy     #ThaiCtx::brk_work_ptr+2
        lda     [thai_ctx_ptr],y
        sta     SF_WBANK,s
        ldy     #ThaiCtx::match_buf_ptr+2
        pha
        lda     [thai_ctx_ptr],y
        sta     SF_OMBUF_BK,s
        pla
        sta     [thai_ctx_ptr],y

        ldy     #ThaiCtx::text_ptr+2
        lda     [thai_ctx_ptr],y
        sta     SF_TBANK,s

        ; Initialize dp_pen[0..len] = $FF, dp_wcnt[0..len] = $FF
        lda     SF_WBANK,s
        sta     thai_dst_ptr+2
        rep     #$20
        .a16
        lda     SF_WBASE,s
        sta     thai_dst_ptr    ; dp_pen base
        lda     SF_LEN,s
        tay
        sep     #$20
        .a8
        lda     #$FF
@init_pen:
        sta     [thai_dst_ptr],y
        dey
        bpl     @init_pen

        rep     #$20
        .a16
        lda     SF_WBASE,s
        clc
        adc     #DP_OFF_WCNT
        sta     thai_dst_ptr
        lda     SF_LEN,s
        tay
        sep     #$20
        .a8
        lda     #$FF
@init_wcnt:
        sta     [thai_dst_ptr],y
        dey
        bpl     @init_wcnt

        ; dp_pen[0] = 0, dp_wcnt[0] = 0, dp_prev[0] = 0
        rep     #$20
        .a16
        lda     SF_WBASE,s
        sta     thai_dst_ptr
        sep     #$20
        .a8
        ldy     #$0000
        lda     #$00
        sta     [thai_dst_ptr],y
        ldy     #DP_OFF_WCNT
        sta     [thai_dst_ptr],y
        rep     #$20
        .a16
        lda     #$0000
        ldy     #DP_OFF_PREV
        sta     [thai_dst_ptr],y
        sta     SF_I,s
        sep     #$20
        .a8
        bra     @dp_loop

@zero_len:
        .a16
        lda     #$0000
        ldy     #ThaiCtx::brk_cache_cnt
        sta     [thai_ctx_ptr],y
        ldy     #ThaiCtx::brk_cache_idx
        sta     [thai_ctx_ptr],y
        tsc
        clc
        adc     #SF_SIZE
        tcs
        ldx     #$0000
        sep     #$20
        .a8
        clc
        plb
        rtl

; --- Main Forward-DP loop: i = 0 .. chunk_len - 1 ---
@dp_loop:
        .a8
        .i16
        rep     #$20
        .a16
        lda     SF_I,s
        cmp     SF_LEN,s
        sep     #$20
        .a8
        bcc     :+
        jmp     @dp_backtrack
:
        ; Check if dp_pen[i] == $FF (unreachable)
        lda     SF_WBANK,s
        sta     thai_dst_ptr+2
        rep     #$20
        .a16
        lda     SF_WBASE,s
        sta     thai_dst_ptr
        lda     SF_I,s
        tay
        sep     #$20
        .a8
        lda     [thai_dst_ptr],y
        cmp     #$FF
        bne     @i_reach
        jmp     @dp_next_i

@i_reach:
        sta     SF_BPEN,s
        rep     #$20
        .a16
        lda     SF_WBASE,s
        clc
        adc     #DP_OFF_WCNT
        sta     thai_dst_ptr
        sep     #$20
        .a8
        lda     [thai_dst_ptr],y
        sta     SF_BWCNT,s

        ; Inspect text[i]
        lda     SF_TBANK,s
        sta     thai_src_ptr+2
        rep     #$20
        .a16
        lda     SF_START,s
        sta     thai_src_ptr
        lda     SF_I,s
        tay
        sep     #$20
        .a8
        lda     [thai_src_ptr],y
        jsr     IsThaiWordByte
        bcs     @thai_pos

        ; Non-Thai byte (space, newline, ASCII, Thai digit/punct):
        ; Advance 1 byte (or contiguous ASCII/digit run) as 0-penalty token
        ; Single-byte for space/newline, or 1 byte per non-Thai char
        rep     #$20
        .a16
        lda     SF_I,s
        inc     a
        sta     SF_J,s
        sep     #$20
        .a8
        ; Candidate: pen = base_pen, wcnt = base_wcnt + 1
        lda     SF_BPEN,s
        sta     thai_b0         ; cand_pen
        lda     SF_BWCNT,s
        inc     a
        bne     :+
        lda     #$FE
:       sta     thai_b1         ; cand_wcnt
        jsr     RelaxEdge
        jmp     @dp_next_i

@thai_pos:
        ; Point ctx.text_ptr = chunk_start + i and call thai_brk_dawg_match
        rep     #$20
        .a16
        lda     SF_START,s
        clc
        adc     SF_I,s
        ldy     #ThaiCtx::text_ptr
        sta     [thai_ctx_ptr],y
        lda     SF_LEN,s
        sec
        sbc     SF_I,s
        tay                     ; Y = remaining len
        sep     #$20
        .a8
        lda     thai_ctx_ptr+2
        ldx     thai_ctx_ptr
        jsl     thai_brk_dawg_match
        bcs     @do_fallback
        sta     SF_MCNT,s
        lda     #$00
        sta     SF_MIDX,s

@match_loop:
        lda     SF_MIDX,s
        cmp     SF_MCNT,s
        bcs     @do_fallback

        ; Read match_len = work[DP_OFF_MATCH + midx]
        lda     SF_WBANK,s
        sta     thai_dst_ptr+2
        rep     #$20
        .a16
        lda     SF_WBASE,s
        clc
        adc     #DP_OFF_MATCH
        sta     thai_dst_ptr
        lda     SF_MIDX,s
        and     #$00FF
        tay
        sep     #$20
        .a8
        lda     [thai_dst_ptr],y

        ; j = i + match_len
        rep     #$20
        .a16
        and     #$00FF
        clc
        adc     SF_I,s
        sta     SF_J,s
        ; Check if j < len and text[j] is combining -> skip invalid split
        cmp     SF_LEN,s
        sep     #$20
        .a8
        bcs     @match_ok
        lda     SF_TBANK,s
        sta     thai_src_ptr+2
        rep     #$20
        .a16
        lda     SF_START,s
        sta     thai_src_ptr
        lda     SF_J,s
        tay
        sep     #$20
        .a8
        lda     [thai_src_ptr],y
        jsr     IsCombining
        bcs     @match_next

@match_ok:
        lda     SF_BPEN,s
        sta     thai_b0         ; pen = base_pen + 0
        lda     SF_BWCNT,s
        inc     a
        bne     :+
        lda     #$FE
:       sta     thai_b1         ; wcnt = base_wcnt + 1
        jsr     RelaxEdge

@match_next:
        lda     SF_MIDX,s
        inc     a
        sta     SF_MIDX,s
        bra     @match_loop

@do_fallback:
        ; Fallback: consume 1 cell (base + trailing combining marks), pen = base_pen + cell_bytes
        lda     SF_TBANK,s
        sta     thai_src_ptr+2
        rep     #$20
        .a16
        lda     SF_START,s
        sta     thai_src_ptr
        lda     SF_I,s
        inc     a
        sta     SF_J,s
        sep     #$20
        .a8
@fb_comb:
        rep     #$20
        .a16
        lda     SF_J,s
        cmp     SF_LEN,s
        sep     #$20
        .a8
        bcs     @fb_relax
        rep     #$20
        .a16
        lda     SF_J,s
        tay
        sep     #$20
        .a8
        lda     [thai_src_ptr],y
        jsr     IsCombining
        bcc     @fb_relax
        rep     #$20
        .a16
        lda     SF_J,s
        inc     a
        sta     SF_J,s
        sep     #$20
        .a8
        bra     @fb_comb

@fb_relax:
        ; cell_bytes = j - i
        rep     #$20
        .a16
        lda     SF_J,s
        sec
        sbc     SF_I,s
        sep     #$20
        .a8
        clc
        adc     SF_BPEN,s
        bcc     :+
        lda     #$FE
:       cmp     #$FF
        bne     :+
        lda     #$FE
:       sta     thai_b0
        lda     SF_BWCNT,s
        inc     a
        bne     :+
        lda     #$FE
:       sta     thai_b1
        jsr     RelaxEdge

@dp_next_i:
        rep     #$20
        .a16
        lda     SF_I,s
        inc     a
        sta     SF_I,s
        sep     #$20
        .a8
        jmp     @dp_loop

; --- Backtrack from chunk_len -> 0 using dp_prev ---
@dp_backtrack:
        lda     SF_WBANK,s
        sta     thai_dst_ptr+2
        rep     #$20
        .a16
        lda     SF_WBASE,s
        clc
        adc     #DP_OFF_PREV
        sta     thai_src_ptr    ; src_ptr -> dp_prev
        lda     SF_WBASE,s
        clc
        adc     #DP_OFF_REV
        sta     thai_dst_ptr    ; dst_ptr -> rev_buf
        sep     #$20
        .a8
        lda     SF_WBANK,s
        sta     thai_src_ptr+2

        rep     #$20
        .a16
        lda     #$0000
        sta     SF_OUTCNT,s
        lda     SF_LEN,s        ; cur = chunk_len
@bt_loop:
        beq     @bt_emit
        ; prev = dp_prev[cur * 2]
        asl     a
        tay
        lda     [thai_src_ptr],y
        sta     thai_tmp2       ; prev
        lda     SF_OUTCNT,s
        cmp     #256
        bcs     @bt_skip_push
        asl     a
        tay
        lda     thai_tmp2
        clc
        adc     SF_START,s      ; absolute offset in text bank!
        sta     [thai_dst_ptr],y
        lda     SF_OUTCNT,s
        inc     a
        sta     SF_OUTCNT,s
@bt_skip_push:
        lda     thai_tmp2       ; A = prev
        bra     @bt_loop

@bt_emit:
        ; Copy rev_buf in reverse order into ctx.brk_out_ptr[0..cnt-1]
        ; Clamp outcnt to max_breaks
        lda     SF_OUTCNT,s
        cmp     SF_MAXBRK,s
        bcc     :+
        lda     SF_MAXBRK,s
        sta     SF_OUTCNT,s
:       ; src_ptr = rev_buf, dst_ptr = ctx.brk_out_ptr
        lda     SF_WBASE,s
        clc
        adc     #DP_OFF_REV
        sta     thai_src_ptr
        ldy     #ThaiCtx::brk_out_ptr
        lda     [thai_ctx_ptr],y
        sta     thai_dst_ptr
        sep     #$20
        .a8
        lda     SF_WBANK,s
        sta     thai_src_ptr+2
        ldy     #ThaiCtx::brk_out_ptr+2
        lda     [thai_ctx_ptr],y
        sta     thai_dst_ptr+2

        rep     #$20
        .a16
        lda     SF_OUTCNT,s
        beq     @dp_cleanup
        ; i_dst = 0, i_src = (outcnt - 1) * 2
        dec     a
        asl     a
        sta     thai_tmp0       ; src byte idx
        stz     thai_tmp1       ; dst byte idx
@rev_copy:
        ldy     thai_tmp0
        lda     [thai_src_ptr],y
        ldy     thai_tmp1
        sta     [thai_dst_ptr],y
        lda     thai_tmp1
        inc     a
        inc     a
        sta     thai_tmp1
        lda     thai_tmp0
        beq     @dp_cleanup
        dec     a
        dec     a
        sta     thai_tmp0
        bra     @rev_copy

@dp_cleanup:
        ; Restore ctx.text_ptr, ctx.match_buf_ptr, store brk_cache_cnt & idx=0
        lda     SF_START,s
        ldy     #ThaiCtx::text_ptr
        sta     [thai_ctx_ptr],y
        lda     SF_OMBUF_LO,s
        ldy     #ThaiCtx::match_buf_ptr
        sta     [thai_ctx_ptr],y
        lda     SF_OUTCNT,s
        ldy     #ThaiCtx::brk_cache_cnt
        sta     [thai_ctx_ptr],y
        lda     SF_OUTCNT,s
        tax
        lda     #$0000
        ldy     #ThaiCtx::brk_cache_idx
        sta     [thai_ctx_ptr],y

        sep     #$20
        .a8
        lda     SF_OMBUF_BK,s
        ldy     #ThaiCtx::match_buf_ptr+2
        sta     [thai_ctx_ptr],y

        ; Free stack frame
        rep     #$20
        .a16
        tsc
        clc
        adc     #SF_SIZE
        tcs
        sep     #$20
        .a8
        clc
        plb
        rtl

; ---------------------------------------------------------------------------
; RelaxEdge (local JSR inside thai_brk_segment; stack offset +2 due to RTS!)
;   Inputs: thai_b0 = cand_pen, thai_b1 = cand_wcnt, (SF_J+2,s) = j, (SF_I+2,s) = i
; ---------------------------------------------------------------------------
RelaxEdge:
        .a8
        .i16
        lda     SF_WBANK+2,s
        sta     thai_dst_ptr+2
        rep     #$20
        .a16
        lda     SF_WBASE+2,s
        sta     thai_dst_ptr    ; dp_pen
        lda     SF_J+2,s
        tay
        sep     #$20
        .a8
        lda     [thai_dst_ptr],y ; cur_pen
        cmp     thai_b0
        bcc     @no_rel         ; cur_pen < cand_pen
        bne     @do_rel         ; cur_pen > cand_pen
        ; Tie on penalty -> compare wcnt
        rep     #$20
        .a16
        lda     SF_WBASE+2,s
        clc
        adc     #DP_OFF_WCNT
        sta     thai_dst_ptr
        sep     #$20
        .a8
        lda     [thai_dst_ptr],y ; cur_wcnt
        cmp     thai_b1
        bcc     @no_rel
        beq     @no_rel
@do_rel:
        ; Update dp_pen[j] = cand_pen
        rep     #$20
        .a16
        lda     SF_WBASE+2,s
        sta     thai_dst_ptr
        sep     #$20
        .a8
        lda     thai_b0
        sta     [thai_dst_ptr],y
        ; Update dp_wcnt[j] = cand_wcnt
        rep     #$20
        .a16
        lda     SF_WBASE+2,s
        clc
        adc     #DP_OFF_WCNT
        sta     thai_dst_ptr
        sep     #$20
        .a8
        lda     thai_b1
        sta     [thai_dst_ptr],y
        ; Update dp_prev[j * 2] = i
        rep     #$20
        .a16
        lda     SF_WBASE+2,s
        clc
        adc     #DP_OFF_PREV
        sta     thai_dst_ptr
        lda     SF_J+2,s
        asl     a
        tay
        lda     SF_I+2,s
        sta     [thai_dst_ptr],y
        sep     #$20
        .a8
@no_rel:
        rts

; ---------------------------------------------------------------------------
; thai_brk_next_word:
;   In (.a8 .i16): A = ctx bank, X = ctx ptr
;   Steps forward through cached brk_out_ptr[0..brk_cache_cnt-1].
;   Updates ctx.text_ptr to next word start, returns X = word byte len, C=1 at EOF.
; ---------------------------------------------------------------------------
thai_brk_next_word:
        .a8
        .i16
        phb
        stx     thai_ctx_ptr
        sta     thai_ctx_ptr+2

        rep     #$20
        .a16
        ldy     #ThaiCtx::brk_cache_idx
        lda     [thai_ctx_ptr],y
        sta     thai_tmp0
        ldy     #ThaiCtx::brk_cache_cnt
        lda     [thai_ctx_ptr],y
        sta     thai_tmp1
        lda     thai_tmp0
        cmp     thai_tmp1
        bcc     @has_next
        sep     #$20
        .a8
        ldx     #$0000
        sec
        plb
        rtl

@has_next:
        ; Load brk_out_ptr
        ldy     #ThaiCtx::brk_out_ptr
        lda     [thai_ctx_ptr],y
        sta     thai_dst_ptr
        sep     #$20
        .a8
        ldy     #ThaiCtx::brk_out_ptr+2
        lda     [thai_ctx_ptr],y
        sta     thai_dst_ptr+2

        rep     #$20
        .a16
        lda     thai_tmp0
        asl     a
        tay
        lda     [thai_dst_ptr],y
        sta     thai_tmp2       ; cur_word_start
        ; Next word start = brk_out[idx+1] if idx+1 < cnt else text_end
        lda     thai_tmp0
        inc     a
        ldy     #ThaiCtx::brk_cache_idx
        sta     [thai_ctx_ptr],y
        cmp     thai_tmp1
        bcs     @use_end
        asl     a
        tay
        lda     [thai_dst_ptr],y
        bra     @got_next
@use_end:
        ldy     #ThaiCtx::text_end
        lda     [thai_ctx_ptr],y
@got_next:
        ldy     #ThaiCtx::text_ptr
        sta     [thai_ctx_ptr],y
        sec
        sbc     thai_tmp2
        tax                     ; X = word len
        sep     #$20
        .a8
        clc
        plb
        rtl

; ---------------------------------------------------------------------------
; thai_brk_prev_word:
;   In (.a8 .i16): A = ctx bank, X = ctx ptr
;   Steps back in cached brk_out_ptr; returns X = word len, C=1 if at index 0.
; ---------------------------------------------------------------------------
thai_brk_prev_word:
        .a8
        .i16
        phb
        stx     thai_ctx_ptr
        sta     thai_ctx_ptr+2

        rep     #$20
        .a16
        ldy     #ThaiCtx::brk_cache_idx
        lda     [thai_ctx_ptr],y
        bne     @can_prev
        sep     #$20
        .a8
        ldx     #$0000
        sec
        plb
        rtl

@can_prev:
        dec     a
        sta     thai_tmp0
        sta     [thai_ctx_ptr],y

        ldy     #ThaiCtx::brk_out_ptr
        lda     [thai_ctx_ptr],y
        sta     thai_dst_ptr
        sep     #$20
        .a8
        ldy     #ThaiCtx::brk_out_ptr+2
        lda     [thai_ctx_ptr],y
        sta     thai_dst_ptr+2

        rep     #$20
        .a16
        lda     thai_tmp0
        asl     a
        tay
        lda     [thai_dst_ptr],y
        sta     thai_tmp2       ; prev_word_start
        ldy     #ThaiCtx::text_ptr
        sta     [thai_ctx_ptr],y
        ; Compute word len = next - prev
        lda     thai_tmp0
        inc     a
        ldy     #ThaiCtx::brk_cache_cnt
        cmp     [thai_ctx_ptr],y
        bcs     @p_end
        asl     a
        tay
        lda     [thai_dst_ptr],y
        bra     @p_len
@p_end:
        ldy     #ThaiCtx::text_end
        lda     [thai_ctx_ptr],y
@p_len:
        sec
        sbc     thai_tmp2
        tax
        sep     #$20
        .a8
        clc
        plb
        rtl
