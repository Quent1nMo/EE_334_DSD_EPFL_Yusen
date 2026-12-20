"""TSC2046 touch driver. Instantiate only after checking the Lab 10c ID."""
from machine import Pin, SPI
from time import sleep_us
from calibration import RAW_LEFT, RAW_RIGHT, SWAP_XY


def pixel_x(raw):
    if RAW_LEFT == RAW_RIGHT:
        raise ValueError("Touch calibration endpoints must differ")
    return max(0, min(479, (raw - RAW_LEFT) * 479 // (RAW_RIGHT - RAW_LEFT)))


class Touch:
    def __init__(self):
        self.cs = Pin(17, Pin.OUT, value=1)
        self.irq = Pin(15, Pin.IN)
        self.busy = Pin(14, Pin.IN)  # Diagnostic only. Fixed 24-clock transfers.
        self.spi = SPI(0, baudrate=400_000, polarity=0, phase=0, bits=8,
                       firstbit=SPI.MSB, sck=Pin(18), mosi=Pin(19),
                       miso=Pin(16, Pin.IN, Pin.PULL_DOWN))
        self.tx = bytearray(3)
        self.rx = bytearray(3)

    def conversion(self, command):
        self.tx[0] = command
        self.cs(0)
        try:
            self.spi.write_readinto(self.tx, self.rx)
        finally:
            self.cs(1)
        # PD1:PD0=00 in both commands restores PENIRQ after each conversion.
        sleep_us(10)
        return ((self.rx[1] << 8) | self.rx[2]) >> 3 & 0xFFF

    def raw(self):
        if self.irq():
            return None
        xs, ys = [], []
        for _ in range(3):
            self.conversion(0xD0)  # Discard first sample after changing axis.
            xs.append(self.conversion(0xD0))
            self.conversion(0x90)
            ys.append(self.conversion(0x90))
        if self.irq():
            return None
        return sorted(xs)[1], sorted(ys)[1]

    def read_x(self):
        pair = self.raw()
        if pair is None:
            return None
        return pixel_x(pair[1] if SWAP_XY else pair[0])

    def close(self):
        self.cs(1)
        self.spi.deinit()
        for number in (17, 18, 19):
            Pin(number, Pin.IN)
