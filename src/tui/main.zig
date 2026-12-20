const std = @import("std");
const vaxis = @import("vaxis");
const app_mod = @import("app.zig");
const App = app_mod.App;

const Event = union(enum) {
    key_press: vaxis.Key,
    winsize: vaxis.Winsize,
};

const frame_ms: u32 = 80;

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

fn printRow(win: vaxis.Window, row: u16, footer_row: u16, text: []const u8) void {
    if (row >= footer_row) return;
    _ = win.printSegment(.{ .text = text }, .{ .row_offset = row, .wrap = .none });
}

fn draw(vx: *vaxis.Vaxis, app: *const App) !void {
    const win = vx.window();
    win.clear();

    var head_buf: [256]u8 = undefined;
    const head = if (app.stalled())
        try std.fmt.bufPrint(
            &head_buf,
            "oqvanta | {s} | task: {s} {s} | no output for {d}s (still working)",
            .{ @tagName(app.panel), app.statusText(), app.spinner(), app.idle_ms / 1000 },
        )
    else
        try std.fmt.bufPrint(
            &head_buf,
            "oqvanta | {s} | task: {s} {s}",
            .{ @tagName(app.panel), app.statusText(), app.spinner() },
        );
    _ = win.printSegment(.{ .text = head }, .{ .row_offset = 0, .wrap = .none });

    if (app.question) |q| {
        var qbuf: [256]u8 = undefined;
        const qline = try std.fmt.bufPrint(&qbuf, "Clarification: {s}", .{q.prompt});
        if (win.height > 1) _ = win.printSegment(.{ .text = qline }, .{ .row_offset = 1, .wrap = .none });
    }

    const body_top: u16 = 2;
    const footer_row: u16 = if (win.height > 0) win.height - 1 else 0;

    if (app.show_help) {
        const help = [_][]const u8{
            "Keys:",
            "  q      quit",
            "  Tab    next panel",
            "  p/r    pause / resume",
            "  s      stop task",
            "  a/d    approve / deny approval",
            "  m      toggle reduce motion",
            "  ?      close help",
        };
        for (help, 0..) |line, i| {
            printRow(win, body_top + @as(u16, @intCast(i)), footer_row, line);
        }
    } else switch (app.panel) {
        .workspace => {
            var buf: [256]u8 = undefined;
            const session_line = if (app.session_kind) |kind|
                try std.fmt.bufPrint(&buf, "Session: {s}", .{@tagName(kind)})
            else
                "Session: none";
            printRow(win, body_top, footer_row, session_line);
            const model_line = if (app.model) |model|
                try std.fmt.bufPrint(&buf, "Model: {s}", .{model})
            else
                "Model: not configured (setup via chat is next)";
            printRow(win, body_top + 1, footer_row, model_line);
        },
        .timeline => {
            if (app.timeline_len == 0) {
                printRow(win, body_top, footer_row, "Timeline: no activity yet");
            } else {
                for (app.timeline[0..app.timeline_len], 0..) |entry, i| {
                    var buf: [256]u8 = undefined;
                    const line = try std.fmt.bufPrint(&buf, "[{s}] {s}", .{ @tagName(entry.kind), entry.text() });
                    printRow(win, body_top + @as(u16, @intCast(i)), footer_row, line);
                }
            }
        },
        .plan => {
            var buf: [256]u8 = undefined;
            const state_line = try std.fmt.bufPrint(&buf, "Task: {s}", .{app.statusText()});
            printRow(win, body_top, footer_row, state_line);
            const evidence_line = if (app.task.evidence) |ev|
                try std.fmt.bufPrint(&buf, "Evidence: {s} (exit {d})", .{ ev.command, ev.exit_code })
            else
                "Evidence: none recorded";
            printRow(win, body_top + 1, footer_row, evidence_line);
        },
        .diff => {
            printRow(win, body_top, footer_row, app.diff_summary orelse "Diff: no changes yet");
        },
    }

    if (win.height > 0) {
        _ = win.printSegment(.{
            .text = "q quit  Tab panel  p pause  r resume  s stop  a approve  d deny  m motion  ? help",
        }, .{ .row_offset = win.height - 1, .wrap = .none });
    }
}

fn handleEvent(
    event: Event,
    app: *App,
    vx: *vaxis.Vaxis,
    alloc: std.mem.Allocator,
    tty_writer: *std.Io.Writer,
) !bool {
    switch (event) {
        .key_press => |key| {
            const action = mapKey(key);
            if (action == .quit) return false;
            app.apply(action);
        },
        .winsize => |ws| try vx.resize(alloc, tty_writer, ws),
    }
    return true;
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
    var dirty = true;
    while (running) {
        while (try loop.tryEvent()) |event| {
            running = try handleEvent(event, &app, &vx, alloc, tty.writer());
            if (!running) break;
            dirty = true;
        }
        if (!running) break;

        if (app.animating()) {
            app.tick(frame_ms);
            dirty = true;
        }

        if (dirty) {
            try draw(&vx, &app);
            try vx.render(tty.writer());
            try tty.writer().flush();
            dirty = false;
        }

        if (app.animating()) {
            // Timer-driven frames only while a task is actually working.
            try io.sleep(.fromMilliseconds(frame_ms), .real);
        } else {
            // No animation: block until a key or resize, then redraw once.
            const event = try loop.nextEvent();
            running = try handleEvent(event, &app, &vx, alloc, tty.writer());
            dirty = true;
        }
    }
}
