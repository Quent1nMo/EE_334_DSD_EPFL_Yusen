"""Pull the picture on the panel out of the FPGA as screenshot.bmp (Lab 10b).

The screenshot registers are the Lab 10b ones and read the frame buffer bank
that is on the panel. The Pico is the only one that commits views, so a
screenshot taken after fpga.wait_idle() cannot be torn by a swap.

Copy it to the laptop afterwards (MicroPico disconnected):

    mpremote cp :screenshot.bmp .

THE IMAGE IS NEVER HELD IN RAM. It is 230400 bytes and the RP2040 has 264 kB,
so each chunk goes from the bus into the file and is forgotten.
"""

import time

import bmp
import fpga

# screenshot_pkg.vhdl
REGISTER_CONTROL = 0x00
REGISTER_WIDTH_HIGH = 0x01
REGISTER_PIXEL = 0x10
REGISTER_ID = 0xFF

CONTROL_REWIND = 0x01
FORMAT_ITERATION = 0x02
ID_BYTE = 0xA9

# Pixels per I2C transaction: each costs an address phase whatever its length.
CHUNK_SIZE = 256


def read_descriptors():
    """(width, height, pixel format) of the picture, from the FPGA."""
    descriptor_bytes = fpga.read_register(REGISTER_WIDTH_HIGH, 5)
    width = (descriptor_bytes[0] << 8) | descriptor_bytes[1]
    height = (descriptor_bytes[2] << 8) | descriptor_bytes[3]
    return width, height, descriptor_bytes[4]


def take(file_name="screenshot.bmp"):
    if fpga.read_byte(REGISTER_ID) != ID_BYTE:
        raise RuntimeError("no screenshot registers on this bitstream")

    width, height, pixel_format = read_descriptors()
    if pixel_format != FORMAT_ITERATION:
        raise RuntimeError("unknown pixel format 0x{:02X}".format(pixel_format))

    fpga.wait_idle()  # no swap during the download
    fpga.write_register(REGISTER_CONTROL, CONTROL_REWIND)

    chunk = bytearray(CHUNK_SIZE)
    view = memoryview(chunk)
    total_pixels = width * height
    pixels_read = 0
    started_at = time.ticks_ms()

    with open(file_name, "wb") as output_file:
        padding_bytes = bmp.write_header(output_file, width, height)
        padding = bytes(padding_bytes)

        # A row is 480 bytes and a chunk 256: collect whole rows, write them.
        row = bytearray()
        while pixels_read < total_pixels:
            this_chunk = min(CHUNK_SIZE, total_pixels - pixels_read)
            fpga.i2c_bus.readfrom_mem_into(
                fpga.SLAVE_ADDRESS, REGISTER_PIXEL, view[:this_chunk]
            )
            row += view[:this_chunk]
            pixels_read += this_chunk

            while len(row) >= width:
                output_file.write(row[:width])
                if padding_bytes:
                    output_file.write(padding)
                row = row[width:]

    elapsed_ms = time.ticks_diff(time.ticks_ms(), started_at)
    print("wrote {} ({} x {}) in {} ms".format(file_name, width, height, elapsed_ms))
    return file_name
