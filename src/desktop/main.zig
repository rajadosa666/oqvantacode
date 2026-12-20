//! Desktop MVP: native nanoui window over the shared Oqvanta core.

const std = @import("std");
const nanoui = @import("nanoui");
const state_mod = @import("state.zig");
const ui = nanoui.ui;

const ViewState = state_mod.ViewState;
const Panel = state_mod.Panel;

fn tab(c: *ui.Context, s: *ViewState, label: []const u8, panel: Panel) void {
    const primary = s.panel == panel;
    if (ui.button(c, label, .{
        .variant = if (primary) .primary else .ghost,
        .size = 14,
    }).clicked) {
        s.showPanel(panel);
    }
}

fn view(s: *ViewState, c: *ui.Context) void {
    ui.column(c, .{
        .width = .fill,
        .height = .fill,
        .align_items = .center,
        .justify = .center,
        .gap = 12,
    });
    defer ui.end(c);

    ui.textf(c, .{ .size = 24, .weight = .bold }, "Oqvanta — task {s}", .{s.statusText()});
    ui.textf(c, .{ .size = 14 }, "desktop | motion {s}", .{if (s.reduce_motion) "reduced" else "on"});

    ui.row(c, .{ .gap = 8 });
    defer ui.end(c);
    tab(c, s, "Workspace", .workspace);
    tab(c, s, "Timeline", .timeline);
    tab(c, s, "Plan", .plan);
    tab(c, s, "Diff", .diff);

    switch (s.panel) {
        .workspace => {
            ui.textf(c, .{ .size = 16 }, "Session: desktop", .{});
            ui.textf(c, .{ .size = 16 }, "Model: {s}", .{s.model orelse "not configured"});
        },
        .timeline => {
            if (s.timeline_len == 0) {
                ui.textf(c, .{ .size = 16 }, "Timeline: no activity yet", .{});
            } else {
                for (s.timeline[0..s.timeline_len]) |entry| {
                    ui.textf(c, .{ .size = 14 }, "[{s}] {s}", .{ @tagName(entry.kind), entry.text() });
                }
            }
        },
        .plan => {
            ui.textf(c, .{ .size = 16 }, "Task: {s}", .{s.statusText()});
            if (s.task.evidence) |ev| {
                ui.textf(c, .{ .size = 16 }, "Evidence: {s} (exit {d})", .{ ev.command, ev.exit_code });
            } else {
                ui.textf(c, .{ .size = 16 }, "Evidence: none recorded", .{});
            }
        },
        .diff => ui.textf(c, .{ .size = 16 }, "{s}", .{s.diff_summary orelse "Diff: no changes yet"}),
    }

    ui.row(c, .{ .gap = 8 });
    defer ui.end(c);
    if (ui.button(c, "Pause", .{ .size = 14 }).clicked) s.pause();
    if (ui.button(c, "Resume", .{ .size = 14 }).clicked) s.unpause();
    if (ui.button(c, "Stop", .{ .size = 14 }).clicked) s.stop();
    if (ui.button(c, "Approve", .{ .size = 14 }).clicked) s.approve();
    if (ui.button(c, "Deny", .{ .size = 14 }).clicked) s.deny();
    const motion_label = if (s.reduce_motion) "Motion on" else "Reduce motion";
    if (ui.button(c, motion_label, .{ .variant = .ghost, .size = 14 }).clicked) s.toggleMotion();
}

pub fn main(init: std.process.Init) !void {
    var state: ViewState = .{};
    const app = try nanoui.App.create(init, .{ .name = "Oqvanta" });
    defer app.destroy();
    _ = try app.newWindow(.{
        .title = "Oqvanta",
        .width = 900,
        .height = 600,
        .content = .{ .view = .init(&state, view) },
    });
    try app.run();
}
