const std = @import("std");
const oqvanta = @import("oqvanta");

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    _ = try init.minimal.args.toSlice(arena);
    // Desktop UI entry point. nanoui windowing is added after the integration spike.
    const states = @typeInfo(oqvanta.task.State).@"enum".field_names.len;
    std.debug.print("oqvanta-desktop: core module loaded ({d} task states)\n", .{states});
}
