//! Native X11 front end. All layout and hit testing use the same logical space.
const std = @import("std");
const c = @import("c.zig").c;
const sky = @import("scene.zig");
const state = @import("state.zig");
const live = @import("live.zig");
const Text = [:0]const u8;
const paper = 0x19191f;
const panel = 0x212127;
const ink = 0xf9f1e8;
const muted = 0xb5b0b4;
const border = 0x3b393f;
const peach = 0xffa278;
const W = 1200;
const H = 804;
var ctx: *c.cairo_t = undefined;
var stack: sky.Stack = undefined;
var pixels: sky.Plane = undefined;
var thumbs: [4]sky.Plane = undefined;
var store: state.Store = undefined;
var model: state.State = undefined;
var selected: ?usize = null;
var drag: ?usize = null;
var session: ?[32]u8 = null;
var session_count: usize = 0;
var toast: [512]u8 = undefined;
var note: Text = "";
var until: i64 = 0;
var task: ?std.Thread = null;
var ready = std.atomic.Value(bool).init(false);
var result: [512]u8 = undefined;
var dirty = true;
fn f(v: anytype) f64 {
    return @floatFromInt(v);
}
fn color(rgb: u32) void {
    c.cairo_set_source_rgb(ctx, f(rgb >> 16) / 255, f(rgb >> 8 & 255) / 255, f(rgb & 255) / 255);
}
fn path(x: f64, y: f64, w: f64, h: f64, r: f64) void {
    const pi = std.math.pi;
    c.cairo_new_sub_path(ctx);
    c.cairo_arc(ctx, x + w - r, y + r, r, -0.5 * pi, 0);
    c.cairo_arc(ctx, x + w - r, y + h - r, r, 0, 0.5 * pi);
    c.cairo_arc(ctx, x + r, y + h - r, r, 0.5 * pi, pi);
    c.cairo_arc(ctx, x + r, y + r, r, pi, 1.5 * pi);
    c.cairo_close_path(ctx);
}
fn box(x: f64, y: f64, w: f64, h: f64, r: f64, col: u32) void {
    color(col);
    path(x, y, w, h, r);
    c.cairo_fill(ctx);
}
fn ring(x: f64, y: f64, w: f64, h: f64, r: f64, col: u32) void {
    color(col);
    path(x, y, w, h, r);
    c.cairo_set_line_width(ctx, 1.5);
    c.cairo_stroke(ctx);
}
fn dot(x: f64, y: f64, r: f64, col: u32) void {
    color(col);
    c.cairo_arc(ctx, x, y, r, 0, 2 * std.math.pi);
    c.cairo_fill(ctx);
}
fn label(x: f64, y: f64, size: f64, col: u32, t: Text) void {
    color(col);
    c.cairo_select_font_face(ctx, if (size >= 24) "Liberation Serif" else "DejaVu Sans", 0, if (size >= 24 or size == 11 or size == 14) c.CAIRO_FONT_WEIGHT_BOLD else c.CAIRO_FONT_WEIGHT_NORMAL);
    c.cairo_set_font_size(ctx, size);
    c.cairo_move_to(ctx, x, y);
    c.cairo_show_text(ctx, t.ptr);
}
fn paint(img: *sky.Plane, x: f64, y: f64, w: f64, h: f64, r: f64) void {
    const image = c.cairo_image_surface_create_for_data(@ptrCast(img), c.CAIRO_FORMAT_RGB24, sky.w, sky.h, sky.w * 4);
    defer c.cairo_surface_destroy(image);
    c.cairo_save(ctx);
    path(x, y, w, h, r);
    c.cairo_clip(ctx);
    c.cairo_translate(ctx, x, y);
    c.cairo_scale(ctx, w / sky.w, h / sky.h);
    c.cairo_set_source_surface(ctx, image, 0, 0);
    c.cairo_pattern_set_extend(c.cairo_get_source(ctx), c.CAIRO_EXTEND_PAD);
    c.cairo_pattern_set_filter(c.cairo_get_source(ctx), c.CAIRO_FILTER_BEST);
    c.cairo_paint(ctx);
    c.cairo_restore(ctx);
}
fn picture(s: sky.Scene, frame: usize, img: *sky.Plane) void {
    sky.render(s, frame, &stack);
    sky.composite(&stack, img);
    for (img) |*p| std.mem.swap(u8, &p.r, &p.b);
}
const Slider = struct { key: []const u8, title: Text, min: u8 = 0, max: u8 = 100 };
const controls = [_]Slider{
    .{ .key = "sun_x", .title = "Position" },
    .{ .key = "elevation", .title = "Elevation" },
    .{ .key = "radius", .title = "Sun size" },
    .{ .key = "glow", .title = "Glow" },
    .{ .key = "clouds", .title = "Cloud cover" },
    .{ .key = "peaks", .title = "Ridge height" },
    .{ .key = "waves", .title = "Waves" },
    .{ .key = "shimmer", .title = "Reflection" },
    .{ .key = "birds", .title = "Birds", .max = 12 },
    .{ .key = "boats", .title = "Sailboats", .max = 5 },
    .{ .key = "travel", .title = "Sun drift" },
    .{ .key = "seconds", .title = "Duration", .min = 2, .max = 24 },
    .{ .key = "pan", .title = "Pan" },
    .{ .key = "tilt", .title = "Tilt" },
    .{ .key = "zoom", .title = "End zoom", .min = 60, .max = 180 },
};
fn field(i: usize) *u8 {
    inline for (controls, 0..) |s, k| if (i == k) return &@field(model.scene, s.key);
    unreachable;
}
fn row(i: usize) f64 {
    return 155 + f(i) * 36 + @as(f64, if (i >= 4) 30 else 0) + @as(f64, if (i >= 10) 30 else 0) + @as(f64, if (i >= 12) 30 else 0);
}
fn draw(frame: usize) void {
    var buf: [180]u8 = undefined;
    box(0, 0, W, H, 0, paper);
    box(0, 77, W, 1, 0, border);
    dot(51, 37, 20, peach);
    for (0..4) |i| box(30, 37 + f(i) * 5, 42, 2 + f(i) * 0.5, 0, paper);
    label(85, 48, 30, ink, "Sunset Lab");
    label(272, 43, 12, muted, if (model.scene.boats > 0) "640 × 360   /   9 LAYERS" else "640 × 360   /   8 LAYERS");
    box(655, 20, 142, 38, 9, border);
    label(668, 44, 12, ink, std.fmt.bufPrintZ(&buf, "Seed  {d}", .{model.scene.seed}) catch "New seed");
    ring(811, 20, 175, 38, 9, border);
    if (session) |id| {
        dot(827, 39, 4, 0x93d6b2);
        label(840, 44, 12, ink, std.fmt.bufPrintZ(&buf, "Underpaint  {s}", .{id[0..6]}) catch unreachable);
    } else label(830, 44, 13, ink, if (session_count > 1) "Choose session" else "Local project");
    label(966, 43, 12, muted, "⌄");
    box(1000, 18, 168, 42, 10, peach);
    label(1021, 44, 14, paper, if (task != null) "Rendering..." else "Export layers  ↗");
    paint(&pixels, 32, 103, 800, 450, 12);
    box(32, 565, 800, 60, 12, panel);
    dot(64, 595, 19, peach);
    if (model.playing and frame < model.scene.poses() - 1) {
        box(58, 588, 4, 14, 1, paper);
        box(66, 588, 4, 14, 1, paper);
    } else {
        color(paper);
        c.cairo_move_to(ctx, 59, 587);
        c.cairo_line_to(ctx, 72, 595);
        c.cairo_line_to(ctx, 59, 603);
        c.cairo_fill(ctx);
    }
    const phase = f(frame) / f(model.scene.poses() - 1);
    label(102, 600, 13, ink, std.fmt.bufPrintZ(&buf, "{d:.2} s", .{phase * f(model.scene.seconds)}) catch unreachable);
    box(169, 593, 518, 4, 2, 0x48454e);
    box(169, 593, 518 * phase, 4, 0, peach);
    dot(169 + 518 * phase, 595, 6, ink);
    label(708, 600, 13, muted, std.fmt.bufPrintZ(&buf, "{d}.00 s", .{model.scene.seconds}) catch unreachable);
    label(767, 600, 11, peach, "Replay");
    label(32, 657, 11, muted, "COLOR STUDIES");
    for (&thumbs, 0..) |*thumb, i| {
        const x = 32 + 204 * f(i);
        const on = model.scene.palette == i;
        paint(thumb, x, 672, 188, 83, 8);
        if (on) ring(x - 3, 669, 194, 89, 11, peach);
        label(x, 779, 13, if (on) peach else ink, sky.names[i]);
    }
    box(860, 103, 308, 680, 14, panel);
    label(882, 136, 11, peach, "SUN");
    label(1094, 136, 12, muted, "Reset");
    label(882, 308, 11, peach, "LANDSCAPE");
    label(882, 554, 11, peach, "MOTION");
    label(882, 656, 11, peach, "CAMERA");
    for (controls, 0..) |ctl, i| {
        const y = row(i);
        const value = field(i).*;
        const t = f(value - ctl.min) / f(ctl.max - ctl.min);
        label(882, y, 13, ink, ctl.title);
        const suffix: Text = switch (i) {
            8, 9 => "",
            11 => " s",
            else => "%",
        };
        const reading = if (i == 12 or i == 13) std.fmt.bufPrintZ(&buf, "{d} {s}", .{ @abs(@as(i16, value) - 50) * 2, if (value == 50) "still" else if (i == 12) (if (value < 50) "left" else "right") else (if (value < 50) "down" else "up") }) catch unreachable else std.fmt.bufPrintZ(&buf, "{d}{s}", .{ value, suffix }) catch unreachable;
        label(1084, y, 13, if (selected == i) peach else muted, reading);
        box(883, y + 14, 261, 4, 2, 0x47464e);
        box(883, y + 14, 261 * t, 4, 0, peach);
        dot(883 + 261 * t, y + 16, if (selected == i) 7 else 5.5, if (selected == i) peach else ink);
    }
    if (task != null or until > state.now()) {
        box(48, 494, 768, 43, 8, paper);
        label(62, 521, 13, ink, if (task != null) "Preparing layers and animation cels..." else note);
    }
}
fn notify(t: Text) void {
    note = t;
    until = state.now() + 6500;
    dirty = true;
}
fn changeSession(cycle: bool) void {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const list = live.sessions(arena.allocator()) catch return notify("Cannot read the Underpaint registry");
    session_count = list.len;
    var next: ?[32]u8 = null;
    if (cycle) {
        if (session) |old| {
            for (list, 0..) |v, i| if (std.mem.eql(u8, v.id, &old) and i + 1 < list.len) {
                next = v.id[0..32].*;
                break;
            };
        } else if (list.len > 0) next = list[0].id[0..32].*;
        if (list.len == 0) notify("No live Underpaint session found. Export will save a local project.");
    } else if (list.len == 1) next = list[0].id[0..32].*;
    session = next;
    dirty = true;
}
fn exportTask(s: sky.Scene, target: ?[32]u8) void {
    defer ready.store(true, .release);
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const r = store.exportScene(arena.allocator(), s, if (target) |*v| v else null) catch |err| {
        _ = std.fmt.bufPrintZ(&result, "Export failed — {s}", .{@errorName(err)}) catch unreachable;
        return;
    };
    const file = std.fs.path.basename(r.path);
    if (r.tab) |tab| {
        _ = std.fmt.bufPrintZ(&result, "Opened {s} in Underpaint tab {d}. Select that tab to edit.", .{ file, tab }) catch unreachable;
    } else if (r.warning) |warning| {
        _ = std.fmt.bufPrintZ(&result, "Saved {s} locally. Live handoff failed — {s}", .{ file, warning }) catch unreachable;
    } else _ = std.fmt.bufPrintZ(&result, "Saved {s}", .{r.path}) catch std.fmt.bufPrintZ(&result, "Saved {s}", .{file}) catch unreachable;
}
fn commit() void {
    if (model.frame >= model.scene.poses() - 1) model.playing = false;
    store.save(&model) catch {
        model = store.snapshot() catch model;
        drag = null;
        notify("Scene changed elsewhere or could not be saved. Try again.");
    };
    dirty = true;
}
fn setDrag(i: usize, x: f64) void {
    if (i == controls.len) {
        selected = null;
        model.playing = false;
        model.frame = @intFromFloat(@round(std.math.clamp((x - 169) / 518, 0, 1) * f(model.scene.poses() - 1)));
    } else {
        const s = controls[i];
        field(i).* = s.min + @as(u8, @intFromFloat(@round(std.math.clamp((x - 883) / 261, 0, 1) * f(s.max - s.min))));
    }
}
fn click(x: f64, y: f64) void {
    if (y >= 18 and y <= 61) {
        if (x >= 1000 and x <= 1168 and task == null) {
            if (session_count > 1 and session == null) return notify("Choose an Underpaint session above first.");
            task = std.Thread.spawn(.{}, exportTask, .{ model.scene, session }) catch return notify("Could not start export");
            dirty = true;
            return;
        }
        if (x >= 811 and x <= 986) return changeSession(true);
        if (x >= 655 and x <= 797) {
            model.scene.seed = store.randomSeed();
            model.frame = 0;
            model.playing = true;
            return commit();
        }
    }
    if (x >= 1090 and x <= 1150 and y >= 112 and y <= 148) {
        model.scene = .{ .seed = store.randomSeed() };
        model.frame = 0;
        model.playing = true;
        return commit();
    }
    if (x >= 32 and x < 832 and y >= 666 and y < 788) {
        model.frame = model.current();
        model.scene.palette = @intFromFloat((x - 32) / 204);
        return commit();
    }
    if (y >= 567 and y <= 623) {
        if (x >= 751 and x <= 831 or (x >= 42 and x <= 89 and model.current() == model.scene.poses() - 1)) {
            model.frame = 0;
            model.playing = true;
            selected = null;
            return commit();
        }
        if (x >= 42 and x <= 89) {
            model.frame = model.current();
            model.playing = !model.playing;
            return commit();
        }
        if (x >= 157 and x <= 701) drag = controls.len;
    }
    if (x >= 870 and x < 1156) for (controls, 0..) |_, i| {
        if (@abs(y - row(i) - 16) < 16) {
            drag = i;
            selected = i;
            break;
        }
    };
    if (drag) |i| {
        model.frame = model.current();
        setDrag(i, x);
        commit();
    }
}

pub fn run(shared: state.Store) !void {
    store = shared;
    model = try store.snapshot();
    changeSession(false);
    const d = c.XOpenDisplay(null) orelse return error.NoDisplay;
    defer _ = c.XCloseDisplay(d);
    const screen = c.XDefaultScreen(d);
    var width: c_int = W;
    var height: c_int = H;
    const win = c.XCreateSimpleWindow(d, c.XRootWindow(d, screen), 60, 50, W, H, 0, 0, paper);
    _ = c.XStoreName(d, win, "Sunset Lab");
    _ = c.XSelectInput(d, win, c.ExposureMask | c.StructureNotifyMask | c.KeyPressMask | c.ButtonPressMask | c.ButtonReleaseMask | c.Button1MotionMask);
    var close = c.XInternAtom(d, "WM_DELETE_WINDOW", 0);
    _ = c.XSetWMProtocols(d, win, &close, 1);
    model.scene.seed = store.randomSeed();
    model.frame = 0;
    model.playing = true;
    try store.save(&model);
    _ = c.XMapWindow(d, win);
    const surface = c.cairo_xlib_surface_create(d, win, c.XDefaultVisual(d, screen), width, height);
    defer c.cairo_surface_destroy(surface);
    defer if (task) |thread| thread.join();
    for (&thumbs, 0..) |*p, i| picture(.{ .palette = @intCast(i) }, 0, p);
    var last: usize = sky.frames;
    var check: i64 = 0;
    var back = c.cairo_image_surface_create(c.CAIRO_FORMAT_RGB24, width, height);
    defer c.cairo_surface_destroy(back);
    while (true) {
        const scale = @min(f(width) / W, f(height) / H);
        const dx = (f(width) - W * scale) / 2;
        const dy = (f(height) - H * scale) / 2;
        while (c.XPending(d) > 0) {
            var e: c.XEvent = undefined;
            _ = c.XNextEvent(d, &e);
            switch (e.type) {
                c.ClientMessage => if (e.xclient.data.l[0] == close) return,
                c.ConfigureNotify => {
                    width = e.xconfigure.width;
                    height = e.xconfigure.height;
                    c.cairo_xlib_surface_set_size(surface, width, height);
                    c.cairo_surface_destroy(back);
                    back = c.cairo_image_surface_create(c.CAIRO_FORMAT_RGB24, width, height);
                    dirty = true;
                },
                c.Expose => dirty = true,
                c.ButtonPress => if (e.xbutton.button == 1) click((f(e.xbutton.x) - dx) / scale, (f(e.xbutton.y) - dy) / scale),
                c.ButtonRelease => drag = null,
                c.MotionNotify => if (drag) |i| {
                    model.frame = model.current();
                    setDrag(i, (f(e.xmotion.x) - dx) / scale);
                    commit();
                },
                c.KeyPress => {
                    const key = c.XLookupKeysym(&e.xkey, 0);
                    switch (key) {
                        c.XK_space => click(64, 590),
                        c.XK_Escape => return,
                        c.XK_Tab => {
                            selected = if (selected) |i| (i + 1) % controls.len else 0;
                            dirty = true;
                        },
                        c.XK_Left, c.XK_Right => {
                            model.frame = model.current();
                            if (selected) |i| {
                                const v = field(i);
                                v.* = if (key == c.XK_Left) @max(controls[i].min, v.* -| 1) else @min(controls[i].max, v.* + 1);
                            } else {
                                model.playing = false;
                                model.frame = if (key == c.XK_Left) model.frame -| 1 else @min(model.frame + 1, model.scene.poses() - 1);
                            }
                            commit();
                        },
                        else => {},
                    }
                },
                else => {},
            }
        }
        if (ready.load(.acquire)) {
            task.?.join();
            task = null;
            ready.store(false, .release);
            notify(std.mem.span(@as([*:0]const u8, @ptrCast(&result))));
        }
        if (state.now() >= check) {
            check = state.now() + 100;
            const value = try store.read();
            if (value.revision != model.revision) {
                model = value;
                dirty = true;
            }
        }
        if (until != 0 and state.now() > until) {
            until = 0;
            dirty = true;
        }
        const frame = model.current();
        if (frame != last or dirty) {
            picture(model.scene, frame, &pixels);
            ctx = c.cairo_create(back).?;
            color(paper);
            c.cairo_paint(ctx);
            c.cairo_translate(ctx, dx, dy);
            c.cairo_scale(ctx, scale, scale);
            draw(frame);
            c.cairo_destroy(ctx);
            const display = c.cairo_create(surface);
            c.cairo_set_source_surface(display, back, 0, 0);
            c.cairo_paint(display);
            c.cairo_destroy(display);
            c.cairo_surface_flush(surface);
            _ = c.XFlush(d);
            last = frame;
            dirty = false;
        }
        _ = c.usleep(8000);
    }
}
