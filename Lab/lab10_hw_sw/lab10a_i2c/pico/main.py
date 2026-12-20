"""Lab 10a -- the Pico side (Exercise 4).

Blinks LD1, LD2 and LD3 on the PYNQ-Z2 by writing one byte over I2C into the
register you built in VHDL.

Bring-up order, every time:
    1. power the PYNQ-Z2
    2. load the bitstream (make && make program)
    3. run this file

The bus pull-ups hang off the PCB's +3V3, which comes from the FPGA board, so
with the PYNQ-Z2 unpowered every transaction here fails.

Run it from the editor with "Run current file on Pico" while you are working.
Upload it as main.py once it works, and the Pico does its job with no computer
attached.
"""

from machine import Pin, I2C
import time

# GP21 <-> SCL <-> FPGA P15, GP20 <-> SDA <-> FPGA P16.
# Both are RP2040 I2C0 pins, so I2C(0, ...) uses the hardware block rather
# than bit-banging.
SCL_PIN_NUMBER = 21
SDA_PIN_NUMBER = 20

SLAVE_ADDRESS = 0x42  # the 7-bit address in i2c_pkg.vhdl
REGISTER_LED = 0x00  # bit 0 -> LD1, bit 1 -> LD2, bit 2 -> LD3
REGISTER_ID = 0xFF  # read-only, returns ID_BYTE (Exercise 5)
ID_BYTE = 0xA9

LED_MASK = 0x07  # only three LEDs are wired to this register
BLINK_STEP_MS = 150

# 100 kHz is standard mode. Exercise 4 asks you to try 400 kHz as well.
BUS_FREQUENCY_HZ = 100_000

i2c_bus = I2C(
    0,
    scl=Pin(SCL_PIN_NUMBER),
    sda=Pin(SDA_PIN_NUMBER),
    freq=BUS_FREQUENCY_HZ,
)


def scan_bus():
    """List every address that acknowledged.

    This is the tool to reach for first, because it splits the problem in two:
    an empty list means nothing past the address byte can be at fault, and
    [0x42] means the whole front end works.
    """
    addresses_found = i2c_bus.scan()
    print("on the bus:", [hex(address) for address in addresses_found])
    return addresses_found


def set_leds(led_bits):
    """Write the LED register. Bit 0 -> LD1, bit 1 -> LD2, bit 2 -> LD3."""
    i2c_bus.writeto_mem(SLAVE_ADDRESS, REGISTER_LED, bytes([led_bits & LED_MASK]))


def read_id():
    """Ask the FPGA to identify itself. Needs the read path (Exercise 5)."""
    try:
        identity = i2c_bus.readfrom_mem(SLAVE_ADDRESS, REGISTER_ID, 1)[0]
    except OSError:
        print("ID read failed: no read path on the FPGA?")
        return False
    print("ID register: 0x{:02X} (expected 0x{:02X})".format(identity, ID_BYTE))
    return identity == ID_BYTE


def main():
    if SLAVE_ADDRESS not in scan_bus():
        raise SystemExit(
            "0x{:02X} did not answer. Is the PYNQ-Z2 powered and programmed, "
            "and is SW0 down?".format(SLAVE_ADDRESS)
        )

    read_id()

    blink_pattern = [0b001, 0b010, 0b100, 0b010]
    while True:
        for pattern_step in blink_pattern:
            set_leds(pattern_step)
            time.sleep_ms(BLINK_STEP_MS)


if __name__ == "__main__":
    main()
