"""Final project -- the Pico side: choose where to look, let the FPGA draw it.

The FPGA renders every view (230 400 pixels, up to 128 iterations each, four
engines in parallel) and plays the game; it does both with no Pico at all.
This program only decides WHICH part of the Mandelbrot set is behind the game
and remembers the high score across power cycles. Per view, 13 bytes cross
the bus; no pixel ever does, except in a screenshot.

    no button      the tour: zoom into one point of interest after another
    BTN0 (held)    zoom in, towards the centre of the current view
    BTN1 (held)    zoom out
    BTN0 + BTN1    screenshot.bmp of the panel (see screenshot.py)

After a few seconds without a button the tour takes over again.

Upload fpga.py, bmp.py and screenshot.py to the Pico before running this file.
Bring-up order, every time: power the PYNQ-Z2, load the bitstream, run this.
"""

import time

import fpga

# Points of interest: (name, c_re, c_im, deepest step). Strings, so that the
# conversion to fixed point is exact. The deepest step keeps each zoom where
# 128 iterations and 24 fraction bits still show detail.
TARGETS = [
    ("seahorse valley", "-0.743643887037151", "0.131825904205330", 48),
    ("misiurewicz point", "-0.101096363845620", "0.956286510809140", 8),
    ("period-3 minibrot", "-1.754877666246693", "0.0", 96),
    ("spiral", "-0.775683770000000", "0.136467370000000", 24),
    ("elephant valley", "0.282", "0.0105", 64),
]

# Per view: zoom in by 16/15 (about 6 %), zoom out by 4/3.
ZOOM_IN = (15, 16)
ZOOM_OUT = (4, 3)
MANUAL_ZOOM_IN = (7, 8)
MANUAL_ZOOM_OUT = (8, 7)
MIN_STEP = 4  # 2**-22: about 26 000 x the full view

# Seconds without a button before the tour resumes.
TOUR_RESUME_MS = 6000
HIGH_SCORE_CHECK_MS = 1000
HIGH_SCORE_FILE = "highscore.txt"


def scaled(step, ratio):
    numerator, denominator = ratio
    return max(MIN_STEP, min(fpga.FULL_VIEW_STEP, step * numerator // denominator))


def magnification(step):
    return fpga.FULL_VIEW_STEP / step


# ---------------------------------------------------------------------------
# High score, kept in the Pico's flash; the FPGA keeps it while powered.
# ---------------------------------------------------------------------------
def load_high_score():
    try:
        with open(HIGH_SCORE_FILE) as score_file:
            return int(score_file.read().strip() or "0")
    except (OSError, ValueError):
        return 0


def save_high_score(score):
    with open(HIGH_SCORE_FILE, "w") as score_file:
        score_file.write(str(score))


class HighScoreKeeper:
    """Restores the saved high score at start and after an FPGA reset,
    saves each new one."""

    def __init__(self):
        self.saved = load_high_score()
        if self.saved > fpga.high_score():
            fpga.set_high_score(self.saved)
        print("high score:", max(self.saved, fpga.high_score()))
        self.checked_at = time.ticks_ms()

    def poll(self):
        if time.ticks_diff(time.ticks_ms(), self.checked_at) < HIGH_SCORE_CHECK_MS:
            return
        self.checked_at = time.ticks_ms()
        current = fpga.high_score()
        if current < self.saved:
            fpga.set_high_score(self.saved)  # the FPGA was reset (SW0)
            print("high score restored:", self.saved)
        elif current > self.saved:
            save_high_score(current)  # flash is written only on a new record
            self.saved = current
            print("new high score:", current)


# ---------------------------------------------------------------------------
# The tour
# ---------------------------------------------------------------------------
class Tour:
    """Zoom into a target down to its deepest step, back out, next target."""

    def __init__(self):
        self.index = 0
        self.zooming_in = True
        self.aim()

    def aim(self):
        name, real, imag, self.deepest = TARGETS[self.index]
        self.real = fpga.to_fixed(real)
        self.imag = fpga.to_fixed(imag)
        print("tour:", name)

    def next_step(self, step):
        if self.zooming_in:
            step = scaled(step, ZOOM_IN)
            if step <= self.deepest:
                self.zooming_in = False
        else:
            step = scaled(step, ZOOM_OUT)
            if step >= fpga.FULL_VIEW_STEP:
                self.index = (self.index + 1) % len(TARGETS)
                self.zooming_in = True
                self.aim()
        return step


def main():
    engines = fpga.check_design()
    print("final design found, {} engines".format(engines))

    keeper = HighScoreKeeper()
    tour = Tour()

    step = fpga.FULL_VIEW_STEP
    shown = None  # the view on the panel, as (c_re, c_im, step)
    last_button_at = time.ticks_add(time.ticks_ms(), -TOUR_RESUME_MS)
    views = 0

    while True:
        try:
            pressed = fpga.buttons()
            now = time.ticks_ms()

            if pressed == fpga.BUTTON_0 | fpga.BUTTON_1:
                import screenshot  # only now: it pulls in bmp

                screenshot.take()
                while fpga.buttons():  # one screenshot per press
                    time.sleep_ms(20)
                last_button_at = time.ticks_ms()
                continue

            if pressed:
                # Manual zoom, about the centre of the current view
                last_button_at = now
                ratio = MANUAL_ZOOM_IN if pressed & fpga.BUTTON_0 else MANUAL_ZOOM_OUT
                step = scaled(step, ratio)
            elif time.ticks_diff(now, last_button_at) >= TOUR_RESUME_MS:
                step = tour.next_step(step)

            view = (tour.real, tour.imag, step)
            if view != shown:
                frames = fpga.show_centred(*view)  # waits for the last view
                shown = view
                views += 1
                if views % 20 == 0:
                    print(
                        "view {}: zoom {:.0f} x, last render {} frames".format(
                            views, magnification(step), frames
                        )
                    )
            else:
                time.sleep_ms(20)

            keeper.poll()
        except OSError as error:
            # The slave does not answer while the FPGA is held in reset (SW0)
            # or being reprogrammed: wait, then send the view again.
            print("bus error ({}), retrying".format(error))
            shown = None
            time.sleep_ms(500)


if __name__ == "__main__":
    main()
