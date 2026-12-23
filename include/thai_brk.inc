; include/thai_brk.inc - libthai_brk.lib JSL imports & break constants
.ifndef _THAI_BRK_INC_
_THAI_BRK_INC_ = 1

THAI_PREBREAK_CHAR = $1F
THAI_DAWG_ROOT_BASE = $A0
THAI_DAWG_MAX_WORD  = 20

.ifndef THAI_BRK_IMPL
.import thai_brk_init
.import thai_brk_prebreak_next
.import thai_brk_prebreak_segment
.import thai_brk_dawg_match
.import thai_brk_segment
.import thai_brk_next_word
.import thai_brk_prev_word
.endif

.endif
