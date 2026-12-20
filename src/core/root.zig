//! Oqvanta core: task state, permissions, evidence. UI frontends import this module.

pub const task = @import("task.zig");
pub const policy = @import("policy.zig");
pub const protocol = @import("protocol.zig");

test {
    _ = task;
    _ = policy;
    _ = protocol;
}
