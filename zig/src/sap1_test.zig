// Ben Eater's 8-bit breadboard computer (circuits/sap1): one test per
// module, then the whole machine running a program. See
// circuits/sap1/README.md for the design.
const std = @import("std");
const circ = @import("circ_test");
const build_options = @import("build_options");

const expectEqual = std.testing.expectEqual;

fn loadModule(comptime name: []const u8) !circ.Dut {
    var buf: [std.fs.max_path_bytes]u8 = undefined;
    const path = try std.fmt.bufPrint(&buf, "{s}/sap1/{s}.circ", .{ build_options.circuits_dir, name });
    return circ.Dut.load(std.testing.allocator, path);
}

const Pin = struct { []const u8, u64 };

fn drive(dut: *circ.Dut, pins: []const Pin) !void {
    for (pins) |pin| try dut.set(pin[0], pin[1]);
}

/// One low-high-low pulse on a pin.
fn pulse(dut: *circ.Dut, pin: []const u8) !void {
    try dut.set(pin, 1);
    try dut.set(pin, 0);
}

fn expectPin(dut: *circ.Dut, pin: []const u8, expected: u64) !void {
    try expectEqual(expected, try dut.getInt(pin));
}

test "sap1 d_latch: follows d while enabled, holds while not, clears" {
    var dut = try loadModule("d_latch");
    defer dut.close();
    try drive(&dut, &.{ .{ "clr", 0 }, .{ "d", 1 }, .{ "en", 1 } });
    try expectPin(&dut, "q", 1);
    try drive(&dut, &.{ .{ "en", 0 }, .{ "d", 0 } });
    try expectPin(&dut, "q", 1);
    try dut.set("en", 1);
    try expectPin(&dut, "q", 0);
    try drive(&dut, &.{ .{ "en", 0 }, .{ "d", 1 } });
    try expectPin(&dut, "q", 0);
    try drive(&dut, &.{ .{ "en", 1 }, .{ "clr", 1 } });
    try expectPin(&dut, "q", 0);
}

test "sap1 d_flip_flop: takes d only on the rising clock edge" {
    var dut = try loadModule("d_flip_flop");
    defer dut.close();
    try drive(&dut, &.{ .{ "clk", 0 }, .{ "d", 0 }, .{ "clr", 1 }, .{ "clr", 0 } });
    try expectPin(&dut, "q", 0);
    try dut.set("d", 1);
    try expectPin(&dut, "q", 0);
    try dut.set("clk", 1);
    try expectPin(&dut, "q", 1);
    // Neither level of the clock lets a later d through.
    try dut.set("d", 0);
    try expectPin(&dut, "q", 1);
    try dut.set("clk", 0);
    try expectPin(&dut, "q", 1);
    try dut.set("clk", 1);
    try expectPin(&dut, "q", 0);
}

test "sap1 d_flip_flop: clr works without a clock" {
    var dut = try loadModule("d_flip_flop");
    defer dut.close();
    try drive(&dut, &.{ .{ "clk", 0 }, .{ "d", 1 }, .{ "clr", 0 }, .{ "clk", 1 } });
    try expectPin(&dut, "q", 1);
    try dut.set("clr", 1);
    try expectPin(&dut, "q", 0);
}

test "sap1 register: loads, holds, and drives the bus only when enabled" {
    var dut = try loadModule("register");
    defer dut.close();
    try drive(&dut, &.{ .{ "clk", 0 }, .{ "load", 0 }, .{ "enable", 0 }, .{ "d", 0 }, .{ "clr", 1 }, .{ "clr", 0 } });
    try expectPin(&dut, "q", 0);
    for ([_]u64{ 0xa5, 0x5a, 0xff, 0x00, 0x01, 0x80 }) |value| {
        try drive(&dut, &.{ .{ "d", value }, .{ "load", 1 } });
        try pulse(&dut, "clk");
        try expectPin(&dut, "q", value);
        // A clock with load low keeps the value, whatever is on the bus.
        try drive(&dut, &.{ .{ "load", 0 }, .{ "d", value ^ 0xff } });
        try pulse(&dut, "clk");
        try expectPin(&dut, "q", value);
        try expectPin(&dut, "bus", 0);
        try dut.set("enable", 1);
        try expectPin(&dut, "bus", value);
        try dut.set("enable", 0);
    }
    try dut.set("clr", 1);
    try expectPin(&dut, "q", 0);
}

test "sap1 full_adder: exhaustive" {
    var dut = try loadModule("full_adder");
    defer dut.close();
    var n: u64 = 0;
    while (n < 8) : (n += 1) {
        const a = n & 1;
        const b = (n >> 1) & 1;
        const cin = n >> 2;
        try drive(&dut, &.{ .{ "a", a }, .{ "b", b }, .{ "cin", cin } });
        try expectPin(&dut, "sum", (a + b + cin) & 1);
        try expectPin(&dut, "cout", (a + b + cin) >> 1);
    }
}

test "sap1 alu: adds, subtracts, carries, and drives the bus only when enabled" {
    var dut = try loadModule("alu");
    defer dut.close();
    const values = [_]u64{ 0, 1, 2, 14, 28, 0x55, 0x7f, 0x80, 0xaa, 0xfe, 0xff };
    try dut.set("enable", 0);
    for (values) |a| {
        for (values) |b| {
            try drive(&dut, &.{ .{ "a", a }, .{ "b", b }, .{ "subtract", 0 } });
            try expectPin(&dut, "sum", (a + b) & 0xff);
            try expectPin(&dut, "carry", (a + b) >> 8);
            try expectPin(&dut, "bus", 0);
            try dut.set("subtract", 1);
            try expectPin(&dut, "sum", (a -% b) & 0xff);
            // Subtracting adds the complement, so carry means "no borrow".
            try expectPin(&dut, "carry", @intFromBool(a >= b));
        }
    }
    try drive(&dut, &.{ .{ "a", 28 }, .{ "b", 14 }, .{ "subtract", 0 }, .{ "enable", 1 } });
    try expectPin(&dut, "bus", 42);
}

test "sap1 clock: selects astable or step, and stops on hlt" {
    var dut = try loadModule("clock");
    defer dut.close();
    var n: u64 = 0;
    while (n < 16) : (n += 1) {
        const astable = n & 1;
        const step = (n >> 1) & 1;
        const manual = (n >> 2) & 1;
        const hlt = n >> 3;
        try drive(&dut, &.{ .{ "astable", astable }, .{ "step", step }, .{ "manual", manual }, .{ "hlt", hlt } });
        const clk: u64 = if (hlt == 1) 0 else if (manual == 1) step else astable;
        try expectPin(&dut, "clk", clk);
        try expectPin(&dut, "clk_n", 1 - clk);
    }
}

test "sap1 memory_address_register: loads from the bus, yields to the switches in program mode" {
    var dut = try loadModule("memory_address_register");
    defer dut.close();
    try drive(&dut, &.{ .{ "clk", 0 }, .{ "load", 0 }, .{ "d", 0 }, .{ "prog", 0 }, .{ "switches", 0 }, .{ "clr", 1 }, .{ "clr", 0 } });
    try expectPin(&dut, "addr", 0);
    var address: u64 = 0;
    while (address < 16) : (address += 1) {
        try drive(&dut, &.{ .{ "d", address }, .{ "load", 1 } });
        try pulse(&dut, "clk");
        try drive(&dut, &.{ .{ "load", 0 }, .{ "d", address ^ 0xf } });
        try pulse(&dut, "clk");
        try expectPin(&dut, "addr", address);
        try drive(&dut, &.{ .{ "switches", 15 - address }, .{ "prog", 1 } });
        try expectPin(&dut, "addr", 15 - address);
        try dut.set("prog", 0);
        try expectPin(&dut, "addr", address);
    }
    try dut.set("clr", 1);
    try expectPin(&dut, "addr", 0);
}

test "sap1 ram: program mode stores the switches, run mode stores the bus" {
    var dut = try loadModule("ram");
    defer dut.close();
    try drive(&dut, &.{ .{ "clk", 0 }, .{ "button", 0 }, .{ "write", 0 }, .{ "enable", 0 }, .{ "prog", 0 }, .{ "addr", 0 }, .{ "d", 0 }, .{ "switches", 0 } });
    // A cell nobody has written is undefined, as on a real chip.
    try std.testing.expect(try dut.isUndefined("data"));

    // Program mode: every address from the switches and the button.
    try dut.set("prog", 1);
    var address: u64 = 0;
    while (address < 16) : (address += 1) {
        try drive(&dut, &.{ .{ "addr", address }, .{ "switches", address * 17 } });
        try pulse(&dut, "button");
    }
    // The clock does not write in program mode.
    try drive(&dut, &.{ .{ "addr", 3 }, .{ "d", 0xee }, .{ "write", 1 } });
    try pulse(&dut, "clk");
    try drive(&dut, &.{ .{ "write", 0 }, .{ "prog", 0 } });
    address = 0;
    while (address < 16) : (address += 1) {
        try dut.set("addr", address);
        try expectPin(&dut, "data", address * 17);
        try expectPin(&dut, "bus", 0);
    }

    // Run mode: the bus on a clock edge, only while write is high.
    try drive(&dut, &.{ .{ "addr", 9 }, .{ "d", 0x42 } });
    try pulse(&dut, "clk");
    try expectPin(&dut, "data", 9 * 17);
    try dut.set("write", 1);
    try pulse(&dut, "clk");
    try expectPin(&dut, "data", 0x42);
    // The button does not write in run mode.
    try drive(&dut, &.{ .{ "write", 0 }, .{ "switches", 0x11 } });
    try pulse(&dut, "button");
    try expectPin(&dut, "data", 0x42);

    try dut.set("enable", 1);
    try expectPin(&dut, "bus", 0x42);
}

test "sap1 program_counter: counts, wraps, holds, jumps" {
    var dut = try loadModule("program_counter");
    defer dut.close();
    try drive(&dut, &.{ .{ "clk", 0 }, .{ "count", 0 }, .{ "load", 0 }, .{ "enable", 0 }, .{ "d", 0 }, .{ "clr", 1 }, .{ "clr", 0 } });
    try dut.set("count", 1);
    var n: u64 = 0;
    while (n < 18) : (n += 1) {
        try expectPin(&dut, "q", n % 16);
        try pulse(&dut, "clk");
    }
    try expectPin(&dut, "q", 2);
    // Without count the clock changes nothing.
    try dut.set("count", 0);
    try pulse(&dut, "clk");
    try expectPin(&dut, "q", 2);
    // A jump loads the bus.
    try drive(&dut, &.{ .{ "d", 12 }, .{ "load", 1 } });
    try pulse(&dut, "clk");
    try dut.set("load", 0);
    try expectPin(&dut, "q", 12);
    try expectPin(&dut, "bus", 0);
    try dut.set("enable", 1);
    try expectPin(&dut, "bus", 12);
    try dut.set("clr", 1);
    try expectPin(&dut, "q", 0);
}

test "sap1 instruction_register: opcode to the control logic, operand to the bus" {
    var dut = try loadModule("instruction_register");
    defer dut.close();
    try drive(&dut, &.{ .{ "clk", 0 }, .{ "load", 0 }, .{ "enable", 0 }, .{ "d", 0 }, .{ "clr", 1 }, .{ "clr", 0 } });
    for ([_]u64{ 0x1e, 0x2f, 0xe0, 0xf0, 0x4a }) |instruction| {
        try drive(&dut, &.{ .{ "d", instruction }, .{ "load", 1 } });
        try pulse(&dut, "clk");
        try drive(&dut, &.{ .{ "load", 0 }, .{ "d", 0 } });
        try expectPin(&dut, "q", instruction);
        try expectPin(&dut, "opcode", instruction >> 4);
        try expectPin(&dut, "bus", 0);
        try dut.set("enable", 1);
        try expectPin(&dut, "bus", instruction & 0xf);
        try dut.set("enable", 0);
    }
}

test "sap1 output_register: loads only when told to" {
    var dut = try loadModule("output_register");
    defer dut.close();
    try drive(&dut, &.{ .{ "clk", 0 }, .{ "load", 0 }, .{ "d", 0 }, .{ "clr", 1 }, .{ "clr", 0 } });
    try drive(&dut, &.{ .{ "d", 42 }, .{ "load", 1 } });
    try pulse(&dut, "clk");
    try expectPin(&dut, "q", 42);
    try drive(&dut, &.{ .{ "d", 7 }, .{ "load", 0 } });
    try pulse(&dut, "clk");
    try expectPin(&dut, "q", 42);
    try dut.set("clr", 1);
    try expectPin(&dut, "q", 0);
}

// The control word, most significant bit first, as on the breadboard.
const signals = [_][]const u8{ "hlt", "mi", "ri", "ro", "io", "ii", "ai", "ao", "eo", "su", "bi", "oi", "ce", "co", "j" };
const fetch = [2][]const u8{ "co mi", "ro ii ce" };
const nop = [3][]const u8{ "", "", "" };

/// Steps T2, T3, T4 of each instruction.
fn microcode(opcode: u64) [3][]const u8 {
    return switch (opcode) {
        0b0001 => .{ "io mi", "ro ai", "" }, // LDA
        0b0010 => .{ "io mi", "ro bi", "eo ai" }, // ADD
        0b0011 => .{ "io mi", "ro bi", "eo ai su" }, // SUB
        0b0100 => .{ "io mi", "ao ri", "" }, // STA
        0b0101 => .{ "io ai", "", "" }, // LDI
        0b0110 => .{ "io j", "", "" }, // JMP
        0b1110 => .{ "ao oi", "", "" }, // OUT
        0b1111 => .{ "hlt", "", "" }, // HLT
        // NOP, and the opcodes with no instruction.
        else => nop,
    };
}

fn listed(list: []const u8, signal: []const u8) bool {
    var it = std.mem.tokenizeScalar(u8, list, ' ');
    while (it.next()) |name| if (std.mem.eql(u8, name, signal)) return true;
    return false;
}

test "sap1 control: every opcode produces its microcode, step by step" {
    var dut = try loadModule("control");
    defer dut.close();
    var opcode: u64 = 0;
    while (opcode < 16) : (opcode += 1) {
        const steps = fetch ++ microcode(opcode);
        try drive(&dut, &.{ .{ "clk", 0 }, .{ "opcode", opcode }, .{ "clr", 1 }, .{ "clr", 0 } });
        // Six steps: the sixth shows the counter back at T0.
        var t: u64 = 0;
        while (t < 6) : (t += 1) {
            try expectPin(&dut, "step", t % 5);
            for (signals) |signal| {
                const expected: u64 = @intFromBool(listed(steps[t % 5], signal));
                expectPin(&dut, signal, expected) catch |err| {
                    std.debug.print("opcode {d} step T{d} signal {s}\n", .{ opcode, t % 5, signal });
                    return err;
                };
            }
            try pulse(&dut, "clk");
        }
    }
}

// ---- The whole computer ----

const LDA = 0x10;
const ADD = 0x20;
const SUB = 0x30;
const STA = 0x40;
const LDI = 0x50;
const JMP = 0x60;
const OUT = 0xe0;
const HLT = 0xf0;

/// Power on, hold reset, and key the program in through the DIP switches.
/// Each entry is an address and the byte to store there.
fn program(dut: *circ.Dut, memory: []const [2]u64) !void {
    try drive(dut, &.{ .{ "clock", 0 }, .{ "step", 0 }, .{ "manual", 0 }, .{ "write", 0 }, .{ "prog", 0 }, .{ "address_switches", 0 }, .{ "data_switches", 0 }, .{ "reset", 1 } });
    try dut.set("prog", 1);
    for (memory) |cell| {
        try drive(dut, &.{ .{ "address_switches", cell[0] }, .{ "data_switches", cell[1] } });
        try pulse(dut, "write");
    }
    try dut.set("prog", 0);
    try dut.set("reset", 0);
}

fn halted(dut: *circ.Dut) !bool {
    return (try dut.getInt("control_word")) >> 14 == 1;
}

test "sap1 computer: adds 28 and 14 and shows 42" {
    var dut = try loadModule("computer");
    defer dut.close();
    try program(&dut, &.{
        .{ 0, LDA | 14 },
        .{ 1, ADD | 15 },
        .{ 2, OUT },
        .{ 3, HLT },
        .{ 14, 28 },
        .{ 15, 14 },
    });
    try expectPin(&dut, "out", 0);
    var cycles: usize = 0;
    while (!try halted(&dut)) : (cycles += 1) {
        try std.testing.expect(cycles < 500);
        try pulse(&dut, "clock");
    }
    try expectPin(&dut, "out", 42);
    try expectPin(&dut, "a_leds", 42);
    try expectPin(&dut, "b_leds", 14);
    // Halted for good: more clock edges change nothing.
    const pc = try dut.getInt("pc_leds");
    for (0..4) |_| try pulse(&dut, "clock");
    try expectPin(&dut, "pc_leds", pc);
    try expectPin(&dut, "clk_led", 0);
}

test "sap1 computer: single-steps with the manual clock" {
    var dut = try loadModule("computer");
    defer dut.close();
    try program(&dut, &.{ .{ 0, LDI | 7 }, .{ 1, OUT }, .{ 2, HLT } });
    try dut.set("manual", 1);
    // The free-running clock is ignored in manual mode.
    for (0..12) |_| try pulse(&dut, "clock");
    try expectPin(&dut, "pc_leds", 0);
    try expectPin(&dut, "step_leds", 0);
    // Two instructions of five steps each.
    for (0..10) |_| try pulse(&dut, "step");
    try expectPin(&dut, "out", 7);
    try expectPin(&dut, "pc_leds", 2);
}

test "sap1 computer: LDI, STA, SUB and JMP (count down from 3)" {
    var dut = try loadModule("computer");
    defer dut.close();
    try program(&dut, &.{
        .{ 0, LDI | 3 }, //  a = 3
        .{ 1, STA | 15 }, // counter = a
        .{ 2, OUT }, //      show the counter
        .{ 3, SUB | 14 }, // a = a - 1
        .{ 4, STA | 15 },
        .{ 5, OUT },
        .{ 6, SUB | 14 },
        .{ 7, JMP | 9 }, //  skip the HLT at 8
        .{ 8, HLT },
        .{ 9, OUT },
        .{ 10, HLT },
        .{ 14, 1 },
    });
    var shown: [8]u64 = undefined;
    var count: usize = 0;
    var cycles: usize = 0;
    while (!try halted(&dut)) : (cycles += 1) {
        try std.testing.expect(cycles < 500);
        try pulse(&dut, "clock");
        const out = try dut.getInt("out");
        if (count == 0 or shown[count - 1] != out) {
            shown[count] = out;
            count += 1;
        }
    }
    try std.testing.expectEqualSlices(u64, &.{ 0, 3, 2, 1 }, shown[0..count]);
    try expectPin(&dut, "pc_leds", 11);
    // STA wrote the counter back to RAM: address 15 holds the 2 from step 4.
    try drive(&dut, &.{ .{ "prog", 1 }, .{ "address_switches", 15 } });
    try expectPin(&dut, "ram_leds", 2);
}
