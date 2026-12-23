; include/thai_vwf.inc - libthai_vwf.lib JSL imports & TVWF v1 binary offsets
.ifndef _THAI_VWF_INC_
_THAI_VWF_INC_ = 1

; TVWF v1 binary layout offsets
TVWF_CELL_H             = 24
TVWF_OFF_CLASS_TBL      = $0010
TVWF_OFF_ANCHOR_TBL     = $0110
TVWF_OFF_GLYPH_META     = $0210
TVWF_OFF_BITMAP_BLOB    = $0A10

; Settled Thai VWF shaping constants
TVWF_SPACE_ADV          = 4
TVWF_BARE_MARK_ADV      = 6
TVWF_TALL_DX            = $FE     ; -2 px for ป/ฝ/ฟ only (NOT ฬ!)
TVWF_DESC_BELOW_DY      = 3       ; +3 px for ฎ/ฏ below-marks
TVWF_TONE_LIFT_Y        = 0       ; Tier 1 lifted tone y_offset
TVWF_GLYPH_YO_FOOTLESS  = $FC
TVWF_GLYPH_THO_FOOTLESS = $FD

; TVWF Glyph Classes
TVWF_C_CTRL             = 0
TVWF_C_SPACE            = 1
TVWF_C_BASE             = 2
TVWF_C_TALL             = 3
TVWF_C_DESC             = 4
TVWF_C_FOOT             = 5
TVWF_C_LEAD             = 6
TVWF_C_ABOVE            = 7
TVWF_C_BELOW            = 8
TVWF_C_TONE             = 9
TVWF_C_AM               = 10
TVWF_C_INVALID          = 11

.ifndef THAI_VWF_IMPL
.import thai_vwf_init
.import thai_vwf_clear
.import thai_vwf_measure_cell
.import thai_vwf_measure_word
.import thai_vwf_render_cell
.import thai_vwf_render_line
.import thai_vwf_render_box
.endif

.endif
