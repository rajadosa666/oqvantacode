//! Redacts secret-looking values from output and logs before they reach the transcript.

const std = @import("std");

const markers = [_][]const u8{
    "sk-",
    "ghp_",
    "gho_",
    "github_pat_",
    "AIza",
    "Bearer ",
    "api_key=",
    "token=",
    "password=",
};

fn isDelimiter(c: u8) bool {
    return switch (c) {
        ' ', '\t', '\n', '\r', '"', '\'', '&', ',', ';', ')', '}', ']' => true,
        else => false,
    };
}

// shortcut: substring markers, upgrade to structured token detection if false positives matter.
pub fn redact(gpa: std.mem.Allocator, text: []const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);

    var i: usize = 0;
    while (i < text.len) {
        var found_at: ?usize = null;
        var found_len: usize = 0;
        for (markers) |marker| {
            if (std.mem.indexOfPos(u8, text, i, marker)) |pos| {
                if (found_at == null or pos < found_at.?) {
                    found_at = pos;
                    found_len = marker.len;
                }
            }
        }
        const at = found_at orelse {
            try out.appendSlice(gpa, text[i..]);
            break;
        };
        try out.appendSlice(gpa, text[i .. at + found_len]);
        var j = at + found_len;
        while (j < text.len and !isDelimiter(text[j])) j += 1;
        try out.appendSlice(gpa, "[redacted]");
        i = j;
    }
    return out.toOwnedSlice(gpa);
}

test "redacts secret markers" {
    const gpa = std.testing.allocator;
    const cases = [_]struct { in: []const u8, out: []const u8 }{
        .{ .in = "token sk-abc123XYZ done", .out = "token sk-[redacted] done" },
        .{ .in = "Authorization: Bearer ghp_secret123\n", .out = "Authorization: Bearer [redacted]\n" },
        .{ .in = "https://x?api_key=secret&a=1", .out = "https://x?api_key=[redacted]&a=1" },
        .{ .in = "plain text", .out = "plain text" },
    };
    for (cases) |c| {
        const got = try redact(gpa, c.in);
        defer gpa.free(got);
        try std.testing.expectEqualStrings(c.out, got);
    }
}
