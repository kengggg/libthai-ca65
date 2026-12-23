#!/usr/bin/env python3
"""Deterministic headless libretro SNES runner: boot ROM, step frames, script joypad, save 256x224 PNGs.

Usage:
  snes_capture.py ROM --frames N --out out.png [--at F=path.png ...] [--press SPEC ...]
  --press SPEC : button:start:len   e.g. a:70:4   (button held frames start..start+len-1)
Buttons: b y select start up down left right a x l r
"""
import argparse, ctypes as C, os, sys
from PIL import Image

DEFAULT_CORE = "/usr/lib/x86_64-linux-gnu/libretro/bsnes_mercury_accuracy_libretro.so"
BUTTONS = {n: i for i, n in enumerate("b y select start up down left right a x l r".split())}

ENV_CB = C.CFUNCTYPE(C.c_bool, C.c_uint, C.c_void_p)
VIDEO_CB = C.CFUNCTYPE(None, C.c_void_p, C.c_uint, C.c_uint, C.c_size_t)
AUDIO_CB = C.CFUNCTYPE(None, C.c_int16, C.c_int16)
AUDIO_BATCH_CB = C.CFUNCTYPE(C.c_size_t, C.c_void_p, C.c_size_t)
POLL_CB = C.CFUNCTYPE(None)
STATE_CB = C.CFUNCTYPE(C.c_int16, C.c_uint, C.c_uint, C.c_uint, C.c_uint)

class GameInfo(C.Structure):
    _fields_ = [("path", C.c_char_p), ("data", C.c_void_p), ("size", C.c_size_t), ("meta", C.c_char_p)]

class Runner:
    def __init__(self, rom, core=DEFAULT_CORE, system_dir="/tmp/snes_capture_sys"):
        os.makedirs(system_dir, exist_ok=True)
        self.core = C.CDLL(core)
        self.frame = 0
        self.pressed = set()
        self.schedule = []  # (button_id, start, end)
        self.last = None     # (bytes, w, h, pitch, fmt)
        self.fmt = 0
        self._dirs = system_dir.encode()
        self._cbs = []

        def env(cmd, data):
            if cmd == 10:  # SET_PIXEL_FORMAT
                self.fmt = C.cast(data, C.POINTER(C.c_int))[0]; return True
            if cmd in (9, 31):  # GET_SYSTEM_DIRECTORY / GET_SAVE_DIRECTORY
                C.cast(data, C.POINTER(C.c_char_p))[0] = self._dirs; return True
            if cmd == 3:  # GET_CAN_DUPE
                C.cast(data, C.POINTER(C.c_bool))[0] = True; return True
            return False

        def video(data, w, h, pitch):
            if data:
                self.last = (C.string_at(data, pitch * h), w, h, pitch, self.fmt)

        def state(port, device, index, id_):
            if port != 0 or device != 1:
                return 0
            f = self.frame
            return 1 if any(b == id_ and s <= f < e for b, s, e in self.schedule) else 0

        self._cbs = [ENV_CB(env), VIDEO_CB(video), AUDIO_CB(lambda l, r: None),
                     AUDIO_BATCH_CB(lambda d, n: n), POLL_CB(lambda: None), STATE_CB(state)]
        c = self.core
        c.retro_set_environment(self._cbs[0]); c.retro_set_video_refresh(self._cbs[1])
        c.retro_set_audio_sample(self._cbs[2]); c.retro_set_audio_sample_batch(self._cbs[3])
        c.retro_set_input_poll(self._cbs[4]); c.retro_set_input_state(self._cbs[5])
        c.retro_init()
        self._rom = open(rom, "rb").read()
        self._buf = C.create_string_buffer(self._rom, len(self._rom))
        info = GameInfo(os.path.abspath(rom).encode(), C.cast(self._buf, C.c_void_p), len(self._rom), None)
        c.retro_load_game.argtypes = [C.POINTER(GameInfo)]
        c.retro_load_game.restype = C.c_bool
        if not c.retro_load_game(C.byref(info)):
            raise RuntimeError("retro_load_game failed")

    def press(self, name, start, length=4):
        self.schedule.append((BUTTONS[name], start, start + length))

    def run(self, frames, shots=None):
        """Run until frame counter == frames; shots: {frame: path} captured after that frame."""
        shots = shots or {}
        while self.frame < frames:
            self.core.retro_run()
            self.frame += 1
            if self.frame in shots:
                self.save(shots[self.frame])

    def image(self):
        raw, w, h, pitch, fmt = self.last
        if pitch >= w * 4:
            fmt = 1  # bsnes-mercury outputs XRGB8888 without announcing it; pitch tells
        img = Image.new("RGB", (w, h))
        px = img.load()
        for y in range(h):
            row = raw[y * pitch:(y + 1) * pitch]
            for x in range(w):
                if fmt == 1:
                    b0, b1, b2, b3 = row[x*4:x*4+4]; px[x, y] = (b2, b1, b0)
                else:
                    v = row[x*2] | (row[x*2+1] << 8)
                    if fmt == 2:
                        r, g, b = (v >> 11) & 31, (v >> 5) & 63, v & 31
                        px[x, y] = ((r << 3) | (r >> 2), (g << 2) | (g >> 4), (b << 3) | (b >> 2))
                    else:
                        r, g, b = (v >> 10) & 31, (v >> 5) & 31, v & 31
                        px[x, y] = ((r << 3) | (r >> 2), (g << 3) | (g >> 2), (b << 3) | (b >> 2))
        if w == 512 and h <= 240:  # bsnes-mercury hi-res buffer: 256-wide modes are doubled
            img = img.resize((256, h), Image.NEAREST)
        return img

    def save(self, path):
        self.image().save(path)

    def close(self):
        self.core.retro_unload_game(); self.core.retro_deinit()

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("rom"); ap.add_argument("--core", default=DEFAULT_CORE)
    ap.add_argument("--frames", type=int, default=60); ap.add_argument("--out")
    ap.add_argument("--at", action="append", default=[], help="FRAME=path.png")
    ap.add_argument("--press", action="append", default=[], help="button:start[:len]")
    a = ap.parse_args()
    r = Runner(a.rom, a.core)
    for p in a.press:
        parts = p.split(":")
        r.press(parts[0], int(parts[1]), int(parts[2]) if len(parts) > 2 else 4)
    shots = {}
    for s in a.at:
        f, path = s.split("=", 1); shots[int(f)] = path
    total = max([a.frames] + list(shots))
    r.run(total, shots)
    if a.out:
        r.save(a.out)
    img = r.image()
    print(f"frame={r.frame} size={img.size[0]}x{img.size[1]} fmt={r.fmt}")
    r.close()

if __name__ == "__main__":
    main()
