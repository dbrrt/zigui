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

test "TextArea stores newlines and follows the text convention" {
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
    };
    var recorder: Recorder = .{};

    const area = try win.textArea(.{ .on_change = Recorder.onText, .ctx = &recorder });
    win.setContent(.{ .text_area = area });
    win.show();
    try app.run();

    area.typeText("a\nb");
    try std.testing.expectEqualStrings("a\nb", area.value);
    try std.testing.expectEqual(1, recorder.edits);

    area.typeText("a\nb");
    try std.testing.expectEqual(1, recorder.edits);

    area.setText("quiet");
    try std.testing.expectEqualStrings("quiet", area.value);
    try std.testing.expectEqual(1, recorder.edits);
}

test "RadioGroup selects one option and drops a repeat" {
    const gpa = std.testing.allocator;
    const app = try zigui.App.create(gpa, .{});
    defer app.destroy();
    const win = try app.createWindow(.{});

    const Recorder = struct {
        edits: u32 = 0,
        fn onSelect(ctx: ?*anyopaque, _: usize) void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            self.edits += 1;
        }
    };
    var recorder: Recorder = .{};

    const group = try win.radioGroup(.{
        .items = &.{ "A", "B", "C" },
        .on_change = Recorder.onSelect,
        .ctx = &recorder,
    });
    win.setContent(.{ .radio_group = group });
    win.show();
    try app.run();

    group.select(1);
    try std.testing.expectEqual(@as(?usize, 1), group.selected);
    try std.testing.expectEqual(1, recorder.edits);

    group.select(1);
    try std.testing.expectEqual(1, recorder.edits);

    group.setSelected(2);
    try std.testing.expectEqual(@as(?usize, 2), group.selected);
    try std.testing.expectEqual(1, recorder.edits);

    const empty = try win.radioGroup(.{ .items = &.{} });
    try std.testing.expectEqual(@as(?usize, null), empty.selected);
    empty.select(0);
    try std.testing.expectEqual(@as(?usize, null), empty.selected);
}

test "DatePicker TimePicker and DateTimePicker reject impossible values" {
    const gpa = std.testing.allocator;
    const app = try zigui.App.create(gpa, .{});
    defer app.destroy();
    const win = try app.createWindow(.{});

    const Dates = struct {
        edits: u32 = 0,
        fn onDate(ctx: ?*anyopaque, _: u16, _: u8, _: u8) void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            self.edits += 1;
        }
        fn onTime(ctx: ?*anyopaque, _: u8, _: u8, _: u8) void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            self.edits += 1;
        }
        fn onDateTime(ctx: ?*anyopaque, _: u16, _: u8, _: u8, _: u8, _: u8, _: u8) void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            self.edits += 1;
        }
    };
    var dates: Dates = .{};

    const date = try win.datePicker(.{ .on_change = Dates.onDate, .ctx = &dates });
    const time = try win.timePicker(.{ .on_change = Dates.onTime, .ctx = &dates });
    const stamp = try win.dateTimePicker(.{ .on_change = Dates.onDateTime, .ctx = &dates });
    win.setContent(.{ .box = try win.box(.{ .children = &.{
        .{ .date_picker = date },
        .{ .time_picker = time },
        .{ .date_time_picker = stamp },
    } }) });
    win.show();
    try app.run();

    date.setDate(2026, 9, 20);
    try std.testing.expectEqual(2026, date.year);
    try std.testing.expectEqual(9, date.month);
    try std.testing.expectEqual(20, date.day);
    try std.testing.expectEqual(0, dates.edits);

    date.setDate(2026, 4, 31);
    try std.testing.expectEqual(20, date.day);

    date.pick(2026, 9, 21);
    try std.testing.expectEqual(21, date.day);
    try std.testing.expectEqual(1, dates.edits);
    date.pick(2026, 9, 21);
    try std.testing.expectEqual(1, dates.edits);

    time.setTime(9, 30, 0);
    try std.testing.expectEqual(9, time.hour);
    try std.testing.expectEqual(30, time.minute);
    try std.testing.expectEqual(1, dates.edits);
    time.setTime(9, 60, 0);
    try std.testing.expectEqual(30, time.minute);
    time.pick(10, 0, 0);
    try std.testing.expectEqual(10, time.hour);
    try std.testing.expectEqual(2, dates.edits);

    stamp.setDate(2026, 1, 2);
    try std.testing.expectEqual(0, stamp.hour);
    stamp.setTime(8, 15, 0);
    try std.testing.expectEqual(2026, stamp.year);
    try std.testing.expectEqual(2, stamp.day);
    stamp.pick(2026, 1, 3, 8, 15, 0);
    try std.testing.expectEqual(3, stamp.day);
    try std.testing.expectEqual(3, dates.edits);
}

test "disabled widgets ignore user input and keep programmatic sets" {
    const gpa = std.testing.allocator;
    const app = try zigui.App.create(gpa, .{});
    defer app.destroy();
    const win = try app.createWindow(.{});

    const Recorder = struct {
        clicks: u32 = 0,
        edits: u32 = 0,
        fn onClick(ctx: ?*anyopaque) void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            self.clicks += 1;
        }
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

    const button = try win.button(.{ .label = "Go", .on_click = Recorder.onClick, .ctx = &recorder });
    const input = try win.textInput(.{ .on_change = Recorder.onText, .ctx = &recorder });
    const box = try win.checkbox(.{ .label = "On", .on_toggle = Recorder.onToggle, .ctx = &recorder });
    const menu = try win.dropdown(.{ .items = &.{ "A", "B" }, .on_change = Recorder.onSelect, .ctx = &recorder });
    const slider = try win.slider(.{ .on_change = Recorder.onValue, .ctx = &recorder });
    win.setContent(.{ .box = try win.box(.{ .children = &.{
        .{ .button = button },
        .{ .text_input = input },
        .{ .checkbox = box },
        .{ .dropdown = menu },
        .{ .slider = slider },
    } }) });
    win.show();
    try app.run();

    button.setEnabled(false);
    input.setEnabled(false);
    box.setEnabled(false);
    menu.setEnabled(false);
    slider.setEnabled(false);

    button.click();
    input.typeText("nope");
    box.toggle();
    menu.select(1);
    slider.slide(9);

    try std.testing.expectEqual(0, recorder.clicks);
    try std.testing.expectEqual(0, recorder.edits);
    try std.testing.expectEqualStrings("", input.value);

    input.setText("kept");
    try std.testing.expectEqualStrings("kept", input.value);
    try std.testing.expectEqual(0, recorder.edits);
}

test "setValid marks a field without being cleared by a later edit" {
    const gpa = std.testing.allocator;
    const app = try zigui.App.create(gpa, .{});
    defer app.destroy();
    const win = try app.createWindow(.{});

    const input = try win.textInput(.{});
    const area = try win.textArea(.{});
    win.setContent(.{ .box = try win.box(.{ .children = &.{
        .{ .text_input = input },
        .{ .text_area = area },
    } }) });
    win.show();
    try app.run();

    input.setValid(false);
    area.setValid(false);
    try std.testing.expect(!input.valid);
    try std.testing.expect(!area.valid);

    input.typeText("still invalid");
    area.typeText("still invalid");
    try std.testing.expect(!input.valid);
    try std.testing.expect(!area.valid);

    input.setValid(true);
    try std.testing.expect(input.valid);
}

test "Box and Form append and remove children after realization" {
    const gpa = std.testing.allocator;
    const app = try zigui.App.create(gpa, .{});
    defer app.destroy();
    const win = try app.createWindow(.{});

    const a = try win.label(.{ .text = "A" });
    const b = try win.label(.{ .text = "B" });
    const c = try win.label(.{ .text = "C" });
    const root = try win.box(.{ .children = &.{ .{ .label = a }, .{ .label = b } } });
    win.setContent(.{ .box = root });
    win.show();
    try app.run();

    try root.append(.{ .label = c });
    try std.testing.expectEqual(3, root.children.len);
    try std.testing.expectEqualStrings("C", root.children[2].label.text);
    try std.testing.expect(c.native != null);

    root.remove(.{ .label = b });
    try std.testing.expectEqual(2, root.children.len);
    try std.testing.expectEqualStrings("A", root.children[0].label.text);
    try std.testing.expectEqualStrings("C", root.children[1].label.text);
    root.remove(.{ .label = b });
    try std.testing.expectEqual(2, root.children.len);

    const name = try win.textInput(.{});
    const email = try win.textInput(.{});
    const extra = try win.textInput(.{});
    const form = try win.form(.{ .rows = &.{
        .{ .label = "Name", .field = .{ .text_input = name } },
        .{ .label = "Email", .field = .{ .text_input = email } },
    } });
    try form.append(.{ .label = "Extra", .field = .{ .text_input = extra } });
    try std.testing.expectEqual(3, form.rows.len);
    form.remove(1);
    try std.testing.expectEqual(2, form.rows.len);
    try std.testing.expectEqualStrings("Name", form.rows[0].label);
    try std.testing.expectEqualStrings("Extra", form.rows[1].label);
}

test "focus moves between widgets and skips a disabled widget" {
    const gpa = std.testing.allocator;
    const app = try zigui.App.create(gpa, .{});
    defer app.destroy();
    const win = try app.createWindow(.{});

    const first = try win.button(.{ .label = "One" });
    const second = try win.button(.{ .label = "Two" });
    win.setContent(.{ .box = try win.box(.{ .children = &.{
        .{ .button = first },
        .{ .button = second },
    } }) });
    win.show();
    try app.run();

    first.setFocus();
    try std.testing.expect(first.focused);
    try std.testing.expect(!second.focused);

    second.setFocus();
    try std.testing.expect(!first.focused);
    try std.testing.expect(second.focused);

    first.setEnabled(false);
    first.setFocus();
    try std.testing.expect(!first.focused);
    try std.testing.expect(second.focused);
}

test "Tab walks the declared order and wraps" {
    const gpa = std.testing.allocator;
    const app = try zigui.App.create(gpa, .{});
    defer app.destroy();
    const win = try app.createWindow(.{});

    const first = try win.button(.{ .label = "One" });
    const second = try win.button(.{ .label = "Two" });
    win.setContent(.{ .box = try win.box(.{ .children = &.{
        .{ .button = first },
        .{ .button = second },
    } }) });
    try win.setTabOrder(&.{ .{ .button = first }, .{ .button = second } });
    win.show();
    try app.run();

    win.tab();
    try std.testing.expect(first.focused);
    win.sendKey(.{ .code = zigui.event.key_tab, .pressed = true });
    try std.testing.expect(second.focused);
    win.tab();
    try std.testing.expect(first.focused);
}

test "tooltip survives realization" {
    const gpa = std.testing.allocator;
    const app = try zigui.App.create(gpa, .{});
    defer app.destroy();
    const win = try app.createWindow(.{});

    const button = try win.button(.{ .label = "Save", .tooltip = "Write the file" });
    win.setContent(.{ .button = button });
    win.show();
    try app.run();

    try std.testing.expectEqualStrings("Write the file", button.tooltip);
    button.setTooltip("Save now");
    try std.testing.expectEqualStrings("Save now", button.tooltip);
}

test "window close can be refused" {
    const gpa = std.testing.allocator;
    const app = try zigui.App.create(gpa, .{});
    defer app.destroy();
    const win = try app.createWindow(.{});
    win.show();
    try app.run();
    try std.testing.expect(win.visible);

    const Refuse = struct {
        fn onClose(_: *zigui.Window) bool {
            return false;
        }
    };
    win.on_close = Refuse.onClose;
    try std.testing.expect(!win.requestClose());
    try std.testing.expect(win.visible);

    win.on_close = null;
    try std.testing.expect(win.requestClose());
    try std.testing.expect(!win.visible);
}

test "keys go to the focused widget and pointer events reach a label" {
    const gpa = std.testing.allocator;
    const app = try zigui.App.create(gpa, .{});
    defer app.destroy();
    const win = try app.createWindow(.{});

    const Recorder = struct {
        keys: u32 = 0,
        presses: u32 = 0,
        last_x: i32 = 0,
        fn onKey(ctx: ?*anyopaque, _: zigui.event.Key) void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            self.keys += 1;
        }
        fn onPointer(ctx: ?*anyopaque, pointer: zigui.event.Pointer) void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            if (pointer.kind == .press) self.presses += 1;
            if (pointer.kind == .release) self.presses += 1;
            if (pointer.kind == .move) self.presses += 1;
            self.last_x = pointer.x;
        }
    };
    var recorder: Recorder = .{};

    const focused = try win.button(.{ .label = "A", .on_key = Recorder.onKey, .ctx = &recorder });
    const other = try win.button(.{ .label = "B", .on_key = Recorder.onKey, .ctx = &recorder });
    const label = try win.label(.{ .text = "hit", .on_pointer = Recorder.onPointer, .ctx = &recorder });
    win.setContent(.{ .box = try win.box(.{ .children = &.{
        .{ .button = focused },
        .{ .button = other },
        .{ .label = label },
    } }) });
    win.show();
    try app.run();

    focused.setFocus();
    win.sendKey(.{ .code = 'x', .pressed = true });
    other.notifyKey(.{ .code = 'y', .pressed = true });
    try std.testing.expectEqual(1, recorder.keys);

    label.pointer(.{ .kind = .press, .button = 1, .x = 12, .y = 4 });
    label.pointer(.{ .kind = .release, .button = 1, .x = 12, .y = 4 });
    label.pointer(.{ .kind = .move, .x = 13, .y = 4 });
    try std.testing.expectEqual(3, recorder.presses);
    try std.testing.expectEqual(13, recorder.last_x);
}
