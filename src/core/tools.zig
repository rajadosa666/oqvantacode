//! Oqvanta tools: direct file tools stay inside the workspace; shell runs natively
//! with a timeout and its output is redacted. Not an OS sandbox.

const std = @import("std");
const redact = @import("redact.zig");

pub const max_output_bytes: usize = 64 * 1024;

/// True when `path` is relative and cannot escape the workspace root.
pub fn isWorkspaceRelative(path: []const u8) bool {
    if (path.len == 0) return false;
    if (std.fs.path.isAbsolute(path)) return false;
    var depth: usize = 0;
    var parts = std.mem.splitScalar(u8, path, '/');
    while (parts.next()) |part| {
        if (part.len == 0 or std.mem.eql(u8, part, ".")) continue;
        if (std.mem.eql(u8, part, "..")) {
            if (depth == 0) return false;
            depth -= 1;
        } else {
            depth += 1;
        }
    }
    return true;
}

fn fullPath(gpa: std.mem.Allocator, root: []const u8, path: []const u8) ![]u8 {
    if (!isWorkspaceRelative(path)) return error.OutsideWorkspace;
    return std.fs.path.join(gpa, &.{ root, path });
}

pub fn readFile(gpa: std.mem.Allocator, io: std.Io, root: []const u8, path: []const u8, limit: usize) ![]u8 {
    const full = try fullPath(gpa, root, path);
    defer gpa.free(full);
    return std.Io.Dir.cwd().readFileAlloc(io, full, gpa, .limited(limit));
}

pub fn writeFile(gpa: std.mem.Allocator, io: std.Io, root: []const u8, path: []const u8, data: []const u8) !void {
    const full = try fullPath(gpa, root, path);
    defer gpa.free(full);
    try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = full, .data = data });
}

pub fn searchFiles(gpa: std.mem.Allocator, io: std.Io, root: []const u8, needle: []const u8) ![][]u8 {
    var dir = try std.Io.Dir.cwd().openDir(io, root, .{ .iterate = true });
    defer dir.close(io);
    var walker = try dir.walk(gpa);
    defer walker.deinit();
    var hits: std.ArrayList([]u8) = .empty;
    errdefer {
        for (hits.items) |hit| gpa.free(hit);
        hits.deinit(gpa);
    }
    while (try walker.next(io)) |entry| {
        if (entry.kind != .file) continue;
        if (needle.len != 0 and std.mem.indexOf(u8, entry.path, needle) == null) continue;
        try hits.append(gpa, try gpa.dupe(u8, entry.path));
    }
    return hits.toOwnedSlice(gpa);
}

pub const ShellResult = struct {
    exit_code: ?u8,
    stdout: []u8,
    stderr: []u8,

    pub fn deinit(self: *ShellResult, gpa: std.mem.Allocator) void {
        gpa.free(self.stdout);
        gpa.free(self.stderr);
    }
};

/// Runs `command` with `sh -c` in `cwd`. Timeout and cancellation surface as errors,
/// never as a zero exit code. Output is redacted.
pub fn runShell(gpa: std.mem.Allocator, io: std.Io, cwd: []const u8, command: []const u8, timeout_ms: i64) !ShellResult {
    const result = try std.process.run(gpa, io, .{
        .argv = &.{ "sh", "-c", command },
        .cwd = .{ .path = cwd },
        .stdout_limit = .limited(max_output_bytes),
        .stderr_limit = .limited(max_output_bytes),
        .timeout = .{ .duration = .{
            .raw = .fromMilliseconds(timeout_ms),
            .clock = .awake,
        } },
    });
    const stdout = try redact.redact(gpa, result.stdout);
    errdefer gpa.free(stdout);
    const stderr = try redact.redact(gpa, result.stderr);
    gpa.free(result.stdout);
    gpa.free(result.stderr);
    const exit_code: ?u8 = switch (result.term) {
        .exited => |code| code,
        else => null,
    };
    return .{ .exit_code = exit_code, .stdout = stdout, .stderr = stderr };
}

test "workspace-relative paths reject escapes" {
    try std.testing.expect(isWorkspaceRelative("src/main.zig"));
    try std.testing.expect(isWorkspaceRelative("a/../b"));
    try std.testing.expect(!isWorkspaceRelative("../outside"));
    try std.testing.expect(!isWorkspaceRelative("a/../../outside"));
    try std.testing.expect(!isWorkspaceRelative("/etc/passwd"));
    try std.testing.expect(!isWorkspaceRelative(""));
}

test "file tools refuse paths outside the workspace" {
    try std.testing.expectError(error.OutsideWorkspace, readFile(std.testing.allocator, std.testing.io, ".", "../x", 1024));
    try std.testing.expectError(error.OutsideWorkspace, writeFile(std.testing.allocator, std.testing.io, ".", "../x", "data"));
}

test "shell runs, reports exit code and redacts output" {
    const gpa = std.testing.allocator;
    var ok = try runShell(gpa, std.testing.io, ".", "echo sk-abc123", 5000);
    defer ok.deinit(gpa);
    try std.testing.expectEqual(@as(?u8, 0), ok.exit_code);
    try std.testing.expectEqualStrings("sk-[redacted]\n", ok.stdout);

    var fail = try runShell(gpa, std.testing.io, ".", "exit 3", 5000);
    defer fail.deinit(gpa);
    try std.testing.expectEqual(@as(?u8, 3), fail.exit_code);
}

test "shell timeout stops the process and is not disguised" {
    try std.testing.expectError(error.Timeout, runShell(std.testing.allocator, std.testing.io, ".", "sleep 5", 150));
}

test "cancelling a running shell stops it" {
    const io = std.testing.io;
    var future = io.async(runShell, .{ std.testing.allocator, io, ".", "sleep 5", 60_000 });
    try io.sleep(std.Io.Duration.fromMilliseconds(100), .awake);
    const result = future.cancel(io);
    try std.testing.expectError(error.Canceled, result);
}

test "file tools read, write and search inside a temporary workspace" {
    const gpa = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();

    const root = try std.fmt.allocPrint(gpa, ".zig-cache/tmp/{s}", .{tmp.sub_path[0..]});
    defer gpa.free(root);

    try writeFile(gpa, std.testing.io, root, "hello.txt", "hi there");
    const data = try readFile(gpa, std.testing.io, root, "hello.txt", 1024);
    defer gpa.free(data);
    try std.testing.expectEqualStrings("hi there", data);

    const hits = try searchFiles(gpa, std.testing.io, root, "hello");
    defer {
        for (hits) |hit| gpa.free(hit);
        gpa.free(hits);
    }
    try std.testing.expectEqual(@as(usize, 1), hits.len);
    try std.testing.expectEqualStrings("hello.txt", hits[0]);
}
