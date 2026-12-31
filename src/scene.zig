const std = @import("std");
pub const w = 640;
pub const h = 360;
pub const frames = 48;
pub const layers = [_][:0]const u8{ "Sky", "Sun and halo", "Clouds", "Far peaks", "Headlands", "Sea", "Light on water", "Birds" };
pub const animated = [_]bool{ false, true, true, false, false, true, true, true };
pub const names = [_][:0]const u8{ "Apricot Bay", "Blue Hour", "Rose Quartz", "Golden Isles" };
// Zenith, middle, horizon, sunlight, cloud shadow, far shore, foreground, sea.
pub const palettes = [_][8]u32{
    .{ 0x423f86, 0xec7583, 0xffcb74, 0xfff9c6, 0x703d69, 0xb45b6e, 0x392c51, 0x352854 },
    .{ 0x101639, 0x5262aa, 0xf49892, 0xffe6cf, 0x312455, 0x644977, 0x1a1a40, 0x101834 },
    .{ 0x493170, 0xef5992, 0xffac9a, 0xffefbf, 0x833078, 0xb64783, 0x451e53, 0x392051 },
    .{ 0x324b66, 0xe68e53, 0xffdd80, 0xfffee8, 0x8d4a3f, 0xb7754f, 0x393444, 0x1d3548 },
};
pub const Scene = struct {
    seed: u32 = 713,
    palette: u8 = 0,
    sun_x: u8 = 59,
    elevation: u8 = 36,
    radius: u8 = 55,
    glow: u8 = 72,
    clouds: u8 = 52,
    peaks: u8 = 56,
    waves: u8 = 48,
    shimmer: u8 = 80,
    birds: u8 = 5,
    travel: u8 = 42,
    seconds: u8 = 6,
    pub fn valid(s: Scene) bool {
        return s.palette < 4 and s.sun_x <= 100 and s.elevation <= 100 and s.radius <= 100 and s.glow <= 100 and s.clouds <= 100 and s.peaks <= 100 and s.waves <= 100 and s.shimmer <= 100 and s.birds <= 12 and s.travel <= 100 and s.seconds >= 2 and s.seconds <= 12;
    }
};
pub const Pixel = extern struct { r: u8 = 0, g: u8 = 0, b: u8 = 0, a: u8 = 0 };
pub const Plane = [w * h]Pixel;
pub const Stack = [layers.len]Plane;
fn f(i: anytype) f32 {
    return @floatFromInt(i);
}
fn unit(x: f32) f32 {
    return @min(1, @max(0, x));
}
fn ease(x: f32) f32 {
    const t = unit(x);
    return t * t * (3 - 2 * t);
}
fn hash(x: u32) u32 {
    var n = x;
    n ^= n >> 16;
    n *%= 0x7feb352d;
    n ^= n >> 15;
    n *%= 0x846ca68b;
    return n ^ (n >> 16);
}
fn rand(n: u32) f32 {
    return f(hash(n) >> 8) / 16777216;
}
fn mix(a: f32, b: f32, t: f32) f32 {
    return a + t * (b - a);
}
fn noise(x: f32, y: f32, seed: u32) f32 {
    const i: u32 = @bitCast(@as(i32, @intFromFloat(@floor(x))));
    const j: u32 = @bitCast(@as(i32, @intFromFloat(@floor(y))));
    const k = seed +% i +% j *% 7919;
    const u = ease(x - @floor(x));
    return mix(mix(rand(k), rand(k +% 1), u), mix(rand(k +% 7919), rand(k +% 7920), u), ease(y - @floor(y)));
}
fn cloud(x: f32, y: f32, s: u32) f32 {
    return noise(x, y, s) * 0.49 + noise(2.2 * x, 2.3 * y, s +% 1) * 0.26 + noise(4.5 * x, 4.4 * y, s +% 2) * 0.15 + noise(10 * x, 10 * y, s +% 3) * 0.07 + noise(21 * x, 20 * y, s +% 4) * 0.03;
}
const Color = @Vector(3, f32);
fn rgb(n: u32) Color {
    return .{ f(n >> 16), f((n >> 8) & 255), f(n & 255) };
}
fn blend(a: Color, b: Color, t: f32) Color {
    return a + (b - a) * @as(Color, @splat(unit(t)));
}
fn byte(x: f32) u8 {
    return @intFromFloat(@max(0, @min(255, x + 0.5)));
}
fn pixel(col: Color, alpha: f32) Pixel {
    return .{ .r = byte(col[0]), .g = byte(col[1]), .b = byte(col[2]), .a = byte(255 * unit(alpha)) };
}
pub fn composite(stack: *const Stack, out: *Plane) void {
    out.* = stack[0];
    for (stack[1..]) |*plane| for (out, plane) |*dst, p| {
        if (p.a == 0) continue;
        if (p.a == 255) {
            dst.* = p;
            continue;
        }
        inline for (.{ "r", "g", "b" }) |k| @field(dst, k) = @intCast((@as(u32, @field(p, k)) * p.a + @as(u32, @field(dst, k)) * (255 - p.a) + 127) / 255);
    };
}
const horizon = 231;
pub fn render(s: Scene, frame: usize, stack: *Stack) void {
    const p = palettes[s.palette];
    const angle = f(frame % frames) * (2 * std.math.pi / f(frames));
    const wave = @sin(angle);
    const swell = @cos(angle);
    const light = rgb(p[3]);
    const sky = rgb(p[2]);
    const sx = f(s.sun_x) * 6.4 + wave * f(s.travel) * 0.25;
    const sy = horizon - 8 - f(s.elevation) * 1.63 + (1 - swell) * f(s.travel) * 0.53;
    const rad = 6 + f(s.radius) * 0.67;
    const seed = s.seed;
    for (stack) |*l| @memset(l, .{});
    for (0..horizon) |j| {
        const y = f(j);
        const t = y / horizon;
        const base = if (t < 0.6) blend(rgb(p[0]), rgb(p[1]), t / 0.6) else blend(rgb(p[1]), sky, (t - 0.6) / 0.4);
        for (0..w) |i| {
            const idx = j * w + i;
            const x = f(i);
            const dx = x - sx;
            const dy = y - sy;
            const d = @sqrt(dx * dx + dy * dy);
            const sun = unit(rad + 0.5 - d);
            const halo = unit(f(s.glow) * 0.011 / (1 + @max(0, d - rad) * 0.023));
            stack[0][idx] = pixel(base, 1);
            stack[1][idx] = pixel(blend(blend(sky, light, 0.2), light, sun), mix(halo, 1, sun));
            if (s.clouds > 0) {
                const u = (x + wave * 22 + y * 0.58) * 0.008;
                const v = y * 0.041 + 0.07 * swell + 0.0011 * x + 0.45 * noise(u, y * 0.022, seed);
                const n = cloud(u, v, seed);
                const density = n - 0.76 + 0.004 * f(s.clouds);
                const alpha = ease(density * 19) * ease((1 - t) * 6) * unit(f(s.clouds) * 0.1);
                const shade = blend(rgb(p[4]), rgb(p[1]), t * 0.74);
                const rim = ease(1 - density * 10) * (0.4 + 0.6 * t);
                stack[2][idx] = pixel(blend(shade, sky, rim), alpha * (0.77 - 0.27 * halo));
            }
        }
    }
    if (s.peaks != 0) for (0..w) |i| {
        const x = f(i) / w;
        for (0..2) |k| {
            const near = k == 1;
            const a = seed +% @as(u32, @intCast(217 * k));
            const shape = cloud(x * 5, 0.15, a);
            const edge = @abs(x - 0.54) * 2;
            const height = (if (near) edge * edge * 1.3 - 0.27 else edge * 0.72 + 0.07) + (shape - 0.5) * 1.25;
            const cut = horizon - f(s.peaks) * height * 1.34;
            for (0..horizon) |j| {
                const y = f(j);
                if (y + 1 < cut) continue;
                const fog = unit((y - cut) / 90);
                stack[3 + k][j * w + i] = pixel(blend(rgb(p[5 + k]), sky, if (near) 0.07 * fog else 0.32 * fog), unit(y + 0.5 - cut));
            }
        }
    };
    for (horizon..h) |j| {
        const y = f(j - horizon);
        const t = y / (h - horizon);
        const base = blend(blend(rgb(p[1]), sky, 0.32), rgb(p[7]), @sqrt(t));
        const scale = 0.48 + 1.4 * t;
        const row = y / (1 + 0.008 * y);
        for (0..w) |i| {
            const idx = j * w + i;
            const x = f(i);
            const n = noise(x / (23 * scale) + wave * 0.64, row * 0.96 + swell * 0.55, seed);
            const m = noise(x / (10 * scale) + swell, row * 3.3 - wave, seed +% 38);
            const ripple = (n - 0.5) * 0.72 + (m - 0.5) * 0.48;
            const r = ripple * f(s.waves) / 50;
            const dx = @abs(x - sx + 52 * r * scale);
            const width = rad * (0.75 + 0.35 * t) + 5;
            const path = unit(1 - dx / (width * 2));
            const sheen = unit(1 - dx / (width * 4));
            const glint = ease((path * 0.88 + r * 1.28 - 0.61 - t * 0.24) * 15);
            const strength = unit((horizon + rad - sy) / rad) * f(s.shimmer) * 0.01;
            stack[5][idx] = pixel(blend(blend(base, rgb(p[7]), -r), rgb(p[1]), r * 0.7), 1);
            stack[6][idx] = pixel(blend(sky, light, glint), strength * unit(0.55 * sheen * sheen + glint + 0.12 * r));
        }
    }
    for (0..s.birds) |b| {
        const k = seed +% @as(u32, @intCast(b * 53));
        const x0 = 60 + rand(k) * 170 + wave * 24;
        const y0 = 55 + rand(k +% 1) * 65 + 6 * @sin(angle + f(b));
        const span = 4 + rand(k +% 2) * 7;
        for (0..25) |u| {
            const dx = f(u) - 12;
            const t = @abs(dx) / span;
            if (t > 1) continue;
            const yy = y0 - @sin(t * 2.1) * span * (0.28 + 0.23 * @sin(angle * 3 + f(b))) + dx * 0.13;
            const center: usize = @intFromFloat(yy);
            for (center - 1..center + 3) |j| stack[7][j * w + @as(usize, @intFromFloat(x0 + dx))] = pixel(rgb(p[6]), unit(1.5 - 0.75 * t - @abs(f(j) - yy)));
        }
    }
}
test "deterministic loop and different middle pose" {
    const a = std.testing.allocator;
    const stack = try a.create(Stack);
    defer a.destroy(stack);
    const pixels = try a.create(Plane);
    defer a.destroy(pixels);
    render(.{}, 0, stack);
    composite(stack, pixels);
    const hash0 = std.hash.Crc32.hash(std.mem.asBytes(pixels));
    render(.{}, frames / 2, stack);
    composite(stack, pixels);
    try std.testing.expect(hash0 != std.hash.Crc32.hash(std.mem.asBytes(pixels)));
    render(.{}, frames, stack);
    composite(stack, pixels);
    try std.testing.expectEqual(hash0, std.hash.Crc32.hash(std.mem.asBytes(pixels)));
}
