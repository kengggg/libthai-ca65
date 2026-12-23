#!/usr/bin/env python3
"""Write/verify SNES LoROM ($20/$30 @ $7FC0) and HiROM ($21/$31 @ $FFC0) header checksums."""
import argparse
import sys

def detect_header_offset(rom: bytes, mode: str = "auto") -> tuple[int, str]:
    if mode == "lorom":
        return 0x7FC0, "LoROM"
    if mode == "hirom":
        return 0xFFC0, "HiROM"
    # Auto-detect by map mode byte & reset vector plausibility
    if len(rom) >= 0x10000:
        hi_map = rom[0xFFD5] & 0xEF
        hi_rst = rom[0xFFFC] | (rom[0xFFFD] << 8)
        lo_map = rom[0x7FD5] & 0xEF
        lo_rst = rom[0x7FFC] | (rom[0x7FFD] << 8)
        if hi_map == 0x21 and hi_rst >= 0x8000 and lo_map != 0x20:
            return 0xFFC0, "HiROM"
        if hi_map == 0x21 and lo_map != 0x20:
            return 0xFFC0, "HiROM"
    return 0x7FC0, "LoROM"

def compute(rom: bytearray, hdr: int) -> int:
    r = bytearray(rom)
    r[hdr + 0x1C : hdr + 0x20] = b"\xff\xff\x00\x00"
    return sum(r) & 0xFFFF

def check(rom: bytes, hdr: int, kind: str) -> list[str]:
    errs = []
    if len(rom) < 0x8000 or (len(rom) & (len(rom) - 1)) != 0:
        errs.append(f"size {len(rom)} is not a power-of-2 >= 32 KiB")
    map_mode = rom[hdr + 0x15]
    expected_map = 0x21 if kind == "HiROM" else 0x20
    if (map_mode & 0xEF) != expected_map:
        errs.append(f"map mode ${map_mode:02X} does not match {kind} (${expected_map:02X})")
    rom_size_code = rom[hdr + 0x17]
    expected_bytes = 1024 << rom_size_code
    if len(rom) != expected_bytes:
        errs.append(f"size {len(rom)} != header ROM size code ${rom_size_code:02X} ({expected_bytes} B)")
    comp = rom[hdr + 0x1C] | (rom[hdr + 0x1D] << 8)
    csum = rom[hdr + 0x1E] | (rom[hdr + 0x1F] << 8)
    if (comp + csum) & 0xFFFF != 0xFFFF:
        errs.append("complement + checksum != $FFFF")
    calc = compute(bytearray(rom), hdr)
    if csum != calc:
        errs.append(f"checksum ${csum:04X} != computed ${calc:04X}")
    reset = rom[hdr + 0x3C] | (rom[hdr + 0x3D] << 8)
    if reset < 0x8000:
        errs.append(f"reset vector ${reset:04X} outside ROM")
    return errs

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("roms", nargs="+")
    ap.add_argument("--verify", action="store_true")
    ap.add_argument("--mode", choices=["auto", "lorom", "hirom"], default="auto")
    args = ap.parse_args()
    rc = 0
    for p in args.roms:
        rom = bytearray(open(p, "rb").read())
        hdr, kind = detect_header_offset(rom, args.mode)
        if not args.verify:
            c = compute(rom, hdr)
            comp = c ^ 0xFFFF
            rom[hdr + 0x1C] = comp & 0xFF
            rom[hdr + 0x1D] = comp >> 8
            rom[hdr + 0x1E] = c & 0xFF
            rom[hdr + 0x1F] = c >> 8
            open(p, "wb").write(rom)
        errs = check(rom, hdr, kind)
        title = rom[hdr : hdr + 21].decode("ascii", "replace").rstrip()
        csum = rom[hdr + 0x1E] | (rom[hdr + 0x1F] << 8)
        status = "OK" if not errs else "FAIL: " + "; ".join(errs)
        print(f"{p}: {len(rom)} B, {kind}, title='{title}', map=${rom[hdr+0x15]:02X}, size=${rom[hdr+0x17]:02X}, csum=${csum:04X} {status}")
        rc |= bool(errs)
    sys.exit(rc)

if __name__ == "__main__":
    main()
