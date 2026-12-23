; include/thai_core.inc - libthai_core.lib JSL imports & WTT 2.0 constants
.ifndef _THAI_CORE_INC_
_THAI_CORE_INC_ = 1

; WTT 2.0 17 character classes (0..16)
WTT_CTRL = 0
WTT_NON  = 1
WTT_CONS = 2
WTT_LV   = 3
WTT_FV1  = 4
WTT_FV2  = 5
WTT_FV3  = 6
WTT_BV1  = 7
WTT_BV2  = 8
WTT_BD   = 9
WTT_TONE = 10
WTT_AD1  = 11
WTT_AD2  = 12
WTT_AD3  = 13
WTT_AV1  = 14
WTT_AV2  = 15
WTT_AV3  = 16

; WTT 2.0 composibility op codes (0..4)
WTT_CP   = 0   ; Composible (attach to current cell)
WTT_XC   = 1   ; Non-composible (start new cell)
WTT_AC   = 2   ; Accept (start new cell)
WTT_RJ   = 3   ; Reject (invalid sequence -> CELL_FLAG_INVALID)
WTT_SR   = 4   ; Strict reject

.ifndef THAI_CORE_IMPL
.import thai_wtt_class
.import thai_wtt_compose
.import thai_next_cell
.import thai_prev_cell
.import thai_tis620_to_ucs2
.import WTT_CLASS_TBL
.import WTT_IO_OP
.import WTT_CLASS_NAMES
.endif

.endif
