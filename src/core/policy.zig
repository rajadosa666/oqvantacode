//! Application-level permissions. Not an OS sandbox: native shell keeps the user's OS rights.

const std = @import("std");

pub const Mode = enum { compass, foundry };
pub const Access = enum { lookout, workshop, open_gate };
pub const Action = enum { read_file, write_file, shell };
pub const Decision = enum { allow, deny, ask };

pub fn decide(mode: Mode, access: Access, action: Action, in_workspace: bool) Decision {
    if (action == .read_file) return .allow;
    if (mode == .compass or access == .lookout) return .deny;
    if (action == .shell or access == .open_gate) return .allow;
    return if (in_workspace) .allow else .ask;
}

test "compass denies writes and shell even with open gate" {
    try std.testing.expectEqual(Decision.deny, decide(.compass, .open_gate, .write_file, true));
    try std.testing.expectEqual(Decision.deny, decide(.compass, .open_gate, .shell, true));
    try std.testing.expectEqual(Decision.allow, decide(.compass, .lookout, .read_file, true));
}

test "lookout denies writes and shell, allows reads" {
    try std.testing.expectEqual(Decision.deny, decide(.foundry, .lookout, .write_file, true));
    try std.testing.expectEqual(Decision.deny, decide(.foundry, .lookout, .shell, true));
    try std.testing.expectEqual(Decision.allow, decide(.foundry, .lookout, .read_file, false));
}

test "workshop allows writes inside the workspace and asks outside" {
    try std.testing.expectEqual(Decision.allow, decide(.foundry, .workshop, .write_file, true));
    try std.testing.expectEqual(Decision.ask, decide(.foundry, .workshop, .write_file, false));
    try std.testing.expectEqual(Decision.allow, decide(.foundry, .workshop, .shell, true));
}

test "open gate allows writes outside the workspace" {
    try std.testing.expectEqual(Decision.allow, decide(.foundry, .open_gate, .write_file, false));
}
