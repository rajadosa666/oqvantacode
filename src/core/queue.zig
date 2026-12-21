//! Thread-safe queue so a background worker can push UI events while the UI loop drains them.
//! The UI drains events without blocking, so prompt and check work can run off the UI thread.

const std = @import("std");

pub const Event = union(enum) {
    prompt_started: []const u8,
    delta: []const u8,
    tool_started: []const u8,
    tool_output: []const u8,
    check_started: []const u8,
    check_finished: struct { passed: bool, exit_code: ?u8 },
    check_done,
    task_state: u8,
    error_msg: []const u8,
    done,
};

pub const Queue = struct {
    mutex: std.Io.Mutex,
    io: std.Io,
    events: std.ArrayList(Event) = .empty,
    gpa: std.mem.Allocator,

    fn lock(self: *Queue) void {
        self.mutex.lockUncancelable(self.io);
    }

    fn unlock(self: *Queue) void {
        self.mutex.unlock(self.io);
    }

    pub fn push(self: *Queue, event: Event) !void {
        self.lock();
        defer self.unlock();
        try self.events.append(self.gpa, event);
    }

    pub fn pop(self: *Queue) ?Event {
        self.lock();
        defer self.unlock();
        if (self.events.items.len == 0) return null;
        const first = self.events.orderedRemove(0);
        return first;
    }

    pub fn drain(self: *Queue, out: *std.ArrayList(Event)) !void {
        self.lock();
        defer self.unlock();
        for (self.events.items) |e| try out.append(self.gpa, e);
        self.events.clearRetainingCapacity();
    }

    pub fn deinit(self: *Queue) void {
        self.lock();
        defer self.unlock();
        for (self.events.items) |e| switch (e) {
            .prompt_started => |s| self.gpa.free(s),
            .delta => |s| self.gpa.free(s),
            .tool_started => |s| self.gpa.free(s),
            .tool_output => |s| self.gpa.free(s),
            .check_started => |s| self.gpa.free(s),
            .error_msg => |s| self.gpa.free(s),
            else => {},
        };
        self.events.deinit(self.gpa);
    }
};

test "queue push, pop, drain" {
    var q: Queue = .{ .mutex = .{ .state = .init(.unlocked) }, .io = std.testing.io, .gpa = std.testing.allocator };
    defer q.deinit();

    try q.push(.{ .delta = try std.fmt.allocPrint(q.gpa, "hi", .{}) });
    try q.push(.{ .done = {} });

    const first = q.pop() orelse unreachable;
    defer q.gpa.free(first.delta);
    try std.testing.expectEqualStrings("hi", first.delta);
    const second = q.pop().?;
    try std.testing.expectEqual(Event{ .done = {} }, second);
    try std.testing.expect(q.pop() == null);

    const boom = try std.fmt.allocPrint(q.gpa, "boom", .{});
    try q.push(.{ .error_msg = boom });
    var batch: std.ArrayList(Event) = .empty;
    defer batch.deinit(std.testing.allocator);
    try q.drain(&batch);
    defer q.gpa.free(batch.items[0].error_msg);
    try std.testing.expectEqual(@as(usize, 1), batch.items.len);
}
