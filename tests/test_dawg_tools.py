#!/usr/bin/env python3
"""Host tests for utf8_to_tis620.py, prebreak_tis620.py, and build_dawg.py (LoROM + HiROM + subset)."""
import json
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DICT = str(ROOT / "data" / "icu_thaidict.txt")
FONT_JSON = str(ROOT / "fonts" / "thai_pixel_retro_vwf.json")

def run(cmd):
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode != 0:
        raise AssertionError(f"Command failed: {' '.join(cmd)}\nSTDOUT:\n{r.stdout}\nSTDERR:\n{r.stderr}")
    return r.stdout

def main():
    with tempfile.TemporaryDirectory() as td:
        td = Path(td)
        sample = td / "sample.txt"
        sample.write_text("เศรษฐีเฒ่าคู่บัณฑิตเพ็ญ ฤทธิ์ฦๅสาย\nน้ำคำช้ำฉ่ำ\n", encoding="utf-8")

        # 1. utf8_to_tis620.py
        run([sys.executable, str(ROOT / "tools/utf8_to_tis620.py"),
             str(sample), "-o", str(td / "sample.bin"), "--check-font", FONT_JSON, "--nul"])
        assert (td / "sample.bin").read_bytes().endswith(b"\x00")

        # 2. prebreak_tis620.py
        out = run([sys.executable, str(ROOT / "tools/prebreak_tis620.py"),
                   str(sample), "--dict", DICT, "-o", str(td / "pre.bin"), "--stats"])
        pre = (td / "pre.bin").read_bytes()
        assert 0x1F in pre, "Expected $1F soft-break hints"
        print("  prebreak:", out.strip())

        # 3. build_dawg.py --lorom --test
        lo_dir = td / "dawg_lo"
        out = run([sys.executable, str(ROOT / "tools/build_dawg.py"),
                   "--dict", DICT, "--out-dir", str(lo_dir), "--lorom", "--base-bank", "0x02", "--test"])
        lo_stats = json.loads((lo_dir / "dawg_stats.json").read_text())
        assert lo_stats["banks_needed"] == 5, f"Expected 5 LoROM banks, got {lo_stats['banks_needed']}"
        assert (lo_dir / "dawg_root_lut.bin").stat().st_size == 288
        print("  lorom:", out.strip().splitlines()[0])

        # 4. build_dawg.py --hirom --test
        hi_dir = td / "dawg_hi"
        out = run([sys.executable, str(ROOT / "tools/build_dawg.py"),
                   "--dict", DICT, "--out-dir", str(hi_dir), "--hirom", "--base-bank", "0xC1", "--test"])
        hi_stats = json.loads((hi_dir / "dawg_stats.json").read_text())
        assert hi_stats["banks_needed"] == 3, f"Expected 3 HiROM banks, got {hi_stats['banks_needed']}"
        assert hi_stats["words"] == lo_stats["words"]
        print("  hirom:", out.strip().splitlines()[0])

        # 5. build_dawg.py --subset --test
        sub_dir = td / "dawg_sub"
        out = run([sys.executable, str(ROOT / "tools/build_dawg.py"),
                   "--dict", DICT, "--out-dir", str(sub_dir), "--lorom", "--subset", str(sample), "--test"])
        sub_stats = json.loads((sub_dir / "dawg_stats.json").read_text())
        assert sub_stats["banks_needed"] == 1 and sub_stats["words"] < 500
        print("  subset:", out.strip().splitlines()[0])

    print("test_dawg_tools.py: ALL PASS")

if __name__ == "__main__":
    main()
