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

const TestServer = struct {
    io: std.Io,
    listener: *std.Io.net.Server,

    fn serve(self: *TestServer) anyerror!void {
        const stream = try self.listener.accept(self.io);
        defer stream.close(self.io);

        var in_buf: [4096]u8 = undefined;
        var out_buf: [4096]u8 = undefined;
        var in_reader: std.Io.net.Stream.Reader = .init(stream, self.io, &in_buf);
        var out_writer: std.Io.net.Stream.Writer = .init(stream, self.io, &out_buf);

        var server = std.http.Server.init(&in_reader.interface, &out_writer.interface);
        var req = try server.receiveHead();
        var chunk_buf: [512]u8 = undefined;
        var body = try req.respondStreaming(&chunk_buf, .{
            .respond_options = .{ .keep_alive = false },
        });
        try body.writer.writeAll("data: {\"choices\":[{\"delta\":{\"content\":\"Hel\"}}]}\n\n");
        try body.writer.writeAll("data: {\"choices\":[{\"delta\":{\"content\":\"lo\"}}]}\n\n");
        try body.writer.writeAll("data: [DONE]\n\n");
        try body.end();
        try out_writer.interface.flush();
    }
};

test "streamChat streams SSE from a local server" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;

    // shortcut: fixed localhost port, use an ephemeral port once the net API exposes the bound address.
    const address: std.Io.net.IpAddress = .{ .ip4 = .loopback(48371) };
    var listener = try address.listen(io, .{});
    defer listener.deinit(io);

    var server_ctx: TestServer = .{ .io = io, .listener = &listener };
    var future = io.async(TestServer.serve, .{&server_ctx});

    const messages = [_]provider.Message{.{ .role = .user, .content = "hi" }};
    var collector: Collector = .{ .gpa = gpa };
    defer collector.text.deinit(gpa);

    try streamChat(gpa, io, .{
        .endpoint = "http://127.0.0.1:48371/v1/chat/completions",
        .api_key = "test",
        .model = "m",
    }, &messages, &collector, Collector.onChunk);

    try std.testing.expectEqualStrings("Hello", collector.text.items);
    try std.testing.expect(collector.done);

    try future.await(io);
}

test "live provider stream (skipped without OQVANTA_TEST_API_KEY)" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;

    const api_key = std.testing.environ.getAlloc(gpa, "OQVANTA_TEST_API_KEY") catch |err| switch (err) {
        error.EnvironmentVariableMissing => return error.SkipZigTest,
        else => return err,
    };
    defer gpa.free(api_key);
    if (api_key.len == 0) return error.SkipZigTest;

    const messages = [_]provider.Message{.{ .role = .user, .content = "Reply with one word: ok" }};
    var collector: Collector = .{ .gpa = gpa };
    defer collector.text.deinit(gpa);

    try streamChat(gpa, io, .{
        .endpoint = "https://api.inferway.ai/v1/chat/completions",
        .api_key = api_key,
        .model = "qwen/qwen4-35b-a3b-uncensored",
    }, &messages, &collector, Collector.onChunk);

    try std.testing.expect(collector.text.items.len > 0);
    try std.testing.expect(collector.done);
    std.debug.print("live provider stream ok: {d} bytes, done={}\n", .{ collector.text.items.len, collector.done });
}
