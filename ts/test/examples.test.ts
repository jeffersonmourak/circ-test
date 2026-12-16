import { test, expect } from "bun:test";
import { load } from "../src/index.ts";

const AND = new URL("../../circuits/and.circ", import.meta.url).pathname;
const FULL_ADDER = new URL("../../circuits/full_adder.circ", import.meta.url).pathname;

test("and gate: exhaustive a & b", async () => {
  const dut = await load(AND);
  try {
    for (let a = 0; a <= 1; a++) {
      for (let b = 0; b <= 1; b++) {
        await dut.set("a", a);
        await dut.set("b", b);
        await dut.settle();
        expect(await dut.getInt("out")).toBe(BigInt(a & b));
      }
    }
  } finally {
    await dut.close();
  }
});

test("full adder: sum and carry via eval, computed reference", async () => {
  const dut = await load(FULL_ADDER);
  try {
    for (let a = 0; a <= 1; a++) {
      for (let b = 0; b <= 1; b++) {
        for (let cin = 0; cin <= 1; cin++) {
          const r = await dut.eval({ a, b, cin }, ["sum", "cout"]);
          const total = a + b + cin;
          expect(r.sum.value).toBe(BigInt(total & 1));
          expect(r.cout.value).toBe(BigInt(total >> 1));
        }
      }
    }
  } finally {
    await dut.close();
  }
});

test("undefined input propagates to undefined output", async () => {
  const dut = await load(AND);
  try {
    await dut.setUndefined("a");
    await dut.set("b", 1);
    await dut.settle();
    expect(await dut.isUndefined("out")).toBe(true);
  } finally {
    await dut.close();
  }
});

const OSCILLATOR = new URL("../../circuits/oscillator.circ", import.meta.url).pathname;

test("compiled engine: the and gate gives the same answers", async () => {
  const dut = await load(AND, { engine: "compiled" });
  try {
    expect(dut.engine).toBe("compiled");
    expect(dut.strict).toBe(true);
    for (let a = 0; a <= 1; a++) {
      for (let b = 0; b <= 1; b++) {
        await dut.set("a", a);
        await dut.set("b", b);
        expect(await dut.getInt("out")).toBe(BigInt(a & b));
      }
    }
    expect(await dut.faults()).toEqual([]);
  } finally {
    await dut.close();
  }
});

test("compiled engine, strict: an oscillator fails the step and names the loop", async () => {
  const dut = await load(OSCILLATOR, { engine: "compiled" });
  try {
    await dut.set("enable", 0);
    expect(await dut.getInt("out")).toBe(0n);
    await expect(dut.set("enable", 1)).rejects.toThrow(/E_NOSETTLE a loop of 2 gates at 'gate' did not settle; use the event engine/);
    expect(await dut.faults()).toEqual([
      { kind: "nosettle", message: "a loop of 2 gates at 'gate' did not settle; use the event engine" },
    ]);
    await dut.reset();
    expect(await dut.faults()).toEqual([]);
    await dut.set("enable", 0);
    expect(await dut.getInt("out")).toBe(0n);
  } finally {
    await dut.close();
  }
});

test("compiled engine, not strict: an oscillator warns once and reads undefined", async () => {
  const dut = await load(OSCILLATOR, { engine: "compiled", strict: false });
  try {
    expect(dut.strict).toBe(false);
    await dut.set("enable", 0);
    await dut.set("enable", 1);
    expect(await dut.isUndefined("out")).toBe(true);
    await dut.set("enable", 0);
    expect(await dut.getInt("out")).toBe(0n);
    await dut.set("enable", 1);
    expect(await dut.faults()).toEqual([
      { kind: "nosettle", message: "a loop of 2 gates at 'gate' did not settle; use the event engine" },
    ]);
  } finally {
    await dut.close();
  }
});

test("event engine: no faults to list, and strict does not apply", async () => {
  const dut = await load(AND, { engine: "event", strict: false });
  try {
    expect(dut.engine).toBe("event");
    expect(dut.strict).toBe(true);
    expect(await dut.faults()).toEqual([]);
  } finally {
    await dut.close();
  }
});

test("compiled engine: a compiler without --engine is named as the cause", async () => {
  // The binary is read once per process, so a stand-in for an old compiler
  // (it refuses the flag as v0.0.4 does) needs a process of its own.
  const { mkdtempSync, writeFileSync, chmodSync, rmSync } = await import("node:fs");
  const { tmpdir } = await import("node:os");
  const { join } = await import("node:path");
  const { spawnSync } = await import("node:child_process");
  const dir = mkdtempSync(join(tmpdir(), "circ-test-"));
  try {
    const old = join(dir, "circ-compile");
    writeFileSync(old, "#!/bin/sh\necho 'usage error: unknown flag' >&2\nexit 2\n");
    chmodSync(old, 0o755);
    const index = new URL("../src/index.ts", import.meta.url).pathname;
    const script = `import { load } from ${JSON.stringify(index)};
      try { await load(${JSON.stringify(AND)}, { engine: "compiled" }); console.log("loaded"); }
      catch (e) { console.log(e.message); }`;
    const run = spawnSync(process.execPath, ["-e", script], { env: { ...process.env, CIRC_COMPILE_BIN: old }, encoding: "utf8" });
    expect(run.stdout).toContain("does not support --engine");
    expect(run.stdout).toContain("Install a newer circ-compile, or run on the event engine");
    expect(run.stdout).toContain("unknown flag");
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});
