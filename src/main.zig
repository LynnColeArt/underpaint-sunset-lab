const std = @import("std");
const project = @import("project.zig");
pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const store = try @import("state.zig").Store.init(init);
    defer _ = @import("c.zig").c.close(store.lock);
    if (args.len == 1) return @import("ui.zig").run(store);
    if (args.len == 2 and std.mem.eql(u8, args[1], "mcp")) return @import("mcp.zig").serve(store);
    if (args.len == 3 and std.mem.eql(u8, args[1], "render")) return project.write(init.io, init.gpa, (try store.snapshot()).scene, args[2]);
    return error.ExpectedMcpOrRenderPath;
}
test {
    _ = @import("scene.zig");
    _ = @import("state.zig");
}
