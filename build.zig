const std = @import("std");
pub fn build(b: *std.Build) void {
    const mod = b.createModule(.{ .root_source_file = b.path("src/main.zig"), .target = b.standardTargetOptions(.{}), .optimize = b.option(std.builtin.OptimizeMode, "optimize", "Optimization") orelse .ReleaseFast, .link_libc = true });
    for ([_][]const u8{ "x11", "cairo", "libpng", "z" }) |lib| mod.linkSystemLibrary(lib, .{});
    const exe = b.addExecutable(.{ .name = "sunset-lab", .root_module = mod });
    b.installArtifact(exe);
    const run = b.addRunArtifact(exe);
    if (b.args) |args| run.addArgs(args);
    b.step("run", "Launch Sunset Lab").dependOn(&run.step);
    b.step("test", "Run scene tests").dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = mod })).step);
}
