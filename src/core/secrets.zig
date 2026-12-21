//! Stores the provider API key in a user-only file, never in the transcript.

const std = @import("std");

pub const dir_name = ".oqvanta";
pub const file_name = "api_key";

// shortcut: POSIX permission bits only; add a keychain path for other OSes.
pub fn saveApiKey(
    gpa: std.mem.Allocator,
    io: std.Io,
    workspace: []const u8,
    key: []const u8,
) !void {
    const cwd = std.Io.Dir.cwd();
    const dir_path = try std.fs.path.join(gpa, &.{ workspace, dir_name });
    defer gpa.free(dir_path);
    try cwd.createDirPath(io, dir_path);

    const path = try std.fs.path.join(gpa, &.{ workspace, dir_name, file_name });
    defer gpa.free(path);
    try cwd.writeFile(io, .{
        .sub_path = path,
        .data = key,
        .flags = .{ .permissions = @fromBackingInt(@intCast(0o600)), .truncate = true },
    });
}

pub fn loadApiKey(gpa: std.mem.Allocator, io: std.Io, workspace: []const u8) ![]u8 {
    const path = try std.fs.path.join(gpa, &.{ workspace, dir_name, file_name });
    defer gpa.free(path);
    return std.Io.Dir.cwd().readFileAlloc(io, path, gpa, .limited(4096));
}

test "api key round-trips through the user-only file" {
    const gpa = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();

    const root = try std.fmt.allocPrint(gpa, ".zig-cache/tmp/{s}", .{tmp.sub_path[0..]});
    defer gpa.free(root);

    try saveApiKey(gpa, std.testing.io, root, "sk-test-secret");
    const loaded = try loadApiKey(gpa, std.testing.io, root);
    defer gpa.free(loaded);
    try std.testing.expectEqualStrings("sk-test-secret", loaded);
}
