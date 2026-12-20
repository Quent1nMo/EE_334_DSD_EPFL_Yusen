# Lab 7a -- Block Memories

Read `DSD-Lab7a_memory.pdf` (in the folder above this one) first. It explains
what a block memory is, what the two routes into one are, and what each
exercise asks for.

Four exercises, each a complete and independent Vivado project:

| | initialised from | memory built by |
|---|---|---|
| `Ex1_ROM_VHDL` | a VHDL constant array | synthesis, by inference |
| `Ex2_ROM_COE`  | a `.coe` file         | the Block Memory Generator |
| `Ex3_RAM_VHDL` | a VHDL constant array | synthesis, by inference |
| `Ex4_RAM_COE`  | a `.coe` file         | the Block Memory Generator |

Exercises 1 and 2 display a photograph with a sprite over it. Exercises 3
and 4 do the same and let you paint into the background with the touch
screen.

Layout. `assets/` (the two source images) and `tools/` (the converter) are
shared by all four exercises and sit beside `Lab7a/`, not inside it. Keep them
where they are: every makefile reaches them by relative path.

    assets/    epfl.bmp, smiley1.png
    tools/     img2mem.py
    Lab7a/     Ex1_ROM_VHDL/ ... Ex4_RAM_COE/

Work inside one exercise directory at a time:

    cd Ex1_ROM_VHDL
    make help          # what the targets do
    make assets        # Task 1: convert the artwork into data/
    make ip            # Exercises 2 and 4 only: run the memory generator
    make sim           # Task 3: run the testbench
    make               # Task 4: synthesise, implement, write the bitstream
    make program       # flash it

Everything you have to write is marked `-- TODO:`, and every marker names the
part of the PDF that supplies it. To see the whole job for an exercise:

    grep -rn "TODO:" src scripts

All of it is in `src/`, plus `scripts/memory_ip.tcl` in Exercises 2 and 4.
Nothing under `src/display_controller/` or `src/touch_controller/` needs
touching; those are Lab 5 and Lab 6, already working.

`make assets` needs Pillow:

    pip install pillow
