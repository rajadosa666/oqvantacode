//! Desktop view state, pure and testable. Drawing lives in main.zig.

const std = @import("std");
const oqvanta = @import("oqvanta");

pub const Panel = enum { workspace, timeline, plan, diff };
const frames = [_][]const u8{ "|", "/", "-", "\\" };

pub const EntryKind = enum { prompt, assistant, tool, output, check, info };
pub const max_timeline = 64;
pub const max_entry_bytes = 160;

pub const Entry = struct {
    kind: EntryKind,
    len: usize = 0,
    buf: [max_entry_bytes]u8 = undefined,

    pub fn text(self: *const Entry) []const u8 {
        return self.buf[0..self.len];
    }
};

pub const ViewState = struct {
    task: oqvanta.task.Task = .{ .state = .running },
    panel: Panel = .workspace,
    reduce_motion: bool = false,
    model: ?[]const u8 = null,
    diff_summary: ?[]const u8 = null,

    timeline: [max_timeline]Entry = undefined,
    timeline_len: usize = 0,
    frame: usize = 0,
    check_buf: [256]u8 = undefined,
    check_len: usize = 0,

    pub fn working(self: *const ViewState) bool {
        return self.task.state == .running or self.task.state == .checking;
    }

    pub fn animating(self: *const ViewState) bool {
        return !self.reduce_motion and self.working();
    }

    pub fn tick(self: *ViewState) void {
        if (self.animating()) self.frame +%= 1;
    }

    pub fn spinText(self: *ViewState) []const u8 {
        if (self.reduce_motion or !self.working()) return "|";
        self.frame +%= 1;
        return frames[self.frame % frames.len];
    }

    pub fn showPanel(self: *ViewState, panel: Panel) void {
        self.panel = panel;
    }

    pub fn pause(self: *ViewState) void {
        self.task.pause() catch {};
    }

    pub fn unpause(self: *ViewState) void {
        self.task.unpause() catch {};
    }

    pub fn stop(self: *ViewState) void {
        self.task.cancel() catch {};
    }

    pub fn approve(self: *ViewState) void {
        if (self.task.state == .approval) self.task.transition(.running) catch {};
    }

    pub fn deny(self: *ViewState) void {
        if (self.task.state == .approval) self.task.transition(.attention) catch {};
    }

    pub fn toggleMotion(self: *ViewState) void {
        self.reduce_motion = !self.reduce_motion;
    }

    pub fn setCheckCommand(self: *ViewState, text: []const u8) void {
        const n = @min(text.len, self.check_buf.len);
        @memcpy(self.check_buf[0..n], text[0..n]);
        self.check_len = n;
    }

    pub fn checkCommand(self: *const ViewState) []const u8 {
        return self.check_buf[0..self.check_len];
    }

    pub fn applyCheckResult(self: *ViewState, passed: bool, exit_code: ?u8) void {
        if (self.task.state != .checking) {
            if (self.task.state == .queued or self.task.state == .attention or self.task.state == .review) {
                self.task.transition(.running) catch {};
            }
            if (self.task.state == .running) self.task.transition(.checking) catch {};
        }
        if (self.task.state != .checking) return;
        const evidence: oqvanta.task.Evidence = .{
            .command = self.checkCommand(),
            .exit_code = exit_code orelse 255,
        };
        self.task.recordCheck(evidence) catch {};
        self.pushEntry(.check, if (passed) "check passed" else "check failed");
    }

    pub fn statusText(self: *const ViewState) []const u8 {
        return switch (self.task.state) {
            .queued => "queued",
            .running => "running",
            .approval => "approval needed",
            .waiting => "waiting",
            .checking => "checking",
            .review => "review",
            .verified => "verified",
            .attention => "attention",
            .stopped => "stopped",
        };
    }

    pub fn pushEntry(self: *ViewState, kind: EntryKind, text_in: []const u8) void {
        if (self.timeline_len == max_timeline) return;
        var entry: Entry = .{ .kind = kind };
        const n = @min(text_in.len, max_entry_bytes);
        @memcpy(entry.buf[0..n], text_in[0..n]);
        entry.len = n;
        self.timeline[self.timeline_len] = entry;
        self.timeline_len += 1;
    }

    pub fn appendAssistant(self: *ViewState, delta: []const u8) void {
        if (self.timeline_len == 0 or self.timeline[self.timeline_len - 1].kind != .assistant) {
            self.pushEntry(.assistant, "");
        }
        const entry = &self.timeline[self.timeline_len - 1];
        const n = @min(max_entry_bytes - entry.len, delta.len);
        @memcpy(entry.buf[entry.len..][0..n], delta[0..n]);
        entry.len += n;
    }

    pub fn onDelta(context: *anyopaque, delta: []const u8) anyerror!void {
        const self: *ViewState = @ptrCast(@alignCast(context));
        self.appendAssistant(delta);
    }

    pub fn onState(context: *anyopaque, state: oqvanta.task.State) anyerror!void {
        const self: *ViewState = @ptrCast(@alignCast(context));
        self.task.state = state;
    }

    pub fn sink(self: *ViewState) oqvanta.runtime.Sink {
        return .{ .context = @ptrCast(self), .on_delta = onDelta, .on_state = onState };
    }
};

test "panels and task controls in desktop state" {
    var s: ViewState = .{};
    s.showPanel(.plan);
    try std.testing.expectEqual(Panel.plan, s.panel);
    s.pause();
    try std.testing.expectEqual(oqvanta.task.State.waiting, s.task.state);
    s.unpause();
    try std.testing.expectEqual(oqvanta.task.State.running, s.task.state);
    s.task.state = .approval;
    s.approve();
    try std.testing.expectEqual(oqvanta.task.State.running, s.task.state);
    s.stop();
    try std.testing.expectEqual(oqvanta.task.State.stopped, s.task.state);
    try std.testing.expectEqualStrings("stopped", s.statusText());
}

test "streamed deltas fill the desktop timeline" {
    var s: ViewState = .{};
    const sink = s.sink();
    try sink.on_delta(sink.context, "Hel");
    try sink.on_delta(sink.context, "lo");
    try std.testing.expectEqual(@as(usize, 1), s.timeline_len);
    try std.testing.expectEqualStrings("Hello", s.timeline[0].text());
}

test "desktop waiting spinner respects reduce motion" {
    var s: ViewState = .{};
    try std.testing.expect(s.animating());
    const first = s.spinText();
    const second = s.spinText();
    try std.testing.expect(!std.mem.eql(u8, first, second));

    s.toggleMotion();
    try std.testing.expect(!s.animating());
    try std.testing.expectEqualStrings("|", s.spinText());
    s.tick();
    try std.testing.expectEqualStrings("|", s.spinText());
}
