//! Project check commands from `.oqvanta/checks`: one command per line,
//! blank lines and lines starting with # are ignored.

const std = @import("std");
const tools = @import("tools.zig");

/// Reads `.oqvanta/checks` from the workspace. A missing file is an empty list.
pub fn load(gpa: std.mem.Allocator, io: std.Io, workspace: []const u8) !List {
    const text = tools.readFile(gpa, io, workspace, ".oqvanta/checks", 64 * 1024) catch |err| switch (err) {
        error.FileNotFound => return .{},
        else => return err,
    };
    defer gpa.free(text);
    var list: List = .{};
    parse(text, &list);
    return list;
}

pub const max_checks = 32;
pub const max_command_bytes = 256;

pub const List = struct {
    count: usize = 0,
    commands: [max_checks][max_command_bytes]u8 = undefined,
    lengths: [max_checks]usize = @splat(0),

    pub fn get(self: *const List, index: usize) []const u8 {
        return self.commands[index][0..self.lengths[index]];
    }
};

pub fn parse(text: []const u8, out: *List) void {
    out.count = 0;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t\r");
        if (line.len == 0 or line[0] == '#') continue;
        if (out.count == max_checks) break;
        const n = @min(line.len, max_command_bytes);
        @memcpy(out.commands[out.count][0..n], line[0..n]);
        out.lengths[out.count] = n;
        out.count += 1;
    }
}

test "parses commands, skips comments and trims whitespace" {
    var list: List = .{};
    parse("# checks\n\n  zig build test  \n# skip\nzig fmt --check src\n", &list);
    try std.testing.expectEqual(@as(usize, 2), list.count);
    try std.testing.expectEqualStrings("zig build test", list.get(0));
    try std.testing.expectEqualStrings("zig fmt --check src", list.get(1));
}

test "respects the check limit" {
    var list: List = .{};
    parse("a\na\na\na\na\na\na\na\na\na\na\na\na\na\na\na\na\na\na\na\na\na\na\na\na\na\na\na\na\na\na\na\na\na\na\na\n", &list);
    try std.testing.expectEqual(@as(usize, max_checks), list.count);
}
