//! Desktop MVP: native nanoui window over the shared Oqvanta core.

const std = @import("std");
const nanoui = @import("nanoui");
const oqvanta = @import("oqvanta");
const state_mod = @import("state.zig");
const ui = nanoui.ui;

const ViewState = state_mod.ViewState;
const Panel = state_mod.Panel;

const Desktop = struct {
    io: std.Io,
    gpa: std.mem.Allocator,
    state: ViewState = .{},
    prompt_buf: ui.TextBuffer = .{},
    endpoint_buf: ui.TextBuffer = .{},
    model_buf: ui.TextBuffer = .{},
    key_buf: ui.TextBuffer = .{},
    check_buf: ui.TextBuffer = .{},

    fn deinit(self: *Desktop) void {
        self.prompt_buf.deinit();
        self.endpoint_buf.deinit();
        self.model_buf.deinit();
        self.key_buf.deinit();
        self.check_buf.deinit();
    }

    fn runCheck(self: *Desktop) void {
        const command = self.check_buf.text();
        if (command.len == 0) {
            self.state.pushEntry(.info, "set a check command first");
            return;
        }
        if (self.state.task.state == .queued or self.state.task.state == .review or self.state.task.state == .attention) {
            self.state.task.transition(.running) catch {};
        }
        if (self.state.task.state == .running) self.state.task.transition(.checking) catch {};
        if (self.state.task.state != .checking) {
            self.state.pushEntry(.info, "task not ready for a check");
            return;
        }
        var res = oqvanta.checks.runCheck(self.gpa, self.io, &self.state.task, ".", command, 120_000) catch |err| {
            self.state.pushEntry(.info, @errorName(err));
            return;
        };
        defer res.deinit(self.gpa);
        self.state.pushEntry(.check, if (res.passed) "check passed" else "check failed");
    }

    fn verify(self: *Desktop) void {
        if (self.state.task.state != .review) return;
        const ev = self.state.task.evidence orelse return;
        self.state.task.markVerified(ev) catch {};
    }

    fn tab(self: *Desktop, c: *ui.Context, label: []const u8, panel: Panel) void {
        const primary = self.state.panel == panel;
        if (ui.button(c, label, .{
            .variant = if (primary) .primary else .ghost,
            .size = 14,
        }).clicked) {
            self.state.showPanel(panel);
        }
    }

    fn submitPrompt(self: *Desktop) void {
        const prompt = self.prompt_buf.text();
        if (prompt.len == 0) return;

        const endpoint = self.endpoint_buf.text();
        const model = self.model_buf.text();
        const key = self.key_buf.text();
        if (endpoint.len == 0 or model.len == 0 or key.len == 0) {
            self.state.pushEntry(.info, "provider not configured");
            return;
        }

        self.state.pushEntry(.prompt, prompt);
        if (self.state.task.state != .queued) self.state.task = .{};
        self.state.model = model;

        // shortcut: runs synchronously, so the window waits for the stream;
        // move it to background work once the view state is thread-safe.
        oqvanta.runtime.runPromptWithTools(self.gpa, self.io, &self.state.task, .{
            .endpoint = endpoint,
            .api_key = key,
            .model = model,
        }, ".", prompt, self.state.sink()) catch |err| {
            self.state.pushEntry(.info, @errorName(err));
        };
        self.prompt_buf.clear();
    }

    fn view(self: *Desktop, c: *ui.Context) void {
        const s = &self.state;

        ui.column(c, .{
            .width = .fill,
            .height = .fill,
            .align_items = .center,
            .justify = .center,
            .gap = 12,
        });
        defer ui.end(c);

        ui.textf(c, .{ .size = 24, .weight = .bold }, "Oqvanta — task {s} {s}", .{
            s.statusText(),
            s.spinText(),
        });
        ui.textf(c, .{ .size = 14 }, "desktop | motion {s}", .{
            if (s.reduce_motion) "reduced" else "on",
        });

        ui.row(c, .{ .gap = 8 });
        defer ui.end(c);
        self.tab(c, "Workspace", .workspace);
        self.tab(c, "Timeline", .timeline);
        self.tab(c, "Plan", .plan);
        self.tab(c, "Diff", .diff);

        switch (s.panel) {
            .workspace => {
                ui.textf(c, .{ .size = 16 }, "Session: desktop", .{});
                _ = ui.textField(c, &self.endpoint_buf, .{
                    .placeholder = "https://api.example.com/v1/chat/completions",
                    .label = "Endpoint",
                    .width = .{ .px = 520 },
                    .mono = true,
                });
                _ = ui.textField(c, &self.model_buf, .{
                    .placeholder = "model name",
                    .label = "Model",
                    .width = .{ .px = 320 },
                    .mono = true,
                });
                const key_res = ui.textField(c, &self.key_buf, .{
                    .placeholder = "API key (hidden)",
                    .label = "API key",
                    .width = .{ .px = 320 },
                    .password = true,
                });
                if (key_res.submitted and self.key_buf.text().len > 0) {
                    oqvanta.secrets.saveApiKey(self.gpa, self.io, ".", self.key_buf.text()) catch {};
                }
                ui.textf(c, .{ .size = 12 }, "API key stays in memory for this session", .{});
            },
            .timeline => {
                if (s.timeline_len == 0) {
                    ui.textf(c, .{ .size = 16 }, "Timeline: no activity yet", .{});
                } else {
                    for (s.timeline[0..s.timeline_len]) |entry| {
                        ui.textf(c, .{ .size = 14 }, "[{s}] {s}", .{
                            @tagName(entry.kind),
                            entry.text(),
                        });
                    }
                }
            },
            .plan => {
                ui.textf(c, .{ .size = 16 }, "Task: {s}", .{s.statusText()});
                if (s.task.evidence) |ev| {
                    ui.textf(c, .{ .size = 16 }, "Evidence: {s} (exit {d})", .{
                        ev.command,
                        ev.exit_code,
                    });
                } else {
                    ui.textf(c, .{ .size = 16 }, "Evidence: none recorded", .{});
                }
                _ = ui.textField(c, &self.check_buf, .{
                    .placeholder = "check command, e.g. zig build test",
                    .label = "Check",
                    .width = .{ .px = 520 },
                    .mono = true,
                });
                ui.row(c, .{ .gap = 8 });
                defer ui.end(c);
                if (ui.button(c, "Run check", .{ .size = 14 }).clicked) self.runCheck();
                if (ui.button(c, "Verify", .{ .size = 14 }).clicked) self.verify();
            },
            .diff => {
                ui.textf(c, .{ .size = 16 }, "{s}", .{
                    s.diff_summary orelse "Diff: no changes yet",
                });
            },
        }

        const prompt_res = ui.textField(c, &self.prompt_buf, .{
            .placeholder = "Describe the task…",
            .label = "Prompt",
            .width = .{ .px = 560 },
            .size = 16,
        });
        if (prompt_res.submitted) self.submitPrompt();

        ui.row(c, .{ .gap = 8 });
        defer ui.end(c);
        if (ui.button(c, "Pause", .{ .size = 14 }).clicked) s.pause();
        if (ui.button(c, "Resume", .{ .size = 14 }).clicked) s.unpause();
        if (ui.button(c, "Stop", .{ .size = 14 }).clicked) s.stop();
        if (ui.button(c, "Approve", .{ .size = 14 }).clicked) s.approve();
        if (ui.button(c, "Deny", .{ .size = 14 }).clicked) s.deny();
        const motion_label = if (s.reduce_motion) "Motion on" else "Reduce motion";
        if (ui.button(c, motion_label, .{ .variant = .ghost, .size = 14 }).clicked) {
            s.toggleMotion();
        }
    }
};

pub fn main(init: std.process.Init) !void {
    var desktop: Desktop = .{ .io = init.io, .gpa = init.gpa };
    defer desktop.deinit();

    if (oqvanta.project_checks.load(init.gpa, init.io, ".")) |list| {
        if (list.count > 0) desktop.check_buf.set(list.get(0));
    } else |_| {}
    if (oqvanta.secrets.loadApiKey(init.gpa, init.io, ".")) |key| {
        defer init.gpa.free(key);
        desktop.key_buf.set(key);
    } else |_| {}

    const app = try nanoui.App.create(init, .{ .name = "Oqvanta" });
    defer app.destroy();
    _ = try app.newWindow(.{
        .title = "Oqvanta",
        .width = 900,
        .height = 640,
        .content = .{ .view = .init(&desktop, Desktop.view) },
    });
    try app.run();
}
