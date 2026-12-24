# Makefile - libthai-ca65: modular SNES 65816 Thai text engine (LoROM & HiROM)
CA65    = ca65
AR65    = ar65
LD65    = ld65
PYTHON  = python3

CAFLAGS = --cpu 65816 -I include --bin-include-dir fonts --bin-include-dir bld

CORE_OBJS = bld/wtt_tables.o bld/wtt_core.o bld/ucs2_map.o bld/cell_iter.o
VWF_OBJS  = bld/vwf_init.o bld/vwf_measure.o bld/vwf_blit_2bpp.o bld/vwf_blit_4bpp.o bld/vwf_render.o
BRK_OBJS  = bld/brk_init.o bld/brk_prebreak.o bld/brk_dawg.o bld/brk_dp.o

LIBS = artifacts/libthai_core.lib artifacts/libthai_vwf.lib artifacts/libthai_brk.lib
ROMS = artifacts/rpg_dialogue.sfc artifacts/stress_viewer.sfc artifacts/test_hirom.sfc

.PHONY: all libs roms verify clean

all: libs roms

libs: $(LIBS)

roms: $(ROMS)

bld:
	mkdir -p bld artifacts

# --- Core archive (libthai_core.lib) ---
bld/%.o: src/core/%.asm include/thai_ctx.inc include/thai_core.inc | bld
	$(CA65) $(CAFLAGS) $< -o $@

artifacts/libthai_core.lib: $(CORE_OBJS) | bld
	rm -f $@
	$(AR65) r $@ $(CORE_OBJS)

# --- VWF 2bpp/4bpp archive (libthai_vwf.lib) ---
bld/%.o: src/vwf/%.asm include/thai_ctx.inc include/thai_core.inc include/thai_vwf.inc include/thai_brk.inc | bld
	$(CA65) $(CAFLAGS) $< -o $@

artifacts/libthai_vwf.lib: $(VWF_OBJS) | bld
	rm -f $@
	$(AR65) r $@ $(VWF_OBJS)

# --- Break / DAWG archive (libthai_brk.lib) ---
bld/%.o: src/brk/%.asm include/thai_ctx.inc include/thai_brk.inc | bld
	$(CA65) $(CAFLAGS) $< -o $@

artifacts/libthai_brk.lib: $(BRK_OBJS) | bld
	rm -f $@
	$(AR65) r $@ $(BRK_OBJS)

# --- Compiled DAWG & assets ---
bld/dawg_lo/dawg_root_lut.bin: data/icu_thaidict.txt tools/build_dawg.py | bld
	$(PYTHON) tools/build_dawg.py --dict data/icu_thaidict.txt --out-dir bld/dawg_lo --lorom --base-bank 0x02

bld/dawg_hi/dawg_root_lut.bin: data/icu_thaidict.txt tools/build_dawg.py | bld
	$(PYTHON) tools/build_dawg.py --dict data/icu_thaidict.txt --out-dir bld/dawg_hi --hirom --base-bank 0xC1

bld/rpg_script.bin: examples/rpg_dialogue/script_thai.txt data/icu_thaidict.txt tools/prebreak_tis620.py | bld
	$(PYTHON) tools/prebreak_tis620.py $< --dict data/icu_thaidict.txt -o $@ --stats

bld/corpus_stress.bin: examples/stress_viewer/corpus_stress.txt fonts/thai_pixel_retro_vwf.json tools/utf8_to_tis620.py | bld
	$(PYTHON) tools/utf8_to_tis620.py $< -o $@ --check-font fonts/thai_pixel_retro_vwf.json

bld/hud_font_4bpp.bin: tools/gen_hud_font.py | bld
	$(PYTHON) tools/gen_hud_font.py $@

# --- Example 1: 32 KiB LoROM, 4bpp BG1/BG2 RPG Dialogue Box (0 B DAWG) ---
bld/rpg_dialogue_main.o: examples/rpg_dialogue/main.asm bld/rpg_script.bin fonts/thai_pixel_retro_vwf.bin | bld
	$(CA65) $(CAFLAGS) $< -o $@

artifacts/rpg_dialogue.sfc: bld/rpg_dialogue_main.o $(LIBS) examples/rpg_dialogue/lorom_32k.cfg
	$(LD65) -C examples/rpg_dialogue/lorom_32k.cfg -m bld/rpg_dialogue.map -o $@ bld/rpg_dialogue_main.o artifacts/libthai_vwf.lib artifacts/libthai_brk.lib artifacts/libthai_core.lib
	$(PYTHON) tools/fix_snes_checksum.py --mode lorom $@

# --- Example 2: 256 KiB LoROM, 2bpp BG3 Stress-Test Viewer (on-ROM ICU DAWG) ---
bld/stress_hud.o: examples/stress_viewer/hud.asm bld/hud_font_4bpp.bin | bld
	$(CA65) $(CAFLAGS) $< -o $@

bld/stress_main.o: examples/stress_viewer/main.asm bld/corpus_stress.bin bld/dawg_lo/dawg_root_lut.bin fonts/thai_pixel_retro_vwf.bin | bld
	$(CA65) $(CAFLAGS) $< -o $@

artifacts/stress_viewer.sfc: bld/stress_main.o bld/stress_hud.o $(LIBS) examples/stress_viewer/lorom_256k.cfg
	$(LD65) -C examples/stress_viewer/lorom_256k.cfg -m bld/stress_viewer.map -o $@ bld/stress_main.o bld/stress_hud.o artifacts/libthai_vwf.lib artifacts/libthai_brk.lib artifacts/libthai_core.lib
	$(PYTHON) tools/fix_snes_checksum.py --mode lorom $@

# --- HiROM ($21) Link & Boot Test ROM (exact same .lib archives) ---
bld/test_hirom_main.o: tests/test_hirom_main.asm bld/dawg_hi/dawg_root_lut.bin fonts/thai_pixel_retro_vwf.bin | bld
	$(CA65) $(CAFLAGS) $< -o $@

artifacts/test_hirom.sfc: bld/test_hirom_main.o $(LIBS) tests/test_link_hirom.cfg
	$(LD65) -C tests/test_link_hirom.cfg -m bld/test_hirom.map -o $@ bld/test_hirom_main.o artifacts/libthai_vwf.lib artifacts/libthai_brk.lib artifacts/libthai_core.lib
	$(PYTHON) tools/fix_snes_checksum.py --mode hirom $@

verify: all
	$(PYTHON) tests/test_wtt_core.py
	$(PYTHON) tests/test_dawg_tools.py
	$(PYTHON) tests/test_left_edge_marks.py
	$(PYTHON) tests/verify_rpg_dialogue.py
	$(PYTHON) tests/verify_stress_viewer.py

clean:
	rm -rf bld
	rm -f artifacts/*.lib artifacts/*.sfc artifacts/*.png
