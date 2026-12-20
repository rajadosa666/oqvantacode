//! Minimal runtime: runs one prompt through the provider and reports state and deltas.

const std = @import("std");
const task_mod = @import("task.zig");
const provider = @import("provider.zig");
const transport = @import("transport.zig");

pub const Config = struct {
    endpoint: []const u8,
    api_key: []const u8,
    model: []const u8,
};

pub const Sink = struct {
    context: *anyopaque,
    on_delta: *const fn (context: *anyopaque, text: []const u8) anyerror!void,
    on_state: *const fn (context: *anyopaque, state: task_mod.State) anyerror!void,
};

const StreamCtx = struct {
    sink: Sink,

    fn onChunk(self: *StreamCtx, chunk: provider.StreamChunk) anyerror!void {
        switch (chunk) {
            .text => |text| try self.sink.on_delta(self.sink.context, text),
            .done => {},
        }
    }
};

/// Moves the task to running, streams the answer, and reports each delta.
/// On failure the task moves to attention so errors are never hidden.
pub fn runPrompt(
    gpa: std.mem.Allocator,
    io: std.Io,
    task: *task_mod.Task,
    config: Config,
    prompt: []const u8,
    sink: Sink,
) !void {
    try task.transition(.running);
    try sink.on_state(sink.context, task.state);

    errdefer {
        task.transition(.attention) catch {};
        sink.on_state(sink.context, task.state) catch {};
    }

    const messages = [_]provider.Message{.{ .role = .user, .content = prompt }};
    var ctx: StreamCtx = .{ .sink = sink };
    try transport.streamChat(gpa, io, .{
        .endpoint = config.endpoint,
        .api_key = config.api_key,
        .model = config.model,
    }, &messages, &ctx, StreamCtx.onChunk);

    // The answer is ready for the developer to review; verification stays separate.
    try task.transition(.review);
    try sink.on_state(sink.context, task.state);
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
        try body.writer.writeAll("data: {\"choices\":[{\"delta\":{\"content\":\"Hi\"}}]}\n\n");
        try body.writer.writeAll("data: [DONE]\n\n");
        try body.end();
        try out_writer.interface.flush();
    }
};

const Collector = struct {
    text: std.ArrayList(u8) = .empty,
    running_seen: bool = false,
    attention_seen: bool = false,

    fn onDelta(context: *anyopaque, text: []const u8) anyerror!void {
        const self: *Collector = @ptrCast(@alignCast(context));
        try self.text.appendSlice(std.testing.allocator, text);
    }

    fn onState(context: *anyopaque, state: task_mod.State) anyerror!void {
        const self: *Collector = @ptrCast(@alignCast(context));
        if (state == .running) self.running_seen = true;
        if (state == .attention) self.attention_seen = true;
    }
};

test "runPrompt streams deltas into the sink and marks running" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;

    const address: std.Io.net.IpAddress = .{ .ip4 = .loopback(48372) };
    var listener = try address.listen(io, .{});
    defer listener.deinit(io);

    var server_ctx: TestServer = .{ .io = io, .listener = &listener };
    var future = io.async(TestServer.serve, .{&server_ctx});

    var collector: Collector = .{};
    defer collector.text.deinit(gpa);

    var task: task_mod.Task = .{};
    try runPrompt(gpa, io, &task, .{
        .endpoint = "http://127.0.0.1:48372/v1/chat/completions",
        .api_key = "test",
        .model = "m",
    }, "say hi", .{
        .context = @ptrCast(&collector),
        .on_delta = Collector.onDelta,
        .on_state = Collector.onState,
    });

    try std.testing.expectEqualStrings("Hi", collector.text.items);
    try std.testing.expect(collector.running_seen);
    try std.testing.expectEqual(task_mod.State.review, task.state);
    try std.testing.expect(!collector.attention_seen);

    try future.await(io);
}
