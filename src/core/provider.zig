//! OpenAI-compatible chat completions: request encoding and SSE stream parsing.

const std = @import("std");

pub const Role = enum { system, user, assistant };

pub const Message = struct {
    role: Role,
    content: []const u8,
};

pub const ChatRequest = struct {
    model: []const u8,
    messages: []const Message,
    stream: bool = true,
};

pub fn encodeRequest(request: ChatRequest, writer: *std.Io.Writer) !void {
    try std.json.Stringify.value(request, .{}, writer);
}

pub const StreamChunk = union(enum) {
    text: []const u8,
    done,
};

const WireDelta = struct {
    content: ?[]const u8 = null,
};

const WireChoice = struct {
    delta: WireDelta = .{},
};

const WireChunk = struct {
    choices: []const WireChoice = &.{},
};

/// Returns null for lines that carry no text. Text slices live in `arena`.
pub fn parseStreamLine(arena: std.mem.Allocator, line: []const u8) !?StreamChunk {
    const trimmed = std.mem.trim(u8, line, " \t\r\n");
    if (!std.mem.startsWith(u8, trimmed, "data:")) return null;
    const payload = std.mem.trim(u8, trimmed["data:".len..], " \t");
    if (std.mem.eql(u8, payload, "[DONE]")) return .done;
    const chunk = try std.json.parseFromSliceLeaky(
        WireChunk,
        arena,
        payload,
        .{ .ignore_unknown_fields = true },
    );
    if (chunk.choices.len == 0) return null;
    const content = chunk.choices[0].delta.content orelse return null;
    return .{ .text = content };
}

test "request encodes as OpenAI chat completions JSON" {
    const gpa = std.testing.allocator;
    var out: std.Io.Writer.Allocating = .init(gpa);
    defer out.deinit();

    const messages = [_]Message{
        .{ .role = .system, .content = "be brief" },
        .{ .role = .user, .content = "hi" },
    };
    try encodeRequest(.{ .model = "m", .messages = &messages }, &out.writer);

    try std.testing.expectEqualStrings(
        "{\"model\":\"m\",\"messages\":[{\"role\":\"system\",\"content\":\"be brief\"},{\"role\":\"user\",\"content\":\"hi\"}],\"stream\":true}",
        out.written(),
    );
}

test "stream lines parse text deltas and done" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();

    const chunk = try parseStreamLine(
        a,
        "data: {\"id\":\"x\",\"choices\":[{\"index\":0,\"delta\":{\"content\":\"Hel\"}}]}",
    );
    try std.testing.expect(chunk != null);
    try std.testing.expectEqualStrings("Hel", chunk.?.text);

    const done = try parseStreamLine(a, "data: [DONE]");
    try std.testing.expect(done.? == .done);

    try std.testing.expect(try parseStreamLine(a, "data: {\"choices\":[{\"delta\":{}}]}") == null);
    try std.testing.expect(try parseStreamLine(a, ": keep-alive") == null);
    try std.testing.expect(try parseStreamLine(a, "") == null);
}
