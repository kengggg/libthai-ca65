#!/usr/bin/env python3
"""Compile ICU Thai wordlist into bank-aligned minimized 4 B/edge DAWG for LoROM or HiROM."""
import argparse
import json
import random
import struct
import sys
from pathlib import Path
from utf8_to_tis620 import encode_tis620_strict

ROOT_BASE = 0xA0
ROOT_SLOTS = 96

def is_thai_word_byte(b: int) -> bool:
    return (0xA1 <= b <= 0xDA) or (0xE0 <= b <= 0xEE)

def load_words(dict_path: str, subset_path: str | None = None) -> list[bytes]:
    subset_blob = None
    if subset_path:
        raw = Path(subset_path).read_bytes()
        try:
            subset_blob = encode_tis620_strict(raw.decode("utf-8"), allow_1f=True)
        except Exception:
            subset_blob = raw

    words = set()
    for line in Path(dict_path).read_text(encoding="utf-8").splitlines():
        w = line.strip()
        if not w or w.startswith("#"):
            continue
        try:
            tb = encode_tis620_strict(w)
        except ValueError:
            continue
        if not tb or not all(is_thai_word_byte(b) for b in tb):
            continue
        if subset_blob is not None and tb not in subset_blob:
            continue
        words.add(tb)
    return sorted(words)

def build_minimized_dawg(words: list[bytes]):
    """Build trie and bottom-up minimize into canonical DAWG states."""
    # Node: [is_end, dict(ch -> child_id)]
    nodes: list[list] = [[False, {}]]
    for w in words:
        cur = 0
        for b in w:
            nxt = nodes[cur][1].get(b)
            if nxt is None:
                nxt = len(nodes)
                nodes.append([False, {}])
                nodes[cur][1][b] = nxt
            cur = nxt
        nodes[cur][0] = True

    # Post-order minimization
    canon_map: dict[tuple, int] = {}
    canon_nodes: list[tuple[bool, tuple[tuple[int, int], ...]]] = []
    memo: dict[int, int] = {}

    def minimize(nid: int) -> int:
        if nid in memo:
            return memo[nid]
        is_end, ch_map = nodes[nid]
        edges = tuple((ch, minimize(cid)) for ch, cid in sorted(ch_map.items()))
        key = (is_end, edges)
        cid = canon_map.get(key)
        if cid is None:
            cid = len(canon_nodes)
            canon_map[key] = cid
            canon_nodes.append(key)
        memo[nid] = cid
        return cid

    root_id = minimize(0)
    return root_id, canon_nodes

def pack_bank_aligned(root_id: int, canon_nodes, edges_per_bank: int):
    # Collect all non-root states that have outgoing edges
    order = [sid for sid, (_, edges) in enumerate(canon_nodes) if sid != root_id and edges]
    # BFS/degree-stable order
    state_edge_idx: dict[int, int] = {}
    cur_idx = 0
    pad_edges = 0
    for sid in order:
        deg = len(canon_nodes[sid][1])
        pos_in_bank = cur_idx % edges_per_bank
        if pos_in_bank + deg > edges_per_bank:
            pad = edges_per_bank - pos_in_bank
            cur_idx += pad
            pad_edges += pad
        state_edge_idx[sid] = cur_idx
        cur_idx += deg

    total_slots = cur_idx
    banks_needed = (total_slots + edges_per_bank - 1) // edges_per_bank if total_slots else 1
    edge_buf = bytearray(total_slots * 4)
    # Fill with pad sentinels ($00, $40, $FF, $FF)
    for i in range(total_slots):
        struct.pack_into("<BBH", edge_buf, i * 4, 0x00, 0x40, 0xFFFF)

    real_edges = 0
    for sid in order:
        _, edges = canon_nodes[sid]
        base_idx = state_edge_idx[sid]
        last_i = len(edges) - 1
        for i, (ch, child_id) in enumerate(edges):
            child_is_end, child_edges = canon_nodes[child_id]
            flags = 0
            if child_is_end:
                flags |= 0x80
            if i == last_i:
                flags |= 0x40
            if child_edges:
                cidx = state_edge_idx[child_id]
                if cidx > 0xFFFF:
                    flags |= 0x01
                cidx_lo = cidx & 0xFFFF
            else:
                cidx_lo = 0xFFFF
            struct.pack_into("<BBH", edge_buf, (base_idx + i) * 4, ch, flags, cidx_lo)
            real_edges += 1

    # Root Direct LUT (96 x 3 = 288 B)
    root_lut = bytearray(ROOT_SLOTS * 3)
    for i in range(ROOT_SLOTS):
        struct.pack_into("<HB", root_lut, i * 3, 0xFFFF, 0x00)
    _, root_edges = canon_nodes[root_id]
    for ch, child_id in root_edges:
        slot = ch - ROOT_BASE
        assert 0 <= slot < ROOT_SLOTS
        child_is_end, child_edges = canon_nodes[child_id]
        flags = 0x80 if child_is_end else 0x00
        if child_edges:
            cidx = state_edge_idx[child_id]
            if cidx > 0xFFFF:
                flags |= 0x01
            cidx_lo = cidx & 0xFFFF
        else:
            cidx_lo = 0xFFFF
        struct.pack_into("<HB", root_lut, slot * 3, cidx_lo, flags)

    bank_bytes = edges_per_bank * 4
    banks = []
    for b in range(banks_needed):
        chunk = edge_buf[b * bank_bytes : (b + 1) * bank_bytes]
        banks.append(bytes(chunk))

    stats = {
        "states": len(canon_nodes),
        "real_edges": real_edges,
        "pad_edges": pad_edges,
        "total_slots": total_slots,
        "total_bytes": len(edge_buf),
        "banks_needed": banks_needed,
        "edges_per_bank": edges_per_bank,
        "root_degree": len(root_edges),
    }
    return bytes(root_lut), banks, stats

def lookup_binary(root_lut: bytes, banks: list[bytes], word: bytes, hirom: bool = False) -> bool:
    if not word:
        return False
    c0 = word[0]
    if c0 < ROOT_BASE or c0 >= ROOT_BASE + ROOT_SLOTS:
        return False
    off = (c0 - ROOT_BASE) * 3
    idx_lo, flags = struct.unpack_from("<HB", root_lut, off)
    if len(word) == 1:
        return bool(flags & 0x80)
    if idx_lo == 0xFFFF:
        return False
    edge_idx = idx_lo | ((flags & 0x01) << 16)
    shift = 14 if hirom else 13
    mask = 0x3FFF if hirom else 0x1FFF
    bank_limit = 65536 if hirom else 32768

    for ci in range(1, len(word)):
        target = word[ci]
        bank_no = edge_idx >> shift
        bank_off = (edge_idx & mask) << 2
        bank = banks[bank_no]
        matched = False
        while True:
            ch = bank[bank_off]
            ef = bank[bank_off + 1]
            if ch == target:
                matched = True
                child_lo = bank[bank_off + 2] | (bank[bank_off + 3] << 8)
                if ci == len(word) - 1:
                    return bool(ef & 0x80)
                if child_lo == 0xFFFF:
                    return False
                edge_idx = child_lo | ((ef & 0x01) << 16)
                break
            if ch > target or (ef & 0x40):
                break
            bank_off += 4
            assert bank_off < bank_limit, "Sibling list crossed bank boundary!"
        if not matched:
            return False
    return False

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--dict", required=True)
    ap.add_argument("--out-dir", required=True)
    g = ap.add_mutually_exclusive_group(required=True)
    g.add_argument("--lorom", action="store_true")
    g.add_argument("--hirom", action="store_true")
    ap.add_argument("--subset", default=None)
    ap.add_argument("--base-bank", default=None)
    ap.add_argument("--test", action="store_true")
    args = ap.parse_args()

    hirom = args.hirom
    edges_per_bank = 16384 if hirom else 8192
    base_bank = int(args.base_bank, 0) if args.base_bank else (0xC1 if hirom else 0x02)

    words = load_words(args.dict, args.subset)
    root_id, canon_nodes = build_minimized_dawg(words)
    root_lut, banks, stats = pack_bank_aligned(root_id, canon_nodes, edges_per_bank)
    stats["words"] = len(words)
    stats["mem_model"] = "hirom" if hirom else "lorom"
    stats["base_bank"] = base_bank

    out_dir = Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    (out_dir / "dawg_root_lut.bin").write_bytes(root_lut)
    for i, bdata in enumerate(banks):
        (out_dir / f"dawg_bank{i}.bin").write_bytes(bdata)

    meta_inc = [
        f"; Generated by build_dawg.py ({stats['mem_model'].upper()}, {stats['words']} words)",
        f"DAWG_BANK_COUNT = {stats['banks_needed']}",
        f"DAWG_EDGE_COUNT = {stats['total_slots']}",
        f"DAWG_BASE_BANK  = ${base_bank:02X}",
        f"DAWG_MEM_MODEL  = {2 if hirom else 1} ; 1=LoROM, 2=HiROM",
    ]
    (out_dir / "dawg_meta.inc").write_text("\n".join(meta_inc) + "\n", encoding="utf-8")
    (out_dir / "dawg_stats.json").write_text(json.dumps(stats, indent=2) + "\n", encoding="utf-8")

    print(f"build_dawg ({stats['mem_model']}): {stats['words']} words -> {stats['states']} states, {stats['real_edges']} real + {stats['pad_edges']} pad edges = {stats['total_bytes']} B ({stats['banks_needed']} banks)")

    if args.test:
        for w in words:
            assert lookup_binary(root_lut, banks, w, hirom=hirom), f"Missing word: {w!r}"
        word_set = set(words)
        rng = random.Random(42)
        checked = 0
        while checked < 1000 and words:
            w = bytearray(rng.choice(words))
            pos = rng.randrange(len(w))
            w[pos] = rng.randint(0xA1, 0xEE)
            cand = bytes(w)
            if cand not in word_set:
                assert not lookup_binary(root_lut, banks, cand, hirom=hirom), f"False positive: {cand!r}"
                checked += 1
        print(f"build_dawg --test: PASS ({len(words)} positive, {checked} negative)")

if __name__ == "__main__":
    main()
