# The SAP-1: Ben Eater's 8-bit breadboard computer

This directory holds the computer from Ben Eater's video series, written
in circ. Each file is one module from the videos. The top file,
`computer.circ`, connects them through the bus.

The machine is the one in the videos: an 8-bit bus, 16 bytes of RAM, a
4-bit program counter, and five microcode steps per instruction. It has
no flags register, so it has no conditional jumps.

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
`sum` always shows the result. `carry` is the carry out of the top bit.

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
keeps this table in two EEPROMs. The file writes it out as gates,
because a circ `rom` takes its contents from the host and a link to the
playground could not carry them.

| Step | Fetch      |
| ---- | ---------- |
| T0   | `CO MI`    |
| T1   | `RO II CE` |

| Instruction | T2      | T3      | T4         |
| ----------- | ------- | ------- | ---------- |
| `LDA`       | `IO MI` | `RO AI` |            |
| `ADD`       | `IO MI` | `RO BI` | `EO AI`    |
| `SUB`       | `IO MI` | `RO BI` | `EO AI SU` |
| `STA`       | `IO MI` | `AO RI` |            |
| `LDI`       | `IO AI` |         |            |
| `JMP`       | `IO J`  |         |            |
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
`ir_leds`, `a_leds`, `b_leds`, `sum_leds`, `carry`, `step_leds`,
`clk_led`, and `out` for the display. `control_word` holds the fifteen
control signals in the order of the breadboard's LEDs, `HLT` on the
left: `HLT MI RI RO IO II AI AO EO SU BI OI CE CO J`.

A circ circuit powers up with every signal undefined, so press `reset`
before anything else. The RAM is undefined until you write it, as it is
on the breadboard.

## A program

This program adds 28 and 14 and shows 42.

| Address | Byte   | Meaning  |
| ------- | ------ | -------- |
| 0       | `0x1e` | `LDA 14` |
| 1       | `0x2f` | `ADD 15` |
| 2       | `0xe0` | `OUT`    |
| 3       | `0xf0` | `HLT`    |
| 14      | `0x1c` | 28       |
| 15      | `0x0e` | 14       |

You key it in the way the videos do: hold `reset`, switch to program
mode, and for each byte set the address switches, set the data switches,
and press `write`. In the simulator's protocol that is:

```
set reset 1
set prog 1
set address_switches 0
set data_switches 0x1e
set write 1
set write 0
set address_switches 1
set data_switches 0x2f
set write 1
set write 0
set address_switches 2
set data_switches 0xe0
set write 1
set write 0
set address_switches 3
set data_switches 0xf0
set write 1
set write 0
set address_switches 14
set data_switches 28
set write 1
set write 0
set address_switches 15
set data_switches 14
set write 1
set write 0
set prog 0
set reset 0
```

## Running it locally

The tests need `circ-compile` on your `PATH`, or `CIRC_COMPILE_BIN`
pointing at it. From the repository root:

```sh
cd ts && bun test     # TypeScript: ts/test/sap1.test.ts
zig build test        # Zig: zig/src/sap1_test.zig
```

Each binding has one test per module and three for the whole computer.
The first of the three keys in the program above and checks that the
display shows 42.

To drive the computer by hand, start a session and type the commands
above, one to a line:

```sh
circ-compile circuits/sap1/computer.circ --sim
```

First send `set clock 0`, `set step 0`, `set manual 0`, `set write 0`,
`set address_switches 0` and `set data_switches 0`, because the session
starts with every input undefined. After the program is in, each
`set clock 1` and `set clock 0` is one clock cycle. The program halts
after 17 cycles. `get out` then answers `ok 0x2a 0xff`: the value 42,
every bit defined.

## Running it in the playground

This link opens the whole computer in the playground as a project of
your own:

[Open the SAP-1 in the playground](https://circ-lang.org/playground/#src=7TvbbttIsu_-ioYfztgYWbEuvhwv8uAkXowHyThwHOwCg6zQFGmJMUXKJBXHO5t_37o2uylKdrKDfTlngImpZlV1dXVVdVV18cULE08yW0_n_WlaTndevDBvDP0-MzY3H675h9mrHwozLYuqOpgWq2WWxOa3q2szs3VS7Zsomad5jAhJbqMs6SOdv83TLIEBk1Zmns7m5t7cFllWPFQm_ot58N7CGLycF1lcEeY0KwG0nCYVDONLWwPtR1OniwQ4mSemTKqkNtGqrot8v7-T5stVbeIe0Osh9s6OBXYAZM-al4Aa0194H8GfBDCKVc0_8qLeS3N4ACwa3t8pSsP0A2QHGHvYASmksIPs3wCDD2mZwEhRwRqQYU90aT4D2ZqFhTH49xFJw4Q21kGkESfTzJYgZXtbJ6VJ6_4OkbzPmYv7fIKyZ45zYPmefhOrxHzD133uQeUNWAjkkduBf1Ge9zKV9wo5m9xm6RL-KZaeyuDYAY6dwZbV9k6W_cVmq8QUtyY2RU4jZVqBAEwSz2h8mt3Rlt-AeoniAWpkp3emLujvGaEtbEVyqEyxBKVh7QFkVR_YJiSDoFVmvyTdkKiGoC2LZVHWqvdm1zeA3Z1GmQBJtElBmYu9mJUpyUMFuhNlQPUVdVBE4onwmET_XtB1Dqc_oewJr39Pgi-TWUq4KvXTgyit3TAbxnnPvOqZNK_qcjWtUxA6WoIQVdBqn2R-xTsSoe5FhS1jEDVsw8n47YfBycjs3RarstnYyiR2Ou-BZtdz0NSssCRxNvh9msYS7nB8ZOoyPahqUBuw0dtbYK7IYTtptlXl7YBTJdyFUK90J34__WRi2RSctCdT-vsjRqecI5hAnTG_NEJOCBfRLEpUNa0rZAzpgHkmqqt58rVGI57e9TwyqG4g9wazeMhVwnZm05xNFflG-FPeyT-Y9-f--w3tldaOblFoEDk2RBA3vkQmfN-2DnGXJEs297oAf9JYPNF1Hm-x-grQBIg0GzDEZyhdFEqF-QEk8Rj-ToJSHpKqIyC-__3wE21Wh7q38AYh3uC5eMMQb_hcvFGIN3ou3jjEGz8X7yjEO3ou3nGId_xcvJMQ72QjnloQKwm77Z6x2YN9rMwXcNlgSuxg3l68qXpk7fjrNgFosezztx_3G9VnSqL7qBLo8nCL5e9Q_o7k71j-HsnfY_l70r8HW2DzQrrqGJ027wfmD87nzMRlCieAeBsw5uzRhRvoE9xJYNDPmLmtwIvT6aFeq2eqArxZnFYIHzc-lihX5p8JHOdOCDjJ1TUdeIu-2h1BdhreH-q_fuxvIA2YWqISnM6d0berLJvYOPYOiwEdFvjC0IszU60WGN-YfwBX_wBRYOgEBGAM2P4fE-2bf5m9PXq_D78BgI-Nv-KxAEc3LLfCg_kO_aVI_3SkwZiFxfYQaWfnK_gXG3E0xSKI9mkQOJgAV_wm8iIpmAqd0tSW5WMQhTn8Bti9ahEIYxmYShSH5xTHxy9x2XKI44xOjGAFTn6g3WdqENUcg1hrfsYl4uLMAUzLKlatorq007oJN7aftCAy3hCwKh07PTZ_h-B6Ok-XqFW2Rhpp_iWBMzPCyNjNAgd8r3X0dp60jUKY3ZZy-Ocsilf2T2dQtduRKO2nCsS1gARgkeT1mSz9JQljDwNZ0JWfzaBPBvl3tAp0SAAixoJUnIjorI2LFZAHcUqgjDsAi5VFwGGbVDU6gj6pDFLTgyoSe2pY_TOevjUn3SMrBc4p2uTJEf49ZMWj8w05eWxOO9E1JrnfwhsI3iDAGzg8JN2f0owh4lAQhwHi0EccdCKOBHEUII58xGEn4lgQxwHi2EccdSIeCeJRgHjkI447EY8F8ThAPPYRjzoRTwTxJEA88RGPBdHtMKRKq0xs_w8SO_iHHstRn4buaeSexu7pyD0du6cTfAr8tHM_PGHofcjLKYsnyuLaOdKg_tfOEYp9nQt8jb_MoohXGFcv0-kdRM1J_ZAk7N5uyyQ5KFd5jgkeobojcmHzlc3I-OtkKYk7ey44HsHLPcyFCDqXFR61c5vV1UbvOYe5zNHREdUEygqOLDi4aXWLIi_0OUr5ib258HL-25sXWrog74pzRuiK6AA350Q3xfPdZsWMYgHEmwNZpLPM8AzAEZ77jLKBYjZjL0YTcqyEkLOyWOUxeE2W3tLmCckhLmj2tOLUaQm7i7UCFI87QnUZONgTGfbMPKu5vmFXdcE679brJ6QMv--yAYOJd6YxCVKMGig8bhNIcSC7JYpAutE0RmwIwR4TFCN0FFOAxdb5CwGnGMAqd-qFZwQfaxBjscIgY3IQwEFWFhmcALMUg7TsFg6Z6eMUhBslcAYmepy4rJaynz7mTY5qa86GmYnUURTQ8bRIFkX5iF4Fd2SylnS_o_dG3rvJz7h8RZyPKdRSCBy5Pn8HzBVgL7bepNIaQ0EC6x_pg6MTVtI5jDE1oYx0CuBe4-83l-9NBWkqVVA4GAkMCjQalrwsi1lpF2jGyXcm4uN2Iu4ScB5E0g2osiLOdszZ8HhrNixZ75iz3nGT9Y6bnHbcnfWGEFuz3nGQ9Y6fkfWO_29mvbr278jlvoXpGGjvGekFF1-qJEumNWux6keP32NVhSu7YnBudnytaoPPjOD_26gNWLqAElagE7dlsZjorKwcjoVoM4Yy1KlOOJ_TJl6dKlQwXYMR0Ax8JM6Ipi15ChFzbglM1rkg8CZnZnBsokc4wTjSVmcDxg7Gj3PwsdvtrMgFXebIPfkBPMBoZZWXNKO3JZdMpVr2Jw9lWidBZnMZepQWpdjW1vdJcsYzGQ4CKLWp5PyLt2dLg9P_5aSo51wji6kA549pkbBCfhy52ZIZmV-SUhxkkmXgmLFeDwL-iet5KO_Gl6EA16uRtIygHOk5wp6uz6E1DjE0kOopC_EKDUixqbEg2ulWy9j0b1NeBB04bSwmrB0-x2I6MDCY9LwzzuBsBDVikuaawm0zEtwltg-6IFnlDZtEisQ_YekTMRE7PNErD4gUOSgkaASqy-goKJA3jLzwQbhBXSed-f20Z9DYQTk4di97JuYomlfJNB8S5UiY1VuCOzfOcXbgDFDPgIqUJXC6_oa8wL38r6UFYmYTyFRyPzZ6L55Axs86oiGuG3Fl3bul4Gs_REPIioIhKcJL_Z1K77Dez6vFct-7YUJnhYQSGz8ZWR0PlLXn1Ey-Oygi2r1tlxRSXv1ZQcHFzi0IGKTCAS4VgrjSkeZTri_cH3qFLcTjIJzSxo0QQoErDfcD7z2hNbE8_d4OJrS4-HA_bAENWrS2gwktrkfcj1pAw6ag625szmizG7-tdzDeOBAsqR6lpev-D8WcmHtsjDlR77bHnDb-YvMp2-QfuHu8ONwF9zR0T7T0b5Jf4cRdQSlO6jkmnuD_41K5Cj_kdXNAui-DAzc4aAaHbnDYDI7c4EgH14JdtSw1DVVr1tzGV467LyZEM374LiCYYIMz9rzoerZ66V0Ed6Wq_kVxlNDF_NdkuqolEsMohcISugqO8LLTStRULKcaYc0KTUGDnJ0iUzblh04CSUleGP_XMbyqWVpwvlyXsTkSxy4ASnYDL72pMARxk10gTJrFWlQ-90Jf8e7uSmc3ENr33Do7EvMki7UpgNzTywCHGkUc8iZ9xhm97ZBCClB2yqmnvv8ORNFxO-afrF7hA7WI960T7Pdxv3_6abPKMdBhvz_-RJrHcOtKdxV2G_j6lq8WEXUDcHqQVlgi695LTCXwehHDX3Nx8f766h1rhdzBkUadHFTJDD0_ldTSGSiYF9ljxU4ua1wzSt9c1uBjvjSXeaJRWOcje-JeAO-usE4TOnF-XHcanUFtB1LkDPhdUDjDIYkzv0O7kDcvpmyrFyzqt6Keo3WjdJu4qUrj5C-ckaFHTLmdYZWDGeeQhSTYRBE36Yb3oq2B6yqomktxHXmFpo7sewkw2VWZV22fQnaMpWIN2NyNkFBDQg9FCWKg0nN6W2MZukpnuc2krFtDYGxwpx9NgYVKKV1DHoovCxMXm7yIdfGiz0NPx0enookJ8otSY0cMNG_APG7GckEOSSsrbkUmgBtAWXk6LQvE5NydQVRQoMvsIzEzgF9oZSBMGABfRjXrHgW0dHcGLtT5XF46rghJGRUm_3czNPo0ck9jBjyE_8xvV-_dr4F5--acQC6vzLtLerq-MueXCjE4NOdv3qxDvOKniwB2YD58fLUdFiAEfACsfLhpT35-Za4vHQSyd6kQbqIBMPXru_c6_isPD3D46uONkrm6dOMD88tbHoe_IrULUhb_UKxqOI0q7v7hhgdqjbw5BBV_jQz2zM0AnmFFl5fm9cX3Zw-8T3zbQk1q9VpV_Mwzh7nNZ0mlHvTWZpm206kD8w9itBCkSfnRY1OBCWvmHb15egcRpC8H8J_54FnEmTnsmUHPDHtmBLlwD3_2-30CpKw9lxitOtQeRBiTEK0aeGMSoVVDF9e8pmxwtexpjKFNgYfSEzmmXguKFzkNyr00KB82-Ua1WnCCU3kAlZe3IAmBANB1IgozDEoIHdTWUTfH4ofbXPbGSHzwHVhNHD7chkW-v-oKpquuYLpqBdPi-UecP0ncrLKphF_eVykOkxq5Atjo9Cx0aKTnpEHkRA_DNlx_jzcJnfAGGzdrO95w43zVVrzR9ysH4Y2fv77Ky49JiH54z4dR2RKmnAJqkOhwyLdUEgLy-yb7KbqHv3q3ZZV3E5jFNmC_cBkm8vtV8saO4tpXlxo2gKNP3mWljeOA8teAcvEfUK5W0Rae_yPKtd3C8xZpFE9RhuDhx-T8JOXPUtb4bjk_SRkeJsWfQrxYJz7P1ogXfwpxrMCA7k2clsReug6DrkwDqj_xAeG3X6qhF62bbmesEqCuKspT0rJJhrGtLLy16QtH-KwTTTz6WkKyHmfpRLcVnhugz4ulA5IZdY00kwMUCi1vc9MOLBonPZz4HNbDQBJKWx3lRO2kHnUsQOhhS16bFmuU7zuDHajHGzZAplVn5U8ru-amVUPzpxUZsiQoaMTelKY47RQSve4aNmtq0H8wz5o-CUJyekIB74ZbO1AgKg-m3jzeadHsQTDXIpXqYBrOdI0zYV8CUpWEXUB5hxrIK4GEAWSgLDwGBuvm1RKvr6v7AWulHDZC0E14iROmHZUr4gCFnRbdshalDmZJZZa0PcvlplkaiaQqkYFDO0e08_amWJAuBNKy_kngC1irnOFZb_8EzYMdB-JSPqzwYVubeH4VMiM7ZH3xuM103MBzSF0kZFsSuiDqbz-aPQiL95k4YySC0WYXkD58BCRtfJTz1uNm3OVMtUVXO3RDNihTfBVIHMlGvh2MNli-kI5SjVlD0ldIuvVxjLf9hW6_JzPMTC4AaxnedWkxZk_uX7TTKFlToNdXHdiebKcq20OH8itmqXgXYPbaiNgpTcd4t0E0Hp-Jf2ban0MxaIuQq9C8gjTxwsLIT5V8ZeTV5VxDEfW4fTh_fzDY72ltJXqUJyqtXF-cv3l30V_E5sFmd3jqlcVqxpl0nGDFglsAqUQ3xw6QwolGGs3o0zfOzm8KHDgzy1VWySeAPXOXgKd0SLA6StX5Krh9iU41I760rykTpqY96XLUxJ2bHnab1sfdJ8t-8t5mK7OrPeNudENDmdnd1mnWwoYZpf_DvWjdwZrdrktZB911SWB2N14dODyp0Ho4XUVfB67Rwa5f8tttIoi_ljDOPZAcPGiPqdY9ghbSo6Ojvvkbbic3KdJVBHdDKrx2RGixgq6K_XZJeUPK4l9RY3uI33fRdNfhSSelxqbbAZWRNMfd4lZ8yd-ol7vjbvoZgnYQRg9aSnxgr3Ts021kx_2jJDUWWZ0uQEra-ErZvFu-a_EUyb30u0c58GiuEZvmTCbZx08ZvYmDRkxmwB_akxxTs0a_1tAQnORadKC9kJldJMQ3Rtg3yi80bOHxRSrDZTBcuuEiGC5kOA2GUzccEEmViA2GrRsOiFglkgTDiQ7rIcbD1UqGo4B2pLSLYLjQYT01eHia6HAw5VSn_OyPfm7F6-yMK962ts9YTqlCJI02fLPTkzYM7CvhnZQ7h8_8y106TItWUcn_-FX2eJPvW9iya2aZaZE-RVl6BrXlxxnhyzWzUh7QkWqnDszel26dhgcxUJwhba207F5pwAI7Im3oCVgK7Hl_p9MVp4E8nCTSNivpM4TuSjn-TV_Z15KOm9N2TmnbU9pnTOloRp00ozbNWR4_TRSPU_xuggJl6jBFUvjgPiDCYLFFOinYsa2dXDLQyWCRPs1OYFZ4e6YH2AWcHzXdoFVy2ySxUDW3JTZorl9t0j23-2hufES3l-42ckGHCX1dIJeZ9NGyUA0-QeS2zJS-NsuLuvkgO-4FnyfKcXl1LQ1YMEWWcf18JmmbGFZwHclLDxtOAF4batw2bnz45qofXgCP1_rtTzRbEiKDkq8yg4_Zq7uKP7fAe9zuS1q9rowmaxeWkd5WljjtZDmdpKX22iynfboFjthcCFDXjMB4a8tEFNOldDgCJr5aaFujbUjBqFzSM9xDGifuAzbFawJ2cFMBOGyTD43YXveI8OVEPhaZOxHo_b2Q6ijo4Pe8rMpB298EVKjBbTcRwPKb9yC4e_8luFfvrTpbv0sBzyAPApaMPtKHSH0SIOl7_6X13tnwVeTzHb7CDz-blyh0zGo7PsLCV_SzfbfhocvxDoMOaHD0SePfCVbHxEbk2HSnpWyfehx1jc6PCZx6XXXHehLoAaBnkh5WemZKYPct-NYlU_0Xz9ZSAfGMbS1wH8VqmwaI898)

The playground starts with every input low, so the switches need no
setting up.

1. Open the console at the bottom of the page and enter the commands of
   the program above, one to a line. Clicking a pin on the canvas does
   the same as its `set` command.
2. Open **Clock**. It offers the `clock` pin. Choose a frequency and
   press **Start**.
3. Watch `out`. At 20 Hz it shows 42 in under a second, and the clock
   LED stops when the computer halts.

To run the program again, enter `set reset 1` and `set reset 0`. The RAM
keeps its contents across a reset of the computer. The console's own
`reset` command is different: it rebuilds the circuit and empties the
RAM.

The link carries the source and nothing else. It cannot carry the RAM
contents, which is why the program goes in through the switches. To
make a fresh link after an edit, press **Share** in the playground.
