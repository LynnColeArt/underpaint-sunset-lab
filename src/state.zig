//! The GUI and stdio clients share a small recipe, never a stream of pixels.
//! Serialize edits under a stable lock and publish snapshots by rename.
const std = @import("std");
const c = @import("c.zig").c;
const scene = @import("scene.zig");
const project = @import("project.zig");
const live = @import("live.zig");
const A = std.mem.Allocator;
const Str = []const u8;
pub const State = struct {
    scene: scene.Scene = .{},
    frame: usize = 0,
    playing: bool = true,
    epoch: i64 = 0,
    revision: u64 = 0,
    pub fn current(self: State) usize {
        if (!self.playing or self.epoch == 0) return self.frame;
        const elapsed: usize = @intCast(@max(0, now() - self.epoch));
        return @min(self.scene.poses() - 1, self.frame + elapsed * self.scene.poses() / (@as(usize, self.scene.seconds) * 1000));
    }
};
pub fn now() i64 {
    var t: c.struct_timespec = undefined;
    _ = c.clock_gettime(c.CLOCK_REALTIME, &t);
    return t.tv_sec * 1000 + @divTrunc(t.tv_nsec, 1000000);
}
pub const Store = struct {
    io: std.Io,
    root: [:0]const u8,
    file: [:0]const u8,
    tmp: [:0]const u8,
    lock: c_int,
    pub fn init(init_: std.process.Init) !Store {
        const a = init_.arena.allocator();
        const home = init_.environ_map.get("HOME") orelse return error.NoHome;
        const root = init_.environ_map.get("SUNSET_LAB_HOME") orelse try std.fmt.allocPrint(a, "{s}/Pictures/Sunset Lab", .{home});
        if (!std.fs.path.isAbsolute(root)) return error.InvalidHome;
        try std.Io.Dir.cwd().createDirPath(init_.io, root);
        const lock = try std.fmt.allocPrintSentinel(a, "{s}/.lock", .{root}, 0);
        const fd = c.open(lock.ptr, c.O_CREAT | c.O_RDWR | c.O_CLOEXEC | c.O_NOFOLLOW, @as(c_uint, 0o600));
        if (fd < 0) return error.Lock;
        return .{ .io = init_.io, .root = try a.dupeZ(u8, root), .file = try std.fmt.allocPrintSentinel(a, "{s}/scene.json", .{root}, 0), .tmp = try std.fmt.allocPrintSentinel(a, "{s}/.pending", .{root}, 0), .lock = fd };
    }
    pub fn read(self: Store) !State {
        var buf: [4096]u8 = undefined;
        const data = std.Io.Dir.cwd().readFile(self.io, self.file, &buf) catch |e| switch (e) {
            error.FileNotFound => return .{},
            else => return e,
        };
        var scratch: [8192]u8 = undefined;
        var fixed = std.heap.FixedBufferAllocator.init(&scratch);
        var state = try std.json.parseFromSliceLeaky(State, fixed.allocator(), data, .{});
        // Upgrade the original six-second default once, preserving custom timings.
        if (state.scene.seconds == 6 and std.mem.indexOf(u8, data, "\"zoom\"") == null) state.scene.seconds = 12;
        if (!state.scene.valid() or state.frame >= state.scene.poses() or state.epoch < 0) return error.BadRecipe;
        return state;
    }
    pub fn save(self: Store, state: *State) !void {
        if (!state.scene.valid() or state.frame >= scene.frames) return error.InvalidParameters;
        if (c.flock(self.lock, c.LOCK_EX) != 0) return error.Lock;
        defer _ = c.flock(self.lock, c.LOCK_UN);
        const old = try self.read();
        if (old.revision != state.revision) return error.RevisionConflict;
        var next = state.*;
        next.frame = @min(next.frame, next.scene.poses() - 1);
        next.revision += 1;
        next.epoch = now();
        var buf: [4096]u8 = undefined;
        var stream = std.Io.Writer.fixed(&buf);
        try std.json.Stringify.value(next, .{}, &stream);
        const data = stream.buffered();
        try std.Io.Dir.cwd().writeFile(self.io, .{ .sub_path = self.tmp, .data = data });
        if (c.rename(self.tmp.ptr, self.file.ptr) != 0) return error.CommitFailed;
        state.* = next;
    }
    pub fn randomSeed(self: Store) u32 {
        var seed: u32 = undefined;
        self.io.random(std.mem.asBytes(&seed));
        return seed;
    }
    pub fn snapshot(self: Store) !State {
        var s = try self.read();
        if (s.epoch == 0) {
            s.scene.seed = self.randomSeed();
            try self.save(&s);
        }
        s.frame = s.current();
        if (s.frame == s.scene.poses() - 1) s.playing = false;
        s.epoch = now();
        return s;
    }
    pub fn exportScene(self: Store, a: A, s: scene.Scene, id: ?Str) !Result {
        const path = try std.fmt.allocPrint(a, "{s}/Sunset-{d}-{d}.underpaint", .{ self.root, s.seed, now() });
        try project.write(self.io, std.heap.smp_allocator, s, path);
        if (id) |target| {
            const tab = live.deliver(a, target, path, s.count()) catch |err| return .{ .path = path, .warning = @errorName(err) };
            return .{ .path = path, .tab = tab };
        }
        return .{ .path = path };
    }
};
pub const Result = struct { path: Str, tab: ?i64 = null, warning: ?Str = null };

test "one-way clock holds at twilight until replay" {
    const s = State{ .epoch = now() - 60000 };
    try std.testing.expectEqual(s.scene.poses() - 1, s.current());
    try std.testing.expectEqual(@as(usize, 0), (State{ .playing = false }).current());
}
