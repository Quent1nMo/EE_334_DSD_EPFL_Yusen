"""Lab 10c register protocol. Coordinates use high byte first."""
ADDRESS = 0x42
STATE = 0x20
COMMIT = 0x28
STATUS = 0x29
BUTTONS = 0x2A
FRAME = 0x2B
CONTROL_ID = 0x2C
APPLIED = 0x2D


class FPGA:
    def __init__(self, bus):
        self.bus = bus
        if self.read(CONTROL_ID) != 0xC3:
            raise RuntimeError("Program the Lab 10c FPGA before enabling touch SPI")
        self.token = self.read(APPLIED)

    def read(self, index):
        return self.bus.readfrom_mem(ADDRESS, index, 1, addrsize=8)[0]

    def busy(self):
        return bool(self.read(STATUS) & 1)

    def publish(self, game):
        """Queue one complete state. Return False while a state is pending."""
        if self.busy():
            return False
        self.token = (self.token + 1) & 255
        flags = int(game.playing) * 3  # bit 0 visible, bit 1 playing
        values = (game.plate_x, game.ball_x, game.ball_y)
        payload = bytearray(9)
        for i, value in enumerate(values):
            payload[2*i] = value >> 8
            payload[2*i+1] = value & 255
        payload[6] = flags
        payload[7] = game.score
        payload[8] = self.token
        # Auto-increment writes 0x20..0x27, then COMMIT at 0x28.
        self.bus.writeto_mem(ADDRESS, STATE, payload, addrsize=8)
        return True
