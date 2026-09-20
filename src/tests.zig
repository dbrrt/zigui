const std = @import("std");
const zigui = @import("zigui.zig");

test "default build uses the headless backend" {
    try std.testing.expectEqualStrings("headless", zigui.backend.Impl.name);
}

test "headless backend realizes the widget tree and dispatches clicks" {
    const gpa = std.testing.allocator;

    const app = try zigui.App.create(gpa, .{ .id = "org.zigui.test" });
    defer app.destroy();

    const win = try app.createWindow(.{ .title = "test" });

    const Counter = struct {
        count: u32 = 0,

        fn onClick(ctx: ?*anyopaque) void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            self.count += 1;
        }
    };
    var counter: Counter = .{};

    const title = try win.label(.{ .text = "hello" });
    const btn = try win.button(.{
        .label = "increment",
        .on_click = Counter.onClick,
        .ctx = &counter,
    });
    const root = try win.box(.{
        .orientation = .vertical,
        .children = &.{ .{ .label = title }, .{ .button = btn } },
    });

    win.setContent(.{ .box = root });
    win.show();
    try app.run();

    // All three widgets (box, label, button) realized, window presented.
    try std.testing.expectEqual(3, app.backend_ctx.realized_widgets);
    try std.testing.expectEqual(1, app.backend_ctx.presented_windows);
    try std.testing.expect(btn.native != null);

    btn.click();
    btn.click();
    try std.testing.expectEqual(2, counter.count);
}

test "Label.setText works before and after realization" {
    const gpa = std.testing.allocator;

    const app = try zigui.App.create(gpa, .{});
    defer app.destroy();

    const win = try app.createWindow(.{});
    const text = try win.label(.{ .text = "initial" });

    // Before realization: no native peer, field still updates.
    text.setText("pre-realize");
    try std.testing.expectEqualStrings("pre-realize", text.text);

    win.setContent(.{ .label = text });
    win.show();
    try app.run();

    try std.testing.expect(text.native != null);
    text.setText("post-realize");
    try std.testing.expectEqualStrings("post-realize", text.text);
}

test "form widgets round-trip values and fire change callbacks" {
    const gpa = std.testing.allocator;

    const app = try zigui.App.create(gpa, .{});
    defer app.destroy();

    const win = try app.createWindow(.{});

    const Recorder = struct {
        edits: u32 = 0,

        fn onText(ctx: ?*anyopaque, _: []const u8) void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            self.edits += 1;
        }
        fn onToggle(ctx: ?*anyopaque, _: bool) void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            self.edits += 1;
        }
        fn onSelect(ctx: ?*anyopaque, _: usize) void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            self.edits += 1;
        }
        fn onValue(ctx: ?*anyopaque, _: f64) void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            self.edits += 1;
        }
    };
    var recorder: Recorder = .{};

    const email = try win.textInput(.{ .placeholder = "you@example.com", .on_change = Recorder.onText, .ctx = &recorder });
    const subscribe = try win.checkbox(.{ .label = "Subscribe", .on_toggle = Recorder.onToggle, .ctx = &recorder });
    const country = try win.dropdown(.{
        .items = &.{ "Switzerland", "France", "Germany" },
        .on_change = Recorder.onSelect,
        .ctx = &recorder,
    });
    const experience = try win.slider(.{ .min = 0, .max = 20, .on_change = Recorder.onValue, .ctx = &recorder });

    win.setContent(.{ .form = try win.form(.{ .rows = &.{
        .{ .label = "Email", .field = .{ .text_input = email } },
        .{ .label = "Country", .field = .{ .dropdown = country } },
        .{ .label = "Experience", .field = .{ .slider = experience } },
        .{ .label = "News", .field = .{ .checkbox = subscribe } },
    } }) });
    win.show();
    try app.run();

    // Simulated user edits update state and fire callbacks.
    email.typeText("ada@example.com");
    subscribe.toggle();
    country.select(2);
    experience.slide(7);

    try std.testing.expectEqualStrings("ada@example.com", email.value);
    try std.testing.expect(subscribe.checked);
    try std.testing.expectEqualStrings("Germany", country.selectedItem());
    try std.testing.expectEqual(7, experience.value);
    try std.testing.expectEqual(4, recorder.edits);

    // Programmatic sets update state without firing callbacks.
    email.setText("grace@example.com");
    subscribe.setChecked(false);
    country.setSelected(1);
    experience.setValue(3);

    try std.testing.expectEqualStrings("grace@example.com", email.value);
    try std.testing.expect(!subscribe.checked);
    try std.testing.expectEqualStrings("France", country.selectedItem());
    try std.testing.expectEqual(3, experience.value);
    try std.testing.expectEqual(4, recorder.edits);
}

test "notify ignores no-op changes and out-of-range input" {
    const gpa = std.testing.allocator;

    const app = try zigui.App.create(gpa, .{});
    defer app.destroy();

    const win = try app.createWindow(.{});

    const Recorder = struct {
        edits: u32 = 0,
        fn onValue(ctx: ?*anyopaque, _: f64) void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            self.edits += 1;
        }
        fn onSelect(ctx: ?*anyopaque, _: usize) void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            self.edits += 1;
        }
    };
    var recorder: Recorder = .{};

    // GTK emits value-changed while realizing a scale; re-notifying the value
    // it already holds must not look like a user edit.
    const experience = try win.slider(.{ .min = 0, .max = 20, .on_change = Recorder.onValue, .ctx = &recorder });
    experience.slide(0);
    try std.testing.expectEqual(0, recorder.edits);

    // Out of range is clamped, and an index past the end is ignored.
    experience.slide(999);
    try std.testing.expectEqual(20, experience.value);
    try std.testing.expectEqual(1, recorder.edits);

    const country = try win.dropdown(.{
        .items = &.{ "Switzerland", "France" },
        .on_change = Recorder.onSelect,
        .ctx = &recorder,
    });
    country.select(9);
    try std.testing.expectEqual(0, country.selected);
    try std.testing.expectEqual(1, recorder.edits);
}

test "text input truncates to its buffer capacity" {
    const gpa = std.testing.allocator;

    const app = try zigui.App.create(gpa, .{});
    defer app.destroy();

    const win = try app.createWindow(.{});
    // capacity includes the NUL terminator, so 5 bytes holds 4 characters.
    const short = try win.textInput(.{ .buffer = try app.arena().alloc(u8, 5) });

    short.setText("truncated");
    try std.testing.expectEqualStrings("trun", short.value);
}

test "hidden windows are not presented" {
    const gpa = std.testing.allocator;

    const app = try zigui.App.create(gpa, .{});
    defer app.destroy();

    _ = try app.createWindow(.{ .title = "never shown" });
    try app.run();

    try std.testing.expectEqual(0, app.backend_ctx.presented_windows);
}
