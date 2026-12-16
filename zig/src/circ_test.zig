const std = @import("std");

/// Wire-protocol version this binding speaks (see DOCS/sim-protocol.md).
pub const PROTO_VERSION: u32 = 1;

pub const Dir = enum { in, out };
pub const PinInfo = struct { dir: Dir, width: u8 };

/// A pin reading: `value` with a per-bit `defined` mask (0 bits are undefined).
pub const Reading = struct { value: u64, defined: u64, width: u8 };

/// The engine that runs the circuit. `event` models every gate delay and is
/// the default. `compiled` gives the settled value of every signal after
/// each step and nothing in between, about ten times faster.
pub const Engine = enum { event, compiled };

pub const LoadOptions = struct {
    engine: Engine = .event,
    /// Compiled engine only. Strict: a ram race or a loop that does not
    /// settle fails the step. Not strict: the step succeeds, the affected
    /// values become undefined, and `faults` lists what happened.
    strict: bool = true,
};

pub const FaultKind = enum { race, nosettle };

/// Something the compiled engine could not compute, and where.
pub const Fault = struct { kind: FaultKind, message: []const u8 };

/// A circuit under test: one `circ-compile --sim` subprocess, driven by pin name.
/// The compiler binary is `$CIRC_COMPILE_BIN`, else `circ-compile` on PATH.
pub const Dut = struct {
    child: std.process.Child,
    arena: std.heap.ArenaAllocator,
    pins: std.StringHashMapUnmanaged(PinInfo),
    /// The engine this session runs on.
    engine: Engine = .event,
    /// Whether a fault of the compiled engine fails the step.
    strict: bool = true,
    line_buf: [4096]u8 = undefined,
    cmd_buf: [4096]u8 = undefined,

    /// Opens a session on the engine `$CIRC_TEST_ENGINE` names (`event` or
    /// `compiled`), else on the event engine.
    pub fn load(gpa: std.mem.Allocator, circuit_path: []const u8) !Dut {
        const name = std.process.getEnvVarOwned(gpa, "CIRC_TEST_ENGINE") catch null;
        defer if (name) |n| gpa.free(n);
        const engine: Engine = if (name) |n|
            (if (n.len == 0) .event else std.meta.stringToEnum(Engine, n) orelse return error.UnknownEngine)
        else
            .event;
        return loadWith(gpa, circuit_path, .{ .engine = engine });
    }

    pub fn loadWith(gpa: std.mem.Allocator, circuit_path: []const u8, options: LoadOptions) !Dut {
        const strict = options.engine == .event or options.strict;
        const bin_owned = std.process.getEnvVarOwned(gpa, "CIRC_COMPILE_BIN") catch null;
        defer if (bin_owned) |b| gpa.free(b);
        const exe = bin_owned orelse "circ-compile";

        // The event engine is asked for by saying nothing, so an older
        // compiler, which knows no other engine, still serves it.
        const argv: []const []const u8 = switch (options.engine) {
            .event => &.{ exe, circuit_path, "--sim" },
            .compiled => if (strict)
                &.{ exe, circuit_path, "--sim", "--engine=compiled" }
            else
                &.{ exe, circuit_path, "--sim", "--engine=compiled", "--engine-strict=off" },
        };
        var child = std.process.Child.init(argv, gpa);
        child.stdin_behavior = .Pipe;
        child.stdout_behavior = .Pipe;
        child.stderr_behavior = .Ignore;
        try child.spawn();
        errdefer _ = child.kill() catch {};

        var arena = std.heap.ArenaAllocator.init(gpa);
        errdefer arena.deinit();
        const a = arena.allocator();

        var buf: [4096]u8 = undefined;
        var reader = child.stdout.?.deprecatedReader();

        // No line at all is a compiler that refused its arguments: one too
        // old to know `--engine=`, when the compiled engine was asked for.
        const header = (try reader.readUntilDelimiterOrEof(&buf, '\n')) orelse {
            if (options.engine != .compiled) return error.StreamClosed;
            std.debug.print(
                "circ-test: the compiled engine was asked for, but this circ-compile ({s}) does not support --engine. " ++
                    "Install a newer circ-compile, or run on the event engine.\n",
                .{exe},
            );
            return error.EngineUnsupported;
        };
        if (std.mem.startsWith(u8, header, "error")) return error.CompileFailed;

        var it = std.mem.tokenizeScalar(u8, header, ' ');
        if (!std.mem.eql(u8, it.next() orelse "", "ready")) return error.BadHandshake;
        const proto = parseField(it.next(), "proto=") orelse return error.BadHandshake;
        if (proto != PROTO_VERSION) return error.UnsupportedProtocol;
        const pin_count = parseField(it.next(), "pins=") orelse return error.BadHandshake;
        const warn_count = parseField(it.next(), "warnings=") orelse return error.BadHandshake;
        // A compiled session names itself after the three fields; an event
        // session adds nothing. Fields this binding does not know are ignored.
        var said_engine: Engine = .event;
        var said_strict = true;
        while (it.next()) |field| {
            if (std.mem.startsWith(u8, field, "engine=")) {
                said_engine = std.meta.stringToEnum(Engine, field["engine=".len..]) orelse return error.BadHandshake;
            } else if (std.mem.startsWith(u8, field, "strict=")) {
                said_strict = std.mem.eql(u8, field["strict=".len..], "on");
            }
        }
        if (said_engine != options.engine or said_strict != strict) return error.BadHandshake;

        var pins: std.StringHashMapUnmanaged(PinInfo) = .{};
        var i: usize = 0;
        while (i < pin_count) : (i += 1) {
            const line = (try reader.readUntilDelimiterOrEof(&buf, '\n')) orelse return error.BadHandshake;
            var pt = std.mem.tokenizeScalar(u8, line, ' ');
            _ = pt.next(); // "pin"
            const name = pt.next() orelse return error.BadHandshake;
            const dir_s = pt.next() orelse return error.BadHandshake;
            const width_s = pt.next() orelse return error.BadHandshake;
            try pins.put(a, try a.dupe(u8, name), .{
                .dir = if (std.mem.eql(u8, dir_s, "in")) .in else .out,
                .width = std.fmt.parseInt(u8, width_s, 10) catch return error.BadHandshake,
            });
        }
        var w: usize = 0;
        while (w < warn_count) : (w += 1) _ = try reader.readUntilDelimiterOrEof(&buf, '\n');

        return .{ .child = child, .arena = arena, .pins = pins, .engine = options.engine, .strict = strict };
    }

    fn readLine(self: *Dut) !?[]const u8 {
        return self.child.stdout.?.deprecatedReader().readUntilDelimiterOrEof(&self.line_buf, '\n');
    }

    fn cmd(self: *Dut, line: []const u8) ![]const u8 {
        try self.child.stdin.?.writeAll(line);
        try self.child.stdin.?.writeAll("\n");
        return (try self.readLine()) orelse error.StreamClosed;
    }

    fn cmdFmt(self: *Dut, comptime fmt: []const u8, args: anytype) ![]const u8 {
        const line = try std.fmt.bufPrint(&self.cmd_buf, fmt, args);
        return self.cmd(line);
    }

    /// Drive a top-level input fully defined.
    pub fn set(self: *Dut, name: []const u8, value: u64) !void {
        const reply = try self.cmdFmt("set {s} {d}", .{ name, value });
        if (!std.mem.startsWith(u8, reply, "ok")) return error.CommandFailed;
    }

    /// Drive a top-level input with an explicit defined mask (0 bits are X).
    pub fn setMask(self: *Dut, name: []const u8, value: u64, mask: u64) !void {
        const reply = try self.cmdFmt("set {s} {d} {d}", .{ name, value, mask });
        if (!std.mem.startsWith(u8, reply, "ok")) return error.CommandFailed;
    }

    /// Drive `name` fully undefined (all bits X).
    pub fn setUndefined(self: *Dut, name: []const u8) !void {
        try self.setMask(name, 0, 0);
    }

    /// Settle the circuit (drains the event queue).
    pub fn settle(self: *Dut) !void {
        if (!std.mem.startsWith(u8, try self.cmd("run"), "ok")) return error.CommandFailed;
    }

    /// Reset to the post-init state (all pins undefined).
    pub fn reset(self: *Dut) !void {
        if (!std.mem.startsWith(u8, try self.cmd("reset"), "ok")) return error.CommandFailed;
    }

    /// Read a pin's current `(value, defined)`.
    pub fn get(self: *Dut, name: []const u8) !Reading {
        const reply = try self.cmdFmt("get {s}", .{name});
        if (!std.mem.startsWith(u8, reply, "ok ")) return error.CommandFailed;
        var it = std.mem.tokenizeScalar(u8, reply, ' ');
        _ = it.next(); // "ok"
        const v = it.next() orelse return error.CommandFailed;
        const d = it.next() orelse return error.CommandFailed;
        return .{
            .value = std.fmt.parseInt(u64, v, 0) catch return error.CommandFailed,
            .defined = std.fmt.parseInt(u64, d, 0) catch return error.CommandFailed,
            .width = (self.pins.get(name) orelse return error.NoSuchPin).width,
        };
    }

    /// Read a pin as an integer, erroring if any bit is undefined.
    pub fn getInt(self: *Dut, name: []const u8) !u64 {
        const r = try self.get(name);
        if (r.defined != fullMask(r.width)) return error.UndefinedBits;
        return r.value;
    }

    /// True if the pin is fully undefined.
    pub fn isUndefined(self: *Dut, name: []const u8) !bool {
        return (try self.get(name)).defined == 0;
    }

    /// What the compiled engine has to report: the fault that stopped a
    /// strict session, or every place a session that is not strict has
    /// warned about. `reset` clears the list. Always empty on the event
    /// engine. The slice lives until `close`.
    pub fn faults(self: *Dut) ![]const Fault {
        const reply = try self.cmd("faults");
        const count = parseField(reply, "faults ") orelse return error.CommandFailed;
        const a = self.arena.allocator();
        const out = try a.alloc(Fault, count);
        for (out) |*fault| {
            const line = (try self.readLine()) orelse return error.StreamClosed;
            var it = std.mem.tokenizeScalar(u8, line, ' ');
            if (!std.mem.eql(u8, it.next() orelse "", "fault")) return error.CommandFailed;
            const kind = std.meta.stringToEnum(FaultKind, it.next() orelse "") orelse return error.CommandFailed;
            fault.* = .{ .kind = kind, .message = try a.dupe(u8, it.rest()) };
        }
        return out;
    }

    /// End the session and reap the subprocess.
    pub fn close(self: *Dut) void {
        if (self.child.stdin) |stdin| {
            _ = stdin.writeAll("quit\n") catch {};
            stdin.close();
            self.child.stdin = null;
        }
        _ = self.child.wait() catch {};
        self.arena.deinit();
    }
};

fn parseField(tok: ?[]const u8, prefix: []const u8) ?u32 {
    const t = tok orelse return null;
    if (!std.mem.startsWith(u8, t, prefix)) return null;
    return std.fmt.parseInt(u32, t[prefix.len..], 10) catch null;
}

fn fullMask(width: u8) u64 {
    if (width >= 64) return std.math.maxInt(u64);
    return (@as(u64, 1) << @intCast(width)) - 1;
}
