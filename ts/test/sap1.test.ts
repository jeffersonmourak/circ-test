// Ben Eater's 8-bit breadboard computer (circuits/sap1): one test per
// module, then the whole machine running a program. See
// circuits/sap1/README.md for the design.
import { test, expect } from "bun:test";
import { readFileSync } from "node:fs";
import { load, type Dut } from "../src/index.ts";

const circuit = (name: string) => new URL(`../../circuits/sap1/${name}.circ`, import.meta.url).pathname;

/** Load a module, run the scenario, always close the session. */
async function withDut(name: string, scenario: (dut: Dut) => Promise<void>): Promise<void> {
  const dut = await load(circuit(name));
  try {
    await scenario(dut);
  } finally {
    await dut.close();
  }
}

async function drive(dut: Dut, pins: Record<string, number>): Promise<void> {
  for (const [name, value] of Object.entries(pins)) await dut.set(name, value);
}

/** One low-high-low pulse on a pin. */
async function pulse(dut: Dut, pin: string): Promise<void> {
  await dut.set(pin, 1);
  await dut.set(pin, 0);
}

const int = async (dut: Dut, pin: string) => Number(await dut.getInt(pin));

test("sap1 d_latch: follows d while enabled, holds while not, clears", async () => {
  await withDut("d_latch", async (dut) => {
    await drive(dut, { clr: 0, d: 1, en: 1 });
    expect(await int(dut, "q")).toBe(1);
    await dut.set("en", 0);
    await dut.set("d", 0);
    expect(await int(dut, "q")).toBe(1);
    await dut.set("en", 1);
    expect(await int(dut, "q")).toBe(0);
    await drive(dut, { en: 0, d: 1 });
    expect(await int(dut, "q")).toBe(0);
    await drive(dut, { en: 1, clr: 1 });
    expect(await int(dut, "q")).toBe(0);
  });
});

test("sap1 d_flip_flop: takes d only on the rising clock edge", async () => {
  await withDut("d_flip_flop", async (dut) => {
    await drive(dut, { clk: 0, d: 0, clr: 1 });
    await dut.set("clr", 0);
    expect(await int(dut, "q")).toBe(0);
    await dut.set("d", 1);
    expect(await int(dut, "q")).toBe(0);
    await dut.set("clk", 1);
    expect(await int(dut, "q")).toBe(1);
    // Neither level of the clock lets a later d through.
    await dut.set("d", 0);
    expect(await int(dut, "q")).toBe(1);
    await dut.set("clk", 0);
    expect(await int(dut, "q")).toBe(1);
    await dut.set("clk", 1);
    expect(await int(dut, "q")).toBe(0);
  });
});

test("sap1 d_flip_flop: clr works without a clock", async () => {
  await withDut("d_flip_flop", async (dut) => {
    await drive(dut, { clk: 0, d: 1, clr: 0 });
    await dut.set("clk", 1);
    expect(await int(dut, "q")).toBe(1);
    await dut.set("clr", 1);
    expect(await int(dut, "q")).toBe(0);
  });
});

test("sap1 register: loads, holds, and drives the bus only when enabled", async () => {
  await withDut("register", async (dut) => {
    await drive(dut, { clk: 0, load: 0, enable: 0, d: 0, clr: 1 });
    await dut.set("clr", 0);
    expect(await int(dut, "q")).toBe(0);
    for (const value of [0xa5, 0x5a, 0xff, 0x00, 0x01, 0x80]) {
      await drive(dut, { d: value, load: 1 });
      await pulse(dut, "clk");
      expect(await int(dut, "q")).toBe(value);
      // A clock with load low keeps the value, whatever is on the bus.
      await drive(dut, { load: 0, d: value ^ 0xff });
      await pulse(dut, "clk");
      expect(await int(dut, "q")).toBe(value);
      expect(await int(dut, "bus")).toBe(0);
      await dut.set("enable", 1);
      expect(await int(dut, "bus")).toBe(value);
      await dut.set("enable", 0);
    }
    await dut.set("clr", 1);
    expect(await int(dut, "q")).toBe(0);
  });
});

test("sap1 full_adder: exhaustive", async () => {
  await withDut("full_adder", async (dut) => {
    for (let n = 0; n < 8; n++) {
      const [a, b, cin] = [n & 1, (n >> 1) & 1, n >> 2];
      const r = await dut.eval({ a, b, cin }, ["sum", "cout"]);
      expect(Number(r.sum.value)).toBe((a + b + cin) & 1);
      expect(Number(r.cout.value)).toBe((a + b + cin) >> 1);
    }
  });
});

test("sap1 alu: adds, subtracts, carries, detects zero, and drives the bus only when enabled", async () => {
  await withDut("alu", async (dut) => {
    const values = [0, 1, 2, 14, 28, 0x55, 0x7f, 0x80, 0xaa, 0xfe, 0xff];
    await dut.set("enable", 0);
    for (const a of values) {
      for (const b of values) {
        const add = await dut.eval({ a, b, subtract: 0 }, ["sum", "carry", "zero", "bus"]);
        expect(Number(add.sum.value)).toBe((a + b) & 0xff);
        expect(Number(add.zero.value)).toBe(((a + b) & 0xff) === 0 ? 1 : 0);
        expect(Number(add.carry.value)).toBe((a + b) >> 8);
        expect(Number(add.bus.value)).toBe(0);
        const sub = await dut.eval({ subtract: 1 }, ["sum", "carry", "zero"]);
        expect(Number(sub.zero.value)).toBe(a === b ? 1 : 0);
        expect(Number(sub.sum.value)).toBe((a - b) & 0xff);
        // Subtracting adds the complement, so carry means "no borrow".
        expect(Number(sub.carry.value)).toBe(a >= b ? 1 : 0);
      }
    }
    const out = await dut.eval({ a: 28, b: 14, subtract: 0, enable: 1 }, ["bus"]);
    expect(Number(out.bus.value)).toBe(42);
  });
});

test("sap1 clock: selects astable or step, and stops on hlt", async () => {
  await withDut("clock", async (dut) => {
    for (let n = 0; n < 16; n++) {
      const [astable, step, manual, hlt] = [n & 1, (n >> 1) & 1, (n >> 2) & 1, n >> 3];
      const r = await dut.eval({ astable, step, manual, hlt }, ["clk", "clk_n"]);
      const clk = hlt ? 0 : manual ? step : astable;
      expect(Number(r.clk.value)).toBe(clk);
      expect(Number(r.clk_n.value)).toBe(1 - clk);
    }
  });
});

test("sap1 memory_address_register: loads from the bus, yields to the switches in program mode", async () => {
  await withDut("memory_address_register", async (dut) => {
    await drive(dut, { clk: 0, load: 0, d: 0, prog: 0, switches: 0, clr: 1 });
    await dut.set("clr", 0);
    expect(await int(dut, "addr")).toBe(0);
    for (let address = 0; address < 16; address++) {
      await drive(dut, { d: address, load: 1 });
      await pulse(dut, "clk");
      await drive(dut, { load: 0, d: address ^ 0xf });
      await pulse(dut, "clk");
      expect(await int(dut, "addr")).toBe(address);
      await drive(dut, { switches: 15 - address, prog: 1 });
      expect(await int(dut, "addr")).toBe(15 - address);
      await dut.set("prog", 0);
      expect(await int(dut, "addr")).toBe(address);
    }
    await dut.set("clr", 1);
    expect(await int(dut, "addr")).toBe(0);
  });
});

test("sap1 ram: program mode stores the switches, run mode stores the bus", async () => {
  await withDut("ram", async (dut) => {
    await drive(dut, { clk: 0, button: 0, write: 0, enable: 0, prog: 0, addr: 0, d: 0, switches: 0 });
    // A cell nobody has written is undefined, as on a real chip.
    expect(await dut.isUndefined("data")).toBe(true);

    // Program mode: every address from the switches and the button.
    await dut.set("prog", 1);
    for (let address = 0; address < 16; address++) {
      await drive(dut, { addr: address, switches: address * 17 });
      await pulse(dut, "button");
    }
    // The clock does not write in program mode.
    await drive(dut, { addr: 3, d: 0xee, write: 1 });
    await pulse(dut, "clk");
    await drive(dut, { write: 0, prog: 0 });
    for (let address = 0; address < 16; address++) {
      await dut.set("addr", address);
      expect(await int(dut, "data")).toBe(address * 17);
      expect(await int(dut, "bus")).toBe(0);
    }

    // Run mode: the bus on a clock edge, only while write is high.
    await drive(dut, { addr: 9, d: 0x42 });
    await pulse(dut, "clk");
    expect(await int(dut, "data")).toBe(9 * 17);
    await dut.set("write", 1);
    await pulse(dut, "clk");
    expect(await int(dut, "data")).toBe(0x42);
    // The button does not write in run mode.
    await drive(dut, { write: 0, switches: 0x11 });
    await pulse(dut, "button");
    expect(await int(dut, "data")).toBe(0x42);

    await dut.set("enable", 1);
    expect(await int(dut, "bus")).toBe(0x42);
  });
});

test("sap1 program_counter: counts, wraps, holds, jumps", async () => {
  await withDut("program_counter", async (dut) => {
    await drive(dut, { clk: 0, count: 0, load: 0, enable: 0, d: 0, clr: 1 });
    await dut.set("clr", 0);
    await dut.set("count", 1);
    for (let n = 0; n < 18; n++) {
      expect(await int(dut, "q")).toBe(n % 16);
      await pulse(dut, "clk");
    }
    expect(await int(dut, "q")).toBe(2);
    // Without count the clock changes nothing.
    await dut.set("count", 0);
    await pulse(dut, "clk");
    expect(await int(dut, "q")).toBe(2);
    // A jump loads the bus.
    await drive(dut, { d: 12, load: 1 });
    await pulse(dut, "clk");
    await dut.set("load", 0);
    expect(await int(dut, "q")).toBe(12);
    expect(await int(dut, "bus")).toBe(0);
    await dut.set("enable", 1);
    expect(await int(dut, "bus")).toBe(12);
    await dut.set("clr", 1);
    expect(await int(dut, "q")).toBe(0);
  });
});

test("sap1 instruction_register: opcode to the control logic, operand to the bus", async () => {
  await withDut("instruction_register", async (dut) => {
    await drive(dut, { clk: 0, load: 0, enable: 0, d: 0, clr: 1 });
    await dut.set("clr", 0);
    for (const instruction of [0x1e, 0x2f, 0xe0, 0xf0, 0x4a]) {
      await drive(dut, { d: instruction, load: 1 });
      await pulse(dut, "clk");
      await drive(dut, { load: 0, d: 0 });
      expect(await int(dut, "q")).toBe(instruction);
      expect(await int(dut, "opcode")).toBe(instruction >> 4);
      expect(await int(dut, "bus")).toBe(0);
      await dut.set("enable", 1);
      expect(await int(dut, "bus")).toBe(instruction & 0xf);
      await dut.set("enable", 0);
    }
  });
});

test("sap1 output_register: loads only when told to", async () => {
  await withDut("output_register", async (dut) => {
    await drive(dut, { clk: 0, load: 0, d: 0, clr: 1 });
    await dut.set("clr", 0);
    await drive(dut, { d: 42, load: 1 });
    await pulse(dut, "clk");
    expect(await int(dut, "q")).toBe(42);
    await drive(dut, { d: 7, load: 0 });
    await pulse(dut, "clk");
    expect(await int(dut, "q")).toBe(42);
    await dut.set("clr", 1);
    expect(await int(dut, "q")).toBe(0);
  });
});

test("sap1 flags_register: takes the flags only while load is high", async () => {
  await withDut("flags_register", async (dut) => {
    await drive(dut, { clk: 0, carry: 0, zero: 0, load: 0, clr: 1 });
    await dut.set("clr", 0);
    expect([await int(dut, "cf"), await int(dut, "zf")]).toEqual([0, 0]);
    // Without load a clock edge changes nothing.
    await drive(dut, { carry: 1, zero: 1 });
    await pulse(dut, "clk");
    expect([await int(dut, "cf"), await int(dut, "zf")]).toEqual([0, 0]);
    await drive(dut, { zero: 0, load: 1 });
    await pulse(dut, "clk");
    expect([await int(dut, "cf"), await int(dut, "zf")]).toEqual([1, 0]);
    // The flags outlive the sum that set them.
    await drive(dut, { carry: 0, zero: 1, load: 0 });
    await pulse(dut, "clk");
    expect([await int(dut, "cf"), await int(dut, "zf")]).toEqual([1, 0]);
    await dut.set("load", 1);
    await pulse(dut, "clk");
    expect([await int(dut, "cf"), await int(dut, "zf")]).toEqual([0, 1]);
    await dut.set("clr", 1);
    expect([await int(dut, "cf"), await int(dut, "zf")]).toEqual([0, 0]);
  });
});

// The control word, most significant bit first, as on the breadboard.
const SIGNALS = ["hlt", "mi", "ri", "ro", "io", "ii", "ai", "ao", "eo", "su", "bi", "oi", "ce", "co", "j", "fi"];
const FETCH = ["co mi", "ro ii ce"];
// Steps T2, T3, T4 of each instruction, given the two flags.
const microcode = (cf: number, zf: number): Record<number, [string, string, string]> => ({
  0b0000: ["", "", ""], // NOP
  0b0001: ["io mi", "ro ai", ""], // LDA
  0b0010: ["io mi", "ro bi", "eo ai fi"], // ADD
  0b0011: ["io mi", "ro bi", "eo ai su fi"], // SUB
  0b0100: ["io mi", "ao ri", ""], // STA
  0b0101: ["io ai", "", ""], // LDI
  0b0110: ["io j", "", ""], // JMP
  0b0111: [cf ? "io j" : "", "", ""], // JC
  0b1000: [zf ? "io j" : "", "", ""], // JZ
  0b1110: ["ao oi", "", ""], // OUT
  0b1111: ["hlt", "", ""], // HLT
});

test("sap1 control: every opcode produces its microcode, step by step, under every flag", async () => {
  await withDut("control", async (dut) => {
    for (let run = 0; run < 64; run++) {
      const opcode = run & 15, cf = (run >> 4) & 1, zf = run >> 5;
      // Opcodes with no instruction behave as NOP.
      const steps = [...FETCH, ...(microcode(cf, zf)[opcode] ?? ["", "", ""])];
      await drive(dut, { clk: 0, opcode, cf, zf, clr: 1 });
      await dut.set("clr", 0);
      // Six steps: the sixth shows the counter back at T0.
      for (let t = 0; t < 6; t++) {
        expect(await int(dut, "step")).toBe(t % 5);
        const expected = new Set(steps[t % 5].split(" ").filter(Boolean));
        for (const signal of SIGNALS) {
          expect(`${opcode}/cf${cf}/zf${zf}/T${t % 5}/${signal}=${await int(dut, signal)}`).toBe(
            `${opcode}/cf${cf}/zf${zf}/T${t % 5}/${signal}=${expected.has(signal) ? 1 : 0}`,
          );
        }
        await pulse(dut, "clk");
      }
    }
  });
});

// ---- The whole computer ----

const LDA = 0x10, ADD = 0x20, SUB = 0x30, STA = 0x40, LDI = 0x50, JMP = 0x60, JC = 0x70, JZ = 0x80, OUT = 0xe0, HLT = 0xf0;

/** Power on, hold reset, and key the program in through the DIP switches. */
async function program(dut: Dut, memory: Record<number, number>): Promise<void> {
  await drive(dut, { clock: 0, step: 0, manual: 0, write: 0, prog: 0, address_switches: 0, data_switches: 0, reset: 1 });
  await dut.set("prog", 1);
  for (const [address, byte] of Object.entries(memory)) {
    await drive(dut, { address_switches: Number(address), data_switches: byte });
    await pulse(dut, "write");
  }
  await dut.set("prog", 0);
  await dut.set("reset", 0);
}

/**
 * Run a script from circuits/sap1/programs, the files a reader pipes into
 * `--sim` or pastes into the playground's console.
 */
async function runScript(dut: Dut, name: string): Promise<void> {
  const text = readFileSync(new URL(`../../circuits/sap1/programs/${name}.sim`, import.meta.url), "utf8");
  for (const line of text.split("\n")) {
    if (line.trim() === "" || line.startsWith("#")) continue;
    const [verb, pin, value] = line.split(" ");
    if (verb !== "set") throw new Error(`${name}.sim: only set lines are expected, got '${line}'`);
    await dut.set(pin, Number(value));
  }
}

/** Clock for a number of cycles and return each new value of the display. */
async function watchOut(dut: Dut, cycles: number): Promise<number[]> {
  const shown = [await int(dut, "out")];
  for (let n = 0; n < cycles; n++) {
    await pulse(dut, "clock");
    const out = await int(dut, "out");
    if (shown[shown.length - 1] !== out) shown.push(out);
  }
  return shown;
}

/** Clock until the computer halts. Returns the number of clock cycles. */
async function runUntilHalt(dut: Dut, limit = 500): Promise<number> {
  for (let cycles = 0; cycles < limit; cycles++) {
    if ((await dut.getInt("control_word")) >> 15n) return cycles;
    await dut.set("clock", 1);
    await dut.set("clock", 0);
  }
  throw new Error(`no HLT within ${limit} clock cycles`);
}

test("sap1 computer: adds 28 and 14 and shows 42", async () => {
  await withDut("computer", async (dut) => {
    await program(dut, {
      0: LDA | 14,
      1: ADD | 15,
      2: OUT,
      3: HLT,
      14: 28,
      15: 14,
    });
    expect(await int(dut, "out")).toBe(0);
    await runUntilHalt(dut);
    expect(await int(dut, "out")).toBe(42);
    expect(await int(dut, "a_leds")).toBe(42);
    expect(await int(dut, "b_leds")).toBe(14);
    // Halted for good: more clock edges change nothing.
    const pc = await int(dut, "pc_leds");
    for (let n = 0; n < 4; n++) await pulse(dut, "clock");
    expect(await int(dut, "pc_leds")).toBe(pc);
    expect(await int(dut, "clk_led")).toBe(0);
  });
});

test("sap1 computer: single-steps with the manual clock", async () => {
  await withDut("computer", async (dut) => {
    await program(dut, { 0: LDI | 7, 1: OUT, 2: HLT });
    await dut.set("manual", 1);
    // The free-running clock is ignored in manual mode.
    for (let n = 0; n < 12; n++) await pulse(dut, "clock");
    expect(await int(dut, "pc_leds")).toBe(0);
    expect(await int(dut, "step_leds")).toBe(0);
    // Two instructions of five steps each.
    for (let n = 0; n < 10; n++) await pulse(dut, "step");
    expect(await int(dut, "out")).toBe(7);
    expect(await int(dut, "pc_leds")).toBe(2);
  });
});

test("sap1 computer: LDI, STA, SUB and JMP (count down from 3)", async () => {
  await withDut("computer", async (dut) => {
    // 0: LDI 3    a = 3
    // 1: STA 15   counter = a
    // 2: OUT      show the counter
    // 3: SUB 14   a = a - 1
    // 4: STA 15
    // 5: OUT
    // 6: SUB 14
    // 7: JMP 9    skip the HLT at 8
    // 8: HLT
    // 9: OUT
    // 10: HLT
    await program(dut, {
      0: LDI | 3,
      1: STA | 15,
      2: OUT,
      3: SUB | 14,
      4: STA | 15,
      5: OUT,
      6: SUB | 14,
      7: JMP | 9,
      8: HLT,
      9: OUT,
      10: HLT,
      14: 1,
    });
    const shown: number[] = [];
    for (let cycles = 0; cycles < 500; cycles++) {
      if ((await dut.getInt("control_word")) >> 15n) break;
      await pulse(dut, "clock");
      const out = await int(dut, "out");
      if (shown[shown.length - 1] !== out) shown.push(out);
    }
    expect(shown).toEqual([0, 3, 2, 1]);
    expect(await int(dut, "pc_leds")).toBe(11);
    // STA wrote the counter back to RAM: address 15 holds the 2 from step 4.
    await drive(dut, { prog: 1, address_switches: 15 });
    expect(await int(dut, "ram_leds")).toBe(2);
  });
});

test("sap1 computer: ADD and SUB set the flags, and only they do", async () => {
  await withDut("computer", async (dut) => {
    // 0: LDI 15   a = 15
    // 1: ADD 14   a = 15 + 241 = 256: carry and zero
    // 2: LDI 1    the flags stay
    // 3: SUB 13   a = 1 - 2: a borrow, so no carry, and not zero
    // 4: HLT
    await program(dut, { 0: LDI | 15, 1: ADD | 14, 2: LDI | 1, 3: SUB | 13, 4: HLT, 13: 2, 14: 241 });
    const flags = async () => [await int(dut, "carry_flag"), await int(dut, "zero_flag")];
    expect(await flags()).toEqual([0, 0]);
    for (let n = 0; n < 5; n++) await pulse(dut, "clock");
    expect(await flags()).toEqual([0, 0]);
    for (let n = 0; n < 5; n++) await pulse(dut, "clock");
    expect(await int(dut, "a_leds")).toBe(0);
    expect(await flags()).toEqual([1, 1]);
    for (let n = 0; n < 5; n++) await pulse(dut, "clock");
    expect(await int(dut, "a_leds")).toBe(1);
    expect(await flags()).toEqual([1, 1]);
    for (let n = 0; n < 5; n++) await pulse(dut, "clock");
    expect(await int(dut, "a_leds")).toBe(255);
    expect(await flags()).toEqual([0, 0]);
    // The reset button clears them with everything else.
    await pulse(dut, "reset");
    expect(await flags()).toEqual([0, 0]);
  });
});

test("sap1 computer: JC and JZ jump only while their flag is set", async () => {
  await withDut("computer", async (dut) => {
    // 0: LDI 1
    // 1: ADD 15   a = 1 + 255 = 0: carry and zero
    // 2: JC 4     taken
    // 3: HLT
    // 4: JZ 6     taken
    // 5: HLT
    // 6: ADD 14   a = 0 + 1: neither flag
    // 7: JC 3     not taken
    // 8: JZ 3     not taken
    // 9: OUT
    // 10: HLT
    await program(dut, {
      0: LDI | 1, 1: ADD | 15, 2: JC | 4, 3: HLT, 4: JZ | 6, 5: HLT,
      6: ADD | 14, 7: JC | 3, 8: JZ | 3, 9: OUT, 10: HLT, 14: 1, 15: 255,
    });
    await runUntilHalt(dut);
    expect(await int(dut, "pc_leds")).toBe(11);
    expect(await int(dut, "out")).toBe(1);
  });
});

test("sap1 programs/add.sim: shows 42 and halts", async () => {
  await withDut("computer", async (dut) => {
    await runScript(dut, "add");
    expect(await runUntilHalt(dut)).toBe(17);
    expect(await int(dut, "out")).toBe(42);
  });
});

test("sap1 programs/multiply.sim: a loop that JC ends, 7 times 6", async () => {
  await withDut("computer", async (dut) => {
    await runScript(dut, "multiply");
    await runUntilHalt(dut, 1000);
    expect(await int(dut, "out")).toBe(42);
  });
});

test("sap1 programs/count.sim: counts up to 255 on JC and back down to 0 on JZ", async () => {
  await withDut("computer", async (dut) => {
    await runScript(dut, "count");
    // Up takes 256 passes of four instructions, down 256 of four; then up again.
    const shown = await watchOut(dut, (256 + 256 + 4) * 4 * 5);
    const up = Array.from({ length: 256 }, (_, n) => n);
    const down = Array.from({ length: 255 }, (_, n) => 254 - n);
    expect(shown.slice(0, 514)).toEqual([...up, ...down, 1, 2, 3]);
  });
}, 60_000);

test("sap1 programs/fibonacci.sim: the sequence to 233, then again", async () => {
  await withDut("computer", async (dut) => {
    await runScript(dut, "fibonacci");
    const shown = await watchOut(dut, 16 * 10 * 5);
    // The display holds one value for both 1s.
    const once = [0, 1, 2, 3, 5, 8, 13, 21, 34, 55, 89, 144, 233];
    expect(shown.slice(0, 16)).toEqual([...once, 0, 1, 2]);
  });
});
