# libthai-ca65 — Native SNES 65816 Thai VWF & Word-Break Library

Clean-room, modular `ca65` / `ar65` / `ld65` library for rendering native **TIS-620** Thai text on stock SNES hardware, with 4-tier Thai shaping, 2bpp/4bpp planar VWF blitting, WTT 2.0 cell iteration, and optional runtime ICU DAWG word-breaking. The same compiled archives link into both **LoROM (`$20`)** and **HiROM (`$21`)** cartridges.

## Modules

| Archive | Sources | Contents |
|---|---|---|
| `libthai_core.lib` | `src/core/` | WTT 2.0 17-class LUT + 17×17 composability matrix, `thai_next_cell` / `thai_prev_cell`, `thai_tis620_to_ucs2` |
| `libthai_vwf.lib` | `src/vwf/` | 2bpp (BG3) and 4bpp (BG1/BG2) planar VWF blitters into a caller-supplied WRAM tile buffer, 4-tier Thai shaping, 1-px drop shadow, `$1F` soft-break box wrapper |
| `libthai_brk.lib` | `src/brk/` | Zero-DAWG `$1F` pre-break scanner, LoROM/HiROM bank-aligned DAWG prefix matcher, runtime 65816 Forward-DP `thbrk` |

All public entry points use the far-call **`JSL` / `RTL`** ABI: `A` = bank of the caller's `ThaiCtx`, `X` = 16-bit address of `ThaiCtx`. Code and tables live in relocatable segments (`THAI_CORE_CODE`, `THAI_VWF_CODE`, `THAI_BRK_CODE`, `THAI_RODATA`), and the library reserves **0 bytes of static WRAM**: every buffer (tile canvas, DP scratch, break output) is supplied by the caller through the 64-byte `ThaiCtx` (`include/thai_ctx.inc`).

Link order: `libthai_vwf.lib libthai_brk.lib libthai_core.lib` (vwf and brk call core). A game that only needs `$1F` pre-broken text can omit the DAWG data entirely.

### LoROM and HiROM

`ThaiCtx::brk_mode` selects `PREBREAK_1F` (0), `DAWG_LOROM` (1) or `DAWG_HIROM` (2); `ThaiCtx::dawg_base_bank` gives the first DAWG bank. `tools/build_dawg.py --lorom` packs 32 KiB banks, `--hirom` packs 64 KiB banks, and no DAWG node crosses a bank boundary. `tests/test_hirom_main.asm` builds a HiROM `$21` ROM from the exact same `.lib` files.

### VWF renderer

- Font: canonical `TVWF` v1 pack `fonts/thai_pixel_retro_vwf.bin` (3,516 B, 142 glyphs).
- Shaping: Sara Am decomposition with tone lift, footless `ญ`/`ฐ` (`$FC`/`$FD`), descender `ฎ`/`ฏ` shift, tall-ascender shift for `ป`/`ฝ`/`ฟ` only (`ฬ` `$CC` is tail-anchored and is not shifted), bare combining marks on a virtual base.
- Configurable box width, line count, and fg / shadow / bg palette indices, for both 2bpp and 4bpp.

## CLI tools (`tools/`)

| Tool | Purpose |
|---|---|
| `utf8_to_tis620.py` | Strict UTF-8 → TIS-620 encoder with TVWF glyph-coverage check (`$0C` = viewer page break) |
| `prebreak_tis620.py` | Build-time ICU-dictionary word segmentation that inserts `$1F` soft breaks |
| `build_dawg.py` | Minimized 4 B/edge DAWG compiler (`--lorom` / `--hirom`, `--subset`, `--test`) |
| `fix_snes_checksum.py` | SNES header checksum fix / verify for LoROM and HiROM |
| `snes_capture.py` | Headless `bsnes-mercury-accuracy` libretro runner with scripted joypad input and 256×224 PNG capture |
| `gen_hud_font.py` | Generates the stress viewer's 4bpp HUD font and OAM cursor tiles |

## Build & verify

Requirements: cc65 (`ca65`, `ar65`, `ld65`), Python 3 with Pillow, and `bsnes_mercury_accuracy_libretro.so`.

```bash
make clean && make && make verify
```

`make` writes transient objects to `bld/` and deliverables to `artifacts/` (three `.lib` archives, `rpg_dialogue.sfc`, `stress_viewer.sfc`, `test_hirom.sfc`). `make verify` runs the host unit tests and the headless emulator checks, and regenerates the PNG captures in `artifacts/`.

## Examples

### `examples/rpg_dialogue/` — 32 KiB LoROM, 4bpp RPG dialogue box

Classic SNES RPG dialogue window on BG1/BG2 with speaker name and frame, caller-supplied WRAM tile buffer, configurable box width and colours, build-time `$1F` pre-break, **0 B DAWG linked**. Controls: `A` next page, `B` palette theme.

![RPG dialogue page 1](docs/screenshots/rpg_dialogue_p1.png)
![RPG dialogue page 2](docs/screenshots/rpg_dialogue_p2.png)

### `examples/stress_viewer/` — 256 KiB LoROM, 2bpp BG3 stress-test viewer

On-ROM 5-bank ICU DAWG, runtime Forward-DP word wrapping, BG1 8×8 live HUD and OAM cursor. The corpus is split into 8 pages by `$0C` page breaks; each section starts at the top of a page:

| Page | Content | Capture |
|---|---|---|
| 0 | Pangram (boot screen) | `stress_s0_pangram.png` |
| 1 | Stress 1: lower vowels with `ญ ฐ ฎ ฏ` | `stress_s1_below.png` |
| 2 | Stress 2: tall ascenders `ป ฝ ฟ ฬ` | `stress_s2_tall.png` |
| 3 | Stress 3: stacked vowels, tones and marks | `stress_s3_stack.png` |
| 4 | Stress 4: leading vowels vs tones, line spacing | `stress_s4_leading.png` |
| 5 | Stress 5: look-alike pairs and special characters | `stress_s5_special.png` |
| 6 | `WTT:RJ!` bare-marks diagnostics | `stress_s6_wtt_rj.png` |
| 7 | Runtime DAWG-wrapped Thai prose | `stress_prose.png` |

Controls: `L`/`R` cycle mode (`CELL` / `WORD` / `PAGE`), `D-Pad Left/Right` step cell/word (or page in `PAGE` mode), `D-Pad Up/Down` move by line, `Select` next page (wraps), `Start` reset to boot state, `A` theme (dark RPG blue / parchment), `B` drop-shadow toggle.

![Pangram boot page](docs/screenshots/stress_s0_pangram.png)
![Stress 1](docs/screenshots/stress_s1_below.png)
![Stress 2](docs/screenshots/stress_s2_tall.png)
![Stress 3](docs/screenshots/stress_s3_stack.png)
![Stress 4](docs/screenshots/stress_s4_leading.png)
![Stress 5](docs/screenshots/stress_s5_special.png)
![WTT:RJ! bare marks](docs/screenshots/stress_s6_wtt_rj.png)
![Wrapped prose](docs/screenshots/stress_prose.png)
![WORD mode](docs/screenshots/stress_word.png)

### HiROM `$21` link & boot test

![HiROM test](docs/screenshots/test_hirom.png)

## Repository layout

```
include/    public headers (ThaiCtx, core/vwf/brk imports, SNES registers)
src/        core/ vwf/ brk/ library sources
tools/      CLI tools
fonts/      TVWF v1 font pack (SIL OFL 1.1)
data/       ICU Thai dictionary (Unicode License v3)
examples/   rpg_dialogue/ stress_viewer/
tests/      host unit tests, HiROM link test, emulator verification
docs/screenshots/  curated captures used by this README
artifacts/  generated .lib / .sfc / .png (not tracked)
bld/        transient objects (not tracked)
```

## Licensing

See [`LICENSES.md`](LICENSES.md): MIT (code and tools), SIL OFL 1.1 (`TVWF` font), Unicode License v3 (ICU Thai dictionary). No LGPL/GPL/NC code or data.
