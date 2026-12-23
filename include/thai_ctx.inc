; include/thai_ctx.inc - ThaiCtx (64 B), THAI_ZP (24 B), and libthai-ca65 constants
.ifndef _THAI_CTX_INC_
_THAI_CTX_INC_ = 1

; --- Break / Memory-Model Modes ---
BRK_MODE_PREBREAK_1F    = 0
BRK_MODE_DAWG_LOROM     = 1
BRK_MODE_DAWG_HIROM     = 2

; --- VWF Flags (ThaiCtx::vwf_flags) ---
VWF_FLAG_SHADOW_EN      = $01
VWF_FLAG_USE_DMA0       = $02
VWF_FLAG_STRICT_WTT     = $04

; --- Cell Flags (ThaiCtx::cell_flags) ---
CELL_FLAG_DECOMP_AM     = $01
CELL_FLAG_FOOTLESS      = $02
CELL_FLAG_TALL          = $04
CELL_FLAG_DESC          = $08
CELL_FLAG_INVALID       = $80

; --- Caller-Allocated Context Struct (64 bytes, WRAM $7E or $7F) ---
.struct ThaiCtx
  ; Text cursor (10 B: $00..$09)
  text_ptr        .res 3  ; $00..$02  24-bit current read cursor
  text_start      .res 2  ; $03..$04  16-bit start offset in text_ptr bank
  text_end        .res 2  ; $05..$06  16-bit exclusive end offset in text_ptr bank
  last_cells      .res 1  ; $07       cell count rendered on last line
  reserved0       .res 2  ; $08..$09

  ; Current decomposed cell (10 B: $0A..$13)
  cell_start      .res 2  ; $0A..$0B  16-bit offset of cell start in text bank
  cell_len        .res 1  ; $0C       byte length of cell (1..4)
  cell_base       .res 1  ; $0D       base TIS-620 byte ($00 if bare mark)
  cell_above      .res 1  ; $0E       above-vowel byte ($00 if none; $ED if Sara Am)
  cell_below      .res 1  ; $0F       below-vowel/phinthu byte ($00 if none)
  cell_tone       .res 1  ; $10       tone/top diacritic byte ($00 if none)
  cell_flags      .res 1  ; $11       bit0=DECOMP_AM,1=FOOTLESS,2=TALL,3=DESC,7=INVALID
  cell_base_wtt   .res 1  ; $12       WTT 2.0 class of base byte
  cell_px_w       .res 1  ; $13       measured advance width in px

  ; VWF canvas config & state (22 B: $14..$29)
  buf_ptr         .res 3  ; $14..$16  24-bit WRAM planar tile buffer ($7E/$7F)
  font_ptr        .res 3  ; $17..$19  24-bit TVWF v1 binary in ROM
  box_width_px    .res 2  ; $1A..$1B  drawable width in px (e.g. 224 or 256)
  max_lines       .res 1  ; $1C       max Thai lines in box (1..9; 24 px each)
  bpp             .res 1  ; $1D       2 (16 B/tile, BG3) or 4 (32 B/tile, BG1/BG2)
  fg_color        .res 1  ; $1E       2bpp: 1..3; 4bpp: 1..15
  shadow_color    .res 1  ; $1F       0=off; 2bpp: 1..3; 4bpp: 1..15
  bg_color        .res 1  ; $20       2bpp: 0..3; 4bpp: 0..15
  vwf_flags       .res 1  ; $21       bit0=SHADOW_EN, bit1=USE_DMA0, bit2=STRICT_WTT
  tiles_per_row   .res 1  ; $22       derived: (box_width_px + 7) >> 3
  cur_line        .res 1  ; $23       current line index (0..max_lines-1)
  pen_x           .res 2  ; $24..$25  current pixel X in line (0..box_width_px)
  buf_bytes       .res 2  ; $26..$27  derived: tiles_per_row * max_lines * 3 * (16|32)
  plane_fg_mask   .res 1  ; $28       derived bit0..3 = fg_color
  plane_sh_mask   .res 1  ; $29       derived bit0..3 = shadow_color

  ; Break / DAWG config (22 B: $2A..$3F)
  brk_mode        .res 1  ; $2A       0=PREBREAK_1F, 1=DAWG_LOROM, 2=DAWG_HIROM
  dawg_base_bank  .res 1  ; $2B       first DAWG ROM bank (LoROM e.g. $02; HiROM e.g. $C1)
  dawg_root_ptr   .res 3  ; $2C..$2E  24-bit ptr to 288 B Root LUT
  brk_work_ptr    .res 3  ; $2F..$31  24-bit ptr to 2,600 B caller DP scratch WRAM
  brk_out_ptr     .res 3  ; $32..$34  24-bit ptr to caller u16[] break-offset array
  match_buf_ptr   .res 3  ; $35..$37  24-bit ptr to caller 20 B match-length buffer
  brk_cache_cnt   .res 2  ; $38..$39  cached break count in brk_out_ptr
  brk_cache_idx   .res 2  ; $3A..$3B  current index into brk_out_ptr
  reserved1       .res 4  ; $3C..$3F  padding to 64 bytes
.endstruct

.assert .sizeof(ThaiCtx) = 64, error, "ThaiCtx must be exactly 64 bytes"

; --- THAI_ZP (24 bytes relocatable zeropage scratch) ---
.ifndef THAI_ZP_OWNER
.importzp thai_ctx_ptr, thai_src_ptr, thai_dst_ptr, thai_fnt_ptr
.importzp thai_tmp0, thai_tmp1, thai_tmp2, thai_tmp3
.importzp thai_b0, thai_b1, thai_b2, thai_b3
.endif

.endif
