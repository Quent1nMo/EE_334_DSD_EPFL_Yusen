# EE-334 Digital System Design (EPFL, Fall 2026)

Lab work and final project for EE-334 on the PYNQ-Z2 board (Zynq xc7z020clg400-1)
with the NHD 480 × 480 RGB panel and TSC2046 touch controller. All designs are
written in VHDL and built with Vivado 2020.2.

## Final project: Pong over a zoomable Mandelbrot set

<p>
  <img src="docs/images/full_set.png" width="320" alt="Full Mandelbrot set rendered on the FPGA">
  <img src="docs/images/zoomed_spiral.png" width="320" alt="Zoomed spiral, screenshot read out of the FPGA frame buffer">
</p>

*Both images are screenshots read out of the FPGA frame buffer over I²C.*

The game from the labs runs on top of a Mandelbrot background that can be
zoomed while you play. Every pixel is computed, stored and drawn in hardware;
a Raspberry Pi Pico W only chooses the view and keeps the high score.

What was added on top of the Lab 9/10 baseline:

- **Four Mandelbrot engines in parallel, Q2.24 fixed point (27 bit).** One
  iteration per clock per engine; columns are interleaved (engine *k* computes
  x = k, k+4, k+8, …), so each engine steps by 4·step, which is a shift.
- **Round-robin write arbiter** with a Valid/Grant handshake. Engines stall when
  their result has not been taken yet; the single write port is busy only about
  15 % of the time, so no FIFO is needed.
- **Ping-pong frame buffer.** The engines render into the hidden bank; the
  banks swap at the first vertical-blanking line, so there is no tearing.
- **View registers over I²C** (slave address 0x42). The Pico writes the
  top-left corner and the step (13 bytes) and then COMMIT; it reads BUSY, the
  render time and the buttons.
- **Score and high score on screen** (5 × 7 digits, binary → BCD), and the
  **paddle aims the ball**: where the ball hits sets 1, 2 or 3 px per frame
  sideways.

### Results (measured on the board)

| | |
|---|---|
| Full set | 67 ms (4 display frames), about 4× faster than the single Lab 9 engine |
| Deepest zoom of the tour | about 11 600×, still sharp |
| Render time per tour view | 17–300 ms (1–18 display frames) |
| 480 × 480 screenshot over I²C | 8.5 s |
| Resources (xc7z020) | LUT 8.3 %, FF 1.4 %, BRAM 92.5 %, DSP 17.7 % |
| Timing | met at 25 MHz, WNS +0.80 ns |

Verification: `mandelbrot_array_tb` is bit-exact against a VHDL reference model
(every pixel written exactly once); `render_tb` checks the commit/render/swap
sequence (swap only in blanking, COMMIT ignored while busy); `score_overlay_tb`
and `pong_fsm_tb` cover the digits, the game rules and the aiming.

Slides: [docs/EE334_Yusen_Huang_presentation.pdf](docs/EE334_Yusen_Huang_presentation.pdf)

### Build and run

From `final_project/` (Vivado 2020.2 and `make` on the PATH):

```
make bitstream    create the Vivado project and write the .bit
make program      program the PYNQ-Z2
make sim_zoom     self-checking renderer testbench (bit-exact vs. model)
make sim_render   commit / render / swap testbench
make sim_score    score overlay testbench
make sim_pong     game FSM testbench
make help         all targets
```

A prebuilt bitstream is in
[final_project/bitstream/](final_project/bitstream/). SW0 is the reset. The FPGA
runs on its own: after programming, the game and a first render of the full set
start without the Pico.

**Pico W (MicroPython):** wire GP21 (SCL) to FPGA P15, GP20 (SDA) to P16 and
GND to GND. Copy the files from [final_project/pico/](final_project/pico/) to
the Pico, e.g. `mpremote cp fpga.py bmp.py screenshot.py main.py :`. Power the
board and load the bitstream first, then reset the Pico.

| Input | Action |
|---|---|
| no button | zoom tour over five points of interest |
| BTN0 held / BTN1 held | zoom in / zoom out |
| BTN0 + BTN1 | save `screenshot.bmp` of the panel on the Pico |
| BTN2 / BTN3, touch panel | move the paddle |

## Repository layout

```
final_project/        final design
  src/zoom/           Mandelbrot array, arbiter, frame buffer, view registers
  src/pong/           game FSM, aiming, score overlay
  src/i2c/, src/screenshot/, src/display_controller/, src/touch_controller/
  pico/               MicroPython side
  constr/, scripts/, makefile, bitstream/
Lab/
  lab01               Vivado introduction
  lab02               PWM colour LED
  lab05_display       NHD panel display controller
  lab06_touch         touch controller, first Pong
  lab07_memory        block memories, sprites
  lab08_pong          Pong game
  lab09_mandelbrot    Mandelbrot background (single engine, Q2.15)
  lab10_hw_sw         I²C slave, screenshot over I²C, Pico control
docs/                 slides and screenshots
```

Yusen Huang, EPFL
