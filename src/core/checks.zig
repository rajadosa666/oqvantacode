//! Verification loop: run a real check, record its command and exit code as
//! evidence, and let `verified` follow only from a passing check.

const std = @import("std");
const task_mod = @import("task.zig");
const tools = @import("tools.zig");

pub const CheckResult = struct {
    evidence: task_mod.Evidence,
    stdout: []u8,
    stderr: []u8,
    passed: bool,

    pub fn deinit(self: *CheckResult, gpa: std.mem.Allocator) void {
        gpa.free(self.stdout);
        gpa.free(self.stderr);
    }
};

/// Runs `command` in `workspace` and records the result on a task in `checking`.
/// Timeout, cancellation and shell errors propagate; nothing is marked passed.
pub fn runCheck(
    gpa: std.mem.Allocator,
    io: std.Io,
    task: *task_mod.Task,
    workspace: []const u8,
    command: []const u8,
    timeout_ms: i64,
) !CheckResult {
    if (task.state != .checking) return error.NotChecking;

    var shell_result = try tools.runShell(gpa, io, workspace, command, timeout_ms);
    errdefer shell_result.deinit(gpa);

    // A process killed by a signal has no exit code; count it as failed, not passed.
    const exit_code: u8 = shell_result.exit_code orelse 255;
    const evidence: task_mod.Evidence = .{ .command = command, .exit_code = exit_code };
    try task.recordCheck(evidence);

    return .{
        .evidence = evidence,
        .stdout = shell_result.stdout,
        .stderr = shell_result.stderr,
        .passed = exit_code == 0,
    };
}

/// Human-readable evidence block for the task; `none` when no check ran.
pub fn summarize(gpa: std.mem.Allocator, task: *const task_mod.Task) ![]u8 {
    const ev = task.evidence orelse return gpa.dupe(u8, "no checks recorded");
    return std.fmt.allocPrint(
        gpa,
        "check: {s}\nexit code: {d}\ntask state: {s}\n",
        .{ ev.command, ev.exit_code, @tagName(task.state) },
    );
}

test "passing check records evidence and allows verified" {
    const gpa = std.testing.allocator;
    var task: task_mod.Task = .{ .state = .checking };

    var result = try runCheck(gpa, std.testing.io, &task, ".", "exit 0", 5000);
    defer result.deinit(gpa);
    try std.testing.expect(result.passed);
    try std.testing.expectEqual(task_mod.State.review, task.state);
    try std.testing.expectEqual(@as(u8, 0), task.evidence.?.exit_code);

    try task.markVerified(task.evidence.?);
    try std.testing.expectEqual(task_mod.State.verified, task.state);

    const text = try summarize(gpa, &task);
    defer gpa.free(text);
    try std.testing.expect(std.mem.indexOf(u8, text, "exit 0") != null);
    try std.testing.expect(std.mem.indexOf(u8, text, "verified") != null);
}

test "failing check moves to attention and never verifies" {
    const gpa = std.testing.allocator;
    var task: task_mod.Task = .{ .state = .checking };

    var result = try runCheck(gpa, std.testing.io, &task, ".", "exit 2", 5000);
    defer result.deinit(gpa);
    try std.testing.expect(!result.passed);
    try std.testing.expectEqual(task_mod.State.attention, task.state);
    try std.testing.expectEqual(@as(u8, 2), task.evidence.?.exit_code);
    try std.testing.expectError(error.NoEvidence, task.markVerified(task.evidence.?));
    try std.testing.expect(task.state != .verified);
}

test "checks require the checking state and timeout leaves no evidence" {
    const gpa = std.testing.allocator;
    var task: task_mod.Task = .{ .state = .running };
    try std.testing.expectError(error.NotChecking, runCheck(gpa, std.testing.io, &task, ".", "exit 0", 5000));

    task.state = .checking;
    try std.testing.expectError(error.Timeout, runCheck(gpa, std.testing.io, &task, ".", "sleep 5", 150));
    try std.testing.expectEqual(task_mod.State.checking, task.state);
    try std.testing.expect(task.evidence == null);
}
