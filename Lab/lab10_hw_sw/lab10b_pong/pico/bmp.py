"""Lab 10b -- write the FPGA's iteration counts out as a .bmp file.

Given rather than set as an exercise.

THE PALETTE IS THE FILE FORMAT. The FPGA sends one iteration count per pixel,
not a colour, because that is what its frame buffer holds: a colour is 24 bits
and a count is 8, and Lab 9 made that trade to fit the picture in block memory
at all. An 8-bit BMP is built exactly the same way. It carries a 256-entry
colour table followed by one index per pixel, so the counts go into the file
untouched and the table is iteration_to_color evaluated 256 times.

Nothing here converts a pixel. The whole image is copied through as it arrives,
which is also why it never has to be held in RAM: a Pico has 264 kB and the
picture is 230400 bytes.

    >>> import bmp
    >>> with open("shot.bmp", "wb") as f:
    ...     bmp.write_header(f, 480, 480)
    ...     for row in rows:          # 480 bytes each, top row first
    ...         f.write(row)
"""

import struct

BMP_HEADER_SIZE = 14
DIB_HEADER_SIZE = 40
PALETTE_ENTRIES = 256
PALETTE_SIZE = PALETTE_ENTRIES * 4  # blue, green, red, unused
PIXEL_DATA_OFFSET = BMP_HEADER_SIZE + DIB_HEADER_SIZE + PALETTE_SIZE

BITS_PER_PIXEL = 8
BMP_ROW_ALIGNMENT = 4

# Must match MAX_ITERATIONS in mandelbrot_pkg.vhdl. A count that reached it
# never escaped, and the set itself is drawn black.
MAX_ITERATIONS = 128


def iteration_to_color(count):
    """The palette from mandelbrot_pkg.vhdl, in Python.

    Four segments along black -> blue -> cyan -> yellow -> red. Because
    MAX_ITERATIONS is 128, the segment is bits 6 and 5 of the count and the
    position within it is bits 4 to 0, so this is the same multiplexer and the
    same subtraction the VHDL does, with no division and no table.

    The two sides have to agree on this function exactly, and REG_FORMAT is how
    the Pico checks that they still do.
    """
    if count >= MAX_ITERATIONS:
        return 0, 0, 0

    position = (count & 0x1F) << 3  # 0 .. 248, spanning a whole channel
    inverse = 255 - position
    segment = (count >> 5) & 0x03

    if segment == 0:
        return 0, 0, position  # black -> blue
    if segment == 1:
        return 0, position, 255  # blue -> cyan
    if segment == 2:
        return position, 255, inverse  # cyan -> yellow
    return 255, inverse, 0  # yellow -> red


def build_palette():
    """The 256-entry colour table, as the bytes a BMP wants: B, G, R, 0."""
    table = bytearray(PALETTE_SIZE)
    for index in range(PALETTE_ENTRIES):
        red, green, blue = iteration_to_color(index)
        entry = index * 4
        table[entry] = blue
        table[entry + 1] = green
        table[entry + 2] = red
    return table


def write_header(output_file, width, height):
    """Write everything that comes before the pixels.

    The height is NEGATIVE on purpose. A BMP stores its rows bottom-up by
    default, and the FPGA sends them top-down; a negative height is how the
    format says "these rows are already the right way round", and it costs one
    sign here instead of a down-counter in the VHDL or 230 kB of buffering on
    the Pico.
    """
    row_bytes = width + (-width) % BMP_ROW_ALIGNMENT
    image_bytes = row_bytes * height

    output_file.write(
        struct.pack(
            "<2sIHHI",
            b"BM",
            PIXEL_DATA_OFFSET + image_bytes,
            0,
            0,
            PIXEL_DATA_OFFSET,
        )
    )

    output_file.write(
        struct.pack(
            "<IiiHHIIiiII",
            DIB_HEADER_SIZE,
            width,
            -height,  # negative: the rows below are top-down
            1,
            BITS_PER_PIXEL,
            0,  # BI_RGB, no compression
            image_bytes,
            2835,  # 72 dpi, in pixels per metre
            2835,
            PALETTE_ENTRIES,
            PALETTE_ENTRIES,
        )
    )

    output_file.write(build_palette())

    return row_bytes - width  # how many padding bytes each row needs
