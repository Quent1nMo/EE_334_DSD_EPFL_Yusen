"""Lab 10b -- the Pico side: pull the FPGA's fractal out over I2C.

Reads 480 x 480 iteration counts out of the frame buffer, one byte each, and
writes them straight to the Pico's filesystem as screenshot.bmp.

Bring-up order, every time:
    1. power the PYNQ-Z2
    2. load the bitstream (make && make program)
    3. run this file

The bus pull-ups hang off the PCB's +3V3, which comes from the FPGA board, so
with the PYNQ-Z2 unpowered every transaction here fails.

There is nothing to trigger and nothing to wait for. The engine sweeps a fixed
window and starts again at the end, so the buffer has held the same picture
since a third of a second after power-on.

bmp.py must be uploaded to the Pico before this file runs (right-click ->
"Upload file to Pico"): the import below runs on the Pico, and without the
upload it stops with "no module named 'bmp'".

The picture reaches your laptop over the micro-USB cable that is already
plugged in, the same one MicroPico uses for the REPL. mpremote opens the same
serial port and copies files across it. Only one program can hold that port at
a time, so disconnect MicroPico from the VS Code / VSCodium status bar first,
and install mpremote inside a virtual environment (current systems refuse a
bare pip install):

    python3 -m venv .venv && source .venv/bin/activate
    pip install mpremote
    mpremote cp :screenshot.bmp .

Then open the file, and reconnect MicroPico from the status bar when you want
the REPL back.

THE IMAGE IS NEVER HELD IN RAM. It is 230400 bytes and this microcontroller has
264 kB, so each chunk goes from the bus into the file and is forgotten.
"""

from machine import Pin, I2C
import time

import bmp

# GP21 <-> SCL <-> FPGA P15, GP20 <-> SDA <-> FPGA P16. Both are RP2040 I2C0
# pins, so I2C(0, ...) uses the hardware block rather than bit-banging.
SCL_PIN_NUMBER = 21
SDA_PIN_NUMBER = 20

SLAVE_ADDRESS = 0x42  # the 7-bit address in i2c_pkg.vhdl

# The register map, straight out of screenshot_pkg.vhdl.
REGISTER_CONTROL = 0x00
REGISTER_WIDTH_HIGH = 0x01
REGISTER_FORMAT = 0x05
REGISTER_PIXEL = 0x10
REGISTER_ID = 0xFF

CONTROL_REWIND = 0x01

FORMAT_ITERATION = 0x02
ID_BYTE = 0xA9

# 400 kHz is fast mode, and four times fewer seconds of waiting than the
# 100 kHz of Lab 10a: 5.2 s for the whole picture instead of 20.7. The RP2040
# will take 1_000_000 as well, fast mode plus, which halves it again. The FPGA
# does not care at either speed: it oversamples the bus at 25 MHz and has no
# timing requirement that comes close.
BUS_FREQUENCY_HZ = 400_000

# How many pixels to ask for per I2C transaction. Each one costs an address
# phase and a repeated start whatever its length, so bigger chunks are faster.
CHUNK_SIZE = 256

OUTPUT_FILE_NAME = "screenshot.bmp"

i2c_bus = I2C(
    0,
    scl=Pin(SCL_PIN_NUMBER),
    sda=Pin(SDA_PIN_NUMBER),
    freq=BUS_FREQUENCY_HZ,
)


def scan_bus():
    """List every address that acknowledged."""
    addresses_found = i2c_bus.scan()
    print("on the bus:", [hex(address) for address in addresses_found])
    return addresses_found


def read_register(register_index, count=1):
    """Read one or more consecutive registers.

    Any index except REGISTER_PIXEL auto-increments, so asking for five bytes
    from REGISTER_WIDTH_HIGH returns the width, the height and the format in
    one transaction instead of five.
    """
    return i2c_bus.readfrom_mem(SLAVE_ADDRESS, register_index, count)


def write_register(register_index, value):
    i2c_bus.writeto_mem(SLAVE_ADDRESS, register_index, bytes([value]))


def read_descriptors():
    """Ask the FPGA how big its picture is and what format it is in.

    Returns (width, height, pixel_format).
    """
    descriptor_bytes = read_register(REGISTER_WIDTH_HIGH, 5)
    width = (descriptor_bytes[0] << 8) | descriptor_bytes[1]
    height = (descriptor_bytes[2] << 8) | descriptor_bytes[3]
    pixel_format = descriptor_bytes[4]
    return width, height, pixel_format


def download_to_file(file_name, width, height):
    """Copy the whole picture from the bus into a BMP, a chunk at a time.

    Every read from REGISTER_PIXEL pops one pixel and moves the FPGA's own
    counters on, so the register index stays at 0x10 for the whole download and
    consecutive reads continue where the last one stopped. REWIND puts those
    counters back at the top-left corner first.
    """
    write_register(REGISTER_CONTROL, CONTROL_REWIND)

    chunk = bytearray(CHUNK_SIZE)
    view = memoryview(chunk)
    total_pixels = width * height
    pixels_read = 0

    with open(file_name, "wb") as output_file:
        padding_bytes = bmp.write_header(output_file, width, height)
        padding = bytes(padding_bytes)

        # A row is 480 bytes and a chunk is 256, so the two do not line up.
        # Collect whole rows, write them, pad them, and keep the remainder.
        row = bytearray()

        while pixels_read < total_pixels:
            this_chunk = min(CHUNK_SIZE, total_pixels - pixels_read)
            i2c_bus.readfrom_mem_into(
                SLAVE_ADDRESS, REGISTER_PIXEL, view[:this_chunk]
            )
            row += view[:this_chunk]
            pixels_read += this_chunk

            while len(row) >= width:
                output_file.write(row[:width])
                if padding_bytes:
                    output_file.write(padding)
                row = row[width:]

            print("  {} / {} pixels".format(pixels_read, total_pixels), end="\r")

    print()
    return total_pixels


def main():
    if SLAVE_ADDRESS not in scan_bus():
        raise SystemExit(
            "0x{:02X} did not answer. Is the PYNQ-Z2 powered and programmed, "
            "and is SW0 down?".format(SLAVE_ADDRESS)
        )

    id_byte = read_register(REGISTER_ID)[0]
    if id_byte != ID_BYTE:
        raise SystemExit(
            "something answered at 0x{:02X}, but it identified itself as "
            "0x{:02X} rather than 0x{:02X}".format(
                SLAVE_ADDRESS, id_byte, ID_BYTE
            )
        )

    width, height, pixel_format = read_descriptors()
    print("picture: {} x {}, format 0x{:02X}".format(width, height, pixel_format))

    if pixel_format != FORMAT_ITERATION:
        raise SystemExit(
            "format 0x{:02X} is not one this script can decode".format(pixel_format)
        )

    started_at = time.ticks_ms()
    pixels = download_to_file(OUTPUT_FILE_NAME, width, height)
    elapsed_ms = time.ticks_diff(time.ticks_ms(), started_at)

    print(
        "read {} bytes in {} ms ({:.1f} kB/s)".format(
            pixels, elapsed_ms, pixels / elapsed_ms
        )
    )
    print("wrote", OUTPUT_FILE_NAME)
    print("now run:  mpremote cp :" + OUTPUT_FILE_NAME + " .")


if __name__ == "__main__":
    main()
