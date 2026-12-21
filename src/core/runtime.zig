//! Minimal runtime: runs one prompt through the provider and reports state and deltas.

const std = @import("std");
const task_mod = @import("task.zig");
const provider = @import("provider.zig");
const transport = @import("transport.zig");
const tools = @import("tools.zig");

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
            .tool_call => {},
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

const ShellArgs = struct {
    command: []const u8,
};

const ToolAcc = struct {
    index: usize = 0,
    id: []const u8 = "",
    name: []const u8 = "",
    args: std.ArrayList(u8) = .empty,
};

const TurnCollector = struct {
    sink: Sink,
    arena: std.mem.Allocator,
    text: std.ArrayList(u8) = .empty,
    tool_calls: [4]ToolAcc = undefined,
    tool_count: usize = 0,

    fn onChunk(self: *TurnCollector, chunk: provider.StreamChunk) anyerror!void {
        switch (chunk) {
            .text => |t| {
                try self.text.appendSlice(self.arena, t);
                try self.sink.on_delta(self.sink.context, t);
            },
            .tool_call => |d| {
                var acc: ?*ToolAcc = null;
                for (self.tool_calls[0..self.tool_count]) |*c| {
                    if (c.index == d.index) acc = c;
                }
                if (acc == null) {
                    if (self.tool_count == self.tool_calls.len) return error.TooManyToolCalls;
                    acc = &self.tool_calls[self.tool_count];
                    acc.?.* = .{ .index = d.index };
                    self.tool_count += 1;
                }
                if (d.id) |id| acc.?.id = try self.arena.dupe(u8, id);
                if (d.name) |name| acc.?.name = try self.arena.dupe(u8, name);
                if (d.arguments) |args| try acc.?.args.appendSlice(self.arena, args);
            },
            .done => {},
        }
    }
};

/// Like runPrompt, but lets the model call the shell tool (up to 4 rounds) and
/// feeds each tool result back to the model.
pub fn runPromptWithTools(
    gpa: std.mem.Allocator,
    io: std.Io,
    task: *task_mod.Task,
    config: Config,
    workspace: []const u8,
    prompt: []const u8,
    sink: Sink,
) !void {
    try task.transition(.running);
    try sink.on_state(sink.context, task.state);

    var arena_state = std.heap.ArenaAllocator.init(gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    errdefer {
        task.transition(.attention) catch {};
        sink.on_state(sink.context, task.state) catch {};
    }

    var messages: std.ArrayList(provider.WireMessage) = .empty;
    try messages.append(arena, .{
        .role = "system",
        .content = "Use the shell tool to inspect or test the workspace when needed. Answer the user directly when done.",
    });
    try messages.append(arena, .{ .role = "user", .content = prompt });

    var rounds: usize = 0;
    while (rounds < 4) : (rounds += 1) {
        const body = try std.json.Stringify.valueAlloc(arena, provider.ToolChatRequest{
            .model = config.model,
            .messages = messages.items,
            .tools = &.{provider.shell_tool},
        }, .{ .emit_null_optional_fields = false });

        var turn: TurnCollector = .{ .sink = sink, .arena = arena };
        try transport.streamChatBody(
            gpa,
            io,
            config.endpoint,
            config.api_key,
            body,
            &turn,
            TurnCollector.onChunk,
        );

        if (turn.tool_count == 0) break;

        var calls_out: std.ArrayList(provider.WireCallOut) = .empty;
        for (turn.tool_calls[0..turn.tool_count]) |acc| {
            try calls_out.append(arena, .{
                .id = acc.id,
                .function = .{ .name = acc.name, .arguments = acc.args.items },
            });
        }
        try messages.append(arena, .{
            .role = "assistant",
            .content = if (turn.text.items.len > 0) turn.text.items else null,
            .tool_calls = calls_out.items,
        });

        for (turn.tool_calls[0..turn.tool_count]) |acc| {
            if (acc.name.len == 0 or !std.mem.eql(u8, acc.name, "shell")) {
                try messages.append(arena, .{
                    .role = "tool",
                    .tool_call_id = acc.id,
                    .content = "unknown tool",
                });
                continue;
            }
            const parsed = std.json.parseFromSliceLeaky(ShellArgs, arena, acc.args.items, .{
                .ignore_unknown_fields = true,
            }) catch {
                try messages.append(arena, .{
                    .role = "tool",
                    .tool_call_id = acc.id,
                    .content = "invalid tool arguments",
                });
                continue;
            };
            var shell = try tools.runShell(gpa, io, workspace, parsed.command, 120_000);
            defer shell.deinit(gpa);
            const output = try std.fmt.allocPrint(arena, "exit {d}\n{s}\n{s}", .{
                shell.exit_code orelse 255,
                shell.stdout,
                shell.stderr,
            });
            try messages.append(arena, .{
                .role = "tool",
                .tool_call_id = acc.id,
                .content = output,
            });
        }
    }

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

const TestToolServer = struct {
    io: std.Io,
    listener: *std.Io.net.Server,
    calls: usize = 0,

    fn serve(self: *TestToolServer) anyerror!void {
        while (self.calls < 2) {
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
            if (self.calls == 0) {
                try body.writer.writeAll(
                    "data: {\"choices\":[{\"delta\":{\"tool_calls\":[{\"index\":0,\"id\":\"call_1\"," ++
                        "\"function\":{\"name\":\"shell\",\"arguments\":\"{\\\"command\\\":\\\"echo hi\\\"}\"}}]}}]}\n\n",
                );
            } else {
                try body.writer.writeAll("data: {\"choices\":[{\"delta\":{\"content\":\"done\"}}]}\n\n");
            }
            try body.writer.writeAll("data: [DONE]\n\n");
            try body.end();
            try out_writer.interface.flush();
            self.calls += 1;
        }
    }
};

test "runPromptWithTools executes a shell call and returns the final text" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;

    const address: std.Io.net.IpAddress = .{ .ip4 = .loopback(48373) };
    var listener = try address.listen(io, .{});
    defer listener.deinit(io);

    var server_ctx: TestToolServer = .{ .io = io, .listener = &listener };
    var future = io.async(TestToolServer.serve, .{&server_ctx});
    defer _ = future.cancel(io) catch {};

    var collector: Collector = .{};
    defer collector.text.deinit(gpa);

    var task: task_mod.Task = .{};
    runPromptWithTools(gpa, io, &task, .{
        .endpoint = "http://127.0.0.1:48373/v1/chat/completions",
        .api_key = "test",
        .model = "m",
    }, ".", "say hi", .{
        .context = @ptrCast(&collector),
        .on_delta = Collector.onDelta,
        .on_state = Collector.onState,
    }) catch |err| {
        std.debug.print("runPromptWithTools error: {s}\n", .{@errorName(err)});
        return err;
    };

    try std.testing.expectEqualStrings("done", collector.text.items);
    try std.testing.expectEqual(task_mod.State.review, task.state);
    try std.testing.expectEqual(@as(usize, 2), server_ctx.calls);

    try future.await(io);
}
