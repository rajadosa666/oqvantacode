const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const core = b.addModule("oqvanta", .{
        .root_source_file = b.path("src/core/root.zig"),
        .target = target,
    });

    const frontends = [_][]const u8{ "tui", "desktop" };
    for (frontends) |name| {
        const exe = b.addExecutable(.{
            .name = b.fmt("oqvanta-{s}", .{name}),
            .root_module = b.createModule(.{
                .root_source_file = b.path(b.fmt("src/{s}/main.zig", .{name})),
                .target = target,
                .optimize = optimize,
                .imports = &.{
                    .{ .name = "oqvanta", .module = core },
                },
            }),
        });
        b.installArtifact(exe);
    }

    const core_tests = b.addTest(.{ .root_module = core });
    const test_step = b.step("test", "Run core tests");
    test_step.dependOn(&b.addRunArtifact(core_tests).step);
}
