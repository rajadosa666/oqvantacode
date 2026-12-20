//! Pure TUI state: panels, key actions and task controls. Drawing lives in main.zig.

const std = @import("std");
const oqvanta = @import("oqvanta");

pub const Panel = enum { workspace, timeline, plan };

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

const frames = [_][]const u8{ "|", "/", "-", "\\" };

pub const App = struct {
    task: oqvanta.task.Task = .{ .state = .running },
    panel: Panel = .workspace,
    show_help: bool = false,
    reduce_motion: bool = false,
    frame: usize = 0,

    question: ?oqvanta.clarify.Question = null,
    clarification_status: enum { none, answered, invalid } = .none,

    pub fn apply(self: *App, action: Action) void {
        switch (action) {
            .none, .quit => {},
            .next_panel => self.panel = switch (self.panel) {
                .workspace => .timeline,
                .timeline => .plan,
                .plan => .workspace,
            },
            .pause => self.task.pause() catch {},
            .unpause => self.task.unpause() catch {},
            .cancel => self.task.cancel() catch {},
            .approve => if (self.task.state == .approval) self.task.transition(.running) catch {},
            .deny => if (self.task.state == .approval) self.task.transition(.attention) catch {},
            .toggle_help => self.show_help = !self.show_help,
            .toggle_motion => self.reduce_motion = !self.reduce_motion,
        }
    }

    /// Advances animation only when motion is allowed.
    pub fn tick(self: *App) void {
        if (!self.reduce_motion) self.frame +%= 1;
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

    pub fn ask(self: *App, question: oqvanta.clarify.Question) void {
        self.question = question;
        self.clarification_status = .none;
    }

    /// Validates an answer through the core clarification rules and clears the panel.
    pub fn answer(self: *App, answer: oqvanta.clarify.Answer) void {
        const q = self.question orelse return;
        if (!oqvanta.clarify.isValid(q, answer)) {
            self.clarification_status = .invalid;
            return;
        }
        self.question = null;
        self.clarification_status = .answered;
    }
};

test "Tab cycles the three panels" {
    var app: App = .{};
    try std.testing.expectEqual(Panel.workspace, app.panel);
    app.apply(.next_panel);
    try std.testing.expectEqual(Panel.timeline, app.panel);
    app.apply(.next_panel);
    try std.testing.expectEqual(Panel.plan, app.panel);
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
    app.tick();
    try std.testing.expect(!std.mem.eql(u8, before, app.spinner()));

    app.apply(.toggle_motion);
    const still = app.spinner();
    app.tick();
    app.tick();
    try std.testing.expectEqualStrings("|", app.spinner());
    try std.testing.expectEqualStrings(still, app.spinner());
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
