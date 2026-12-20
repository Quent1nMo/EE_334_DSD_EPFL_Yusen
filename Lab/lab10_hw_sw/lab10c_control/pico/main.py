"""Lab 10c. Open pico/ in MicroPico and upload every Python module first."""
from machine import I2C, Pin
from time import ticks_ms, ticks_diff, sleep_ms
from fpga import FPGA, FRAME, BUTTONS
from game import Game, Debouncer
from touch import Touch

# The onboard LED blinks while run() is in its main loop, and goes dark when
# the program stops. A dark LED next to a moving picture means the FPGA is
# holding its last published state on its own.
HEARTBEAT_MS = 500


def run():
    # A previous SPI instance may survive a failed development run.
    for number in (17, 18, 19):
        Pin(number, Pin.IN)
    bus = I2C(0, scl=Pin(21), sda=Pin(20), freq=400_000)
    led = Pin("LED", Pin.OUT)
    touch = None
    try:
        fpga = FPGA(bus)  # The check must precede Touch().
        game, debounce = Game(), Debouncer()
        last_frame = fpga.read(FRAME)
        last_progress = ticks_ms()
        last_blink = last_progress
        touch = Touch()
        print("Lab 10c: touch to start, release and touch again after a loss")
        # Publish the stopped state on every program start, including a restart
        # after Ctrl-C while the FPGA still shows the previous game.
        while not fpga.publish(game):
            if ticks_diff(ticks_ms(), last_progress) > 1000:
                raise RuntimeError("FPGA commit timeout: check reset and clock")
            sleep_ms(1)
        while True:
            now = ticks_ms()
            if ticks_diff(now, last_blink) >= HEARTBEAT_MS:
                last_blink = now
                led.toggle()
            frame = fpga.read(FRAME)
            if frame != last_frame and not fpga.busy():
                # Dropped frame counts do not cause a burst of catch-up steps.
                last_frame = frame
                last_progress = ticks_ms()
                buttons = debounce.update(fpga.read(BUTTONS) & 3)
                game.step(touch.read_x(), buttons)
                fpga.publish(game)
            if ticks_diff(ticks_ms(), last_progress) > 1000:
                raise RuntimeError("FPGA frame timeout: check reset and clock")
            sleep_ms(1)
    finally:
        led.off()
        if touch is not None:
            touch.close()
        for number in (17, 18, 19):
            Pin(number, Pin.IN)
        print("Touch pins released")


if __name__ == "__main__":
    run()
