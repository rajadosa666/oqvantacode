//! Structured clarification panel. Separate flow from tool approval: questions
//! gather context, approval grants an action.

const std = @import("std");

pub const Question = struct {
    prompt: []const u8,
    options: []const []const u8 = &.{},
    multiple: bool = false,
    free_text: bool = false,
};

pub const Answer = union(enum) {
    choices: []const usize,
    text: []const u8,
};

pub fn isValid(question: Question, answer: Answer) bool {
    switch (answer) {
        .choices => |chosen| {
            if (chosen.len == 0) return false;
            if (chosen.len > 1 and !question.multiple) return false;
            for (chosen, 0..) |index, k| {
                if (index >= question.options.len) return false;
                for (chosen[0..k]) |earlier| {
                    if (earlier == index) return false;
                }
            }
            return true;
        },
        .text => |text| return question.free_text and text.len > 0,
    }
}

test "single choice accepts one valid option only" {
    const q: Question = .{ .prompt = "Which branch?", .options = &.{ "main", "dev" } };
    try std.testing.expect(isValid(q, .{ .choices = &.{1} }));
    try std.testing.expect(!isValid(q, .{ .choices = &.{ 0, 1 } }));
    try std.testing.expect(!isValid(q, .{ .choices = &.{2} }));
    try std.testing.expect(!isValid(q, .{ .choices = &.{} }));
}

test "multiple choice and free text follow the question flags" {
    const multi: Question = .{ .prompt = "Pick files", .options = &.{ "a", "b" }, .multiple = true };
    try std.testing.expect(isValid(multi, .{ .choices = &.{ 0, 1 } }));
    try std.testing.expect(!isValid(multi, .{ .choices = &.{ 0, 0 } }));
    try std.testing.expect(!isValid(multi, .{ .text = "other" }));

    const free: Question = .{ .prompt = "Describe it", .free_text = true };
    try std.testing.expect(isValid(free, .{ .text = "use sqlite" }));
    try std.testing.expect(!isValid(free, .{ .text = "" }));
}
