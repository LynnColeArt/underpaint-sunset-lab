const std = @import("std");
const state = @import("state.zig");
const scene = @import("scene.zig");
const live = @import("live.zig");
const A = std.mem.Allocator;
const Str = []const u8;
const V = std.json.Value;
const eq = struct {
    fn same(a: Str, b: Str) bool {
        return std.mem.eql(u8, a, b);
    }
}.same;
fn field(o: V, k: Str) !V {
    if (o != .object) return error.InvalidObject;
    return o.object.get(k) orelse error.MissingField;
}
fn json(a: A, v: anytype) !Str {
    return std.json.Stringify.valueAlloc(a, v, .{});
}
fn response(a: A, id: V, result: anytype) !Str {
    return json(a, .{ .jsonrpc = "2.0", .id = id, .result = result });
}
fn failure(a: A, id: V, code: i32, msg: Str) !Str {
    return json(a, .{ .jsonrpc = "2.0", .id = id, .@"error" = .{ .code = code, .message = msg } });
}
fn natural(v: V, max: u64) !u64 {
    if (v != .integer or v.integer < 0 or v.integer > max) return error.OutOfRange;
    return @intCast(v.integer);
}
fn run(a: A, store: state.Store, name: Str, args: V) !Str {
    if (args != .object) return error.InvalidArguments;
    var s = try store.snapshot();
    const edit = eq(name, "sunset_set");
    const preview = eq(name, "sunset_preview");
    const send = eq(name, "sunset_export");
    var target: ?Str = null;
    var reroll = false;
    var it = args.object.iterator();
    while (it.next()) |entry| {
        const k = entry.key_ptr.*;
        const v = entry.value_ptr.*;
        if ((edit or send) and eq(k, "expected_revision")) {
            if (try natural(v, std.math.maxInt(i64)) != s.revision) return error.RevisionConflict;
        } else if ((edit or preview) and eq(k, "frame")) s.frame = @intCast(try natural(v, scene.frames - 1)) else if (send and eq(k, "session_id")) {
            if (v != .string or v.string.len != 32) return error.InvalidSession;
            const list = try live.sessions(a);
            for (list) |session| if (eq(session.id, v.string)) {
                target = session.id;
                break;
            };
            if (target == null) return error.SessionGone;
        } else if (edit and eq(k, "randomize")) {
            if (v != .bool) return error.ExpectedBoolean;
            reroll = v.bool;
        } else if (edit and eq(k, "playing")) {
            if (v != .bool) return error.ExpectedBoolean;
            s.playing = v.bool;
        } else if (edit) {
            var matched = false;
            inline for (std.meta.fields(scene.Scene)) |f| if (eq(k, f.name)) {
                @field(s.scene, f.name) = @intCast(try natural(v, std.math.maxInt(f.type)));
                matched = true;
            };
            if (!matched) return error.UnknownControl;
        } else return error.UnknownParameter;
    }
    if (reroll) {
        if (args.object.contains("seed")) return error.ChooseSeedOrRandomize;
        s.scene.seed = store.randomSeed();
        if (!args.object.contains("frame")) s.frame = 0;
    }
    if (s.frame >= s.scene.poses()) {
        if (args.object.contains("frame")) return error.OutOfRange;
        s.frame = s.scene.poses() - 1;
    }
    if (s.playing and s.frame == s.scene.poses() - 1 and !args.object.contains("frame")) s.frame = 0;
    if (edit) try store.save(&s);
    if (preview) {
        const data = try @import("project.zig").preview(a, s.scene, s.frame);
        const enc = std.base64.standard.Encoder;
        const b = try a.alloc(u8, enc.calcSize(data.len));
        return json(a, .{ .content = .{.{ .type = "image", .mimeType = "image/png", .data = enc.encode(b, data) }} });
    }
    const text = if (send) try json(a, try store.exportScene(a, s.scene, target)) else if (eq(name, "sunset_sessions")) try json(a, try live.sessions(a)) else if (edit or eq(name, "sunset_scene")) try json(a, s) else return error.UnknownTool;
    return json(a, .{ .content = .{.{ .type = "text", .text = text }} });
}
fn handle(a: A, store: state.Store, line: Str) !?Str {
    const req = std.json.parseFromSliceLeaky(V, a, line, .{}) catch return try failure(a, .null, -32700, "Parse error");
    const id = field(req, "id") catch return null;
    const method = field(req, "method") catch return try failure(a, id, -32600, "Missing method");
    if (method != .string) return try failure(a, id, -32600, "Invalid method");
    const m = method.string;
    if (eq(m, "initialize")) return try response(a, id, .{ .protocolVersion = "2025-06-18", .capabilities = .{ .tools = .{ .listChanged = false } }, .serverInfo = .{ .name = "sunset-lab", .version = "0.1.0" } });
    if (eq(m, "ping")) return try response(a, id, try std.json.parseFromSliceLeaky(V, a, "{}", .{}));
    if (eq(m, "tools/list")) return try response(a, id, try std.json.parseFromSliceLeaky(V, a, @embedFile("tools.json"), .{}));
    if (!eq(m, "tools/call")) return try failure(a, id, -32601, "Method not found");
    const params = field(req, "params") catch return try failure(a, id, -32602, "Missing params");
    const name = field(params, "name") catch return try failure(a, id, -32602, "Missing tool");
    if (name != .string) return try failure(a, id, -32602, "Invalid tool");
    const args = field(params, "arguments") catch try std.json.parseFromSliceLeaky(V, a, "{}", .{});
    const result = run(a, store, name.string, args) catch |err| return try response(a, id, .{ .isError = true, .content = .{.{ .type = "text", .text = @errorName(err) }} });
    return try std.fmt.allocPrint(a, "{{\"jsonrpc\":\"2.0\",\"id\":{s},\"result\":{s}}}", .{ try json(a, id), result });
}
pub fn serve(store: state.Store) !void {
    var buf: [65536]u8 = undefined;
    var input = std.Io.File.stdin().readerStreaming(store.io, &buf);
    const output = std.Io.File.stdout();
    while (try input.interface.takeDelimiter('\n')) |line| {
        var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
        defer arena.deinit();
        const msg = try handle(arena.allocator(), store, line) orelse continue;
        try output.writeStreamingAll(store.io, msg);
        try output.writeStreamingAll(store.io, "\n");
    }
}
