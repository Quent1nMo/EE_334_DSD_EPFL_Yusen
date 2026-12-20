#!/usr/bin/env python3
"""ViewTBImgFile - view the Mandelbrot testbench image.

The mandelbrot_tb dumps one iteration count per pixel (raster order) into a raw
file of 32-bit integers named "ImgDataFile" (VHDL `file of integer`). This
script reshapes it to the frame buffer and applies the same iteration -> RGB
mapping the design uses, then saves and shows mandelbrot_tb.png.

USAGE (from a terminal):
    python ViewTBImgFile.py <path-to-ImgDataFile> [iter_lim] [--size N]
e.g.
    python ViewTBImgFile.py ../build/pong/pong.sim/sim_1/behav/xsim/ImgDataFile

REQUIRES numpy + Pillow:  pip install numpy pillow
"""
import argparse

import numpy as np
from PIL import Image

# The engine fills the FRAME BUFFER, which is BG_SIZE square, not the panel;
# the buffer is drawn at 2x so the picture still fills the screen.
IMG_SIZE = 240   # memory_pkg.BG_SIZE


def view(file_name, iter_lim=100, size=IMG_SIZE):
    # The testbench writes 32-bit integers in raster order (x fastest).
    data = np.fromfile(file_name, dtype=np.int32)
    n = size * size
    if data.size < n:
        raise ValueError(f"{file_name}: got {data.size} values, expected {n} "
                         f"({size}x{size}). Did the testbench finish?")
    img = data[:n].reshape(size, size)             # img[y, x]

    # Pixels that never escaped (iter == iter_lim) are drawn black.
    img = np.where(img == iter_lim, 0, img).astype(np.uint8)

    # Iteration count -> RGB. With <=100 iterations we use 7 bits and spread them:
    #   red   = ITER(6 downto 4)  (3 bits), green = ITER(3 downto 2) (2 bits),
    #   blue  = ITER(1 downto 0)  (2 bits). Shift each field up to the MSBs of an
    #   8-bit channel (same mapping as the design and the old MATLAB script).
    rgb = np.zeros((size, size, 3), dtype=np.uint8)
    rgb[:, :, 0] = (img & 0x70) << 1              # bits 6:4 -> 7:5
    rgb[:, :, 1] = (img & 0x0C) << 4              # bits 3:2 -> 7:6
    rgb[:, :, 2] = (img & 0x03) << 6              # bits 1:0 -> 7:6

    out = Image.fromarray(rgb, mode="RGB")
    out.save("mandelbrot_tb.png")
    print(f"wrote mandelbrot_tb.png ({size}x{size})")
    try:
        out.show()
    except Exception:
        pass                                       # headless: the PNG is enough


if __name__ == "__main__":
    ap = argparse.ArgumentParser(
        description="View the Mandelbrot testbench image.")
    ap.add_argument("file_name", help="path to the testbench's ImgDataFile")
    ap.add_argument("--size", type=int, default=IMG_SIZE,
                    help="points per side (memory_pkg.BG_SIZE, default 240)")
    ap.add_argument("iter_lim", nargs="?", type=int, default=100,
                    help="MAX_ITER value used in the design (default: 100)")
    args = ap.parse_args()
    view(args.file_name, args.iter_lim, args.size)
