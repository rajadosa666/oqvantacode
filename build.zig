const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const core = b.addModule("oqvanta", .{
        .root_source_file = b.path("src/core/root.zig"),
        .target = target,
    });

    const nanoui = b.dependency("nanoui", .{ .target = target, .optimize = optimize });
    const vaxis = b.dependency("vaxis", .{ .target = target, .optimize = optimize });

    const frontends = [_]struct { name: []const u8, ui_name: []const u8, ui: *std.Build.Module }{
        .{ .name = "tui", .ui_name = "vaxis", .ui = vaxis.module("vaxis") },
        .{ .name = "desktop", .ui_name = "nanoui", .ui = nanoui.module("nanoui") },
    };
    for (frontends) |frontend| {
        const exe = b.addExecutable(.{
            .name = b.fmt("oqvanta-{s}", .{frontend.name}),
            .root_module = b.createModule(.{
                .root_source_file = b.path(b.fmt("src/{s}/main.zig", .{frontend.name})),
                .target = target,
                .optimize = optimize,
                .imports = &.{
                    .{ .name = "oqvanta", .module = core },
                    .{ .name = frontend.ui_name, .module = frontend.ui },
                },
            }),
        });
        b.installArtifact(exe);
    }

    const core_tests = b.addTest(.{ .root_module = core });
    const test_step = b.step("test", "Run tests");
    test_step.dependOn(&b.addRunArtifact(core_tests).step);

    const app_tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/tui/app.zig"),
            .target = target,
            .imports = &.{
                .{ .name = "oqvanta", .module = core },
            },
        }),
    });
    test_step.dependOn(&b.addRunArtifact(app_tests).step);

    const desktop_tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/desktop/state.zig"),
            .target = target,
            .imports = &.{
                .{ .name = "oqvanta", .module = core },
            },
        }),
    });
    test_step.dependOn(&b.addRunArtifact(desktop_tests).step);
}
