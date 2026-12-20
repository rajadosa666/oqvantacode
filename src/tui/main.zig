const std = @import("std");
const vaxis = @import("vaxis");
const app_mod = @import("app.zig");
const App = app_mod.App;

const Event = union(enum) {
    key_press: vaxis.Key,
    winsize: vaxis.Winsize,
};

pub const panic = vaxis.panic_handler;

fn mapKey(key: vaxis.Key) app_mod.Action {
    if (key.matches('q', .{}) or key.matches('c', .{ .ctrl = true })) return .quit;
    if (key.matches(vaxis.Key.tab, .{})) return .next_panel;
    if (key.matches('p', .{})) return .pause;
    if (key.matches('r', .{})) return .unpause;
    if (key.matches('s', .{})) return .cancel;
    if (key.matches('a', .{})) return .approve;
    if (key.matches('d', .{})) return .deny;
    if (key.matches('m', .{})) return .toggle_motion;
    if (key.matches('?', .{})) return .toggle_help;
    return .none;
}

fn draw(vx: *vaxis.Vaxis, app: *const App) !void {
    const win = vx.window();
    win.clear();

    var head_buf: [256]u8 = undefined;
    const head = try std.fmt.bufPrint(
        &head_buf,
        "oqvanta | {s} | task: {s} {s} | reduce motion: {}",
        .{ @tagName(app.panel), app.statusText(), app.spinner(), app.reduce_motion },
    );
    _ = win.printSegment(.{ .text = head }, .{ .row_offset = 0, .wrap = .none });

    if (app.question) |q| {
        var qbuf: [256]u8 = undefined;
        const qline = try std.fmt.bufPrint(&qbuf, "Clarification: {s}", .{q.prompt});
        if (win.height > 1) _ = win.printSegment(.{ .text = qline }, .{ .row_offset = 1, .wrap = .none });
    }

    const lines: []const []const u8 = if (app.show_help) &.{
        "Keys:",
        "  q      quit",
        "  Tab    next panel",
        "  p/r    pause / resume",
        "  s      stop task",
        "  a/d    approve / deny approval",
        "  m      toggle reduce motion",
        "  ?      close help",
    } else switch (app.panel) {
        .workspace => &.{
            "Workspace: no repository selected yet",
            "Provider: not configured yet (chat-driven setup is next)",
        },
        .timeline => &.{
            "Timeline: no activity yet",
            "Tool starts, outputs and checks will stream here",
        },
        .plan => &.{
            "Plan: no plan yet",
            "Evidence: none recorded",
        },
    };

    for (lines, 0..) |line, i| {
        const row = i + 2;
        if (row >= @as(usize, win.height)) break;
        _ = win.printSegment(.{ .text = line }, .{ .row_offset = @intCast(row), .wrap = .none });
    }

    if (win.height > 0) {
        _ = win.printSegment(.{
            .text = "q quit  Tab panel  p pause  r resume  s stop  a approve  d deny  m motion  ? help",
        }, .{ .row_offset = win.height - 1, .wrap = .none });
    }
}

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const alloc = init.gpa;

    var buffer: [1024]u8 = undefined;
    var tty: vaxis.Tty = try .init(io, &buffer);
    defer tty.deinit();

    var vx = try vaxis.init(io, alloc, init.environ_map, .{});
    defer vx.deinit(alloc, tty.writer());

    var loop: vaxis.Loop(Event) = .init(io, &tty, &vx);
    try loop.start();
    defer loop.stop();

    try vx.enterAltScreen(tty.writer());
    try vx.queryTerminal(tty.writer(), .fromSeconds(1));

    var app: App = .{};
    var running = true;
    while (running) {
        const event = try loop.nextEvent();
        switch (event) {
            .key_press => |key| {
                const action = mapKey(key);
                if (action == .quit) {
                    running = false;
                } else {
                    app.apply(action);
                }
            },
            .winsize => |ws| try vx.resize(alloc, tty.writer(), ws),
        }

        app.tick();
        try draw(&vx, &app);
        try vx.render(tty.writer());
        try tty.writer().flush();
    }
}
