//! Versioned local session store. Sessions carry their client source.

const std = @import("std");
const protocol = @import("protocol.zig");
const task = @import("task.zig");

pub const version: u32 = 1;

pub const Session = struct {
    id: u64,
    kind: protocol.SessionKind,
    state: task.State = .queued,
    evidence: ?task.Evidence = null,
};

pub const Store = struct {
    version: u32 = version,
    sessions: []Session,
};

pub fn stringify(store: Store, writer: *std.Io.Writer) !void {
    try std.json.Stringify.value(store, .{}, writer);
}

/// Caller owns the returned slices; use an arena or free them.
pub fn parse(gpa: std.mem.Allocator, json: []const u8) !Store {
    const store = try std.json.parseFromSliceLeaky(Store, gpa, json, .{});
    if (store.version != version) return error.UnsupportedVersion;
    return store;
}

test "store round-trips sessions with evidence" {
    const gpa = std.testing.allocator;
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();

    const sessions = [_]Session{
        .{ .id = 1, .kind = .tui },
        .{
            .id = 2,
            .kind = .desktop,
            .state = .verified,
            .evidence = .{ .command = "zig build test", .exit_code = 0 },
        },
    };
    try stringify(.{ .sessions = &sessions }, &out.writer);

    const loaded = try parse(gpa, out.written());
    defer gpa.free(loaded.sessions);
    defer gpa.free(loaded.sessions[1].evidence.?.command);

    try std.testing.expectEqual(@as(usize, 2), loaded.sessions.len);
    try std.testing.expectEqual(protocol.SessionKind.desktop, loaded.sessions[1].kind);
    try std.testing.expectEqual(task.State.verified, loaded.sessions[1].state);
    try std.testing.expectEqualStrings("zig build test", loaded.sessions[1].evidence.?.command);
}

test "unknown store version is rejected" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    try std.testing.expectError(
        error.UnsupportedVersion,
        parse(arena.allocator(), "{\"version\":9,\"sessions\":[]}"),
    );
}
