//! Command/Event contract between UI and core. Both frontends use these types.

const std = @import("std");

pub const SessionKind = enum { desktop, tui };

pub const Command = union(enum) {
    create_session: SessionKind,
    send_prompt: []const u8,
    cancel_turn,
    submit_clarification_answer: []const u8,
    approve_tool,
    deny_tool,
    change_model: []const u8,
    add_provider: []const u8,
    install_mcp: []const u8,
    add_skill: []const u8,
    connect_github,
};

pub const Event = union(enum) {
    session_created: u64,
    assistant_text_delta: []const u8,
    tool_started: []const u8,
    tool_output: []const u8,
    clarification_required: []const u8,
    clarification_answered: []const u8,
    approval_required: []const u8,
    setup_progress: []const u8,
    credential_required: []const u8,
    integration_connected: []const u8,
    tool_finished: bool,
    turn_finished,
    agent_error: []const u8,
};

test "command and event carry their tags" {
    const cmd: Command = .{ .send_prompt = "fix the failing test" };
    try std.testing.expect(cmd == .send_prompt);
    const ev: Event = .{ .session_created = 1 };
    try std.testing.expect(ev == .session_created);
}
