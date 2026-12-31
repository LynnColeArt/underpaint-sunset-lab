const std = @import("std");
pub const w = 640;
pub const h = 360;
pub const frames = 96;
pub const layers = [_][:0]const u8{ "Sky", "Sun and halo", "Clouds", "Far peaks", "Headlands", "Sea", "Light on water", "Birds", "Sailboats" };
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
    seconds: u8 = 12,
    boats: u8 = 0,
    pan: u8 = 60,
    tilt: u8 = 50,
    zoom: u8 = 115,
    pub fn count(s: Scene) usize {
        return layers.len - @as(usize, @intFromBool(s.boats == 0));
    }
    pub fn poses(s: Scene) usize {
        return @min(frames, @as(usize, s.seconds) * 24);
    }
    pub fn valid(s: Scene) bool {
        return s.palette < 4 and s.sun_x <= 100 and s.elevation <= 100 and s.radius <= 100 and s.glow <= 100 and s.clouds <= 100 and s.peaks <= 100 and s.waves <= 100 and s.shimmer <= 100 and s.birds <= 12 and s.travel <= 100 and s.seconds >= 2 and s.seconds <= 24 and s.pan <= 100 and s.tilt <= 100 and s.zoom >= 60 and s.zoom <= 180 and s.boats <= 5;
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
const night = [_]u32{ 0x060d24, 0x202550, 0x885372, 0xff9360, 0x131933, 0x302c4e, 0x0e1025, 0x080e24 };
fn coord(x: f32) usize {
    return @intFromFloat(@max(0, x));
}

pub fn render(s: Scene, frame: usize, stack: *Stack) void {
    const time = unit(f(frame) / f(s.poses() - 1));
    const move = ease(time);
    const dusk = ease((time - 0.19) / 0.81);
    const zoom = mix(1, f(s.zoom) / 100, move);
    const pan = (f(s.pan) - 50) * 3.4 * move;
    const horizon = @round(231 + (f(s.tilt) - 50) * 1.5 * move);
    const line = coord(horizon);
    var p: [8]Color = undefined;
    for (&p, palettes[s.palette], night) |*dst, start, end| dst.* = blend(rgb(start), rgb(end), dusk);
    const angle = time * 12;
    const wave = @sin(angle);
    const swell = @cos(angle);
    const light = p[3];
    const sky = p[2];
    const sx = f(s.sun_x) * 6.4 + time * f(s.travel) * 0.65;
    const rad = 6 + f(s.radius) * 0.67;
    const sy = mix(231 - 8 - f(s.elevation) * 1.63, 231 + rad + 12, unit(time * 1.2));
    const seed = s.seed;
    for (stack) |*l| @memset(l, .{});
    for (0..line) |j| {
        const y = 231 + (f(j) - horizon) / zoom;
        const t = unit(y / 231);
        const base = if (t < 0.6) blend(p[0], p[1], t / 0.6) else blend(p[1], sky, (t - 0.6) / 0.4);
        for (0..w) |i| {
            const idx = j * w + i;
            const x = 320 + (f(i) - 320) / zoom + pan;
            const dx = x - sx;
            const dy = y - sy;
            const d = @sqrt(dx * dx + dy * dy);
            const sun = unit((rad - d) * zoom + 0.5);
            const halo = unit(f(s.glow) * 0.011 / (1 + @max(0, d - rad) * 0.023));
            stack[0][idx] = pixel(base, 1);
            stack[1][idx] = pixel(blend(blend(sky, light, 0.2), light, sun), mix(halo * (1 - dusk), 1, sun));
            if (s.clouds > 0) {
                const u = (x + time * 85 + y * 0.58) * 0.008;
                const v = y * 0.041 + 0.07 * swell + 0.0011 * x + 0.45 * noise(u, y * 0.022, seed);
                const n = cloud(u, v, seed);
                const density = n - 0.76 + 0.004 * f(s.clouds);
                const alpha = ease(density * 19) * ease((1 - t) * 6) * unit(f(s.clouds) * 0.1);
                const shade = blend(p[4], p[1], t * 0.74);
                const rim = ease(1 - density * 10) * (0.4 + 0.6 * t);
                stack[2][idx] = pixel(blend(shade, sky, rim), alpha * (0.77 - 0.27 * halo));
            }
        }
    }
    if (s.peaks != 0) for (0..w) |i| {
        for (0..2) |k| {
            const near = k == 1;
            const x = (320 + (f(i) - 320) / zoom + pan * @as(f32, if (near) 1.45 else 1.08)) / w;
            const a = seed +% @as(u32, @intCast(217 * k));
            const shape = cloud(x * 5, 0.15, a);
            const edge = @abs(x - 0.54) * 2;
            const height = (if (near) edge * edge * 1.3 - 0.27 else edge * 0.72 + 0.07) + (shape - 0.5) * 1.25;
            const cut = horizon - zoom * f(s.peaks) * height * 1.34;
            for (0..line) |j| {
                const y = f(j);
                if (y + 1 < cut) continue;
                const fog = unit((y - cut) / 90);
                stack[3 + k][j * w + i] = pixel(blend(p[5 + k], sky, if (near) 0.07 * fog else 0.32 * fog), unit(y + 0.5 - cut));
            }
        }
    };
    for (line..h) |j| {
        const y = f(j - line) / zoom;
        const t = unit(y / 129);
        const base = blend(blend(p[1], sky, 0.32), p[7], @sqrt(t));
        const scale = 0.48 + 1.4 * t;
        const row = y / (1 + 0.008 * y);
        for (0..w) |i| {
            const idx = j * w + i;
            const x = 320 + (f(i) - 320) / zoom + pan;
            const n = noise(x / (23 * scale) + wave * 0.64, row * 0.96 + swell * 0.55, seed);
            const m = noise(x / (10 * scale) + swell, row * 3.3 - wave, seed +% 38);
            const ripple = (n - 0.5) * 0.72 + (m - 0.5) * 0.48;
            const r = ripple * f(s.waves) / 50;
            const dx = @abs(x - sx + 52 * r * scale);
            const width = rad * (0.75 + 0.35 * t) + 5;
            const path = unit(1 - dx / (width * 2));
            const sheen = unit(1 - dx / (width * 4));
            const glint = ease((path * 0.88 + r * 1.28 - 0.61 - t * 0.24) * 15);
            const strength = unit((231 + rad - sy) / rad) * f(s.shimmer) * 0.01;
            stack[5][idx] = pixel(blend(blend(base, p[7], -r), p[1], r * 0.7), 1);
            stack[6][idx] = pixel(blend(sky, light, glint), strength * unit(0.55 * sheen * sheen + glint + 0.12 * r));
        }
    }
    for (0..s.birds) |b| {
        const k = seed +% @as(u32, @intCast(b * 53));
        const x0 = 320 + (60 + rand(k) * 170 + time * (1040 + rand(k +% 3) * 140) - 320 - pan * 1.2) * zoom;
        const y0 = horizon + (55 + rand(k +% 1) * 65 + 7 * @sin(angle + f(b)) - 231) * zoom;
        const span = (5 + rand(k +% 2) * 7) * zoom;
        const beat = @sin(time * (68 + 12 * rand(k)) + f(b) * 3.2);
        if (x0 - span >= w or x0 + span < 0) continue;
        for (coord(x0 - span)..@min(w, coord(x0 + span + 1))) |i| {
            const dx = f(i) - x0;
            const t = @abs(dx) / span;
            if (t > 1) continue;
            const yy = y0 - span * (0.29 * @sin(t * 2.8) + 0.65 * beat * t) + dx * 0.09;
            if (yy < 0 or yy >= h) continue;
            for (coord(yy - 2)..@min(h, coord(yy + 3))) |j| stack[7][j * w + i] = pixel(p[6], unit(1.65 - 0.8 * t - @abs(f(j) - yy)));
        }
    }
    for (0..s.boats) |b| {
        const n = seed +% @as(u32, @intCast(739 * b));
        const depth = 0.25 + 0.7 * rand(n +% 17);
        const cx = 320 + zoom * ((f(b) + 0.28 + rand(n) * 0.32) * w / f(s.boats) - 320 + time * 58 - pan * (1 + depth * 0.4));
        const cy = horizon + zoom * (depth * 43 + @sin(angle * 1.5 + f(b)));
        const size = (12 + depth * 24) * zoom;
        if (cx < -size or cx > w + size) continue;
        for (coord(cy - size - 2)..@min(h, coord(cy + size * 0.65))) |j| {
            const y = (cy - f(j)) / size;
            for (coord(cx - size)..@min(w, coord(cx + size))) |i| {
                const x = (f(i) - cx) / size;
                const mast = @abs(x) < 0.65 / size and y > 0 and y < 1;
                const hull = y >= 0 and y < 0.105 and @abs(x) < 0.35 + y;
                const sail = y > 0.15 and ((x < -0.03 and x > -0.39 * (1 - y)) or (x > 0.03 and x < 0.49 * (0.8 - y)));
                const lamp = @abs(x) < 1.2 / size and @abs(y - 0.96) < 1.4 / size and dusk > 0.45;
                const wake = y < 0 and @abs(x + 0.12 * noise(f(j), angle, n)) < 0.35 + y * 0.5;
                if (lamp or hull or mast or sail or wake)
                    stack[8][j * w + i] = pixel(if (lamp) rgb(0xffcf78) else if (sail) blend(p[5], p[3], (1 - dusk) * 0.67) else p[6], if (wake) 0.45 * (1 + y) else 1);
            }
        }
    }
}
test "deterministic sunset and different middle pose" {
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
    render(.{}, frames - 1, stack);
    for (stack[7]) |bird| try std.testing.expectEqual(0, bird.a);
    try std.testing.expect(stack[0][0].b < 50);
    render(.{ .seed = 4294967295, .boats = 5, .pan = 100, .tilt = 100, .zoom = 180, .birds = 12 }, frames - 1, stack);
    render(.{}, 0, stack);
    composite(stack, pixels);
    try std.testing.expectEqual(hash0, std.hash.Crc32.hash(std.mem.asBytes(pixels)));
}
