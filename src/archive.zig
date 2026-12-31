//! Small ZIP32 profile for raster projects. Store already-compressed PNGs
//! directly. Adapted from Underpaint src/engine/archive.zig.
//! See docs/Underpaint-LICENSE.txt for the original MIT notice.
const std = @import("std");
const z = @cImport(@cInclude("zlib.h"));
const Bytes = []const u8;
const Allocator = std.mem.Allocator;
pub const max_bytes = 1536 * 1024 * 1024;
const limit = 64;
fn put(buf: []u8, p: usize, comptime T: type, n: usize) void {
    std.mem.writeInt(T, buf[p..][0..@sizeOf(T)], @intCast(n), .little);
}
pub const Writer = struct {
    sink: union(enum) { file: struct { io: std.Io, handle: std.Io.File }, memory: *std.Io.Writer },
    offset: usize = 0,
    count: usize = 0,
    central: std.Io.Writer.Allocating,
    fn emit(w: *Writer, b: Bytes) !void {
        switch (w.sink) {
            .file => |out| try out.handle.writeStreamingAll(out.io, b),
            .memory => |out| try out.writeAll(b),
        }
    }

    pub fn add(w: *Writer, name: Bytes, data: Bytes) !void {
        try w.writeEntry(name, data.len, std.hash.Crc32.hash(data), data);
    }

    fn writeEntry(w: *Writer, name: Bytes, length: usize, crc: u32, payload: Bytes) !void {
        if (w.count >= limit or w.offset + 30 + name.len + payload.len > max_bytes) return error.ProjectTooLarge;
        var block: [46]u8 = @splat(0);
        put(&block, 0, u32, 0x04034b50);
        put(&block, 4, u16, 20);
        put(&block, 8, u16, if (payload.len != length) 8 else 0);
        put(&block, 12, u16, 33);
        put(&block, 14, u32, crc);
        put(&block, 18, u32, payload.len);
        put(&block, 22, u32, length);
        put(&block, 26, u16, name.len);
        try w.emit(block[0..30]);
        try w.emit(name);
        try w.emit(payload);
        std.mem.copyBackwards(u8, block[6..32], block[4..30]);
        put(&block, 0, u32, 0x02014b50);
        put(&block, 42, u32, w.offset);
        try w.central.writer.writeAll(&block);
        try w.central.writer.writeAll(name);
        w.count += 1;
        w.offset += 30 + name.len + payload.len;
    }
    pub fn finish(w: *Writer) !void {
        var end: [22]u8 = @splat(0);
        if (w.offset + w.central.written().len + end.len > max_bytes) return error.ProjectTooLarge;
        put(&end, 0, u32, 0x06054b50);
        put(&end, 8, u16, w.count);
        put(&end, 10, u16, w.count);
        put(&end, 12, u32, w.central.written().len);
        put(&end, 16, u32, w.offset);
        try w.emit(w.central.written());
        try w.emit(&end);
    }
};

// Keep one stable DEFLATE stream per layer. Each frame is consumed once.
pub const Book = struct {
    stream: z.z_stream = std.mem.zeroes(z.z_stream),
    crc: std.hash.Crc32 = std.hash.Crc32.init(),
    bytes: std.ArrayList(u8) = .empty,
    pub fn start(b: *Book) !void {
        if (z.deflateInit2_(&b.stream, z.Z_BEST_SPEED, z.Z_DEFLATED, -15, 8, z.Z_DEFAULT_STRATEGY, z.ZLIB_VERSION, @sizeOf(z.z_stream)) != z.Z_OK) return error.Compression;
    }
    pub fn deinit(b: *Book, a: Allocator) void {
        if (b.stream.state != null) _ = z.deflateEnd(&b.stream);
        b.bytes.deinit(a);
    }
    pub fn push(b: *Book, a: Allocator, src: Bytes) !void {
        b.crc.update(src);
        b.stream.next_in = @constCast(src.ptr);
        b.stream.avail_in = @intCast(src.len);
        const flushing = src.len == 0;
        while (true) {
            var buf: [32768]u8 = undefined;
            b.stream.next_out = &buf;
            b.stream.avail_out = buf.len;
            const status = z.deflate(&b.stream, if (flushing) z.Z_FINISH else z.Z_NO_FLUSH);
            if (status != z.Z_OK and status != z.Z_STREAM_END) return error.Compression;
            try b.bytes.appendSlice(a, buf[0 .. buf.len - b.stream.avail_out]);
            if (status == z.Z_STREAM_END or (!flushing and b.stream.avail_in == 0)) break;
        }
    }
    pub fn finish(b: *Book, a: Allocator, w: *Writer, name: Bytes) !void {
        try b.push(a, "");
        if (b.bytes.items.len >= b.stream.total_in) return error.InvalidBook;
        try w.writeEntry(name, b.stream.total_in, b.crc.final(), b.bytes.items);
    }
};
