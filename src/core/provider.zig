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
    tool_call: ToolCallDelta,
    done,
};

pub const ToolCallDelta = struct {
    index: usize = 0,
    id: ?[]const u8 = null,
    name: ?[]const u8 = null,
    arguments: ?[]const u8 = null,
};

const WireFunction = struct {
    name: ?[]const u8 = null,
    arguments: ?[]const u8 = null,
};

const WireToolCall = struct {
    index: usize = 0,
    id: ?[]const u8 = null,
    function: ?WireFunction = null,
};

const WireDelta = struct {
    content: ?[]const u8 = null,
    tool_calls: []const WireToolCall = &.{},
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
    const delta = chunk.choices[0].delta;
    if (delta.content) |content| return .{ .text = content };
    if (delta.tool_calls.len > 0) {
        const call = delta.tool_calls[0];
        return .{ .tool_call = .{
            .index = call.index,
            .id = call.id,
            .name = if (call.function) |f| f.name else null,
            .arguments = if (call.function) |f| f.arguments else null,
        } };
    }
    return null;
}

pub const WireMessage = struct {
    role: []const u8,
    content: ?[]const u8 = null,
    tool_call_id: ?[]const u8 = null,
    tool_calls: ?[]const WireCallOut = null,
};

pub const WireCallOut = struct {
    id: []const u8,
    type: []const u8 = "function",
    function: WireFunctionOut,
};

pub const WireFunctionOut = struct {
    name: []const u8,
    arguments: []const u8,
};

const ShellParameters = struct {
    type: []const u8 = "object",
    properties: struct { command: struct { type: []const u8 = "string" } = .{} } = .{},
    required: []const []const u8 = &.{"command"},
};

pub const ToolDef = struct {
    type: []const u8 = "function",
    function: struct {
        name: []const u8,
        description: []const u8,
        parameters: ShellParameters = .{},
    },
};

pub const shell_tool = ToolDef{ .function = .{
    .name = "shell",
    .description = "Run a shell command in the workspace",
} };

pub const ToolChatRequest = struct {
    model: []const u8,
    messages: []const WireMessage,
    tools: []const ToolDef,
    stream: bool = true,
};

pub fn encodeToolRequest(request: ToolChatRequest, writer: *std.Io.Writer) !void {
    try std.json.Stringify.value(request, .{ .emit_null_optional_fields = false }, writer);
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

test "tool call deltas parse" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();

    const line =
        "data: {\"choices\":[{\"delta\":{\"tool_calls\":[{\"index\":0,\"id\":\"c1\"," ++
        "\"function\":{\"name\":\"shell\",\"arguments\":\"{\\\"command\\\"\"}}]}}]}\n";
    const chunk = try parseStreamLine(a, line);
    try std.testing.expect(chunk != null);
    const tc = chunk.?.tool_call;
    try std.testing.expectEqualStrings("c1", tc.id.?);
    try std.testing.expectEqualStrings("shell", tc.name.?);
    try std.testing.expectEqualStrings("{\"command\"", tc.arguments.?);
}

test "tool request encodes without null fields" {
    var out: std.Io.Writer.Allocating = .init(std.testing.allocator);
    defer out.deinit();

    const messages = [_]WireMessage{.{ .role = "user", .content = "hi" }};
    try encodeToolRequest(.{
        .model = "m",
        .messages = &messages,
        .tools = &.{shell_tool},
    }, &out.writer);

    const json = out.written();
    try std.testing.expect(std.mem.indexOf(u8, json, "\"tools\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, json, "\"shell\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, json, "tool_call_id") == null);
}
