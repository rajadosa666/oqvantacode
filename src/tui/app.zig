//! Pure TUI state: panels, key actions, task controls and activity timing.
//! Drawing lives in main.zig.

const std = @import("std");
const oqvanta = @import("oqvanta");

pub const Panel = enum { workspace, timeline, plan, diff };

pub const Action = enum {
    none,
    quit,
    next_panel,
    pause,
    unpause,
    cancel,
    approve,
    deny,
    toggle_help,
    toggle_motion,
};

pub const EntryKind = enum { prompt, assistant, tool, output, check, info };

pub const max_timeline = 64;
pub const max_entry_bytes = 160;

pub const Entry = struct {
    kind: EntryKind,
    len: usize = 0,
    buf: [max_entry_bytes]u8 = undefined,

    pub fn text(self: *const Entry) []const u8 {
        return self.buf[0..self.len];
    }
};

const frames = [_][]const u8{ "|", "/", "-", "\\" };

/// Notice threshold when a task produces no output. Not a timeout.
pub const idle_notice_ms: u32 = 30_000;

pub const App = struct {
    task: oqvanta.task.Task = .{ .state = .running },
    panel: Panel = .workspace,
    show_help: bool = false,
    reduce_motion: bool = false,
    frame: usize = 0,
    idle_ms: u32 = 0,

    timeline: [max_timeline]Entry = undefined,
    timeline_len: usize = 0,
    session_kind: ?oqvanta.protocol.SessionKind = null,
    model: ?[]const u8 = null,
    diff_summary: ?[]const u8 = null,

    question: ?oqvanta.clarify.Question = null,
    clarification_status: enum { none, answered, invalid } = .none,

    pub fn apply(self: *App, action: Action) void {
        switch (action) {
            .none, .quit => {},
            .next_panel => self.panel = switch (self.panel) {
                .workspace => .timeline,
                .timeline => .plan,
                .plan => .diff,
                .diff => .workspace,
            },
            .pause => self.task.pause() catch {},
            .unpause => self.task.unpause() catch {},
            .cancel => self.task.cancel() catch {},
            .approve => if (self.task.state == .approval) self.task.transition(.running) catch {},
            .deny => if (self.task.state == .approval) self.task.transition(.attention) catch {},
            .toggle_help => self.show_help = !self.show_help,
            .toggle_motion => self.reduce_motion = !self.reduce_motion,
        }
        self.noteActivity();
    }

    fn working(self: *const App) bool {
        return self.task.state == .running or self.task.state == .checking;
    }

    /// True when the spinner should advance and the loop should redraw on a timer.
    pub fn animating(self: *const App) bool {
        return !self.reduce_motion and self.working();
    }

    pub fn tick(self: *App, elapsed_ms: u32) void {
        if (self.working()) self.idle_ms +|= elapsed_ms;
        if (self.animating()) self.frame +%= 1;
    }

    /// No output for 30 seconds while working: show a quiet notice, never stop.
    pub fn stalled(self: *const App) bool {
        return self.working() and self.idle_ms >= idle_notice_ms;
    }

    pub fn spinner(self: *const App) []const u8 {
        if (self.reduce_motion) return "|";
        return frames[self.frame % frames.len];
    }

    pub fn statusText(self: *const App) []const u8 {
        return switch (self.task.state) {
            .queued => "queued",
            .running => "running",
            .approval => "approval needed",
            .waiting => "waiting",
            .checking => "checking",
            .review => "review",
            .verified => "verified",
            .attention => "attention",
            .stopped => "stopped",
        };
    }

    fn noteActivity(self: *App) void {
        self.idle_ms = 0;
    }

    /// Adds a timeline entry, copying up to max_entry_bytes. Bounded at max_timeline.
    pub fn pushEntry(self: *App, kind: EntryKind, text_in: []const u8) void {
        if (self.timeline_len == max_timeline) return;
        var entry: Entry = .{ .kind = kind };
        const n = @min(text_in.len, max_entry_bytes);
        @memcpy(entry.buf[0..n], text_in[0..n]);
        entry.len = n;
        self.timeline[self.timeline_len] = entry;
        self.timeline_len += 1;
        self.noteActivity();
    }

    /// Appends streamed assistant text to the last assistant entry (or starts one).
    pub fn appendAssistant(self: *App, delta: []const u8) void {
        if (self.timeline_len == 0 or self.timeline[self.timeline_len - 1].kind != .assistant) {
            self.pushEntry(.assistant, "");
        }
        const entry = &self.timeline[self.timeline_len - 1];
        const n = @min(max_entry_bytes - entry.len, delta.len);
        @memcpy(entry.buf[entry.len..][0..n], delta[0..n]);
        entry.len += n;
        self.noteActivity();
    }

    /// Runtime sink callbacks so streamed answers fill the Timeline panel.
    pub fn onDelta(context: *anyopaque, delta: []const u8) anyerror!void {
        const self: *App = @ptrCast(@alignCast(context));
        self.appendAssistant(delta);
    }

    pub fn onState(context: *anyopaque, state: oqvanta.task.State) anyerror!void {
        const self: *App = @ptrCast(@alignCast(context));
        self.task.state = state;
    }

    pub fn sink(self: *App) oqvanta.runtime.Sink {
        return .{ .context = @ptrCast(self), .on_delta = onDelta, .on_state = onState };
    }

    pub fn ask(self: *App, question: oqvanta.clarify.Question) void {
        self.question = question;
        self.clarification_status = .none;
        self.noteActivity();
    }

    /// Validates an answer through the core clarification rules and clears the panel.
    pub fn answer(self: *App, reply: oqvanta.clarify.Answer) void {
        const q = self.question orelse return;
        if (!oqvanta.clarify.isValid(q, reply)) {
            self.clarification_status = .invalid;
            return;
        }
        self.question = null;
        self.clarification_status = .answered;
        self.noteActivity();
    }
};

test "Tab cycles the four panels" {
    var app: App = .{};
    try std.testing.expectEqual(Panel.workspace, app.panel);
    app.apply(.next_panel);
    try std.testing.expectEqual(Panel.timeline, app.panel);
    app.apply(.next_panel);
    try std.testing.expectEqual(Panel.plan, app.panel);
    app.apply(.next_panel);
    try std.testing.expectEqual(Panel.diff, app.panel);
    app.apply(.next_panel);
    try std.testing.expectEqual(Panel.workspace, app.panel);
}

test "pause, resume and stop drive the core task" {
    var app: App = .{};
    app.apply(.pause);
    try std.testing.expectEqual(oqvanta.task.State.waiting, app.task.state);
    app.apply(.unpause);
    try std.testing.expectEqual(oqvanta.task.State.running, app.task.state);
    app.apply(.cancel);
    try std.testing.expectEqual(oqvanta.task.State.stopped, app.task.state);
    try std.testing.expectEqualStrings("stopped", app.statusText());
}

test "approve and deny only act on approval" {
    var app: App = .{};
    app.apply(.approve);
    try std.testing.expectEqual(oqvanta.task.State.running, app.task.state);

    app.task.state = .approval;
    app.apply(.deny);
    try std.testing.expectEqual(oqvanta.task.State.attention, app.task.state);
}

test "reduce motion keeps the spinner still" {
    var app: App = .{};
    const before = app.spinner();
    app.tick(80);
    try std.testing.expect(!std.mem.eql(u8, before, app.spinner()));

    app.apply(.toggle_motion);
    const still = app.spinner();
    app.tick(80);
    app.tick(80);
    try std.testing.expectEqualStrings("|", app.spinner());
    try std.testing.expectEqualStrings(still, app.spinner());
    try std.testing.expect(!app.animating());
}

test "timeline appends and caps entries" {
    var app: App = .{};
    app.pushEntry(.prompt, "fix the failing test");
    app.pushEntry(.tool, "shell: zig build test");
    try std.testing.expectEqual(@as(usize, 2), app.timeline_len);
    try std.testing.expectEqualStrings("shell: zig build test", app.timeline[1].text());

    var i: usize = 0;
    while (i < max_timeline + 5) : (i += 1) app.pushEntry(.info, "x");
    try std.testing.expectEqual(@as(usize, max_timeline), app.timeline_len);
}

test "streamed assistant deltas accumulate in the timeline" {
    var app: App = .{};
    app.appendAssistant("Hel");
    app.appendAssistant("lo");
    try std.testing.expectEqual(@as(usize, 1), app.timeline_len);
    try std.testing.expectEqualStrings("Hello", app.timeline[0].text());
    try std.testing.expectEqual(EntryKind.assistant, app.timeline[0].kind);
}

test "idle notice appears after 30 seconds and resets on activity" {
    var app: App = .{};
    var elapsed: u32 = 0;
    while (elapsed < idle_notice_ms - 80) : (elapsed += 80) app.tick(80);
    try std.testing.expect(!app.stalled());
    app.tick(160);
    try std.testing.expect(app.stalled());

    app.pushEntry(.output, "tool finished");
    try std.testing.expect(!app.stalled());
}

test "clarification answers validate through core" {
    var app: App = .{};
    app.ask(.{ .prompt = "Which branch?", .options = &.{ "main", "dev" } });
    app.answer(.{ .choices = &.{ 0, 1 } });
    try std.testing.expect(app.question != null);
    try std.testing.expectEqual(@as(@TypeOf(app.clarification_status), .invalid), app.clarification_status);

    app.answer(.{ .choices = &.{1} });
    try std.testing.expect(app.question == null);
    try std.testing.expectEqual(@as(@TypeOf(app.clarification_status), .answered), app.clarification_status);
}
