"""Run in MicroPico after uploading modules. Ctrl-C releases the touch bus.
Record raw pairs at left, right, top and bottom before editing calibration.py.
"""
from machine import I2C, Pin
from time import sleep_ms
from fpga import FPGA
from touch import Touch


def run():
    for number in (17, 18, 19):
        Pin(number, Pin.IN)
    bus = I2C(0, scl=Pin(21), sda=Pin(20), freq=400_000)
    FPGA(bus)
    touch = None
    try:
        touch = Touch()
        while True:
            pair = touch.raw()
            if pair is not None:
                print("raw X={}, raw Y={}".format(*pair))
            sleep_ms(100)
    finally:
        if touch is not None:
            touch.close()
        for number in (17, 18, 19):
            Pin(number, Pin.IN)


if __name__ == "__main__":
    run()
