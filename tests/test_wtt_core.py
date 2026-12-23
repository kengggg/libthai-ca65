#!/usr/bin/env python3
"""Host reference tests for WTT 2.0 17-class table, TVWF font invariants, and Thai shaping."""
import json
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools"))
from utf8_to_tis620 import encode_tis620_strict, check_font_coverage

# Keng's Pangram + all 5 Stress Tests verbatim from spec Section 6.3
PANGRAM = "เศรษฐีเฒ่าคู่บัณฑิตเพ็ญ ฤทธิ์ฦๅสาย ขี่วาฬไล่ผีเมฆกุฏิภูเฌอ ให้ชฎาฅนซึ้ง โถ แป๊ะจ๋า ฃาฝืด ฟู่ฉ่ำฮา"
STRESS_1 = "ญ ฐ ฎ ฏ ญุ ฐุ ฎุ ฏุ ญู ฐู ฎู ฏู ญฺ ฐฺ ฎฺ ฏฺ"
STRESS_2 = "ป ฝ ฟ ฬ ปี ปี่ ปี้ ปิ๊ ปิ๋ ฝี ฝุ่น ฟื้น ฬา ฬี"
STRESS_3 = "กิ้ กี่ กึ๊ กื๋ กุ้ กู่ กู้ ญุ่ ฎู๊ น้ำ ค่ำ ช้ำ ฉ่ำ"
STRESS_4 = "ไก่ โป๊ะ ไฝ่ โฟ้ ใฝ่ ไข้"
STRESS_5 = "฿๑,๒๓๔.๕๖ ๏ ๚ ๛ & |"

def test_font_binary_invariants():
    fbin = (ROOT / "fonts" / "thai_pixel_retro_vwf.bin").read_bytes()
    assert len(fbin) == 3516, f"Expected 3516 B TVWF, got {len(fbin)}"
    assert fbin[:4] == b"TVWF", "Bad magic"
    class_tbl = fbin[0x0010:0x0110]
    anchor_tbl = fbin[0x0110:0x0210]
    meta_tbl = fbin[0x0210:0x0A10]

    # Check ฬ ($CC): BASE (2) + anchor=3 (NO TALL_DX double-shift!)
    assert class_tbl[0xCC] == 2, f"ฬ class expected 2 (BASE), got {class_tbl[0xCC]}"
    assert anchor_tbl[0xCC] == 3, f"ฬ anchor expected 3, got {anchor_tbl[0xCC]}"
    # Check ป/ฝ/ฟ ($BB/$BD/$BF): TALL (3)
    for b in (0xBB, 0xBD, 0xBF):
        assert class_tbl[b] == 3, f"Expected TALL (3) for ${b:02X}, got {class_tbl[b]}"
    # Check ญ/ฐ ($AD/$B0): FOOT (5) and footless slots $FC/$FD active
    assert class_tbl[0xAD] == 5 and class_tbl[0xB0] == 5
    for slot in (0xFC, 0xFD):
        w, adv, xo, yo, h, talt, boff = struct.unpack_from("<BBbBBBH", meta_tbl, slot * 8)
        assert adv > 0 and h > 0, f"Footless slot ${slot:02X} missing!"
    # Check ฎ/ฏ ($AE/$AF): DESC (4)
    assert class_tbl[0xAE] == 4 and class_tbl[0xAF] == 4
    # Check ๏ ($EF): valid glyph & CLASS_TBL[$EF] == BASE (2)
    assert class_tbl[0xEF] == 2, f"๏ class expected 2, got {class_tbl[0xEF]}"
    w, adv, xo, yo, h, talt, boff = struct.unpack_from("<BBbBBBH", meta_tbl, 0xEF * 8)
    assert adv > 0 and h > 0, "๏ glyph missing!"

def test_corpus_coverage():
    fjson = str(ROOT / "fonts" / "thai_pixel_retro_vwf.json")
    all_lines = [PANGRAM, STRESS_1, STRESS_2, STRESS_3, STRESS_4, STRESS_5]
    for idx, s in enumerate(all_lines):
        data = encode_tis620_strict(s)
        missing = check_font_coverage(data, fjson)
        assert not missing, f"Line {idx} missing glyphs: {missing}"
    assert len(encode_tis620_strict(PANGRAM)) == 97, "Pangram should be 97 TIS-620 bytes"
    assert len(encode_tis620_strict(STRESS_5)) == 19, "Stress 5 should be 19 TIS-620 bytes"

if __name__ == "__main__":
    test_font_binary_invariants()
    test_corpus_coverage()
    print("test_wtt_core.py: ALL PASS")
