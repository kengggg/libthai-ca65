#!/usr/bin/env python3
"""Build-time Thai ICU forward-DP word segmentation -> $1F soft word-break hints."""
import argparse
import sys
from pathlib import Path
from utf8_to_tis620 import encode_tis620_strict, format_ca65_inc

# Thai combining/non-initial characters that cannot start a new word break
COMBINING = frozenset({
    0xD1, 0xD4, 0xD5, 0xD6, 0xD7, 0xD8, 0xD9, 0xDA,
    0xE7, 0xE8, 0xE9, 0xEA, 0xEB, 0xEC, 0xED, 0xEE,
})
THAI_MIN = 0xA1
THAI_MAX = 0xFB

def is_thai_word_byte(b: int) -> bool:
    return (0xA1 <= b <= 0xDA) or (0xE0 <= b <= 0xEE)

def load_dict_tis620(dict_path: str) -> tuple[set[bytes], int]:
    words = set()
    max_len = 0
    for line in Path(dict_path).read_text(encoding="utf-8").splitlines():
        w = line.strip()
        if not w or w.startswith("#"):
            continue
        try:
            tb = encode_tis620_strict(w)
        except ValueError:
            continue
        if all(is_thai_word_byte(b) for b in tb):
            words.add(tb)
            if len(tb) > max_len:
                max_len = len(tb)
    return words, max_len

def segment_thai_chunk_dp(chunk: bytes, words: set[bytes], max_len: int) -> list[int]:
    """Exact mirror of 65816 Forward-DP segmenter: min unknown bytes, tie-break min word count."""
    n = len(chunk)
    INF = 10**9
    dp_pen = [INF] * (n + 1)
    dp_wcnt = [INF] * (n + 1)
    dp_prev = [-1] * (n + 1)
    dp_pen[0] = 0
    dp_wcnt[0] = 0

    for i in range(n):
        if dp_pen[i] == INF:
            continue
        # Dictionary transitions
        limit = min(n, i + min(max_len, 24))
        for j in range(i + 1, limit + 1):
            if chunk[i:j] in words:
                # Don't end right before a combining mark
                if j < n and chunk[j] in COMBINING:
                    continue
                pen = dp_pen[i]
                wc = dp_wcnt[i] + 1
                if pen < dp_pen[j] or (pen == dp_pen[j] and wc < dp_wcnt[j]):
                    dp_pen[j] = pen
                    dp_wcnt[j] = wc
                    dp_prev[j] = i
        # Fallback: 1 cell (base + trailing combining marks) with penalty = cell bytes
        k = i + 1
        while k < n and chunk[k] in COMBINING:
            k += 1
        pen = dp_pen[i] + (k - i)
        wc = dp_wcnt[i] + 1
        if pen < dp_pen[k] or (pen == dp_pen[k] and wc < dp_wcnt[k]):
            dp_pen[k] = pen
            dp_wcnt[k] = wc
            dp_prev[k] = i

    breaks = []
    cur = n
    while cur > 0:
        prev = dp_prev[cur]
        if prev > 0:
            breaks.append(prev)
        cur = prev
    breaks.reverse()
    return breaks

def prebreak_tis620(data: bytes, words: set[bytes], max_len: int) -> tuple[bytes, dict]:
    out = bytearray()
    i = 0
    n = len(data)
    word_count = 0
    hints_inserted = 0
    unknown_chunks = []

    while i < n:
        if is_thai_word_byte(data[i]):
            j = i
            while j < n and is_thai_word_byte(data[j]):
                j += 1
            chunk = data[i:j]
            brks = segment_thai_chunk_dp(chunk, words, max_len)
            prev = 0
            for bpos in brks + [len(chunk)]:
                seg = chunk[prev:bpos]
                if seg:
                    out.extend(seg)
                    word_count += 1
                    if seg not in words:
                        unknown_chunks.append(seg)
                if bpos < len(chunk):
                    out.append(0x1F)
                    hints_inserted += 1
                prev = bpos
            i = j
        else:
            out.append(data[i])
            i += 1
    return bytes(out), {
        "input_bytes": n,
        "output_bytes": len(out),
        "word_count": word_count,
        "hints_inserted": hints_inserted,
        "unknown_count": len(unknown_chunks),
    }

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("input")
    ap.add_argument("--dict", required=True)
    ap.add_argument("-o", "--output", required=True)
    ap.add_argument("--format", choices=["bin", "inc"], default="bin")
    ap.add_argument("--label", default="PREBROKEN_TEXT")
    ap.add_argument("--nul", action="store_true")
    ap.add_argument("--raw-tis620", action="store_true")
    ap.add_argument("--stats", action="store_true")
    args = ap.parse_args()

    raw = Path(args.input).read_bytes()
    data = raw if args.raw_tis620 else encode_tis620_strict(raw.decode("utf-8"))
    words, max_len = load_dict_tis620(args.dict)
    out, stats = prebreak_tis620(data, words, max_len)
    if args.nul:
        out += b"\x00"

    out_path = Path(args.output)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    if args.format == "bin":
        out_path.write_bytes(out)
    else:
        out_path.write_text(format_ca65_inc(out, args.label), encoding="utf-8")
    if args.stats:
        print(f"prebreak_tis620: {stats['input_bytes']} B -> {len(out)} B, words={stats['word_count']}, $1F={stats['hints_inserted']}, unknown={stats['unknown_count']}")

if __name__ == "__main__":
    main()
