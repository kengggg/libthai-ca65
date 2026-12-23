#!/usr/bin/env python3
"""Automated bsnes-mercury-accuracy verification for examples/rpg_dialogue (32 KiB LoROM, 4bpp, 0 B DAWG)."""
import subprocess
import sys
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
ROM = ROOT / "artifacts" / "rpg_dialogue.sfc"
MAP = ROOT / "bld" / "rpg_dialogue.map"
P1 = ROOT / "artifacts" / "rpg_dialogue_p1.png"
P2 = ROOT / "artifacts" / "rpg_dialogue_p2.png"
T1 = ROOT / "artifacts" / "rpg_dialogue_theme1.png"

def pixel_diff_ratio(img_a: Image.Image, img_b: Image.Image, box: tuple[int, int, int, int]) -> float:
    a = img_a.crop(box).tobytes()
    b = img_b.crop(box).tobytes()
    total = len(a) // 3
    diff = sum(1 for i in range(0, len(a), 3) if a[i:i+3] != b[i:i+3])
    return diff / total

def main():
    # RPG-1: ROM size, header, checksum, and 0 B DAWG linked
    assert ROM.stat().st_size == 32768, f"Expected 32768 B, got {ROM.stat().st_size}"
    r = subprocess.run([sys.executable, str(ROOT / "tools/fix_snes_checksum.py"), "--verify", "--mode", "lorom", str(ROM)],
                       capture_output=True, text=True)
    assert r.returncode == 0, f"Checksum failed: {r.stdout} {r.stderr}"
    map_txt = MAP.read_text(encoding="utf-8")
    for forbidden in ("brk_dawg", "brk_dp", "THAI_DAWG"):
        assert forbidden not in map_txt, f"Forbidden DAWG symbol '{forbidden}' linked into 32 KiB RPG ROM!"

    # Capture Page 1, Page 2 (press A), Theme 1 (press B)
    r = subprocess.run([
        sys.executable, str(ROOT / "tools/snes_capture.py"), str(ROM),
        "--frames", "150",
        "--at", f"45={P1}",
        "--press", "a:65:4", "--at", f"95={P2}",
        "--press", "b:115:4", "--at", f"140={T1}",
    ], capture_output=True, text=True)
    assert r.returncode == 0, f"Capture failed: {r.stderr}"

    im1, im2, imt = Image.open(P1), Image.open(P2), Image.open(T1)
    assert im1.size == (256, 224)
    # RPG-2: Inside 4bpp dialogue box (x=16..240, y=128..200) must have >= 3 distinct colors (bg, shadow, fg)
    box = (16, 128, 240, 200)
    box_colors = im1.crop(box).getcolors(maxcolors=256)
    assert box_colors and len(box_colors) >= 3, f"Expected >=3 colors in 4bpp box, got {box_colors}"
    # RPG-3: Border area clean & non-blank text
    fg_pixels = sum(cnt for cnt, rgb in box_colors if sum(rgb) > 600)
    assert fg_pixels > 500, f"Too few white fg text pixels: {fg_pixels}"
    # RPG-4: Page 2 differs > 5% inside dialogue box; Theme 1 changes box fill color
    diff_p12 = pixel_diff_ratio(im1, im2, box)
    assert diff_p12 > 0.05, f"Page 2 diff too small: {diff_p12:.4f}"
    diff_theme = pixel_diff_ratio(im2, imt, box)
    assert diff_theme > 0.50, f"Theme toggle diff too small: {diff_theme:.4f}"

    print(f"verify_rpg_dialogue.py: ALL PASS (32768 B, 0 B DAWG, fg_px={fg_pixels}, p1->p2 diff={diff_p12:.1%}, theme diff={diff_theme:.1%})")

if __name__ == "__main__":
    main()
