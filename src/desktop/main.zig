const std = @import("std");
const nanoui = @import("nanoui");
const oqvanta = @import("oqvanta");

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    _ = try init.minimal.args.toSlice(arena);
    // Desktop UI entry point. Window content lands after the integration spike.
    const app = try nanoui.App.create(init, .{ .name = "Oqvanta" });
    defer app.destroy();
    const states = @typeInfo(oqvanta.task.State).@"enum".field_names.len;
    std.debug.print("oqvanta-desktop: core module loaded ({d} task states)\n", .{states});
}
