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
number.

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

[Open the SAP-1 in the playground](https://circ-lang.org/playground/#src=7Tzbbhs5su_-ioIfdiyMoliyfDle5MEzyWA8SMaBk2AXO8gK7G5KYtxqys3uOM5s_v2gLmSTUstxsot9OWeAiSV2VbFYLNaN1Xr6FIpZqZp8OcpNne89fQrPgb6fg6rgzTV_gYPmzkJeW-ee5LZdl7qA36-uYaEa7QaQ6aWpCkTQlcpKPUI6f1uaUoOuwDhYmsUSbmFuy9LeOSj-CnfR09LewS0sbVk4wszLGua2zrWDW3qoGlDVPTRmpeGgWWqotdMNZG3T2Gow2jPVum2gGIKuhoi9t6eqApxuDhQ8A1UV9LcYQgbPQFeDkW0b_lLZ5sBU8AyxaHiwZ2tg-glyACwi7IQUUthD9t8uNdyZWkNeWqcdIMOR6Ey1OAcFK5XXFlbqHklDrVXhB5FGofNS1boANW90DaYZ7RHJ24q5uK1mKHvmuLI13NJ3YpWY7_i6rSKoqgNLgSJye7ZtUJ63MlX8CFmbzUuzns1Lu450Bsee4Ng53EKjbmTdH1XZarBzKMBWNFIbZ6oF6GJB43l5Q3v-9s56zdMOMpXfQGPp7zmhrZQjQTiwa12J-uTljdcfVRVIBkFdqT7qfkjUw9GeWa1t3XjFh_34BOzvddqUlzeiTh6UuTgoWJt0lWrQjWgD6q_og0ckngiPSYxuBd3PERQoFT7hjW5Z8rVeGEL2Yj97kpkmDPPRuBjCT0MwlWvqNm-MrVA0IFQ9qBuQ0K94SzLUvsyqujgHPOen05dvxqdHcDC3bd3trAOt8uUQ7kyzBAWlVSRyPvIDmkYR7mR6DE1tnrhGNRqydj7XNdiqsTxb66ItCLqE25Aqlt-KP87eQyG7gpMOZcp4g-TYec4RTKDOmV8aITOEi-gWJbpqGoeMIZ3SVNora6U_NXiM85thRAb1zTQRpr2rvITVQpmKDyvyjfBnvJV_Mu-P_fcLnlhaOxpGoUHk-CiqqsCHyERs3bYhbrRe84FvbK2L7swT3WDzVu2nP87eEyDS7MAQn6H8olAqzM-q_SSGId7JzDSHpOsIiM__OHxPm9Wj7xt44xRv_Fi8SYo3eSzeUYp39Fi8aYo3fSzecYp3_Fi8kxTv5LF4pyne6U48f4JYSdhuD0GVd-rewUfjTFaK73354rkb0mnHb3OtC5CTffHy3aBTfaYkuo8qgTYPt1j-TuTvkfydyt9j-Xsif09Ht18GYhaRrreMQZsHyfGfTI_PoajNR-2tDdiqvA8BB9qE4AoA7QwslYOK3G6wWkNwFhQUxiF80dlYouzgs66tC0LASa6uyeOtRv7cEWTvwfvT26_v-5tII2udxCU4XSeOeVuWM1UUkbcYk7fAB0APzsG1Kwxx4J-QwT8hNxg92baBZ3Cg4C-QDeBfcHBAzwfwFwRgv_EL-gU7x_U6dM03aDBF_GdHPh5TQ8iGiLS398nWoDIOqFgG2YAGXbuaZUZCrSwKpkxFVilXdX2fBGIBvwMOjzYIpOGMa1eiOTynWD5-iMsWN44zdnJUZRsEePHy3bk_Em6JgayCH3GNuDp4ApkomWuzplZ500UcD_vaydkR74gbhrGzE_j71TXkS7NGvVIN0jDVR103kGF0HGYxthpuON9eX9tpBOxvaEfsaVG-soF-Bq94exKo_eAgt6t1qVe6as5l6c9IGAcYzGYD-BHGIzqSf8dzgSYJMn9ckEoQEXnbwrZZqR0oCZZxC8D4RZT2TrsGTcGIdAapeVeVyYnqWP1PfPrS-bp71gqcU5QikqMqikPWPPJwyMl95-9E2ZjkYANvLHjjBG8c8JD0KKcZU8SJIE4SxEmMOO5FPBLEowTxKEac9CJOBXGaIE5jxKNexGNBPE4Qj2PEaS_iiSCeJIgnMeJxL-KpIJ4miKcx4okghh2utWtLOfx_kthduxqyHP2nSfh0FD5Nw6fj8OkkfDrFT4mlDvaHJ0zND5k5z-KpsPj0KfxD1_ac49a7pa6gsngOxPaS_TYOMzl2zSElD57p4vfnSEbg56VaoDcvtB2M0Lyq6n5W2juSmq199ijcBZ2OhsbvI7u7jTHZxjh63-XVOB2uZcd8023s44fnO9nGOPXzYb5b2UqL96CFxj6DWUm2Ab067wIiynnfcufdZP9Fd447N9tKAH-hDfXD51DrlV5luo7tqFcFXJxXhFI5coi7PJP35uPToyEsVTlHRNNAW7VOFyO45EzMicP75ZK8E3u7IQ7mS_xKOtroNepureHi-XPi5s27nwDF7VVYkq1vTgx5gUNaWZIfdnkhuiPMc7r0iRQRA-LZdmwh9Hwe1RNi5HMKHW67DIr2KGg4ESY1iuniwINkPz9ENonpmYEQ1c9CuPKYhODzBjLy9RBuME9ziY2Eze7AyIPP4QHX72x-E3T0Z_wGK1u0mIyvTX7jINPNnda87fNa6yd1W1VYFiLUoLIrVbWqpHgBtYjrfRzsuAYLEmQTSdXtat1ifL5UZeN2BlzLWms4Pj6mUmLt4EC5hs_iylbWf84MfyILHFnSp8G8YkCGc2YYvVDUDxdE16DpVaVdUAKBeEvrKHZblxg24gjPfU4lBLtYcOBDE7IVR8hFbduq-MGJ9Naq0iSHwtLsxnG9ZV1rhyVGFE8Iu_0ycHAoMhzCsmy4LKraRrQzrDcuYzH8IJQQAMt1pU9kkGLWQaHKa9MsNVtmJN0pNyN2hOq2IihG6KnBLstmI2bPyxvxma1UMSXT40hYF6IwyJjYPFs1tS2htAuTs-lSkN_npYZMz22tfQQaSmF0JkdkKTzVjTk7ZmZSfvWAnYFe6ZWt7zESwS3ZttSv6DnI88hkU9mbWJ9SfuYhcOT64hWU1t44UM2jTHWXBoyPT1lLl6oS-kKZ4oGPuvZZ-_PL1-DuDBde2Z4nJ8o4MBWsa7uo1QrPsf7G8t10s3wXzDMPIukO1LMiAdqUa2jTB2toUiubcq1s2hn7aVcJm_bXylKIB2tl06RWNn1ErWz6f7NW5tf-DRWgL2kRZ3x8ek56waGv06XOG4knRD-G_BxrsXwjJAcuzI6PvdrgZ0aI_-3Upm4rASWsRCfmtV3N_KysHIGFbDeGZ6hXnXC-oE28Oq9QyXQdRkIzMZI4Ix5tKW4Qsc4u1WoVbND1xatzGJ9Adt9ox-m5tza5XWlHk7Dj7bdWZIMuK2SfDAG6MFqai2ptaG_JKNMVDxuUu9o0OimHXKYmZYNSoRoVGyXx8kyGwwCJONkDFg-XWMZn_8OVlGGwjSwnWzuqpQgrZMiRmwfKKfCrrsVC6rJ0oPCiz9T5D3wNgPLujBkKcPsSg5aR3GJElnDo1xfQOouYnhD3tSMS1SeRYleaRbSzB4_Grn-7W4m6rc66I5NeOTzmyPRgYPITmWecIRwS1IiZqXzd56FTgrvE-k83q23VsUmkSPwzlj4RE7HDM34UAZEiJ6G8j0H9MvpyBDSHWRRACDeo66Qzf5wNAU97UdSc8NdDKDjr41UyzTvtORJm41A94i-1BqhnqlESsON0u_LY8PC_l8bKOZvltq3i6Oi1mAIZP--JhyRzpRu56HaTGwYQDSEdhUOST8q9HV3ZHSj40K7Wg-hqGq0VEtKq-GpsdTL2rD2m0vrNYRHRHj50uSnXMj96UAX5UpkKpcIxLpWPuT5qqpyrkreHUT0c8TgOp5RxJ4RQ4Prk7Th6TmhdOE_fHwYTWlyyvJ1sAI03aD0MJrS4inl7tAE06XQs3PSe02Z3htvf3UbjpsprqmL7K6_Rd0WdmH7sjDpR7x6OOlXxUVU5H8o_cfd4cbgL4dMkfKKlf5EUCyfuC0tx0sgy8QT_H5lKE80hr5tD0oEMjsPguBuchMFJN3gUBo_84Fa460-WPxperVlzO2M57b_QFM347jvEZIJd1jgyo9sJ62XUQdKXrcYdJpmmlp5POm8bicUwTqHAhHpIMuySUBI32XXuY6yF9VlokrdTbMpn-a6XgK7JDOP_fgzveNeqbqQ2oyokjv1DlO8mZnpXcUiDUyuEMWXh76IuouBXzHu4C95PhPYt7SqBxFKXhW8nIvv0LMGhHrOAvEuhccZoO6SYossiaKf3-_GzrHU91-qxa42KH6hGvG-9YH9MR6Oz97t1joEOR6Ppe1Y9BtzWuqu0TylWuKrFyrZ37oVxWCfr30zMJrAxASNgePHi9fXVK1YLub0nlTp94vQCbT_V1czCNHFwj2U7ueQNfWxU9670x64NQFQKi310oLiLKOoyaIwmn_P9ytMpDaq7v6zhZ0n1LJSWB9-iXuFSpF-_nj6F322zxOON0u0iJ2cK_VdOytAmGm6EaqvcVpXO0Z_qqugyjujBpgpu66BXXQ7tyC501eTYTpxD09aV27Qq4drBx2zhKlmoIaE7WxdDBjWfGixGO7OoVCnF3UaXJeBW34PFcqUUsOGOHloo7C47okLIGPMw9ONHZ6KKGvlFsbEpbiy8PRyN3k6lt-bOiuY6OgO4A5SZm7y2iMn5O4N4QelKrCRmB42mpjSgqxfluHI9pJiWLt3Xug5Wl5eOK0JS4IXJ_72dgP90FD5NGfDw8PAQfr96Hb6N4eXzCwK5vIJXl_Tp-gouLj3E-JDugbYgfuJPLxBWLpQIfEzXRQ-Dv3nXYYwPD-HN200WLq7guoNAJi89RGBtPD6E31699uO_heEx_PYzhGH-dBA1FXV3bXhNJzeyA0Yfo4B--8fX0Olyrgcbebp699av4eoyjI_h15c8_uvLt7JxL0hfY8_sGlU3jnsXuV2LWrvfHsIz-BmlM4S3Y3iGEr28hJ9ffHsOw6riXf48uZBkHY3sMhtlbhvCI3lnYYU1-U6NfbqHKur8lUY-H8LnOV8t3fiLxfQK4Dw69UtVLbTznmKuytJ3HHtDHUccaAhI6pgJ3nfFpvSCoKd9OXAXJ2pPnjx5Am-ig38Oh0MYD2EyhKMhTIf4dTQaESAVKCqJRt2hv7duoJJg1I2jMYlF3STchPxMeW-7HvpgyvdNH0rf-JS60Sgy5oSvihK-atJlVq5dcSrnIgAXZWhIQiDa1XibiIeZJNWSHmrbqLuzjsPHXmwmOcf4G7C6jGPyEBb5ONeXNri-tMFtpA3i4Y44U5QMwcvGCb-8r1IIJzUKtb6js_PUbpOekwaRrzhMX1WI93iX0AlvvHOzHsab7JzPPYh39O3KQXjTx6_PRZUAEmKcx7DPrTeEKc7OH0g0amRbnMS6_LzL82z_8KfoatBF155loRL2bdJb82m7rcYDfkpaaj6l3TSU-xRFQvlTQtn-G5Rdmz3A879FuVEP8PyANOzXKJeF-T45f5XyByngfLOcv045_z4xf53w5--Tcrp_dpuwbZuZ_Y-Io4f4stwibv8jxKn5rChmQa-LqJTi2iyU0MpCzWLAslBxGY0ebDQiBPMimUPrKKQzdVenwEbh9EptJBzhZz_RLKLvy3sqTHaBAUthcCJVUn2Pmk34EweSmIFFMaSUqn-_es0pzJ1xmuaNCCWy_pBHVdV5j4w_fO7GPs-7rqdQ4vwQVx2jaSL5mpk_TmVhOmBfsCQoEZzfKhJYgBQSG2b-7WZE13nHySwWdDNJNtTT9h5q5g1Uc9SzD0IPm8U3afHBiJ1WokjNdIceybTeS8TTivKFab2Fi6cVIbIkKCPADqju_iOcK3R3W9h84JIul2XZdeMQUtBASqV23AyDqagCbaJ5Ijfd7UEy18pIAdqkM13jTNj8glSlIiSgvEMd5JVA2rZBBmobMTDe1uAN8cZHbpCw5htBhWCY8BInND21UeIAhW1sv6xFqZNZjMxiNme53DVLJxHjJTLubASiXWxuijIzzGBk_bPEpLFWdQ260f4JWgQ7TcTl-VDCh9rYxIurlBnZIRWLJ2xm4Ma2aWe0EgmpDQm9IOov38GBa1cDJs4YWjA22X36FOsEEDryJdCJuJn2-QT_8oh_dyRlg8oQPyUSR7JZfA6Odpx8IZ0ZnyykpK-Q9MZ7m9H2W7_9kcwwJXwBEDorfP1Lqn0HcsXn-9n0lgL9fNWDHck297I9DChU0CAndLCJiO_wUDDSfyAik8_UPzDxD6kcfkE5pHWFSAxz07_bXBLjFrZQPPxJV_BCNbr-wcm7s1FtIjS8URPmm4vXT8aDoS_7Zffyiap-1y8unr96MVoVcKfKG_T7tW0XXGEpNBbTuEeVysdL7FCyQarSCUmvdHPV5q3FgXMuM6gAGIqW1xevhrBuSyfvvVPVspLeUWm2Da_v5bVZN3HHnnsKN_o-oZvwG5oofOWHm3f2uybe_a_WruW5KlvY9y9MhdEdnZGw_1DL5AY27Ps-pvBgo5UA9vt6CwJ031UX7O-8AAt4cs0Q4fTdXATwtE0f9nva9gOsj1b24xL3fhfR_FLbquHOXw5mfGe1L4AljdPHx8cj-BuW-bg1V1rxqVBgXNIF5KtW1B0RNwnLE1KyuCsDW6LiXqOupRQ9r2hp1-GDGk7tKaFxwXFjS9eXFNo6ZpH6RS1QjJ60UcXA0V1JTLeTHXdNk9RYZI1ZmWrh272prBOWHxqbRXLP4p5pDoS6m_OuJZlJjvC1_2jipP2YGYiHDqTY4MsHUnSa0ytmauFGXOoMXz_PfUmqm25W-doU7ZTwFeI2vkHFXmp-4IMsHl8ZGa6T4ToM22TYyrBJhk0YTogYT0QlwyoMJ0SUJ6KTYe2HvcvlYdfKcJbQzjxtmwxbP-x9HA_n2g8nU-Z-yg_x6AcZnCeU52Yj6WC34HivN43SOqf6onSk8QXoUNqVsAGLt19u5j7wt3A1l2--mxH_uoRs_S7julJ138wy08p8jbJ01_reuHByn22dRc8DWmrf0rZS9Uja2joe5FTjDGZjpXX_ShMW2Hr5zreEpcQIDPZ6bb1J5BEkYTZZMY8QeigExhfi9cgXBMOcqndKtTmlesSUgWbWSzPbpLmoiq8TRX-NbyVStO9fPsrwQ3g9FyPeDdLasjXc8HX09YCvweiSYBS9nSUj_B6U8Dw3X-dwy_3KQK8Q7CMIJkcX77G9Z31hFsuG7rKdXPtK5OeWqsZu6e0mA7rCC--9T4-pjyD0BazIy9HLPtJWQD88IlSTnxHw1Rt01JVtuh9VKYbJTwyIH7-6lmbIFaiy5BueheS3cniTxgBeetr8tahCc1tQlZ0fvoRqV5TpYIfN5s8sbEiIDq38skLygzTuxvHbT9hR0d8u4RsHstlW60Dm-wZqnHa2zmem9n1v63xE_RgZH0kC9GtGYOyfYCIeM-S-OKJmrl35HmPVkULl5X4ZhrszhQ6voHu8LrNZ6RRclWUMjdhRJ5fwFUQ-FZkHEfhWGiHVU_nC3-RgVU56cGelLjrczX6edR49X-fRRdX0PZrw6Kk36HHDEPq5CEKvRmiHYwgTkzB1NAH-zkD0TKWPspjv9BH-dkP3EIWO6X_Pa9TBAKUPZ2im_Cv9HG8lb_9uPf8837y-i-aX0KTR6wA0PnnvI_sZ1iHlkHljJz4-uHbRA2-6vB0PRlfgvIvwvsO7Le-tvAP1ntU7eAldvyTvsJX-IImJ3NAlMbGb6hR-IMN3Xt0O9v4X&img=q1YqSszVS84sSlayqlZKTs3JKVayUko1MEozNzEzME5LNbAwMDMxQAWGSrW1AA)

1. Click **Live**.
2. Click the `reset` pin twice, on and off. The playground starts with
   every input low, but the flip-flops are undefined until a reset.
3. Open **Clock**. It offers the `clock` pin. Choose a frequency and
   press **Start**.
4. Watch `out`. One count takes 20 clock cycles, so at 20 Hz the display
   moves once a second. `carry_flag` lights when the count turns around
   at 255, and `zero_flag` when it turns again at 0.

To load another program, open the console at the bottom of the page and
paste the whole of a script from `programs/`. Each line runs in turn.
Then start the clock again.

The link carries the source and the RAM's kept image. The `reset` pin
restarts the computer and leaves the RAM alone. The console's `reset`
command rebuilds the circuit: it puts the kept image back, so the count
program returns even after a pasted script replaced it. A RAM with no
kept image would come back empty.

To make a fresh link after an edit, press **Share**. The link has room
for 8192 characters, and this project uses about 7600 of them.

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
