//! Oqvanta core: task state, permissions, tools, runtime. UI frontends import this module.

pub const task = @import("task.zig");
pub const policy = @import("policy.zig");
pub const protocol = @import("protocol.zig");
pub const session = @import("session.zig");
pub const provider = @import("provider.zig");
pub const redact = @import("redact.zig");
pub const clarify = @import("clarify.zig");
pub const tools = @import("tools.zig");
pub const transport = @import("transport.zig");
pub const runtime = @import("runtime.zig");
pub const checks = @import("checks.zig");
pub const project_checks = @import("project_checks.zig");
pub const secrets = @import("secrets.zig");
pub const queue = @import("queue.zig");

test {
    _ = task;
    _ = policy;
    _ = protocol;
    _ = session;
    _ = provider;
    _ = redact;
    _ = clarify;
    _ = tools;
    _ = transport;
    _ = runtime;
    _ = checks;
    _ = project_checks;
    _ = secrets;
    _ = queue;
}
