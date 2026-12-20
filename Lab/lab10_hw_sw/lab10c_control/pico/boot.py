"""Release the shared touch bus before main.py checks the FPGA identity."""
from machine import Pin
for number in (17, 18, 19):
    Pin(number, Pin.IN)
