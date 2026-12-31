//! Underpaint's native OpenRaster extension. Frames are 1-based exposures.
const std = @import("std");
const c = @import("c.zig").c;
const scene = @import("scene.zig");
const Zip = @import("archive.zig").Writer;
const A = std.mem.Allocator;
pub fn png(a: A, p: *const scene.Plane) ![]u8 {
    var im = std.mem.zeroes(c.png_image);
    im.version = c.PNG_IMAGE_VERSION;
    im.width = scene.w;
    im.height = scene.h;
    im.format = c.PNG_FORMAT_RGBA;
    defer c.png_image_free(&im);
    var size: usize = 0;
    if (c.png_image_write_to_memory(&im, null, &size, 0, p, 0, null) == 0) return error.Encode;
    const data = try a.alloc(u8, size);
    errdefer a.free(data);
    if (c.png_image_write_to_memory(&im, data.ptr, &size, 0, p, 0, null) == 0) return error.Encode;
    return a.realloc(data, size);
}
pub fn preview(a: A, s: scene.Scene, frame: usize) ![]u8 {
    const stack = try a.create(scene.Stack);
    defer a.destroy(stack);
    const pixels = try a.create(scene.Plane);
    defer a.destroy(pixels);
    scene.render(s, frame, stack);
    scene.composite(stack, pixels);
    return png(a, pixels);
}

pub fn write(io: std.Io, a: A, s: scene.Scene, path: []const u8) !void {
    const dir = std.Io.Dir.cwd();
    const file = try dir.createFile(io, path, .{ .exclusive = true });
    errdefer dir.deleteFile(io, path) catch {};
    defer file.close(io);
    var z = Zip{ .sink = .{ .file = .{ .io = io, .handle = file } }, .central = .init(a) };
    defer z.central.deinit();
    try z.add("mimetype", "application/x-underpaint");
    const stack = try a.create(scene.Stack);
    defer a.destroy(stack);
    const pixels = try a.create(scene.Plane);
    defer a.destroy(pixels);
    var xml = std.Io.Writer.Allocating.init(a);
    defer xml.deinit();
    const out = &xml.writer;
    try out.print("<image w=\"{d}\" h=\"{d}\" version=\"0.0.3\" underpaint-version=\"5\"><stack>", .{ scene.w, scene.h });
    const stride = @sizeOf(scene.Plane) + 4;
    var books: [scene.layers.len][]u8 = @splat(&.{});
    defer for (books) |b| a.free(b);
    for (scene.animated, 0..) |animated, i| if (animated) {
        books[i] = try a.alloc(u8, scene.frames * stride);
    };
    for (0..scene.frames) |frame| {
        scene.render(s, frame, stack);
        if (frame == 0) {
            scene.composite(stack, pixels);
            const merged = try png(a, pixels);
            defer a.free(merged);
            try z.add("mergedimage.png", merged);
        }
        for (books, 0..) |book, i| {
            if (frame == 0) {
                var buf: [40]u8 = undefined;
                const name = try std.fmt.bufPrint(&buf, "data/{d}.png", .{i});
                const image = try png(a, &stack[i]);
                defer a.free(image);
                try z.add(name, image);
            }
            if (book.len == 0) continue;
            const row = book[frame * stride ..][0..stride];
            std.mem.writeInt(u32, row[0..4], @intCast(1 + frame * s.seconds / 2), .little);
            @memcpy(row[4..], std.mem.asBytes(&stack[i]));
        }
    }
    for (0..books.len) |k| {
        const i = books.len - 1 - k;
        try out.print("<layer name=\"{s}\" src=\"data/{d}.png\" underpaint-id=\"{d}\" opacity=\"1\" visibility=\"visible\" composite-op=\"svg:src-over\"", .{ scene.layers[i], i, i + 1 });
        if (books[i].len > 0) {
            var buf: [40]u8 = undefined;
            const name = try std.fmt.bufPrint(&buf, "data/cels{d}.bin", .{i});
            try z.addCompressed(a, name, books[i]);
            try out.print(" underpaint-cels-v1=\"{s}\"", .{name});
        }
        try out.writeAll("/>");
    }
    try out.writeAll("</stack></image>");
    try z.add("stack.xml", xml.written());
    const length = @as(u32, s.seconds) * 24;
    const timeline = try std.json.Stringify.valueAlloc(a, .{ .fps = 24, .length = length, .first = 1, .last = length, .loop = true }, .{});
    defer a.free(timeline);
    try z.add("underpaint/timeline.json", timeline);
    const recipe = try std.json.Stringify.valueAlloc(a, s, .{});
    defer a.free(recipe);
    try z.add("sunset-lab/scene.json", recipe);
    try z.finish();
}
