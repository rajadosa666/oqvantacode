const std = @import("std");
const vaxis = @import("vaxis");
const oqvanta = @import("oqvanta");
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
    if (key.matches('i', .{})) return .start_prompt;
    if (key.matches('e', .{})) return .start_endpoint;
    if (key.matches('l', .{})) return .start_model;
    if (key.matches('k', .{})) return .start_api_key;
    if (key.matches('c', .{})) return .start_check;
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

const WorkerCtx = struct {
    gpa: std.mem.Allocator,
    io: std.Io,
    queue: *oqvanta.queue.Queue,
    endpoint: []u8,
    api_key: []u8,
    model: []u8,
    prompt: []u8,

    fn onDelta(context: *anyopaque, text: []const u8) anyerror!void {
        const self: *WorkerCtx = @ptrCast(@alignCast(context));
        const copy = try self.gpa.dupe(u8, text);
        self.queue.push(.{ .delta = copy }) catch |err| {
            self.gpa.free(copy);
            return err;
        };
    }

    fn onState(context: *anyopaque, state: oqvanta.task.State) anyerror!void {
        const self: *WorkerCtx = @ptrCast(@alignCast(context));
        try self.queue.push(.{ .task_state = @backingInt(state) });
    }
};

fn runPromptWorker(ctx: *WorkerCtx) anyerror!void {
    defer {
        ctx.gpa.free(ctx.endpoint);
        ctx.gpa.free(ctx.api_key);
        ctx.gpa.free(ctx.model);
        ctx.gpa.free(ctx.prompt);
        ctx.gpa.destroy(ctx);
    }
    var task: oqvanta.task.Task = .{};
    oqvanta.runtime.runPromptWithTools(ctx.gpa, ctx.io, &task, .{
        .endpoint = ctx.endpoint,
        .api_key = ctx.api_key,
        .model = ctx.model,
    }, ".", ctx.prompt, .{
        .context = @ptrCast(ctx),
        .on_delta = WorkerCtx.onDelta,
        .on_state = WorkerCtx.onState,
    }) catch |err| {
        const msg = std.fmt.allocPrint(ctx.gpa, "{s}", .{@errorName(err)}) catch null;
        if (msg) |m| {
            ctx.queue.push(.{ .error_msg = m }) catch ctx.gpa.free(m);
        }
    };
    ctx.queue.push(.{ .done = {} }) catch {};
}

fn startPromptAsync(
    io: std.Io,
    alloc: std.mem.Allocator,
    app: *App,
    queue: *oqvanta.queue.Queue,
    future: *?std.Io.Future(anyerror!void),
) void {
    if (!app.providerConfigured()) {
        app.pushEntry(.info, "provider not configured: e endpoint, l model, k key");
        return;
    }
    if (future.* != null) {
        app.pushEntry(.info, "prompt already running");
        return;
    }
    const endpoint = alloc.dupe(u8, app.endpoint()) catch {
        app.pushEntry(.info, "out of memory");
        return;
    };
    const api_key = alloc.dupe(u8, app.apiKey()) catch {
        alloc.free(endpoint);
        app.pushEntry(.info, "out of memory");
        return;
    };
    const model = alloc.dupe(u8, app.modelName()) catch {
        alloc.free(endpoint);
        alloc.free(api_key);
        app.pushEntry(.info, "out of memory");
        return;
    };
    const prompt = alloc.dupe(u8, app.lastPrompt()) catch {
        alloc.free(endpoint);
        alloc.free(api_key);
        alloc.free(model);
        app.pushEntry(.info, "out of memory");
        return;
    };
    const ctx = alloc.create(WorkerCtx) catch {
        alloc.free(endpoint);
        alloc.free(api_key);
        alloc.free(model);
        alloc.free(prompt);
        app.pushEntry(.info, "out of memory");
        return;
    };
    ctx.* = .{
        .gpa = alloc,
        .io = io,
        .queue = queue,
        .endpoint = endpoint,
        .api_key = api_key,
        .model = model,
        .prompt = prompt,
    };
    if (app.task.state != .queued) app.task = .{};
    future.* = io.async(runPromptWorker, .{ctx});
}
const CheckCtx = struct {
    gpa: std.mem.Allocator,
    io: std.Io,
    queue: *oqvanta.queue.Queue,
    command: []u8,
};

fn runCheckWorker(ctx: *CheckCtx) anyerror!void {
    defer {
        ctx.gpa.free(ctx.command);
        ctx.gpa.destroy(ctx);
    }
    var task: oqvanta.task.Task = .{ .state = .checking };
    var res = oqvanta.checks.runCheck(ctx.gpa, ctx.io, &task, ".", ctx.command, 120_000) catch |err| {
        const msg = std.fmt.allocPrint(ctx.gpa, "{s}", .{@errorName(err)}) catch null;
        if (msg) |m| ctx.queue.push(.{ .error_msg = m }) catch ctx.gpa.free(m);
        ctx.queue.push(.{ .check_done = {} }) catch {};
        return;
    };
    defer res.deinit(ctx.gpa);
    ctx.queue.push(.{ .check_finished = .{
        .passed = res.passed,
        .exit_code = res.evidence.exit_code,
    } }) catch {};
    ctx.queue.push(.{ .check_done = {} }) catch {};
}

fn startCheckAsync(
    io: std.Io,
    alloc: std.mem.Allocator,
    app: *App,
    queue: *oqvanta.queue.Queue,
    check_future: *?std.Io.Future(anyerror!void),
) void {
    const command = app.checkCommand();
    if (command.len == 0) {
        app.pushEntry(.info, "check command not set (press c)");
        return;
    }
    if (check_future.* != null) {
        app.pushEntry(.info, "check already running");
        return;
    }
    const command_copy = alloc.dupe(u8, command) catch {
        app.pushEntry(.info, "out of memory");
        return;
    };
    const ctx = alloc.create(CheckCtx) catch {
        alloc.free(command_copy);
        app.pushEntry(.info, "out of memory");
        return;
    };
    ctx.* = .{ .gpa = alloc, .io = io, .queue = queue, .command = command_copy };

    if (app.task.state == .queued or app.task.state == .review or app.task.state == .attention) {
        app.task.transition(.running) catch {};
    }
    if (app.task.state == .running) app.task.transition(.checking) catch {};
    check_future.* = io.async(runCheckWorker, .{ctx});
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

    if (app.input_mode != .none) {
        var ibuf: [600]u8 = undefined;
        const line = switch (app.input_mode) {
            .prompt => try std.fmt.bufPrint(&ibuf, "Prompt> {s}", .{app.inputBuf()}),
            .endpoint => try std.fmt.bufPrint(&ibuf, "Endpoint> {s}", .{app.inputBuf()}),
            .model => try std.fmt.bufPrint(&ibuf, "Model> {s}", .{app.inputBuf()}),
            .api_key => try std.fmt.bufPrint(&ibuf, "API key> <hidden, {d} chars>", .{app.inputBuf().len}),
            .check => try std.fmt.bufPrint(&ibuf, "Check command> {s}", .{app.inputBuf()}),
            .none => unreachable,
        };
        if (win.height > 1) _ = win.printSegment(.{ .text = line }, .{ .row_offset = 1, .wrap = .none });
    } else if (app.question) |q| {
        var qbuf: [256]u8 = undefined;
        const qline = try std.fmt.bufPrint(&qbuf, "Clarification: {s}", .{q.prompt});
        if (win.height > 1) _ = win.printSegment(.{ .text = qline }, .{ .row_offset = 1, .wrap = .none });
    }

    const body_top: u16 = 2;
    const footer_row: u16 = if (win.height > 0) win.height - 1 else 0;

    if (app.show_help) {
        const help = [_][]const u8{
            "Keys:",
            "  q          quit",
            "  Tab        next panel",
            "  i          prompt",
            "  e/l/k/c    endpoint / model / API key / check",
            "  Enter/Esc  submit / cancel input",
            "  g/v        run check / verify after passing check",
            "  p/r        pause / resume",
            "  s          stop task",
            "  a/d        approve / deny approval",
            "  m          toggle reduce motion",
            "  ?          close help",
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

            const endpoint_line = if (app.endpoint().len > 0)
                try std.fmt.bufPrint(&buf, "Endpoint: {s}", .{app.endpoint()})
            else
                "Endpoint: not configured (press e)";
            printRow(win, body_top + 1, footer_row, endpoint_line);

            const model_line = if (app.modelName().len > 0)
                try std.fmt.bufPrint(&buf, "Model: {s}", .{app.modelName()})
            else
                "Model: not configured (press l)";
            printRow(win, body_top + 2, footer_row, model_line);

            const key_line = if (app.apiKey().len > 0) "API key: configured (hidden)" else "API key: not configured (press k)";
            printRow(win, body_top + 3, footer_row, key_line);

            const check_line = if (app.checkCommand().len > 0)
                try std.fmt.bufPrint(&buf, "Check: {s}", .{app.checkCommand()})
            else
                "Check: not set (press c), then g to run";
            printRow(win, body_top + 4, footer_row, check_line);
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
            .text = "q quit  Tab panel  i prompt  e/l/k/c config  g check  v verify  p/r pause/resume  s stop  a/d approve/deny  m motion  ? help",
        }, .{ .row_offset = win.height - 1, .wrap = .none });
    }
}

fn handleEvent(
    event: Event,
    app: *App,
    vx: *vaxis.Vaxis,
    alloc: std.mem.Allocator,
    io: std.Io,
    tty_writer: *std.Io.Writer,
    queue: *oqvanta.queue.Queue,
    future: *?std.Io.Future(anyerror!void),
    check_future: *?std.Io.Future(anyerror!void),
) !bool {
    switch (event) {
        .key_press => |key| {
            if (app.input_mode != .none) {
                if (key.matches(vaxis.Key.escape, .{})) {
                    app.cancelInput();
                } else if (key.matches(vaxis.Key.enter, .{})) {
                    const was_key = app.input_mode == .api_key;
                    const submitted = app.submit();
                    if (submitted == .prompt_ready) {
                        startPromptAsync(io, alloc, app, queue, future);
                    } else if (was_key and app.apiKey().len > 0) {
                        oqvanta.secrets.saveApiKey(alloc, io, ".", app.apiKey()) catch {};
                    }
                } else if (key.matches(vaxis.Key.backspace, .{})) {
                    app.backspace();
                } else if (!key.mods.ctrl and !key.mods.alt and key.codepoint >= 32 and key.codepoint <= 126) {
                    app.inputChar(@intCast(key.codepoint));
                }
                return true;
            }
            const action = mapKey(key);
            if (key.matches('g', .{})) {
                startCheckAsync(io, alloc, app, queue, check_future);
                return true;
            }
            if (key.matches('v', .{})) {
                app.verify();
                return true;
            }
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

    if (oqvanta.project_checks.load(alloc, io, ".")) |list| {
        if (list.count > 0) app.setCheckCommand(list.get(0));
    } else |_| {}
    if (oqvanta.secrets.loadApiKey(alloc, io, ".")) |key| {
        defer alloc.free(key);
        app.setApiKey(key);
    } else |_| {}

    var running = true;
    var dirty = true;
    var queue: oqvanta.queue.Queue = .{
        .mutex = .{ .state = .init(.unlocked) },
        .io = io,
        .gpa = alloc,
    };
    var future: ?std.Io.Future(anyerror!void) = null;
    var check_future: ?std.Io.Future(anyerror!void) = null;
    defer {
        if (future) |*f| {
            _ = f.cancel(io) catch {};
            future = null;
        }
        if (check_future) |*f| {
            _ = f.cancel(io) catch {};
            check_future = null;
        }
        queue.deinit();
    }
    while (running) {
        while (try loop.tryEvent()) |event| {
            running = try handleEvent(event, &app, &vx, alloc, io, tty.writer(), &queue, &future, &check_future);
            if (!running) break;
            dirty = true;
        }
        if (!running) break;

        while (queue.pop()) |ev| {
            switch (ev) {
                .delta => |text| {
                    app.appendAssistant(text);
                    alloc.free(text);
                },
                .task_state => |state| app.task.state = @fromBackingInt(@intCast(state)),
                .error_msg => |msg| {
                    app.pushEntry(.info, msg);
                    alloc.free(msg);
                },
                .done => {
                    if (future) |*f| {
                        _ = f.await(io) catch {};
                        future = null;
                    }
                },
                .check_finished => |res| app.applyCheckResult(res.passed, res.exit_code),
                .check_done => {
                    if (check_future) |*f| {
                        _ = f.await(io) catch {};
                        check_future = null;
                    }
                },
                else => {},
            }
            dirty = true;
        }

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
        } else if (future != null or check_future != null) {
            // Worker is running: poll briefly so its events reach the UI.
            try io.sleep(.fromMilliseconds(frame_ms), .real);
        } else {
            // No animation: block until a key or resize, then redraw once.
            const event = try loop.nextEvent();
            running = try handleEvent(event, &app, &vx, alloc, io, tty.writer(), &queue, &future, &check_future);
            dirty = true;
        }
    }
}
