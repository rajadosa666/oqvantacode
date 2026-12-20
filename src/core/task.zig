//! Task lifecycle. A state only becomes `verified` after a check actually ran and passed.

const std = @import("std");

pub const State = enum {
    queued,
    running,
    approval,
    waiting,
    checking,
    review,
    verified,
    attention,
    stopped,
};

/// Allowed transitions. `verified` and `stopped` are terminal.
/// `attention` means a check failed or the agent needs the developer.
pub fn canTransition(from: State, to: State) bool {
    return switch (from) {
        .queued => to == .running or to == .stopped,
        .running => to == .approval or to == .waiting or to == .checking or to == .review or to == .attention or to == .stopped,
        .approval => to == .running or to == .attention or to == .stopped,
        .waiting => to == .running or to == .stopped,
        .checking => to == .review or to == .attention or to == .stopped,
        .review => to == .verified or to == .attention or to == .running or to == .stopped,
        .attention => to == .running or to == .stopped,
        .verified, .stopped => false,
    };
}

/// What a check actually produced. Evidence is required to be `verified`.
pub const Evidence = struct {
    command: []const u8,
    exit_code: u8,
};

pub const Task = struct {
    state: State = .queued,
    evidence: ?Evidence = null,

    pub fn transition(self: *Task, to: State) error{InvalidTransition}!void {
        if (!canTransition(self.state, to)) return error.InvalidTransition;
        self.state = to;
    }

    /// Marks work done only with proof: `verified` needs a passing check.
    pub fn markVerified(self: *Task, evidence: Evidence) error{ InvalidTransition, NoEvidence }!void {
        if (evidence.command.len == 0 or evidence.exit_code != 0) return error.NoEvidence;
        self.evidence = evidence;
        try self.transition(.verified);
    }

    /// Records the real check result: pass moves to review, failure to attention.
    pub fn recordCheck(self: *Task, evidence: Evidence) error{InvalidTransition}!void {
        if (self.state != .checking) return error.InvalidTransition;
        self.evidence = evidence;
        const passed = evidence.command.len != 0 and evidence.exit_code == 0;
        try self.transition(if (passed) .review else .attention);
    }

    pub fn pause(self: *Task) error{InvalidTransition}!void {
        if (self.state != .running) return error.InvalidTransition;
        try self.transition(.waiting);
    }

    pub fn unpause(self: *Task) error{InvalidTransition}!void {
        if (self.state != .waiting) return error.InvalidTransition;
        try self.transition(.running);
    }

    pub fn cancel(self: *Task) error{InvalidTransition}!void {
        try self.transition(.stopped);
    }
};

test "happy path reaches verified with evidence" {
    var t: Task = .{};
    try t.transition(.running);
    try t.transition(.checking);
    try t.transition(.review);
    try t.markVerified(.{ .command = "zig build test", .exit_code = 0 });
    try std.testing.expectEqual(State.verified, t.state);
    try std.testing.expectEqualStrings("zig build test", t.evidence.?.command);
}

test "verified without a passing check is refused" {
    var t: Task = .{ .state = .review };
    try std.testing.expectError(error.NoEvidence, t.markVerified(.{ .command = "zig build test", .exit_code = 1 }));
    try std.testing.expectEqual(State.review, t.state);
    try std.testing.expect(t.evidence == null);
}

test "invalid transitions are rejected" {
    var t: Task = .{};
    try std.testing.expectError(error.InvalidTransition, t.transition(.verified));
    try std.testing.expectEqual(State.queued, t.state);
}

test "terminal states do not move" {
    try std.testing.expect(!canTransition(.verified, .running));
    try std.testing.expect(!canTransition(.stopped, .queued));
}

test "failed check is recorded as evidence and moves to attention" {
    var t: Task = .{ .state = .checking };
    try t.recordCheck(.{ .command = "zig build test", .exit_code = 2 });
    try std.testing.expectEqual(State.attention, t.state);
    try std.testing.expectEqual(@as(u8, 2), t.evidence.?.exit_code);
}

test "passing check moves checking to review with evidence" {
    var t: Task = .{ .state = .checking };
    try t.recordCheck(.{ .command = "zig build test", .exit_code = 0 });
    try std.testing.expectEqual(State.review, t.state);
    try std.testing.expectEqualStrings("zig build test", t.evidence.?.command);
}

test "pause, resume and cancel follow the lifecycle" {
    var t: Task = .{ .state = .running };
    try t.pause();
    try std.testing.expectEqual(State.waiting, t.state);
    try t.unpause();
    try std.testing.expectEqual(State.running, t.state);
    try t.cancel();
    try std.testing.expectEqual(State.stopped, t.state);
    try std.testing.expectError(error.InvalidTransition, t.cancel());
}
