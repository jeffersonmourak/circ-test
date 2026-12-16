const std = @import("std");
const circ = @import("circ_test");
const build_options = @import("build_options");

fn loadCircuit(name: []const u8) !circ.Dut {
    var buf: [std.fs.max_path_bytes]u8 = undefined;
    const path = try std.fmt.bufPrint(&buf, "{s}/{s}", .{ build_options.circuits_dir, name });
    return circ.Dut.load(std.testing.allocator, path);
}

test "and gate: exhaustive a & b" {
    var dut = try loadCircuit("and.circ");
    defer dut.close();
    var a: u64 = 0;
    while (a <= 1) : (a += 1) {
        var b: u64 = 0;
        while (b <= 1) : (b += 1) {
            try dut.set("a", a);
            try dut.set("b", b);
            try dut.settle();
            try std.testing.expectEqual(a & b, try dut.getInt("out"));
        }
    }
}

test "full adder: sum and carry, computed reference" {
    var dut = try loadCircuit("full_adder.circ");
    defer dut.close();
    var a: u64 = 0;
    while (a <= 1) : (a += 1) {
        var b: u64 = 0;
        while (b <= 1) : (b += 1) {
            var cin: u64 = 0;
            while (cin <= 1) : (cin += 1) {
                try dut.set("a", a);
                try dut.set("b", b);
                try dut.set("cin", cin);
                try dut.settle();
                const total = a + b + cin;
                try std.testing.expectEqual(total & 1, try dut.getInt("sum"));
                try std.testing.expectEqual(total >> 1, try dut.getInt("cout"));
            }
        }
    }
}

test "undefined input propagates to undefined output" {
    var dut = try loadCircuit("and.circ");
    defer dut.close();
    try dut.setUndefined("a");
    try dut.set("b", 1);
    try dut.settle();
    try std.testing.expect(try dut.isUndefined("out"));
}

fn loadCircuitWith(name: []const u8, options: circ.LoadOptions) !circ.Dut {
    var buf: [std.fs.max_path_bytes]u8 = undefined;
    const path = try std.fmt.bufPrint(&buf, "{s}/{s}", .{ build_options.circuits_dir, name });
    return circ.Dut.loadWith(std.testing.allocator, path, options);
}

const loop_message = "a loop of 2 gates at 'gate' did not settle; use the event engine";

test "compiled engine: the and gate gives the same answers" {
    var dut = try loadCircuitWith("and.circ", .{ .engine = .compiled });
    defer dut.close();
    try std.testing.expectEqual(circ.Engine.compiled, dut.engine);
    try std.testing.expect(dut.strict);
    var a: u64 = 0;
    while (a <= 1) : (a += 1) {
        var b: u64 = 0;
        while (b <= 1) : (b += 1) {
            try dut.set("a", a);
            try dut.set("b", b);
            try std.testing.expectEqual(a & b, try dut.getInt("out"));
        }
    }
    try std.testing.expectEqual(@as(usize, 0), (try dut.faults()).len);
}

test "compiled engine, strict: an oscillator fails the step and names the loop" {
    var dut = try loadCircuitWith("oscillator.circ", .{ .engine = .compiled });
    defer dut.close();
    try dut.set("enable", 0);
    try std.testing.expectEqual(@as(u64, 0), try dut.getInt("out"));
    try std.testing.expectError(error.CommandFailed, dut.set("enable", 1));
    const faults = try dut.faults();
    try std.testing.expectEqual(@as(usize, 1), faults.len);
    try std.testing.expectEqual(circ.FaultKind.nosettle, faults[0].kind);
    try std.testing.expectEqualStrings(loop_message, faults[0].message);
    try dut.reset();
    try std.testing.expectEqual(@as(usize, 0), (try dut.faults()).len);
    try dut.set("enable", 0);
    try std.testing.expectEqual(@as(u64, 0), try dut.getInt("out"));
}

test "compiled engine, not strict: an oscillator warns once and reads undefined" {
    var dut = try loadCircuitWith("oscillator.circ", .{ .engine = .compiled, .strict = false });
    defer dut.close();
    try std.testing.expect(!dut.strict);
    try dut.set("enable", 0);
    try dut.set("enable", 1);
    try std.testing.expect(try dut.isUndefined("out"));
    try dut.set("enable", 0);
    try std.testing.expectEqual(@as(u64, 0), try dut.getInt("out"));
    try dut.set("enable", 1);
    const faults = try dut.faults();
    try std.testing.expectEqual(@as(usize, 1), faults.len);
    try std.testing.expectEqualStrings(loop_message, faults[0].message);
}

test "event engine: no faults to list, and strict does not apply" {
    var dut = try loadCircuitWith("and.circ", .{ .engine = .event, .strict = false });
    defer dut.close();
    try std.testing.expectEqual(circ.Engine.event, dut.engine);
    try std.testing.expect(dut.strict);
    try std.testing.expectEqual(@as(usize, 0), (try dut.faults()).len);
}
