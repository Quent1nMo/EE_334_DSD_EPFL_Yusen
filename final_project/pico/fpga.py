"""The FPGA's register map over I2C, for the final design.

Two register files sit behind the one slave address:

    0x00 .. 0x10, 0xFF   screenshot_reader   (Lab 10b, unchanged)
    0x20 .. 0x34         view_registers      (this design)

All coordinates are fixed point with 24 fractional bits, the format of the
FPGA's datapath, so a value v is sent as the integer round(v * 2**24).
MicroPython floats are single precision (24-bit mantissa) and cannot hold a
deep-zoom coordinate; Python integers are exact at any size, so every
coordinate here is kept as an integer and never as a float.
"""

from machine import Pin, I2C
import time

# GP21 <-> SCL <-> FPGA P15, GP20 <-> SDA <-> FPGA P16 (RP2040 I2C0)
SCL_PIN_NUMBER = 21
SDA_PIN_NUMBER = 20
BUS_FREQUENCY_HZ = 400_000

SLAVE_ADDRESS = 0x42

# view_pkg.vhdl
REGISTER_VIEW = 0x20  # 12 bytes: c_re, c_im, step; 32 bits each, MSB first
REGISTER_VIEW_COMMIT = 0x2C
REGISTER_STATUS = 0x2D
REGISTER_RENDER_FRAMES = 0x2E
REGISTER_FRAME = 0x2F
REGISTER_SCORE = 0x30
REGISTER_HIGH_SCORE = 0x31
REGISTER_BUTTONS = 0x32
REGISTER_ENGINES = 0x33
REGISTER_DESIGN_ID = 0x34

STATUS_BUSY = 0x01
STATUS_PLAYING = 0x02

BUTTON_0 = 0x01
BUTTON_1 = 0x02

DESIGN_ID = 0xF1

FRACTION_BITS = 24
ONE = 1 << FRACTION_BITS

# The panel, and the view the FPGA renders after reset
PICTURE_SIZE = 480
FULL_VIEW_STEP = 3 * ONE // PICTURE_SIZE

i2c_bus = I2C(
    0,
    scl=Pin(SCL_PIN_NUMBER),
    sda=Pin(SDA_PIN_NUMBER),
    freq=BUS_FREQUENCY_HZ,
)


def to_fixed(value):
    """A decimal string or a number, as an integer with 24 fraction bits.

    Strings are converted digit by digit so that no precision is lost on the
    way: to_fixed("-0.743643887037151") is exact to the last bit.
    """
    if not isinstance(value, str):
        return int(round(value * ONE))
    negative = value.startswith("-")
    value = value.lstrip("+-")
    whole, _, fraction = value.partition(".")
    numerator = int(whole or "0") * 10 ** len(fraction) + int(fraction or "0")
    denominator = 10 ** len(fraction)
    fixed = (numerator * ONE + denominator // 2) // denominator
    return -fixed if negative else fixed


def read_register(register_index, count=1):
    return i2c_bus.readfrom_mem(SLAVE_ADDRESS, register_index, count)


def read_byte(register_index):
    return read_register(register_index)[0]


def write_register(register_index, data):
    if isinstance(data, int):
        data = bytes([data])
    i2c_bus.writeto_mem(SLAVE_ADDRESS, register_index, data)


def check_design():
    """Make sure the final design, and not a lab bitstream, is loaded."""
    if SLAVE_ADDRESS not in i2c_bus.scan():
        raise SystemExit(
            "0x{:02X} did not answer. Is the PYNQ-Z2 powered and programmed, "
            "and is SW0 down?".format(SLAVE_ADDRESS)
        )
    design_id = read_byte(REGISTER_DESIGN_ID)
    if design_id != DESIGN_ID:
        raise SystemExit(
            "design id 0x{:02X}, expected 0x{:02X}: load the final "
            "bitstream".format(design_id, DESIGN_ID)
        )
    return read_byte(REGISTER_ENGINES)


def busy():
    return bool(read_byte(REGISTER_STATUS) & STATUS_BUSY)


def wait_idle(timeout_ms=5000):
    """Wait until the last view is rendered AND on the panel."""
    started_at = time.ticks_ms()
    while busy():
        if time.ticks_diff(time.ticks_ms(), started_at) > timeout_ms:
            raise RuntimeError("render did not finish")
        time.sleep_ms(2)


def _word(value):
    return (value & 0xFFFFFFFF).to_bytes(4, "big")


def show(real_left, imag_top, step):
    """Render a view: wait for the previous one, send this one, commit.

    real_left, imag_top: c of the top-left pixel, fixed point
    step:                c distance between two neighbouring pixels

    View bytes and the commit go out as ONE 13-byte write, 0x20 .. 0x2C: the
    slave auto-increments, so the commit lands last, after the view it
    commits. A commit while BUSY would be ignored, hence the wait first.

    Returns the display frames (1/60 s) the PREVIOUS view took to render,
    read before this commit clears the count.
    """
    wait_idle()
    frames = read_byte(REGISTER_RENDER_FRAMES)
    write_register(
        REGISTER_VIEW,
        _word(real_left) + _word(imag_top) + _word(step) + b"\x01",
    )
    return frames


def show_centred(real_centre, imag_centre, step):
    half = step * (PICTURE_SIZE // 2)
    return show(real_centre - half, imag_centre - half, step)


def buttons():
    return read_byte(REGISTER_BUTTONS)


def playing():
    return bool(read_byte(REGISTER_STATUS) & STATUS_PLAYING)


def high_score():
    return read_byte(REGISTER_HIGH_SCORE)


def set_high_score(value):
    write_register(REGISTER_HIGH_SCORE, value & 0xFF)
