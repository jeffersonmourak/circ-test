# The SAP-1: Ben Eater's 8-bit breadboard computer

This directory holds the computer from Ben Eater's video series, written
in circ. Each file is one module from the videos. The top file,
`computer.circ`, connects them through the bus.

The machine is the one in the videos: an 8-bit bus, 16 bytes of RAM, a
4-bit program counter, a flags register, and five microcode steps per
instruction.

Two things differ from the breadboard:

- **The microcode is gates, not EEPROMs.** `control.circ` writes the
  control table out as one line of gates per control signal.
- **The host drives the clock.** A 555 timer is an analog part. The
  playground's Clock panel, a test, or a script toggles the `clock` pin
  in its place.

A program does not have to be keyed in. The playground link below
carries one in the RAM, and the scripts in `programs/` load the others.

## Instructions

An instruction is one byte. The high four bits are the opcode and the
low four bits are the operand.

| Opcode | Name    | What it does                              |
| ------ | ------- | ----------------------------------------- |
| `0000` | `NOP`   | Nothing.                                  |
| `0001` | `LDA a` | Load RAM address `a` into A.              |
| `0010` | `ADD a` | Add RAM address `a` to A.                 |
| `0011` | `SUB a` | Subtract RAM address `a` from A.          |
| `0100` | `STA a` | Store A at RAM address `a`.               |
| `0101` | `LDI n` | Load the number `n` (0 to 15) into A.     |
| `0110` | `JMP a` | Continue at address `a`.                  |
| `0111` | `JC a`  | Continue at `a` if the carry flag is set. |
| `1000` | `JZ a`  | Continue at `a` if the zero flag is set.  |
| `1110` | `OUT`   | Copy A to the display.                    |
| `1111` | `HLT`   | Stop the clock.                           |

## The modules

The modules follow the order of the videos.

### Clock: `clock.circ`

The breadboard clock is three 555 timers and the gates that combine
them. A 555 is an analog part, so the file keeps only the gates. The
host plays the timers: it toggles `astable` and presses `step`. With
`manual` low the clock follows `astable`. With `manual` high it follows
`step`. `hlt` stops it. The module also puts out `clk_n`, the inverted
clock that steps the control logic.

### Registers: `d_latch.circ`, `d_flip_flop.circ`, `register.circ`

`d_latch.circ` is the SR latch of two NOR gates behind an enable.
`d_flip_flop.circ` is two latches back to back, a master and a slave,
which makes the pair edge-triggered. The videos use an RC edge detector
there; a simulator has no RC delay to lean on.

`register.circ` is the 8-bit register used for A, B, the instruction
register and the output register: eight flip-flops with a load enable
(the two 74LS173s) and a gated output (the 74LS245). `q` is the stored
value, which feeds the LEDs and the ALU. `bus` is the value while
`enable` is high and zero otherwise.

### ALU: `full_adder.circ`, `alu.circ`

Eight full adders in a row stand for the two 74LS283s. Eight XOR gates
flip B when `subtract` is high, and `subtract` is also the carry into
the lowest bit, so the ALU computes A plus the two's complement of B.
`sum` always shows the result. `carry` is the carry out of the top bit,
and `zero` is high while every bit of the result is low.

### Flags register: `flags_register.circ`

Two flip-flops with a load enable stand for the 74LS173. They take
`carry` and `zero` from the ALU while `load` (FI) is high, which is the
step where `ADD` and `SUB` put the sum on the bus. No other instruction
changes them. After `SUB`, the carry flag set means no borrow.

### RAM: `memory_address_register.circ`, `ram.circ`

The memory address register is four flip-flops and a selector. In
program mode (`prog` high) the selector passes the address switches
instead of the register.

The RAM is circ's own `ram`, 16 words of 8 bits, in place of the two
74189 chips. In run mode it stores the bus on a clock edge while `write`
(RI) is high. In program mode it stores the data switches when `button`
goes high.

### Program counter: `program_counter.circ`

Four flip-flops and a chain of half adders stand for the 74LS161.
`count` (CE) adds one on the clock. `load` (J) takes the low four bits
of the bus instead.

### Output register: `output_register.circ`

An 8-bit register that never drives the bus. The breadboard decodes its
value to four 7-segment digits with an EEPROM; here the host shows the
number. The playground link draws the register as a number readout, a
chip face that reads `q`.

### Instruction register: `instruction_register.circ`

An 8-bit register split in two. `opcode`, the high four bits, goes to
the control logic. `bus`, the low four bits, goes back to the bus when
`enable` (IO) is high.

### Control logic: `control.circ`

A step counter counts 0 to 4 on the inverted clock. A decoder turns the
count into the lines T0 to T4, and a second decoder turns the opcode
into one line per instruction. The control word is the AND of a step
and an instruction, one line of gates per control signal. The breadboard
keeps this table in two EEPROMs and feeds the two flags to them as
address lines. Here the flags gate the jump: `JC` and `JZ` are `JMP`
while their flag is set and `NOP` otherwise.

| Step | Fetch      |
| ---- | ---------- |
| T0   | `CO MI`    |
| T1   | `RO II CE` |

| Instruction | T2      | T3      | T4         |
| ----------- | ------- | ------- | ---------- |
| `LDA`       | `IO MI` | `RO AI` |            |
| `ADD`       | `IO MI` | `RO BI` | `EO AI FI`    |
| `SUB`       | `IO MI` | `RO BI` | `EO AI SU FI` |
| `STA`       | `IO MI` | `AO RI` |            |
| `LDI`       | `IO AI` |         |            |
| `JMP`       | `IO J`  |         |            |
| `JC`        | `IO J` if carry |  |           |
| `JZ`        | `IO J` if zero  |  |           |
| `OUT`       | `AO OI` |         |            |
| `HLT`       | `HLT`   |         |            |

### The bus and the front panel: `computer.circ`

circ has no tri-state output. Each module drives zeros while its enable
is low, and the bus is the OR of every module's output. The effect is
the same as long as the control logic enables one module at a time,
which it does.

The inputs are the switches and buttons of the breadboard:

| Input              | On the breadboard                              |
| ------------------ | ---------------------------------------------- |
| `clock`            | The free-running 555.                          |
| `manual`, `step`   | The clock select switch and the step button.   |
| `reset`            | The reset button.                              |
| `prog`             | The run/program switch.                        |
| `address_switches` | The four address DIP switches.                 |
| `data_switches`    | The eight data DIP switches.                   |
| `write`            | The RAM write button.                          |

The outputs are the LEDs: `bus_leds`, `pc_leds`, `mar_leds`, `ram_leds`,
`ir_leds`, `a_leds`, `b_leds`, `sum_leds`, `carry`, `carry_flag`,
`zero_flag`, `step_leds`, `clk_led`, and `out` for the display.
`control_word` holds the sixteen control signals in the order of the
breadboard's LEDs, `HLT` on the left:
`HLT MI RI RO IO II AI AO EO SU BI OI CE CO J FI`.

A circ circuit powers up with every signal undefined, so press `reset`
before anything else. The RAM is undefined until something loads it, as
it is on the breadboard.

## Programs

`programs/` holds one script for each program. A script is the lines a
reader would type at the simulator: it holds `reset`, switches to
program mode, stores each byte through the address and data switches,
and leaves the computer ready to run.

| Script          | What it does                                             |
| --------------- | -------------------------------------------------------- |
| `count.sim`     | Counts up to 255 and back down to 0, forever.            |
| `fibonacci.sim` | Shows the Fibonacci numbers up to 233, forever.          |
| `multiply.sim`  | Multiplies 7 by 6 in a loop, shows 42 and halts.         |
| `add.sim`       | Adds 28 and 14, shows 42 and halts after 17 clock cycles. |

`count.sim` is the program of the conditional jumps video. `JC` turns
the count around at the top and `JZ` at the bottom.

| Address | Byte   | Meaning  |
| ------- | ------ | -------- |
| 0       | `0xe0` | `OUT`    |
| 1       | `0x2f` | `ADD 15` |
| 2       | `0x74` | `JC 4`   |
| 3       | `0x60` | `JMP 0`  |
| 4       | `0x3f` | `SUB 15` |
| 5       | `0xe0` | `OUT`    |
| 6       | `0x80` | `JZ 0`   |
| 7       | `0x64` | `JMP 4`  |
| 15      | `0x01` | 1        |

## Running it in the playground

This link opens the whole computer in the playground as a project of
your own, with `count.sim`'s program already in the RAM:

[circ-lang.org/sap1](https://circ-lang.org/sap1)

The link opens two panels, Data and Clock.

1. In the Data panel, find the row named `reset` under INPUT. Switch it
   on, then off. The playground starts with every input low, but the
   flip-flops are undefined until a reset. The **Reset** button at the
   foot of that panel is something else: it rebuilds the circuit.
2. Press **Start** in the Clock panel. The link opens it on the `clock`
   pin at 200 Hz.
3. Watch the `out` row at the end of the Data panel, which the link
   shows in decimal. One count takes 20 clock cycles, so at 200 Hz it
   moves ten times a second. `carry_flag` lights when the count turns
   around at 255, and `zero_flag` when it turns again at 0. The output
   register on the Live canvas shows the same number: the link draws it
   as a number readout in place of its box.

To load another program, open the console at the bottom of the page and
paste the whole of a script from `programs/`. Each line runs in turn.
Then start the clock again.

The short address forwards to a playground link, which carries the
source, the RAM's kept image, the panels to open (Data in decimal, and
Clock on the `clock` pin at 200 Hz), and the chip face on the output
register. The `reset` pin
restarts the computer and leaves the RAM alone. The console's `reset`
command rebuilds the circuit: it puts the kept image back, so the count
program returns even after a pasted script replaced it. A RAM with no
kept image would come back empty.

To make a fresh link after an edit, press **Share**. The link records
the panels open at that moment. A link has room for 16,384
characters, and this project uses about 8100 of them. The
target of the short address is generated in the compiler repository:
`bun run scripts/sap1-link.ts <this directory>` in `site/`.

## Running it locally

The tests need `circ-compile` on your `PATH`, or `CIRC_COMPILE_BIN`
pointing at it. From the repository root:

```sh
cd ts && bun test     # TypeScript: ts/test/sap1.test.ts
zig build test        # Zig: zig/src/sap1_test.zig
```

Each binding has one test per module, five for the whole computer, and
one for each script in `programs/`.

To drive the computer by hand, load a script and keep the session open:

```sh
cd circuits/sap1
cat programs/add.sim - | circ-compile computer.circ --sim
```

Each `set clock 1` and `set clock 0` after that is one clock cycle.
`add.sim` halts after 17 cycles. `get out` then answers `ok 0x2a 0xff`:
the value 42, every bit defined.
