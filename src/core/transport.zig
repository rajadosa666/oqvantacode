//! HTTP transport for OpenAI-compatible chat completions.
//! Returns the response body; SSE lines are parsed with provider.parseStreamLine.

const std = @import("std");
const provider = @import("provider.zig");

pub const Config = struct {
    endpoint: []const u8,
    api_key: []const u8,
    model: []const u8,
};

pub fn chat(gpa: std.mem.Allocator, io: std.Io, config: Config, messages: []const provider.Message) ![]u8 {
    const body = try std.json.Stringify.valueAlloc(gpa, provider.ChatRequest{
        .model = config.model,
        .messages = messages,
    }, .{});
    defer gpa.free(body);

    const auth = try std.fmt.allocPrint(gpa, "Bearer {s}", .{config.api_key});
    defer gpa.free(auth);

    var client: std.http.Client = .{ .allocator = gpa, .io = io };
    defer client.deinit();

    var out: std.Io.Writer.Allocating = .init(gpa);
    errdefer out.deinit();

    const result = try client.fetch(.{
        .location = .{ .url = config.endpoint },
        .method = .POST,
        .payload = body,
        .response_writer = &out.writer,
        .headers = .{
            .authorization = .{ .override = auth },
            .content_type = .{ .override = "application/json" },
        },
    });
    if (result.status != .ok) return error.HttpStatus;
    return out.toOwnedSlice();
}

test "transport compiles" {
    _ = &chat;
}
