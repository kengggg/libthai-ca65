#!/usr/bin/env python3
"""Automated bsnes-mercury-accuracy verification for examples/stress_viewer (256 KiB LoROM, ICU DAWG) + HiROM ($21).

Stress viewer pages (8 lines each, $0C page breaks in corpus_stress.txt):
  0 Pangram | 1..5 Stress sections 1..5 | 6 WTT:RJ! bare marks | 7 wrapped Thai prose
Select advances one page (wraps after the last). PAGE mode Right/Left steps pages too.
"""
import subprocess
import sys
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools"))
from snes_capture import Runner  # noqa: E402
import ctypes as C  # noqa: E402

ART = ROOT / "artifacts"
ROM = ART / "stress_viewer.sfc"
HIROM = ART / "test_hirom.sfc"
HI_PNG = ART / "test_hirom.png"
PAGES = ["stress_s0_pangram", "stress_s1_below", "stress_s2_tall", "stress_s3_stack",
         "stress_s4_leading", "stress_s5_special", "stress_s6_wtt_rj", "stress_prose"]
# expected non-blank text rows per page (from the verbatim corpus, runtime DAWG wrap)
EXPECT_ROWS = [2, 5, 7, 6, 7, 6, 1, 6]
SCROLL_LINE_ZP = 0x20


def diff_ratio(a: Image.Image, b: Image.Image, box=None) -> float:
    if box:
        a, b = a.crop(box), b.crop(box)
    ba, bb = a.tobytes(), b.tobytes()
    return sum(1 for i in range(0, len(ba), 3) if ba[i:i+3] != bb[i:i+3]) / (len(ba) // 3)


def row_fg(im: Image.Image, row: int) -> int:
    strip = im.crop((8, 8 + row * 24, 248, 8 + (row + 1) * 24))
    return sum(cnt for cnt, rgb in strip.getcolors(maxcolors=256) if sum(rgb) > 600)


class Emu:
    def __init__(self, rom):
        self.r = Runner(str(rom))
        self.c = self.r.core
        self.c.retro_get_memory_data.restype = C.c_void_p
        self.frame = 0

    def ram(self):
        return C.string_at(self.c.retro_get_memory_data(2), 131072)

    def step(self, n):
        for _ in range(n):
            self.c.retro_run()
            self.frame += 1
            self.r.frame = self.frame

    def press(self, name, hold=10, settle=60):
        self.r.press(name, self.frame + 2, hold)
        self.step(settle)

    def save(self, path):
        self.r.save(str(path))
        return Image.open(path)


def check_corpus_verbatim():
    """Corpus must contain Keng's Pangram + the 5 verbatim stress sections, $0C page breaks, all glyphs in TVWF."""
    sys.path.insert(0, str(ROOT / "tools"))
    from utf8_to_tis620 import encode_tis620_strict, check_font_coverage
    text = (ROOT / "examples/stress_viewer/corpus_stress.txt").read_text(encoding="utf-8")
    sections = [s for s in text.split("\f") ]
    assert len(sections) == 8, f"Expected 8 page sections separated by $0C, got {len(sections)}"
    must = [
        "เศรษฐีเฒ่าคู่บัณฑิตเพ็ญ ฤทธิ์ฦๅสาย ขี่วาฬไล่ผีเมฆกุฏิภูเฌอ ให้ชฎาฅนซึ้ง โถ แป๊ะจ๋า ฃาฝืด ฟู่ฉ่ำฮา",
        "กตัญญู วิญญูชน ญุติ อัฏฐุ ฐูเป ญุ ญู ญฺ ฐุ ฐู ฐฺ | ญี่ปุ่น ญัตติ ฐิติ ฐาน อัฏฐิ",
        "ปุ่ ปุ้ ปุ๊ ปุ๋ ปู่ ปู๊น ฝุ่ ฝุ้ ฟู่มฟ่าม ฬี ฬี่ ฬึ้ ฬุ่ ฬา",
        "สิทธิ์ ฤทธิ์ ศักดิ์สิทธิ์ พิสุทธิ์ กษัตริย์ พันธุ์ โพธิ์ คอมพิวเตอร์ ก็ เป็น เด็ก เป็ด เพ็ญ แข็ง ล็อก ช็อก ก๊อก",
        "ปิ๊งปั๊ง ฟุ้งซ่าน ฝึ้งฝื้ง ปั๊มปื๊ด ฟ่ำฟ้ำ สิทธิ์ฤทธิ์ กั๊งกึ๊ง ป๊ำป๋ำ",
        "ขฃชซ คฅดต ฎฏ ผฝพฟ บป กถภ นมห รธ วฉจง ยษฆฒ ๐โโอว แ เเ",
        "นโม ตสฺส ภควโต สมฺมาสมฺพุทฺธสฺส ตํ สํ ฤๅษี ฦๅสาย ฯพณฯ กรุงเทพฯ ฯลฯ ซ้ำๆ ฿๑,๒๓๔.๕๖ ๏ ๚ ๛",
        "WTT:RJ!] BARE MARKS",
    ]
    for m in must:
        assert m in text, f"Corpus missing verbatim text: {m}"
    data = encode_tis620_strict(text)
    missing = check_font_coverage(data, str(ROOT / "fonts/thai_pixel_retro_vwf.json"))
    assert not missing, f"Missing TVWF glyphs: {[hex(b) for b in missing]}"
    for ch in "เฅฃฦๅฯๆ๏๚๛|&-[].฿ฺํ":
        assert ch in text, f"Expected char {ch} in corpus"


# STR-0: marks whose anchor puts them left of pen_x=0 at the start of a line must
# still be drawn (left-edge partial clip), not dropped. The check compares the
# exact set of white foreground pixels (rgb == (255,255,255); shadow pixels and
# the invariant base stem are not part of the mark) in the left-edge crop with a
# TVWF reference layout, so a dropped gx < 0 mark, a 1-px shift, or a lost mark
# pixel fails. Cases: tests/test_left_edge_marks.py LEFT_EDGE_CASES
# (page index, text row, corpus prefix, label).
sys.path.insert(0, str(ROOT / "tests"))
from test_left_edge_marks import LEFT_EDGE_CASES, Font, check_left_edge_crop, reference_text  # noqa: E402


def check_left_edge_marks(shots):
    font = Font()
    counts = []
    for page, row, prefix, label in LEFT_EDGE_CASES:
        res = check_left_edge_crop(shots[page], font, row, reference_text(page, prefix), label)
        counts.append(res["white_px"])
    return counts


def main():
    check_corpus_verbatim()

    # STR-0: 256 KiB LoROM checksum + 256 KiB HiROM ($21) checksum
    assert ROM.stat().st_size == 262144, f"Expected 262144 B, got {ROM.stat().st_size}"
    assert HIROM.stat().st_size == 262144, f"Expected 262144 B HiROM, got {HIROM.stat().st_size}"
    for mode, path in (("lorom", ROM), ("hirom", HIROM)):
        r = subprocess.run([sys.executable, str(ROOT / "tools/fix_snes_checksum.py"), "--verify", "--mode", mode, str(path)],
                           capture_output=True, text=True)
        assert r.returncode == 0, f"Checksum failed for {path}: {r.stdout} {r.stderr}"

    r = subprocess.run([sys.executable, str(ROOT / "tools/snes_capture.py"), str(HIROM), "--frames", "45", "--out", str(HI_PNG)],
                       capture_output=True, text=True)
    assert r.returncode == 0, f"HiROM capture failed: {r.stderr}"
    hi_cols = Image.open(HI_PNG).getcolors(maxcolors=256)
    assert hi_cols and len(hi_cols) >= 3, f"HiROM render blank or missing shadow: {hi_cols}"

    # STR-1: boot page = Pangram, then Select steps through all 8 pages
    e = Emu(ROM)
    e.step(95)
    shots = []
    for k, name in enumerate(PAGES):
        scroll = e.ram()[SCROLL_LINE_ZP]
        assert scroll == 8 * k, f"Page {k}: expected scroll_line {8*k}, got {scroll}"
        im = e.save(ART / f"{name}.png")
        assert im.size == (256, 224)
        rows = [row_fg(im, rr) > 10 for rr in range(8)]
        exp = EXPECT_ROWS[k]
        assert rows[:exp] == [True] * exp and not any(rows[exp:]), \
            f"Page {k} ({name}): non-blank rows {rows}, expected first {exp} rows drawn"
        shots.append(im)
        if k < len(PAGES) - 1:
            e.press("select")
    edge_counts = check_left_edge_marks(shots)
    for i in range(len(shots)):
        for j in range(i + 1, len(shots)):
            assert diff_ratio(shots[i], shots[j], (8, 8, 248, 200)) > 0.005, f"Pages {i} and {j} look identical"
    e.press("select")
    assert e.ram()[SCROLL_LINE_ZP] == 0, "Select after last page did not wrap to page 0"

    # STR-2: WORD mode + Right updates HUD/OAM
    boot = shots[0]
    e.press("r")
    e.press("right")
    word = e.save(ART / "stress_word.png")
    hud_diff = diff_ratio(boot, word, (0, 208, 256, 224))
    assert hud_diff > 0.01, f"HUD did not update on R+Right: {hud_diff:.4f}"

    # STR-3: PAGE mode Right/Left steps pages
    e.press("r")  # WORD -> PAGE
    e.press("right")
    assert e.ram()[SCROLL_LINE_ZP] == 8, "PAGE mode Right did not advance one page"
    e.press("left")
    assert e.ram()[SCROLL_LINE_ZP] == 0, "PAGE mode Left did not go back one page"
    e.press("start")

    # STR-4: A toggles parchment theme, B toggles shadow
    e.press("a")
    parch = e.save(ART / "stress_parchment.png")
    theme_diff = diff_ratio(boot, parch, (0, 0, 256, 200))
    assert theme_diff > 0.70, f"Parchment theme toggle diff too small: {theme_diff:.4f}"
    e.press("a")
    e.press("b")
    noshadow = e.save(ART / "stress_noshadow.png")
    shadow_diff = diff_ratio(boot, noshadow, (8, 8, 248, 56))
    assert shadow_diff > 0.005, "B shadow toggle did not change rendering"

    boot.save(ART / "stress_boot.png")
    shots[7].save(ART / "stress_page2.png")
    print(f"verify_stress_viewer.py: ALL PASS (LoROM 256 KiB + HiROM 256 KiB, 8/8 pages via Select, "
          f"rows per page {EXPECT_ROWS}, left-edge crops exact white fg px {edge_counts}, PAGE mode R/L ok, HUD diff={hud_diff:.1%}, theme diff={theme_diff:.1%}, "
          f"shadow diff={shadow_diff:.1%})")


if __name__ == "__main__":
    main()
