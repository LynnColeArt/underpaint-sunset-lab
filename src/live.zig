//! Connect directly to the current user's Underpaint MCP socket.
//! Bind an independent tab before loading any bytes into the desktop.
const std = @import("std");
const c = @import("c.zig").c;
const A = std.mem.Allocator;
const Str = []const u8;
pub const Session = struct { id: Str, path: [:0]const u8 };
pub fn sessions(a: A) ![]Session {
    const dir = if (c.getenv("XDG_RUNTIME_DIR")) |r| try std.fmt.allocPrintSentinel(a, "{s}/underpaint", .{std.mem.span(r)}, 0) else try std.fmt.allocPrintSentinel(a, "/tmp/underpaint-{d}", .{c.geteuid()}, 0);
    var st: c.struct_stat = undefined;
    if (c.lstat(dir.ptr, &st) != 0) return &.{};
    if (st.st_uid != c.geteuid() or st.st_mode & 0o077 != 0 or st.st_mode & c.S_IFMT != c.S_IFDIR) return error.UnsafeRegistry;
    const d = c.opendir(dir.ptr) orelse return error.RegistryUnavailable;
    defer _ = c.closedir(d);
    var list: std.ArrayList(Session) = .empty;
    while (c.readdir(d)) |e| {
        const name = std.mem.sliceTo(e.*.d_name[0..], 0);
        if (name.len != 37 or !std.mem.endsWith(u8, name, ".sock")) continue;
        const path = try std.fmt.allocPrintSentinel(a, "{s}/{s}", .{ dir, name }, 0);
        if (c.lstat(path.ptr, &st) != 0 or st.st_uid != c.geteuid() or st.st_mode & c.S_IFMT != c.S_IFSOCK) continue;
        const lock = try std.fmt.allocPrintSentinel(a, "{s}/{s}.lock", .{ dir, name[0..32] }, 0);
        const fd = c.open(lock.ptr, c.O_RDONLY | c.O_NOFOLLOW | c.O_CLOEXEC);
        if (fd < 0) continue;
        defer _ = c.close(fd);
        if (c.flock(fd, c.LOCK_SH | c.LOCK_NB) == 0) continue;
        try list.append(a, .{ .id = try a.dupe(u8, name[0..32]), .path = path });
    }
    return list.items;
}
const Value = std.json.Value;
fn call(a: A, fd: c_int, id: u32, name: Str, args: anytype) !Value {
    const req = try std.json.Stringify.valueAlloc(a, .{ .jsonrpc = "2.0", .id = id, .method = "tools/call", .params = .{ .name = name, .arguments = args } }, .{});
    var rest: Str = try std.mem.concat(a, u8, &.{ req, "\n" });
    while (rest.len > 0) {
        const n = c.send(fd, rest.ptr, rest.len, c.MSG_NOSIGNAL);
        if (n <= 0) return error.Send;
        rest = rest[@intCast(n)..];
    }
    var line: std.ArrayList(u8) = .empty;
    while (line.items.len < 1024 * 1024) {
        var buf: [4096]u8 = undefined;
        const n = c.read(fd, &buf, buf.len);
        if (n <= 0) return error.SessionDisconnected;
        try line.appendSlice(a, buf[0..@intCast(n)]);
        if (line.items[line.items.len - 1] == '\n') {
            const Response = struct {
                result: ?struct {
                    isError: bool = false,
                    structuredContent: ?Value = null,
                    content: []const struct { text: ?Str = null } = &.{},
                } = null,
            };
            const msg = try std.json.parseFromSliceLeaky(Response, a, line.items, .{ .ignore_unknown_fields = true });
            const res = msg.result orelse return error.UnderpaintRejectedRequest;
            if (res.isError) return error.UnderpaintToolFailed;
            if (res.structuredContent) |data| return data;
            if (res.content.len == 0) return error.NoContent;
            return std.json.parseFromSliceLeaky(Value, a, res.content[0].text orelse return error.NoText, .{});
        }
    }
    return error.ResponseLimit;
}
pub fn deliver(a: A, id: Str, path: Str) !i64 {
    const list = try sessions(a);
    const target = for (list) |s| {
        if (std.mem.eql(u8, s.id, id)) break s;
    } else return error.SessionGone;
    var addr = std.mem.zeroes(c.struct_sockaddr_un);
    addr.sun_family = c.AF_UNIX;
    if (target.path.len >= addr.sun_path.len) return error.PathTooLong;
    @memcpy(addr.sun_path[0..target.path.len], target.path);
    const fd = c.socket(c.AF_UNIX, c.SOCK_STREAM | c.SOCK_CLOEXEC, 0);
    if (fd < 0) return error.Socket;
    defer _ = c.close(fd);
    const timeout = c.struct_timeval{ .tv_sec = 30, .tv_usec = 0 };
    _ = c.setsockopt(fd, c.SOL_SOCKET, c.SO_RCVTIMEO, &timeout, @sizeOf(c.struct_timeval));
    if (c.connect(fd, @ptrCast(&addr), @sizeOf(c.struct_sockaddr_un)) != 0) return error.SessionUnavailable;
    const info = try call(a, fd, 1, "documents", .{ .action = "create", .width = 640, .height = 360 });
    const Tabs = struct {
        bound: i64,
        tabs: []const struct { tab_id: i64, dirty: bool, document_id: u64, revision: u64 },
    };
    const bound = try std.json.parseFromValueLeaky(Tabs, a, info, .{ .ignore_unknown_fields = true });
    for (bound.tabs) |t| {
        if (t.tab_id != bound.bound) continue;
        if (t.dirty) return error.TabChanged;
        _ = try call(a, fd, 2, "load", .{ .path = path, .expected_document_id = t.document_id, .expected_revision = t.revision });
        const stack = try call(a, fd, 3, "layers", .{ .bounds = false });
        if (stack != .object) return error.IncompleteImport;
        const layers = stack.object.get("layers") orelse return error.IncompleteImport;
        if (layers != .array or layers.array.items.len != @import("scene.zig").layers.len) return error.IncompleteImport;
        return bound.bound;
    }
    return error.Unbound;
}
