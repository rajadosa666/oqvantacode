//! HTTP transport for OpenAI-compatible chat completions.
//! SSE lines are parsed incrementally as the response arrives.

const std = @import("std");
const provider = @import("provider.zig");

pub const Config = struct {
    endpoint: []const u8,
    api_key: []const u8,
    model: []const u8,
};

/// Reads SSE lines from `reader` and invokes `on_chunk` as text arrives.
/// Text slices live in `arena` during the call.
pub fn consumeStream(
    reader: *std.Io.Reader,
    arena: std.mem.Allocator,
    context: anytype,
    comptime on_chunk: fn (@TypeOf(context), provider.StreamChunk) anyerror!void,
) !void {
    while (true) {
        const line = reader.takeDelimiterInclusive('\n') catch |err| switch (err) {
            error.EndOfStream => break,
            else => return err,
        };
        const chunk = (try provider.parseStreamLine(arena, line)) orelse continue;
        try on_chunk(context, chunk);
        if (chunk == .done) break;
    }
}

/// Streams a chat completion, calling `on_chunk` for each delta and for `[DONE]`.
pub fn streamChat(
    gpa: std.mem.Allocator,
    io: std.Io,
    config: Config,
    messages: []const provider.Message,
    context: anytype,
    comptime on_chunk: fn (@TypeOf(context), provider.StreamChunk) anyerror!void,
) !void {
    const body = try std.json.Stringify.valueAlloc(gpa, provider.ChatRequest{
        .model = config.model,
        .messages = messages,
    }, .{});
    defer gpa.free(body);

    const auth = try std.fmt.allocPrint(gpa, "Bearer {s}", .{config.api_key});
    defer gpa.free(auth);

    const uri = try std.Uri.parse(config.endpoint);
    var client: std.http.Client = .{ .allocator = gpa, .io = io };
    defer client.deinit();

    var req = try client.request(.POST, uri, .{
        .headers = .{
            .authorization = .{ .override = auth },
            .content_type = .{ .override = "application/json" },
            .accept_encoding = .omit,
        },
    });
    defer req.deinit();

    req.transfer_encoding = .{ .content_length = body.len };
    var send = try req.sendBodyUnflushed(&.{});
    try send.writer.writeAll(body);
    try send.end();
    try req.connection.?.flush();

    var response = try req.receiveHead(&.{});
    if (response.head.status != .ok) return error.HttpStatus;

    var transfer_buffer: [64]u8 = undefined;
    const reader = response.reader(&transfer_buffer);

    var arena = std.heap.ArenaAllocator.init(gpa);
    defer arena.deinit();
    try consumeStream(reader, arena.allocator(), context, on_chunk);
}

const Collector = struct {
    gpa: std.mem.Allocator,
    text: std.ArrayList(u8) = .empty,
    done: bool = false,

    fn onChunk(self: *Collector, chunk: provider.StreamChunk) anyerror!void {
        switch (chunk) {
            .text => |t| try self.text.appendSlice(self.gpa, t),
            .done => self.done = true,
        }
    }
};

test "consumeStream yields deltas incrementally" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();

    const input =
        "data: {\"choices\":[{\"delta\":{\"content\":\"Hel\"}}]}\n" ++
        "\n" ++
        ": keep-alive\n" ++
        "data: {\"choices\":[{\"delta\":{\"content\":\"lo\"}}]}\n" ++
        "data: [DONE]\n";
    var reader = std.Io.Reader.fixed(input);

    var collector: Collector = .{ .gpa = std.testing.allocator };
    defer collector.text.deinit(std.testing.allocator);

    try consumeStream(&reader, arena.allocator(), &collector, Collector.onChunk);
    try std.testing.expectEqualStrings("Hello", collector.text.items);
    try std.testing.expect(collector.done);
}

test "streamChat compiles" {
    _ = &streamChat;
}
