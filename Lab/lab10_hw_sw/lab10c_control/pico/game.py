"""Pong state and collisions. No machine module, so host tests can run."""
WIDTH = HEIGHT = 480
PLATE_WIDTH = 64
PLATE_HEIGHT = 16
PLATE_Y = 456
PLATE_MAX = WIDTH - PLATE_WIDTH
BALL_SIZE = 16
BALL_MAX = WIDTH - BALL_SIZE
STEP = 2


def clamp(value, lo, hi):
    return max(lo, min(hi, value))


class Debouncer:
    """Accept a button mask after three consecutive equal samples."""
    def __init__(self):
        self.candidate = self.stable = self.count = 0

    def update(self, sample):
        if sample != self.candidate:
            self.candidate, self.count = sample, 1
        else:
            self.count = min(3, self.count + 1)
        if self.count == 3:
            self.stable = self.candidate
        return self.stable


class Game:
    def __init__(self):
        self.plate_x = 208
        self.ball_x = self.ball_y = 232
        self.dx, self.dy = STEP, -STEP
        self.playing = False
        self.score = 0
        self.was_start = False

    def step(self, touch_x, buttons):
        """Advance once per observed FPGA frame. None means no valid touch."""
        if touch_x is not None:
            self.plate_x = clamp(touch_x - PLATE_WIDTH // 2, 0, PLATE_MAX)
        elif buttons == 1:
            self.plate_x = max(0, self.plate_x - 4)
        elif buttons == 2:
            self.plate_x = min(PLATE_MAX, self.plate_x + 4)
        start = touch_x is not None or buttons == 3
        start_edge = start and not self.was_start
        self.was_start = start
        if not self.playing:
            if start_edge:
                self.ball_x = self.ball_y = 232
                self.dx, self.dy = STEP, -STEP
                self.score = 0
                self.playing = True
            return
        # Match the Lab 8/9 next-step collision tests, using Python integers.
        if self.ball_x <= STEP:
            self.dx = STEP
        elif self.ball_x >= BALL_MAX - STEP:
            self.dx = -STEP
        if self.ball_y <= STEP:
            self.dy = STEP
        overlap = (self.ball_x < self.plate_x + PLATE_WIDTH and
                   self.ball_x + BALL_SIZE > self.plate_x)
        hit_plate = (self.dy > 0 and overlap and
                     self.ball_y + BALL_SIZE + STEP >= PLATE_Y)
        hit_floor = self.ball_y >= BALL_MAX - STEP
        if hit_plate:
            self.dy = -STEP
            self.score = (self.score + 1) & 255
        elif hit_floor:
            self.dy = -STEP
            self.playing = False
        self.ball_x += self.dx
        self.ball_y += self.dy
