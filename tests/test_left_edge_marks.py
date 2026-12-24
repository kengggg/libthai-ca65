#!/usr/bin/env python3
"""Host-side regression tests for left-edge marks (marks drawn at gx < 0).

Marks anchored right of a tall base (ป ฝ ฟ) can start left of pen_x = 0 when the
base is the first glyph of a line. Both blitters (src/vwf/vwf_blit_2bpp.asm and
src/vwf/vwf_blit_4bpp.asm) handle this the same way:

  * gx in -7..-1 : draw at x = 0 with the leftmost -gx glyph columns dropped
  * gx <= -8     : the glyph is fully off the left edge and is not drawn
  * gx >= box_width_px : not drawn

This module contains
  1. a reference model of that clipping rule (``blit_glyph``),
  2. checks that both assembly blitters still implement the rule (a silent
     revert to "drop the whole glyph when gx < 0" fails on the host),
  3. a TVWF-based reference layout of a text line giving the expected white
     foreground pixels of the left-edge marks, and
  4. ``check_left_edge_crop`` used by tests/verify_stress_viewer.py to compare
     emulator captures against that reference pixel for pixel.
"""
from __future__ import annotations

import re
import struct
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FONT_BIN = ROOT / "fonts" / "thai_pixel_retro_vwf.bin"
BLIT_SOURCES = {
    "2bpp": ROOT / "src" / "vwf" / "vwf_blit_2bpp.asm",
    "4bpp": ROOT / "src" / "vwf" / "vwf_blit_4bpp.asm",
}

WHITE = (255, 255, 255)
TALL_DX = -2
CLASS_NAMES = {1: "SPACE", 2: "BASE", 3: "TALL", 4: "DESC", 5: "FOOT", 6: "LEAD",
               7: "ABOVE", 8: "BELOW", 9: "TONE", 10: "AM", 11: "INVALID"}

# Stress viewer layout: text origin at screen (8, 8), 24 px per text row.
SCREEN_X0 = 8
SCREEN_Y0 = 8
ROW_H = 24

# Left-edge mark crops on the stress viewer (2bpp BG3):
#   (page index, text row, corpus line prefix, label)
# The crop covers box x 0..4 and cell rows 0..6: the visible part of the gx < 0
# mark plus the invariant tall-stem / tone pixels that must not be mistaken for it.
# Each reference text is the word drawn at the left edge of that text row.
LEFT_EDGE_CASES = [
    (2, 1, "ปั่น", "s2 ปั่น (mai han-akat gx=-1 on ป)"),
    (2, 3, "ฝั่น", "s2 ฝั่น (mai han-akat gx=-2 on ฝ)"),
    (2, 4, "ฟั่น", "s2 ฟั่น (mai han-akat gx=-1 on ฟ)"),
    (3, 1, "กั่", "s3 กั่ (mai han-akat gx=-1 on ก)"),
    (3, 5, "ก๊อก", "s3 ก๊อก (mai tri gx=-1 on ก, wrapped row)"),
    (4, 5, "ปิ๊งปั๊ง", "s4 ปิ๊งปั๊ง (mai tri gx=-1 on ป, lifted tier)"),
]
CROP_W = 5
CROP_H = 7


# ---------------------------------------------------------------------------
# TVWF font (canonical binary pack)
# ---------------------------------------------------------------------------
class Font:
    def __init__(self, path: Path = FONT_BIN):
        b = path.read_bytes()
        assert b[:4] == b"TVWF", "bad TVWF magic"
        self.class_tbl = b[0x0010:0x0110]
        self.anchor_tbl = b[0x0110:0x0210]
        self.meta = {}
        for gid in range(256):
            w, adv, xo, yo, h, tall_alt, boff = struct.unpack_from("<BBbBBBH", b, 0x0210 + gid * 8)
            rows = list(b[0x0A10 + boff:0x0A10 + boff + h]) if h else []
            self.meta[gid] = dict(width=w, adv=adv, xoff=xo, yoff=yo, height=h,
                                  tall_alt=tall_alt, rows=rows)

    def cls(self, gid: int) -> str:
        return CLASS_NAMES.get(self.class_tbl[gid], "?")


# ---------------------------------------------------------------------------
# 1. Reference model of the blitter left-edge clipping rule
# ---------------------------------------------------------------------------
def blit_glyph(rows, gx: int, gy: int, box_width_px: int = 240, mode: str = "clip"):
    """Canvas pixels (x, y) a 1bpp glyph writes (bit 7 = leftmost glyph column).

    mode="clip"          library rule: partial clip for -7 <= gx <= -1
    mode="drop_negative" bug model: the whole glyph is dropped when gx < 0
    mode="unsigned"      bug model: gx < 0 is read as a large positive x
    """
    if mode == "unsigned" and gx < 0:
        gx &= 0xFFFF
    if gx >= box_width_px:
        return set()
    left_clip = 0
    if gx < 0:
        if mode == "drop_negative" or gx <= -8:
            return set()
        left_clip = -gx
        gx = 0
    out = set()
    for r, v in enumerate(rows):
        v = (v << left_clip) & 0xFF
        for col in range(8):
            if v & (0x80 >> col):
                x = gx + col
                if x < box_width_px:
                    out.add((x, gy + r))
    return out


# ---------------------------------------------------------------------------
# 2. Assembly source checks
# ---------------------------------------------------------------------------
def _code_lines(src: str) -> list[str]:
    out = []
    for ln in src.splitlines():
        ln = ln.split(";", 1)[0].strip().lower()
        if ln:
            out.append(re.sub(r"\s+", " ", ln))
    return out


def check_blit_source(path: Path) -> None:
    """Assert the blitter still partially clips glyphs with gx in -7..-1."""
    lines = _code_lines(path.read_text(encoding="utf-8"))
    j = next((k for k, ln in enumerate(lines) if ln.startswith("bpl @gx_nonneg")), None)
    assert j is not None, f"{path.name}: negative-gx branch 'bpl @gx_nonneg' missing"
    assert "lda thai_tmp3" in lines[max(0, j - 3):j], f"{path.name}: gx (thai_tmp3) not tested before bpl"
    end = next(k for k in range(j + 1, len(lines)) if lines[k] == "@gx_nonneg:")
    neg = lines[j + 1:end]
    joined = " | ".join(neg)
    assert "adc #8" in neg, f"{path.name}: gx+8 boundary test (gx <= -8) missing: {joined}"
    assert "eor #$ff" in neg and "inc a" in neg, f"{path.name}: left_clip = -gx computation missing: {joined}"
    assert "sta 11,s" in neg, f"{path.name}: left_clip not stored: {joined}"
    assert "lda #$0000" in neg and "sta thai_tmp3" in neg, \
        f"{path.name}: gx not reset to 0 for the partial clip: {joined}"
    # Structure of the negative path: gx+8 ; fully-off exits only for gx <= -8 ;
    # then left_clip = -gx ; gx := 0. Nothing may leave before the gx <= -8 test.
    assert neg[0] == "clc" and neg[1] == "adc #8", f"{path.name}: negative path must start with gx+8: {joined}"
    assert neg[2].startswith("beq @") and neg[3].startswith("bmi @"), \
        f"{path.name}: gx <= -8 exit (beq/bmi) missing after gx+8: {joined}"
    branches = [ln for ln in neg[4:] if ln.split(" ")[0] in ("jmp", "bra", "beq", "bne", "bmi", "bpl", "bcc", "bcs", "bvc", "bvs")]
    assert not branches, f"{path.name}: negative path exits before the partial clip is set up: {branches}"
    i_store = neg.index("sta 11,s")
    assert neg.index("eor #$ff") < i_store, f"{path.name}: left_clip store precedes -gx computation: {joined}"
    k = next((n for n, ln in enumerate(lines) if ln == "@clip_loop:"), None)
    assert k is not None, f"{path.name}: @clip_loop missing (left glyph columns no longer dropped)"
    assert lines[k + 1] == "asl a", f"{path.name}: @clip_loop does not shift the row bits left"
    assert any(ln == "lda 12,s" for ln in lines), f"{path.name}: left_clip not loaded in the row loop"
    return None


# ---------------------------------------------------------------------------
# 3. Reference layout of one text line
# ---------------------------------------------------------------------------
def _cells(font: Font, data: bytes):
    cells = []
    i, n = 0, len(data)
    comb = {"ABOVE": "above", "BELOW": "below", "TONE": "tone"}
    while i < n:
        b = data[i]
        if b in (0x1F, 0x0A, 0x0C):
            i += 1
            continue
        c = {"base": b, "above": 0, "below": 0, "tone": 0}
        k = font.cls(b)
        if k in comb:
            c["base"] = 0
            c[comb[k]] = b
        i += 1
        while i < n and font.cls(data[i]) in comb:
            m = data[i]
            slot = comb[font.cls(m)]
            if c[slot]:
                break
            c[slot] = m
            i += 1
        cells.append(c)
    return cells


def layout_line(font: Font, text: str, mode: str = "clip", shadow: bool = False):
    """Lay out one line from pen_x = 0.

    Returns (fg, shadow_only, marks); marks = [(glyph_id, gx, gy), ...].
    Coordinates are box pixels.
    """
    fg, sh, marks = set(), set(), []
    pen = 0
    for c in _cells(font, text.encode("tis-620")):
        base = c["base"]
        if base == 0x20:
            pen += 4
            continue
        bg = base
        if base in (0xAD, 0xB0) and c["below"] in (0xD8, 0xD9, 0xDA):
            bg = 0xFC if base == 0xAD else 0xFD
        tall = bool(base) and font.cls(base) == "TALL"

        def emit(gid, gx, gy, is_mark):
            rows = font.meta[gid]["rows"]
            if shadow:
                sh.update(blit_glyph(rows, gx + 1, gy + 1, mode=mode))
            fg.update(blit_glyph(rows, gx, gy, mode=mode))
            if is_mark:
                marks.append((gid, gx, gy))

        if bg:
            m = font.meta[bg]
            emit(bg, pen + m["xoff"], m["yoff"], False)

        def mark(mid, below):
            if not mid:
                return
            m = font.meta[mid]
            banch = font.anchor_tbl[bg] if base else 4
            gx = pen + banch + 1 - m["width"] + m["xoff"]
            if not below and tall and not m["tall_alt"]:
                gx += TALL_DX
            if below:
                gy = m["yoff"] + (3 if base and font.cls(base) == "DESC" else 0)
            else:
                gy = 0 if (mid == c["tone"] and c["above"]) else m["yoff"]
            emit(mid, gx, gy, True)

        mark(c["above"], False)
        mark(c["below"], True)
        mark(c["tone"], False)
        if base:
            pen += font.meta[bg]["adv"]
    return fg, sh - fg, marks


def _crop(s):
    return {(x, y) for x, y in s if 0 <= x < CROP_W and 0 <= y < CROP_H}


def left_edge_expectation(font: Font, line: str) -> dict:
    fg, shadow_only, marks = layout_line(font, line, shadow=True)
    fg_drop, _, _ = layout_line(font, line, mode="drop_negative", shadow=True)
    return {
        "neg_marks": [(gid, gx) for gid, gx, gy in marks if gx < 0],
        "fg": _crop(fg),
        "shadow_only": _crop(shadow_only),
        "fg_if_dropped": _crop(fg_drop),
    }


# ---------------------------------------------------------------------------
# 4. Emulator screenshot check (exact white foreground pixels)
# ---------------------------------------------------------------------------
def crop_white(img, row: int):
    img = img.convert("RGB")
    y0 = SCREEN_Y0 + row * ROW_H
    return {(x, y) for y in range(CROP_H) for x in range(CROP_W)
            if img.getpixel((SCREEN_X0 + x, y0 + y)) == WHITE}


def check_left_edge_crop(img, font: Font, row: int, line: str, label: str) -> dict:
    exp = left_edge_expectation(font, line)
    assert exp["neg_marks"], f"{label}: reference layout has no gx < 0 mark; test case is stale"
    assert exp["fg"] != exp["fg_if_dropped"], f"{label}: dropping the gx < 0 mark would not change the crop"
    got = crop_white(img, row)
    if got != exp["fg"]:
        missing = sorted(exp["fg"] - got)
        extra = sorted(got - exp["fg"])
        hint = " (matches a dropped gx < 0 mark)" if got == exp["fg_if_dropped"] else ""
        raise AssertionError(f"{label}: left-edge white fg pixels differ{hint}; missing={missing} extra={extra}")
    return {"label": label, "white_px": len(got), "neg_marks": exp["neg_marks"]}


def reference_text(page: int, word: str) -> str:
    """Return the reference word after checking it is still in that corpus page."""
    text = (ROOT / "examples" / "stress_viewer" / "corpus_stress.txt").read_text(encoding="utf-8")
    assert word in text.split("\f")[page], f"corpus page {page}: {word!r} missing; test case is stale"
    return word


# ---------------------------------------------------------------------------
# Host unit tests
# ---------------------------------------------------------------------------
def test_clip_rule_model():
    rows = [0b01000100, 0b10101000, 0b01110000]  # mai han-akat $D1
    full = blit_glyph(rows, 0, 0)
    got = blit_glyph(rows, -1, 3)  # columns 1..5 land at x 0..4
    exp = {(c - 1, 3 + r) for c, r in ((1, 0), (5, 0), (2, 1), (4, 1), (1, 2), (2, 2), (3, 2))}
    assert got == exp, f"gx=-1 clip: {sorted(got)} != {sorted(exp)}"
    got = blit_glyph(rows, -2, 3)  # columns 2..5 land at x 0..3
    exp = {(c - 2, 3 + r) for c, r in ((5, 0), (2, 1), (4, 1), (2, 2), (3, 2))}
    assert got == exp, f"gx=-2 clip: {sorted(got)} != {sorted(exp)}"
    assert blit_glyph(rows, -8, 0) == set(), "gx=-8 must be fully clipped"
    assert blit_glyph(rows, -7, 0) == {(0, r) for r, v in enumerate(rows) if v & 0x01}, \
        "gx=-7 keeps only glyph column 7"
    assert blit_glyph(rows, 5, 0) == {(x + 5, y) for x, y in full}
    assert blit_glyph(rows, 240, 0, box_width_px=240) == set()
    for gx in range(-8, 0):
        assert all(x >= 0 for x, _ in blit_glyph(rows, gx, 0)), "pixel written left of x=0"


def test_negative_controls_model():
    font = Font()
    for page, row, prefix, label in LEFT_EDGE_CASES:
        line = reference_text(page, prefix)
        exp = left_edge_expectation(font, line)
        assert exp["neg_marks"], f"{label}: expected a gx < 0 mark"
        assert exp["fg"] - exp["fg_if_dropped"], f"{label}: dropped left-edge mark leaves the crop unchanged"
        assert {(x + 1, y) for x, y in exp["fg"]} != exp["fg"], f"{label}: 1-px shift not detectable"
        assert exp["shadow_only"], f"{label}: expected shadow pixels in the crop"
        assert not (exp["shadow_only"] & exp["fg"]), f"{label}: shadow overlaps fg"
    rows = font.meta[0xD1]["rows"]
    assert blit_glyph(rows, -1, 0, mode="unsigned") == set()
    assert blit_glyph(rows, -1, 0, mode="drop_negative") == set()
    assert blit_glyph(rows, -1, 0) != set()


def test_blit_sources_implement_clip():
    for bpp, path in BLIT_SOURCES.items():
        check_blit_source(path)


def _paint(row, fg_px, sh_px, dx=0):
    from PIL import Image
    im = Image.new("RGB", (256, 224), (0, 16, 74))
    y0 = SCREEN_Y0 + row * ROW_H
    for x, y in sh_px:
        if 0 <= x + dx < 248 and y < ROW_H:
            im.putpixel((SCREEN_X0 + x + dx, y0 + y), (0, 8, 33))
    for x, y in fg_px:
        if 0 <= x + dx < 248 and y < ROW_H:
            im.putpixel((SCREEN_X0 + x + dx, y0 + y), WHITE)
    return im


def test_crop_check_detects_regressions():
    """Run the emulator crop check on synthetic captures, good and mutated."""
    font = Font()
    for page, row, prefix, label in LEFT_EDGE_CASES:
        line = reference_text(page, prefix)
        fg, shadow_only, _ = layout_line(font, line, shadow=True)
        fgd, shd, _ = layout_line(font, line, mode="drop_negative", shadow=True)
        check_left_edge_crop(_paint(row, fg, shadow_only), font, row, line, label)

        def must_fail(im, what):
            try:
                check_left_edge_crop(im, font, row, line, label)
            except AssertionError:
                return
            raise AssertionError(f"{label}: negative control '{what}' was not detected")

        must_fail(_paint(row, fgd, shd), "dropped gx < 0 mark")
        must_fail(_paint(row, fg, shadow_only, dx=1), "1-px shift")
        # a shadow pixel recoloured white adds a pixel that is not in the fg set
        must_fail(_paint(row, fg | shadow_only, set()), "shadow pixels counted as white")
        # dropping only the leftmost visible column of the mark
        mark_px = left_edge_expectation(font, line)["fg"] - left_edge_expectation(font, line)["fg_if_dropped"]
        one = min(mark_px)
        must_fail(_paint(row, fg - {one}, shadow_only), "single mark pixel lost")


def main():
    tests = [test_clip_rule_model, test_negative_controls_model,
             test_blit_sources_implement_clip, test_crop_check_detects_regressions]
    for t in tests:
        t()
    print(f"test_left_edge_marks.py: ALL PASS ({len(tests)} tests: clip rule model, negative controls, "
          f"2bpp/4bpp blitter source checks, crop check regression detection)")


if __name__ == "__main__":
    main()
