const std = @import("std");
const zigui = @import("zigui.zig");

test "unit tests run against the headless backend" {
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

test "waves 016-040 basic controls follow the state convention" {
    const gpa = std.testing.allocator;
    const app = try zigui.App.create(gpa, .{});
    defer app.destroy();
    const win = try app.createWindow(.{});

    const Rec = struct {
        n: u32 = 0,
        fn onInt(ctx: ?*anyopaque, _: i32) void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            self.n += 1;
        }
        fn onValue(ctx: ?*anyopaque, _: f64) void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            self.n += 1;
        }
        fn onToggle(ctx: ?*anyopaque, _: bool) void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            self.n += 1;
        }
        fn onClick(ctx: ?*anyopaque) void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            self.n += 1;
        }
        fn onText(ctx: ?*anyopaque, _: []const u8) void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            self.n += 1;
        }
        fn onSelect(ctx: ?*anyopaque, _: usize) void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            self.n += 1;
        }
        fn onRange(ctx: ?*anyopaque, _: f64, _: f64) void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            self.n += 1;
        }
        fn onActivate(ctx: ?*anyopaque) void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            self.n += 1;
        }
    };
    var rec: Rec = .{};

    const spin = try win.spinBox(.{ .min = 0, .max = 10, .on_change = Rec.onInt, .ctx = &rec });
    spin.setValue(99);
    try std.testing.expectEqual(10, spin.value);
    spin.setValue(4);
    spin.stepBy(1);
    try std.testing.expectEqual(5, spin.value);
    try std.testing.expectEqual(1, rec.n);
    spin.notifyValue(5);
    try std.testing.expectEqual(1, rec.n);

    const dspin = try win.doubleSpinBox(.{ .min = 0, .max = 2, .step = 0.25, .decimals = 2, .on_change = Rec.onValue, .ctx = &rec });
    dspin.stepBy(1);
    try std.testing.expectEqual(0.25, dspin.value);
    dspin.setValue(9);
    try std.testing.expectEqual(2, dspin.value);

    const bar = try win.progressBar(.{ .min = 0, .max = 10 });
    bar.setValue(50);
    try std.testing.expectEqual(10, bar.value);
    bar.setIndeterminate(true);
    try std.testing.expect(bar.indeterminate);

    const scroll = try win.scrollBar(.{ .orientation = .horizontal, .min = 0, .max = 20, .page = 5, .on_change = Rec.onValue, .ctx = &rec });
    const before_scroll = rec.n;
    scroll.setValue(3);
    try std.testing.expectEqual(before_scroll, rec.n);
    scroll.slide(8);
    try std.testing.expectEqual(8, scroll.value);
    try std.testing.expect(scroll.page <= scroll.max - scroll.min);

    const dial = try win.dial(.{ .min = 0, .max = 10, .on_change = Rec.onValue, .ctx = &rec });
    dial.setValue(50);
    try std.testing.expectEqual(10, dial.value);
    dial.slide(4);
    dial.slide(4);
    try std.testing.expectEqual(4, dial.value);

    const sw = try win.toggleSwitch(.{ .on_toggle = Rec.onToggle, .ctx = &rec });
    sw.setChecked(true);
    try std.testing.expect(sw.checked);
    sw.setChecked(false);
    sw.toggle();
    try std.testing.expect(sw.checked);

    const tool = try win.toolButton(.{ .label = "Save", .on_click = Rec.onClick, .ctx = &rec });
    tool.click();
    tool.setEnabled(false);
    tool.click();

    const link = try win.commandLink(.{ .title = "Open", .description = "Open a file", .on_click = Rec.onClick, .ctx = &rec });
    try std.testing.expectEqualStrings("Open a file", link.description);
    link.click();

    const round = try win.roundButton(.{ .label = "+", .on_click = Rec.onClick, .ctx = &rec });
    round.click();

    var delay_rec: Rec = .{};
    const delay = try win.delayButton(.{ .label = "Hold", .delay_ms = 100, .on_activate = Rec.onActivate, .ctx = &delay_rec });
    delay.hold(40);
    try std.testing.expectEqual(0, delay_rec.n);
    delay.release();
    delay.hold(100);
    try std.testing.expectEqual(1, delay_rec.n);

    const lcd = try win.lcdNumber(.{ .digits = 3 });
    lcd.setValue(12);
    try std.testing.expectEqual(12, lcd.value);
    lcd.setValue(1000);
    try std.testing.expect(lcd.overflow);

    var search_rec: Rec = .{};
    const search = try win.searchField(.{ .on_change = Rec.onText, .ctx = &search_rec });
    search.typeText("zig");
    search.clear();
    try std.testing.expectEqualStrings("", search.value);
    try std.testing.expectEqual(2, search_rec.n);
    search.clear();
    try std.testing.expectEqual(2, search_rec.n);

    const fonts = try win.fontComboBox(.{ .families = &.{ "Sans", "Mono" }, .on_change = Rec.onSelect, .ctx = &rec });
    fonts.setSelected(1);
    fonts.select(0);
    try std.testing.expectEqualStrings("Sans", fonts.selectedFamily());

    var seq_rec: Rec = .{};
    const seq = try win.keySequenceEdit(.{ .on_change = Rec.onText, .ctx = &seq_rec });
    seq.setSequence("Ctrl+S");
    try std.testing.expectEqual(0, seq_rec.n);
    seq.record("Ctrl+O");
    try std.testing.expectEqualStrings("Ctrl+O", seq.sequence);
    try std.testing.expectEqual(1, seq_rec.n);

    var range_rec: Rec = .{};
    const range = try win.rangeSlider(.{ .min = 0, .max = 10, .first = 2, .second = 8, .on_change = Rec.onRange, .ctx = &range_rec });
    range.setRange(9, 1);
    try std.testing.expectEqual(1, range.first);
    try std.testing.expectEqual(9, range.second);
    try std.testing.expectEqual(0, range_rec.n);
    range.slide(3, 3);
    try std.testing.expectEqual(1, range_rec.n);
    range.slide(3, 3);
    try std.testing.expectEqual(1, range_rec.n);

    const indicator = try win.scrollIndicator(.{ .orientation = .vertical });
    indicator.setPosition(0.4);
    try std.testing.expectEqual(0.4, indicator.position);

    const busy = try win.busyIndicator(.{});
    busy.setRunning(true);
    try std.testing.expect(busy.running);
    busy.setRunning(false);

    const pages = try win.pageIndicator(.{ .count = 3 });
    pages.setCurrent(9);
    try std.testing.expectEqual(2, pages.current);

    const tumbler = try win.tumbler(.{ .items = &.{ "A", "B" }, .on_change = Rec.onSelect, .ctx = &rec });
    tumbler.select(1);
    tumbler.select(1);

    win.setContent(.{ .box = try win.box(.{ .children = &.{
        .{ .spin_box = spin },
        .{ .toggle_switch = sw },
        .{ .search_field = search },
    } }) });
    win.show();
    try app.run();
    try std.testing.expect(spin.native != null);
}

test "waves 028-034 label and text input properties" {
    const gpa = std.testing.allocator;
    const app = try zigui.App.create(gpa, .{});
    defer app.destroy();
    const win = try app.createWindow(.{});

    const label = try win.label(.{ .text = "hello world", .wrap = true, .image_path = "logo.png", .h_align = .center });
    try std.testing.expect(label.wrap);
    try std.testing.expectEqualStrings("hello world", label.text);
    try std.testing.expectEqualStrings("logo.png", label.image_path);
    try std.testing.expectEqual(zigui.widget.Align.center, label.h_align);
    const right = try win.label(.{ .text = "r", .h_align = .end });
    try std.testing.expectEqual(zigui.widget.Align.end, right.h_align);

    var edits: u32 = 0;
    const Rec = struct {
        fn onText(ctx: ?*anyopaque, _: []const u8) void {
            const n: *u32 = @ptrCast(@alignCast(ctx.?));
            n.* += 1;
        }
    };
    const capped = try win.textInput(.{ .max_length = 3, .on_change = Rec.onText, .ctx = &edits });
    capped.typeText("abcdef");
    try std.testing.expectEqualStrings("abc", capped.value);
    try std.testing.expectEqual(1, edits);
    capped.setText("zzzz");
    try std.testing.expectEqualStrings("zzz", capped.value);

    const ro = try win.textInput(.{ .read_only = true });
    ro.typeText("nope");
    try std.testing.expectEqualStrings("", ro.value);
    ro.setText("kept");
    try std.testing.expectEqualStrings("kept", ro.value);

    const secret = try win.textInput(.{ .password = true, .value = "hidden" });
    try std.testing.expectEqual(zigui.widget.EchoMode.password, secret.echo);
    try std.testing.expectEqualStrings("hidden", secret.value);
    const none = try win.textInput(.{ .echo = .no_echo, .value = "x" });
    try std.testing.expectEqualStrings("x", none.value);
    const reveal = try win.textInput(.{ .echo = .password_on_edit, .value = "y" });
    try std.testing.expectEqualStrings("y", reveal.value);

    const complete = try win.textInput(.{ .completions = &.{ "apple", "apricot", "banana" } });
    var matches: [4][:0]const u8 = undefined;
    const n = complete.matchingCompletions("ap", &matches);
    try std.testing.expectEqual(2, n);
    complete.chooseCompletion(0);
    try std.testing.expectEqualStrings("apple", complete.value);

    win.setContent(.{ .label = label });
    win.show();
    try app.run();
    try std.testing.expect(label.wrap);
}

test "waves 041-055 layout containers" {
    const gpa = std.testing.allocator;
    const app = try zigui.App.create(gpa, .{});
    defer app.destroy();
    const win = try app.createWindow(.{ .resizable = false });
    try std.testing.expect(!win.options.resizable);

    const a = try win.label(.{ .text = "A" });
    const b = try win.label(.{ .text = "B" });
    const c = try win.label(.{ .text = "C" });
    const d = try win.label(.{ .text = "D" });
    const grid = try win.grid(.{ .margin = 4, .cells = &.{
        .{ .row = 0, .column = 0, .child = .{ .label = a } },
        .{ .row = 0, .column = 1, .child = .{ .label = b } },
        .{ .row = 1, .column = 0, .child = .{ .label = c } },
        .{ .row = 1, .column = 1, .child = .{ .label = d } },
    } });
    try std.testing.expectEqual(4, grid.cells.len);
    try std.testing.expectEqual(4, grid.margin);

    const spacer = try win.spacer(.{ .stretch = 2 });
    const box = try win.box(.{ .margin = 6, .children = &.{ .{ .label = a }, .{ .spacer = spacer } } });
    try std.testing.expectEqual(2, box.children.len);
    try std.testing.expectEqual(6, box.margin);

    a.h_policy = .expand;
    try std.testing.expectEqual(zigui.widget.SizePolicy.expand, a.h_policy);

    const frame = try win.frame(.{ .child = .{ .label = b }, .margin = 2 });
    const group = try win.groupBox(.{ .title = "Group", .child = .{ .label = c }, .checkable = true });
    try std.testing.expectEqualStrings("Group", group.title);
    group.toggle();
    try std.testing.expect(!group.checked);
    const pane = try win.pane(.{ .child = .{ .label = d }, .padding = 10 });

    const page1 = try win.label(.{ .text = "p1" });
    const page2 = try win.label(.{ .text = "p2" });
    const stack = try win.stack(.{ .children = &.{ .{ .label = page1 }, .{ .label = page2 } } });
    stack.setCurrent(1);
    try std.testing.expectEqual(1, stack.current);
    stack.setCurrent(9);
    try std.testing.expectEqual(1, stack.current);
    stack.notifyCurrent(0);
    try std.testing.expectEqual(0, stack.current);

    var tab_edits: u32 = 0;
    const Rec = struct {
        fn onSelect(ctx: ?*anyopaque, _: usize) void {
            const n: *u32 = @ptrCast(@alignCast(ctx.?));
            n.* += 1;
        }
    };
    const tabs = try win.tabBar(.{ .tabs = &.{ "One", "Two" }, .on_change = Rec.onSelect, .ctx = &tab_edits });
    tabs.setCurrent(1);
    try std.testing.expectEqual(0, tab_edits);
    tabs.select(0);
    try std.testing.expectEqual(1, tab_edits);
    tabs.select(0);
    try std.testing.expectEqual(1, tab_edits);
    const tabbed = try win.tabWidget(tabs, stack);
    tabbed.select(1);
    try std.testing.expectEqual(1, stack.current);

    const toolbox = try win.toolBox(.{ .titles = &.{ "A", "B", "C" }, .pages = &.{ .{ .label = page1 }, .{ .label = page2 }, .{ .label = a } } });
    toolbox.open(2);
    try std.testing.expectEqual(2, toolbox.current);

    const split = try win.splitter(.{ .first = .{ .label = a }, .second = .{ .label = b } });
    split.setPosition(0.3);
    try std.testing.expectEqual(0.3, split.position);
    split.drag(0.7);
    try std.testing.expectEqual(0.7, split.position);

    const area = try win.scrollArea(.{ .child = .{ .label = a } });
    area.setOffset(4, 8);
    try std.testing.expectEqual(4, area.offset_x);

    const grip = try win.sizeGrip(.{});
    const form = try win.form(.{ .rows = &.{
        .{ .label = "Name", .field = .{ .label = a } },
        .{ .field = .{ .label = b }, .span = true },
    } });
    try std.testing.expect(form.rows[1].span);

    win.setContent(.{ .box = try win.box(.{ .children = &.{
        .{ .grid = grid },
        .{ .frame = frame },
        .{ .group_box = group },
        .{ .pane = pane },
        .{ .tab_widget = tabbed },
        .{ .tool_box = toolbox },
        .{ .splitter = split },
        .{ .scroll_area = area },
        .{ .size_grip = grip },
        .{ .form = form },
    } }) });
    win.show();
    try app.run();
    try std.testing.expect(grid.native != null);
    try std.testing.expect(a.native != null);
    try std.testing.expect(grip.native != null);
}

test "waves 056-077 item views and models" {
    const gpa = std.testing.allocator;
    const app = try zigui.App.create(gpa, .{});
    defer app.destroy();
    const win = try app.createWindow(.{});

    const model = try win.stringListModel(&.{ "ant", "bear", "cat" });
    try std.testing.expectEqual(3, model.rowCount());
    try std.testing.expectEqualStrings("bear", model.rowText(1));
    try model.setRows(&.{ "one", "two" });
    try std.testing.expectEqual(2, model.rowCount());
    try model.setRows(&.{ "ant", "bear", "cat" });
    try model.setIcons(&.{ "", "bear.png", "" });
    try std.testing.expectEqualStrings("bear.png", model.iconPath(1));

    var edits: u32 = 0;
    const Rec = struct {
        fn onSelect(ctx: ?*anyopaque, _: usize) void {
            const n: *u32 = @ptrCast(@alignCast(ctx.?));
            n.* += 1;
        }
        fn onToggle(ctx: ?*anyopaque, _: bool) void {
            const n: *u32 = @ptrCast(@alignCast(ctx.?));
            n.* += 1;
        }
        fn onClick(ctx: ?*anyopaque) void {
            const n: *u32 = @ptrCast(@alignCast(ctx.?));
            n.* += 1;
        }
        fn onCell(ctx: ?*anyopaque, _: usize, _: usize, _: []const u8) void {
            const n: *u32 = @ptrCast(@alignCast(ctx.?));
            n.* += 1;
        }
        fn onNode(ctx: ?*anyopaque, _: []const usize) void {
            const n: *u32 = @ptrCast(@alignCast(ctx.?));
            n.* += 1;
        }
    };

    const list = try win.list(.{ .model = model, .on_change = Rec.onSelect, .ctx = &edits });
    list.select(2);
    try std.testing.expectEqual(@as(?usize, 2), list.selected);
    try std.testing.expectEqual(1, edits);
    list.select(2);
    try std.testing.expectEqual(1, edits);

    list.mode = .multiple;
    list.select(0);
    list.select(1);
    try std.testing.expect(list.isSelected(0) and list.isSelected(1));
    list.mode = .none;
    const before_none = list.selected_many.len;
    list.select(2);
    try std.testing.expectEqual(before_none, list.selected_many.len);

    list.delegate = .button;
    list.check_rows = true;
    list.on_toggle = Rec.onToggle;
    const selected_before_check = list.selected;
    list.toggleRow(1);
    try std.testing.expect(list.row_checked[1]);
    try std.testing.expectEqual(selected_before_check, list.selected);

    list.radio_rows = true;
    list.row_checked[0] = true;
    list.row_checked[1] = false;
    list.toggleRow(1);
    try std.testing.expect(list.row_checked[1]);
    try std.testing.expect(!list.row_checked[0]);

    list.switch_rows = true;
    list.toggleRow(2);

    var swipe_clicks: u32 = 0;
    list.swipe_rows = true;
    list.on_swipe_action = Rec.onClick;
    list.ctx = &swipe_clicks;
    list.swipe(0);
    try std.testing.expectEqual(@as(?usize, 0), list.swipe_open);
    list.activateSwipe();
    try std.testing.expectEqual(1, swipe_clicks);

    const table = try win.table(2, 3);
    table.setCell(1, 2, "x");
    try std.testing.expectEqualStrings("x", table.cell(1, 2));
    const headers_h = try app.arena().dupe([:0]const u8, &.{ "Name", "Kind", "Note" });
    const headers_v = try app.arena().dupe([:0]const u8, &.{ "r0", "r1" });
    table.column_headers = headers_h;
    table.row_headers = headers_v;
    try std.testing.expectEqualStrings("Name", table.columnTitle(0));
    try std.testing.expectEqualStrings("r1", table.rowTitle(1));

    table.setCell(0, 0, "pear");
    table.setCell(1, 0, "apple");
    table.sortBy(0, true);
    try std.testing.expectEqualStrings("apple", table.cell(0, 0));
    table.sortBy(0, false);
    try std.testing.expectEqualStrings("pear", table.cell(0, 0));

    table.setCell(0, 1, "banana");
    table.setCell(1, 1, "cherry");
    table.setFilter(1, "an");
    try std.testing.expect(table.rowVisible(0));
    try std.testing.expect(!table.rowVisible(1));
    table.setFilter(1, "");
    try std.testing.expect(table.rowVisible(1));

    try table.selectRect(0, 0, 1, 1);
    try std.testing.expectEqual(4, table.selected_cells.len);

    var cell_edits: u32 = 0;
    table.on_cell = Rec.onCell;
    table.ctx = &cell_edits;
    table.beginEdit(0, 0);
    table.commitEdit("z");
    try std.testing.expectEqualStrings("z", table.cell(0, 0));
    try std.testing.expectEqual(1, cell_edits);
    table.beginEdit(0, 0);
    table.cancelEdit();
    try std.testing.expectEqualStrings("z", table.cell(0, 0));

    var node_edits: u32 = 0;
    const tree = try win.tree(&.{
        .{ .text = "root", .children = &.{
            .{ .text = "child", .checkable = true },
        } },
    });
    tree.on_change = Rec.onNode;
    tree.ctx = &node_edits;
    tree.select(&.{ 0, 0 });
    try std.testing.expectEqual(1, node_edits);
    tree.select(&.{ 0, 0 });
    try std.testing.expectEqual(1, node_edits);
    try std.testing.expectEqual(2, tree.visibleCount());
    tree.collapse(&.{0});
    try std.testing.expectEqual(1, tree.visibleCount());
    tree.expand(&.{0});
    try std.testing.expectEqual(2, tree.visibleCount());
    var check_edits: u32 = 0;
    tree.on_toggle = Rec.onToggle;
    tree.ctx = &check_edits;
    tree.toggleCheck(&.{ 0, 0 });
    try std.testing.expectEqual(1, check_edits);
    tree.notifyChecked(&.{ 0, 0 }, true);
    try std.testing.expectEqual(1, check_edits);

    const columns = try win.columnView(tree);
    try columns.select(0, 0);
    try std.testing.expect(columns.columns.len >= 2);

    const stack = try app.undoStack();
    const undo_view = try win.undoView(stack);
    try stack.push("one");
    try stack.push("two");
    try std.testing.expectEqual(2, undo_view.stack.count());
    stack.undo();
    try std.testing.expectEqual(1, stack.index);
    stack.redo();
    try std.testing.expectEqual(2, stack.index);

    const name = try win.textInput(.{});
    const caption = try win.label(.{ .text = "" });
    var mapper: zigui.Mapper = .{
        .table = table,
        .fields = &.{
            .{ .column = 0, .input = name },
            .{ .column = 1, .label = caption },
        },
    };
    table.setCell(1, 0, "mapped");
    table.setCell(1, 1, "kind");
    mapper.setCurrent(1);
    try std.testing.expectEqualStrings("mapped", name.value);
    try std.testing.expectEqualStrings("kind", caption.text);
    name.setText("submitted");
    mapper.submit();
    try std.testing.expectEqualStrings("submitted", table.cell(1, 0));

    var tmp = std.testing.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "a.txt", .data = "a" });
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "b.txt", .data = "b" });
    var path_buf: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const path_len = try tmp.dir.realPath(std.testing.io, &path_buf);
    const fs_model = try app.fileSystemModel();
    const root = try app.arena().dupeZ(u8, path_buf[0..path_len]);
    try fs_model.setRoot(std.testing.io, root);
    try std.testing.expectEqual(2, fs_model.rowCount());

    const combo = try win.dropdown(.{ .items = &.{ "A", "B" }, .editable = true, .on_change = Rec.onSelect, .ctx = &edits });
    combo.typeText("typed");
    try std.testing.expectEqualStrings("typed", combo.text);
    combo.select(1);
    try std.testing.expectEqualStrings("B", combo.text);

    table.delegate_text = true;
    tree.delegate_text = true;

    win.setContent(.{ .box = try win.box(.{ .children = &.{
        .{ .list = list },
        .{ .table = table },
        .{ .tree = tree },
        .{ .column_view = columns },
        .{ .undo_view = undo_view },
    } }) });
    win.show();
    try app.run();
    try std.testing.expect(list.native != null);
}

test "waves 078-107 dialogs and chrome" {
    const gpa = std.testing.allocator;
    const app = try zigui.App.create(gpa, .{});
    defer app.destroy();
    const win = try app.createWindow(.{});

    const content = try win.label(.{ .text = "body" });
    const dialog = try app.createDialog("Hi", .{ .label = content });
    dialog.open();
    try std.testing.expect(dialog.open_flag);
    dialog.close();
    try std.testing.expect(!dialog.open_flag);

    var ok_clicks: u32 = 0;
    var cancel_clicks: u32 = 0;
    const Rec = struct {
        fn onOk(ctx: ?*anyopaque) void {
            const n: *u32 = @ptrCast(@alignCast(ctx.?));
            n.* += 1;
        }
        fn onCancel(ctx: ?*anyopaque) void {
            const n: *u32 = @ptrCast(@alignCast(ctx.?));
            n.* += 1;
        }
        fn onClick(ctx: ?*anyopaque) void {
            const n: *u32 = @ptrCast(@alignCast(ctx.?));
            n.* += 1;
        }
    };
    const buttons = try win.dialogButtonBox(.{
        .on_ok = Rec.onOk,
        .on_cancel = Rec.onCancel,
        .ctx = &ok_clicks,
    });
    buttons.ctx = &ok_clicks;
    buttons.clickOk();
    try std.testing.expectEqual(1, ok_clicks);
    buttons.on_cancel = Rec.onCancel;
    buttons.ctx = &cancel_clicks;
    buttons.clickCancel();
    try std.testing.expectEqual(1, cancel_clicks);

    app.pending_button = .yes;
    try std.testing.expectEqual(zigui.kind.DialogButton.yes, app.messageBox(.question, "Save?"));
    app.pending_text = "typed";
    try std.testing.expectEqualStrings("typed", app.inputText("Name").?);
    try std.testing.expect(app.inputText("Name") == null);
    app.pending_path = "/tmp/file";
    try std.testing.expectEqualStrings("/tmp/file", app.fileDialog(.open).?);
    try std.testing.expect(app.fileDialog(.save) == null);
    app.pending_path = "/tmp";
    try std.testing.expectEqualStrings("/tmp", app.fileDialog(.directory).?);
    app.pending_color = .{ .r = 255, .g = 0, .b = 0 };
    const color = app.colorDialog().?;
    try std.testing.expectEqual(255, color.r);
    try std.testing.expect(app.colorDialog() == null);
    app.pending_font = .{ .family = "Mono", .size = 14 };
    try std.testing.expectEqualStrings("Mono", app.fontDialog().?.family);

    const progress = try win.progressBar(.{});
    progress.setValue(40);
    try std.testing.expectEqual(40, progress.value);
    var cancels: u32 = 0;
    const cancel_btn = try win.button(.{ .label = "Cancel", .on_click = Rec.onClick, .ctx = &cancels });
    cancel_btn.click();
    try std.testing.expectEqual(1, cancels);

    try std.testing.expect(app.showError("boom", true));
    try std.testing.expect(!app.showError("boom", false));

    const p1 = try win.label(.{ .text = "one" });
    const p2 = try win.label(.{ .text = "two" });
    const wizard = try win.wizard(&.{ .{ .label = p1 }, .{ .label = p2 } });
    wizard.next();
    try std.testing.expectEqual(1, wizard.current);
    wizard.back();
    try std.testing.expectEqual(0, wizard.current);
    wizard.next();
    wizard.finish();
    try std.testing.expect(wizard.finished);

    const status = try win.statusBar("ready");
    status.setText("done");
    try std.testing.expectEqualStrings("done", status.text);
    status.showMessage("saved");
    try std.testing.expectEqualStrings("saved", status.currentText());

    var item_clicks: u32 = 0;
    var file_items = [_]zigui.MenuItem{
        .{ .text = "Open", .on_click = Rec.onClick, .ctx = &item_clicks },
        .{ .separator = true },
        .{ .text = "Quit", .on_click = Rec.onClick, .ctx = &item_clicks },
    };
    const file_menu = try win.menu(.{ .title = "File", .items = &file_items });
    try std.testing.expectEqual(3, file_menu.items.len);
    file_menu.activate(0);
    try std.testing.expectEqual(1, item_clicks);
    var recent_items = [_]zigui.MenuItem{.{ .text = "a.txt", .on_click = Rec.onClick, .ctx = &item_clicks }};
    const nested = try win.menu(.{ .title = "Recent", .items = &recent_items });
    file_menu.items[0].submenu = nested;
    nested.activate(0);
    try std.testing.expectEqual(2, item_clicks);

    const bar = try win.menuBar(&.{file_menu});
    try std.testing.expectEqualStrings("File", bar.menus[0].title);

    content.context_menu = file_menu;
    try std.testing.expect(content.requestContextMenu());
    try std.testing.expect(file_menu.open_flag);

    const tool_a = try win.toolButton(.{ .label = "A" });
    const tool_b = try win.toolButton(.{ .label = "B" });
    const sep = try win.spacer(.{});
    const toolbar = try win.toolBar(&.{ .{ .tool_button = tool_a }, .{ .spacer = sep }, .{ .tool_button = tool_b } });
    try std.testing.expectEqual(3, toolbar.children.len);
    toolbar.setWidth(80);
    try std.testing.expectEqual(1, toolbar.visible_count);
    try std.testing.expect(toolbar.overflow.len >= 1);
    toolbar.setWidth(400);
    try std.testing.expectEqual(3, toolbar.visible_count);

    const dock_child = try win.label(.{ .text = "dock" });
    const left = try win.dockWidget(.{ .title = "Left", .child = .{ .label = dock_child }, .side = .left });
    const right = try win.dockWidget(.{ .title = "Right", .child = .{ .label = dock_child }, .side = .right });
    const main = try win.mainWindow(.{
        .menu = bar,
        .toolbar = toolbar,
        .central = .{ .label = content },
        .status = status,
    });
    try main.addDock(left);
    try main.addDock(right);
    const left2 = try win.dockWidget(.{ .title = "Left 2", .child = .{ .label = dock_child }, .side = .left });
    try main.addDock(left2);
    main.tabify(left, left2);
    try std.testing.expect(main.docks[2].tabbed_with == left);

    const action = try app.action(.{ .text = "Go", .on_trigger = Rec.onClick, .ctx = &item_clicks });
    action.trigger();
    action.setEnabled(false);
    action.trigger();
    const group = try app.actionGroup(true);
    const act_a = try app.action(.{ .text = "A" });
    const act_b = try app.action(.{ .text = "B" });
    try group.add(act_a);
    try group.add(act_b);
    act_a.trigger();
    act_b.trigger();
    try std.testing.expect(!act_a.checked);
    try std.testing.expect(act_b.checked);
    const free = try app.actionGroup(false);
    try free.add(act_a);
    try free.add(act_b);
    act_a.trigger();
    try std.testing.expect(act_a.checked and act_b.checked);

    const tabs = try win.tabBar(.{ .tabs = &.{ "A", "B" } });
    const tab_btn = try win.tabButton(.{ .label = "B", .bar = tabs, .index = 1 });
    tab_btn.click();
    try std.testing.expectEqual(1, tabs.current);

    const drawer = try win.drawer(.{ .child = .{ .label = content } });
    drawer.open();
    try std.testing.expect(drawer.open_flag);
    drawer.close();
    try std.testing.expect(!drawer.open_flag);

    const page = try win.page(.{ .title = "Home", .content = .{ .label = content } });
    try std.testing.expectEqualStrings("Home", page.title);

    const stack_view = try win.stackView(.{ .label = p1 });
    try stack_view.push(.{ .label = p2 });
    try std.testing.expectEqual(2, stack_view.depth());
    stack_view.pop();
    try std.testing.expectEqual(1, stack_view.depth());

    var swipe_edits: u32 = 0;
    const swipe = try win.swipeView(&.{ .{ .label = p1 }, .{ .label = p2 } });
    swipe.on_change = struct {
        fn onSelect(ctx: ?*anyopaque, _: usize) void {
            const n: *u32 = @ptrCast(@alignCast(ctx.?));
            n.* += 1;
        }
    }.onSelect;
    swipe.ctx = &swipe_edits;
    swipe.swipe(1);
    try std.testing.expectEqual(1, swipe.current);
    try std.testing.expectEqual(1, swipe_edits);

    const popup = try win.popup(.{ .child = .{ .label = content } });
    popup.open();
    try std.testing.expect(popup.open_flag);
    popup.close();

    win.setContent(.{ .main_window = main });
    win.show();
    try app.run();
    try std.testing.expect(main.native != null);
    try std.testing.expect(content.native != null);

    dialog.modal = true;
    dialog.open();
    const parent_btn = try win.button(.{ .label = "Parent", .on_click = Rec.onClick, .ctx = &item_clicks });
    parent_btn.host = &win.focus_host;
    const before = item_clicks;
    parent_btn.click();
    try std.testing.expectEqual(before, item_clicks);
    dialog.close();
    parent_btn.click();
    try std.testing.expectEqual(before + 1, item_clicks);
}

test "waves 108-150 text, platform, graphics, and closeout" {
    const gpa = std.testing.allocator;
    const app = try zigui.App.create(gpa, .{});
    defer app.destroy();
    const win = try app.createWindow(.{ .title = "snap" });

    const edit = try win.textEdit(.{});
    edit.typeText("plain");
    try std.testing.expectEqualStrings("plain", edit.value);
    edit.setBold(0, 5);
    try std.testing.expectEqual(0, edit.boldSpan()[0]);
    try std.testing.expectEqual(5, edit.boldSpan()[1]);
    edit.setItalic(1, 3);

    var href_hit: u32 = 0;
    const browser = try win.textBrowser(.{
        .html = "<a href='https://ziglang.org'>zig</a>",
        .on_link = struct {
            fn onLink(ctx: ?*anyopaque, _: []const u8) void {
                const n: *u32 = @ptrCast(@alignCast(ctx.?));
                n.* += 1;
            }
        }.onLink,
        .ctx = &href_hit,
    });
    browser.activateLink("https://ziglang.org");
    try std.testing.expectEqual(1, href_hit);

    var date_edits: u32 = 0;
    const calendar = try win.calendar(.{
        .on_change = struct {
            fn onDate(ctx: ?*anyopaque, _: u16, _: u8, _: u8) void {
                const n: *u32 = @ptrCast(@alignCast(ctx.?));
                n.* += 1;
            }
        }.onDate,
        .ctx = &date_edits,
    });
    calendar.pick(2026, 3, 15);
    calendar.pick(2026, 3, 15);
    try std.testing.expectEqual(1, date_edits);
    const month = try win.monthGrid(.{ .year = 2026, .month = 3 });
    try std.testing.expectEqual(31, month.dayCount());
    const dow = try win.dayOfWeekRow(.{});
    const weeks = try win.weekNumberColumn(.{ .year = 2026, .month = 3 });
    try std.testing.expectEqual(9, weeks.weekNumber(1));
    _ = dow;

    var splash: zigui.SplashScreen = .{ .image_path = "splash.png", .message = "Loading" };
    splash.show();
    try std.testing.expect(splash.visible);
    splash.finish();
    try std.testing.expect(!splash.visible);

    var tray_hits: u32 = 0;
    var tray: zigui.SystemTrayIcon = .{
        .icon_path = "tray.png",
        .tooltip = "zigui",
        .on_activate = struct {
            fn onClick(ctx: ?*anyopaque) void {
                const n: *u32 = @ptrCast(@alignCast(ctx.?));
                n.* += 1;
            }
        }.onClick,
        .ctx = &tray_hits,
    };
    tray.show();
    try std.testing.expect(tray.visible);
    tray.activate();
    try std.testing.expectEqual(1, tray_hits);
    tray.hide();
    try std.testing.expect(!tray.visible);

    const band = try win.rubberBand(.{});
    band.setGeometry(.{ .origin = .{ .x = 1, .y = 2 }, .size = .{ .width = 3, .height = 4 } });
    try std.testing.expectEqual(3, band.geometry.size.width);
    band.show();
    try std.testing.expect(band.visible);
    band.hide();

    const help = try win.label(.{ .text = "Help", .whats_this = "Longer help" });
    try std.testing.expectEqualStrings("Longer help", help.whats_this);

    const mdi = try win.mdiArea();
    const sub_a = try win.label(.{ .text = "A" });
    const sub_b = try win.label(.{ .text = "B" });
    try mdi.addSubWindow("A", .{ .label = sub_a });
    try mdi.addSubWindow("B", .{ .label = sub_b });
    try std.testing.expectEqual(2, mdi.windows.len);
    mdi.cascade();
    try std.testing.expectEqual(24, mdi.windows[1].x);

    const focus_frame = try win.focusFrame();
    const focused = try win.button(.{ .label = "Focus" });
    focused.setFocus();
    focus_frame.track(.{ .button = focused });
    try std.testing.expect(focus_frame.target != null);

    const slider = try win.slider(.{ .min = 0, .max = 10, .value = 5 });
    slider.wheel(.{ .delta_y = 1 });
    try std.testing.expectEqual(6, slider.value);

    var dropped: u32 = 0;
    const drop_label = try win.label(.{
        .text = "drop",
        .on_drop = struct {
            fn onDrop(ctx: ?*anyopaque, text: []const u8) void {
                const n: *u32 = @ptrCast(@alignCast(ctx.?));
                if (std.mem.eql(u8, text, "hello")) n.* += 1;
            }
        }.onDrop,
        .ctx = &dropped,
    });
    drop_label.drop("hello");
    try std.testing.expectEqual(1, dropped);

    try app.setClipboard("clip");
    try std.testing.expectEqualStrings("clip", app.clipboard());

    var gestures: u32 = 0;
    const gest = try win.label(.{
        .text = "g",
        .on_gesture = struct {
            fn onGesture(ctx: ?*anyopaque, _: zigui.event.Gesture) void {
                const n: *u32 = @ptrCast(@alignCast(ctx.?));
                n.* += 1;
            }
        }.onGesture,
        .ctx = &gestures,
    });
    gest.gesture(.{ .kind = .tap });
    gest.gesture(.{ .kind = .swipe, .delta_x = 10 });
    gest.gesture(.{ .kind = .pinch, .scale = 1.2 });
    try std.testing.expectEqual(3, gestures);

    const named = try win.button(.{ .label = "OK", .accessible_name = "confirm" });
    try std.testing.expectEqualStrings("confirm", named.accessible_name);
    const field = try win.textInput(.{ .accessible_name = "email", .accessible_role = .text });
    try std.testing.expectEqual(zigui.widget.AccessibleRole.text, field.accessible_role);

    named.cursor = .hand;
    try std.testing.expectEqual(zigui.widget.Cursor.hand, named.cursor);

    app.setPalette(.{ .accent = .{ .r = 1, .g = 2, .b = 3 } });
    try std.testing.expectEqual(1, app.palette.accent.r);

    const scene = try app.graphicsScene();
    try scene.add(.{ .kind = .rect, .w = 10, .h = 10 });
    try scene.add(.{ .kind = .ellipse, .w = 8, .h = 8 });
    try std.testing.expectEqual(2, scene.count());
    scene.remove(0);
    try std.testing.expectEqual(1, scene.count());
    try scene.add(.{ .kind = .line, .x2 = 4, .y2 = 5 });
    try scene.add(.{ .kind = .pixmap, .path = "pic.png" });
    try scene.add(.{ .kind = .text, .text = "hi" });
    try std.testing.expectEqualStrings("hi", scene.items[3].text);
    const view = try win.graphicsView(scene);
    view.setScale(2);
    view.setOffset(3, 4);
    try std.testing.expectEqual(2, view.scale);
    try std.testing.expectEqual(3, view.offset_x);

    const gpu = try win.gpuView(.{ .width = 120, .height = 80 });
    try std.testing.expectEqual(120, gpu.width);

    const save = try win.button(.{ .label = "&Save", .on_click = struct {
        fn onClick(ctx: ?*anyopaque) void {
            const n: *u32 = @ptrCast(@alignCast(ctx.?));
            n.* += 1;
        }
    }.onClick, .ctx = &tray_hits });
    const ok = try win.button(.{ .label = "OK", .default = true, .on_click = struct {
        fn onClick(ctx: ?*anyopaque) void {
            const n: *u32 = @ptrCast(@alignCast(ctx.?));
            n.* += 1;
        }
    }.onClick, .ctx = &dropped });
    const cancel = try win.button(.{ .label = "Cancel", .cancel = true, .on_click = struct {
        fn onClick(ctx: ?*anyopaque) void {
            const n: *u32 = @ptrCast(@alignCast(ctx.?));
            n.* += 1;
        }
    }.onClick, .ctx = &gestures });

    win.setContent(.{ .box = try win.box(.{ .children = &.{
        .{ .label = help },
        .{ .text_edit = edit },
        .{ .text_browser = browser },
        .{ .calendar = calendar },
        .{ .month_grid = month },
        .{ .rubber_band = band },
        .{ .mdi_area = mdi },
        .{ .focus_frame = focus_frame },
        .{ .slider = slider },
        .{ .graphics_view = view },
        .{ .gpu_view = gpu },
        .{ .button = save },
        .{ .button = ok },
        .{ .button = cancel },
        .{ .button = focused },
    } }) });
    win.show();
    try app.run();
    try std.testing.expectEqual(1, win.scale);
    try std.testing.expectEqual(640, win.options.size.width);

    win.sendKey(.{ .code = 's', .text = "s", .pressed = true, .alt = true });
    try std.testing.expectEqual(2, tray_hits);
    win.sendKey(.{ .code = zigui.event.key_return, .pressed = true });
    try std.testing.expectEqual(2, dropped);
    win.sendKey(.{ .code = zigui.event.key_escape, .pressed = true });
    try std.testing.expectEqual(4, gestures);

    win.setTitle("renamed");
    try std.testing.expectEqualStrings("renamed", win.options.title);
    win.setIcon("app.png");
    try std.testing.expectEqualStrings("app.png", win.icon);

    const dump = try win.snapshot(gpa);
    defer gpa.free(dump);
    try std.testing.expect(std.mem.indexOf(u8, dump, "label Help") != null);
    try std.testing.expect(std.mem.indexOf(u8, dump, "box") != null);

    const other = try app.createWindow(.{ .title = "two" });
    other.show();
    try app.run();
    try std.testing.expect(win.visible and other.visible);
    try std.testing.expect(other.requestClose());
    try std.testing.expect(win.visible);

    app.pending_page = "A4";
    try std.testing.expectEqualStrings("A4", app.printDialog().?);
    try std.testing.expect(app.pageSetupDialog() == null);

    const icon_btn = try win.button(.{ .label = "Icon", .icon_path = "save.png" });
    try std.testing.expectEqualStrings("save.png", icon_btn.icon_path);
    var icon_items = [_]zigui.MenuItem{.{ .text = "Open", .icon_path = "open.png" }};
    const menu = try win.menu(.{ .items = &icon_items });
    try std.testing.expectEqualStrings("open.png", menu.items[0].icon_path);
}

test "gallery snapshot lists the form tree" {
    const gpa = std.testing.allocator;
    const app = try zigui.App.create(gpa, .{});
    defer app.destroy();
    const win = try app.createWindow(.{ .title = "form" });
    const name = try win.textInput(.{ .value = "Ada" });
    const root = try win.box(.{ .children = &.{
        .{ .label = try win.label(.{ .text = "Create account" }) },
        .{ .form = try win.form(.{ .rows = &.{
            .{ .label = "Name", .field = .{ .text_input = name } },
        } }) },
    } });
    win.setContent(.{ .box = root });
    win.show();
    try app.run();
    const dump = try win.snapshot(gpa);
    defer gpa.free(dump);
    try std.testing.expect(std.mem.indexOf(u8, dump, "label Create account") != null);
    try std.testing.expect(std.mem.indexOf(u8, dump, "text_input Ada") != null);
    try std.testing.expect(std.mem.indexOf(u8, dump, "form") != null);
    try std.testing.expect(std.mem.indexOf(u8, dump, "box") != null);
}

test "setFocus works on every focusable widget added after wave 015" {
    const app = try zigui.App.create(std.testing.allocator, .{});
    defer app.destroy();
    const win = try app.createWindow(.{});
    const spin = try win.spinBox(.{});
    const dial = try win.dial(.{});
    const search = try win.searchField(.{});
    win.setContent(.{ .box = try win.box(.{ .children = &.{
        .{ .spin_box = spin },
        .{ .dial = dial },
        .{ .search_field = search },
    } }) });
    win.show();
    try app.run();
    spin.setFocus();
    try std.testing.expect(spin.focused);
    dial.setFocus();
    try std.testing.expect(dial.focused and !spin.focused);
    search.setFocus();
    try std.testing.expect(search.focused and !dial.focused);
}

fn countHit(ctx: ?*anyopaque) void {
    const n: *u32 = @ptrCast(@alignCast(ctx.?));
    n.* += 1;
}

fn countIndex(ctx: ?*anyopaque, _: usize) void {
    countHit(ctx);
}

test "a modal dialog blocks its parent but not its own buttons" {
    const app = try zigui.App.create(std.testing.allocator, .{});
    defer app.destroy();
    const win = try app.createWindow(.{});
    var outside: u32 = 0;
    var inside: u32 = 0;
    var dismissed: u32 = 0;
    const parent = try win.button(.{ .label = "Parent", .on_click = countHit, .ctx = &outside });
    const accept = try win.button(.{ .label = "Accept", .on_click = countHit, .ctx = &inside });
    win.setContent(.{ .button = parent });
    const dialog = try app.createDialog("Modal", .{ .box = try win.box(.{ .children = &.{.{ .button = accept }} }) });
    dialog.modal = true;
    dialog.on_close = countHit;
    dialog.ctx = &dismissed;
    dialog.open();
    parent.click();
    accept.click();
    try std.testing.expectEqual(0, outside);
    try std.testing.expectEqual(1, inside);
    accept.setFocus();
    try std.testing.expect(accept.focused);

    dialog.close();
    try std.testing.expectEqual(0, dismissed);
    parent.click();
    try std.testing.expectEqual(1, outside);
    dialog.open();
    dialog.notifyClosed();
    dialog.notifyClosed();
    try std.testing.expectEqual(1, dismissed);
    try std.testing.expect(!dialog.open_flag);
}

test "a tab bar moves the pages it is paired with" {
    const app = try zigui.App.create(std.testing.allocator, .{});
    defer app.destroy();
    const win = try app.createWindow(.{});
    const a: zigui.Widget = .{ .label = try win.label(.{ .text = "a" }) };
    const b: zigui.Widget = .{ .label = try win.label(.{ .text = "b" }) };
    var changes: u32 = 0;
    const bar = try win.tabBar(.{ .tabs = &.{ "A", "B" }, .on_change = countIndex, .ctx = &changes });
    const pages = try win.stack(.{ .children = &.{ a, b } });
    const tabs = try win.tabWidget(bar, pages);
    bar.select(1);
    try std.testing.expectEqual(1, pages.current);
    try std.testing.expectEqual(1, changes);
    tabs.setCurrent(0);
    try std.testing.expectEqual(0, pages.current);
    try std.testing.expectEqual(1, changes);
    bar.setEnabled(false);
    tabs.select(1);
    try std.testing.expectEqual(0, pages.current);
}

test "views follow their model" {
    const app = try zigui.App.create(std.testing.allocator, .{});
    defer app.destroy();
    const win = try app.createWindow(.{});
    const rows = try win.stringListModel(&.{ "a", "b", "c" });
    const list = try win.list(.{ .model = rows, .check_rows = true });
    list.select(2);
    list.toggleRow(0);
    try rows.setRows(&.{ "x", "y" });
    try std.testing.expectEqual(null, list.selected);
    try std.testing.expectEqual(2, list.row_checked.len);
    try std.testing.expect(list.row_checked[0]);
    try rows.setRows(&.{ "x", "y", "z", "w" });
    list.toggleRow(3);
    try std.testing.expect(list.row_checked[3]);

    const undo = try app.undoStack();
    _ = try win.undoView(undo);
    try undo.push("one");
    try undo.push("two");
    try undo.push("three");
    undo.moveTo(1);
    try std.testing.expectEqualStrings("one", undo.currentText());
    undo.moveTo(99);
    try std.testing.expectEqualStrings("three", undo.currentText());
}

test "sorting a filtered table keeps the matching rows visible" {
    const app = try zigui.App.create(std.testing.allocator, .{});
    defer app.destroy();
    const win = try app.createWindow(.{});
    const table = try win.table(3, 1);
    table.setCell(0, 0, "pear");
    table.setCell(1, 0, "banana");
    table.setCell(2, 0, "mango");
    table.setFilter(0, "an");
    table.sortBy(0, true);
    for (0..3) |row| {
        const matches = std.mem.indexOf(u8, table.cell(row, 0), "an") != null;
        try std.testing.expectEqual(matches, table.rowVisible(row));
    }
}

test "tree rows map back to node paths" {
    const app = try zigui.App.create(std.testing.allocator, .{});
    defer app.destroy();
    const win = try app.createWindow(.{});
    const tree = try win.tree(&.{
        .{ .text = "a", .children = &.{ .{ .text = "a0" }, .{ .text = "a1" } } },
        .{ .text = "b" },
    });
    var buf: [zigui.Tree.max_depth]usize = undefined;
    try std.testing.expectEqualSlices(usize, &.{ 0, 1 }, tree.pathOfRow(2, &buf).?);
    try std.testing.expectEqualSlices(usize, &.{1}, tree.pathOfRow(3, &buf).?);
    try std.testing.expectEqual(null, tree.pathOfRow(4, &buf));
    tree.collapse(&.{0});
    try std.testing.expectEqualSlices(usize, &.{1}, tree.pathOfRow(1, &buf).?);
}

test "action shortcuts run from the window" {
    const app = try zigui.App.create(std.testing.allocator, .{});
    defer app.destroy();
    const win = try app.createWindow(.{});
    var saves: u32 = 0;
    const save = try app.action(.{ .text = "Save", .shortcut = "Ctrl+S", .on_trigger = countHit, .ctx = &saves });
    var inner = [_]zigui.MenuItem{.{ .text = "Save", .action = save }};
    const sub = try win.menu(.{ .title = "More", .items = &inner });
    var outer = [_]zigui.MenuItem{.{ .text = "More", .submenu = sub }};
    const menu = try win.menu(.{ .title = "File", .items = &outer });
    win.setContent(.{ .menu_bar = try win.menuBar(&.{menu}) });
    win.sendKey(.{ .code = 's', .text = "s", .pressed = true, .ctrl = true });
    win.sendKey(.{ .code = 's', .text = "s", .pressed = true });
    win.sendKey(.{ .code = 's', .text = "s", .pressed = true, .ctrl = true, .shift = true });
    try std.testing.expectEqual(1, saves);
    save.setEnabled(false);
    win.sendKey(.{ .code = 's', .text = "s", .pressed = true, .ctrl = true });
    try std.testing.expectEqual(1, saves);

    const wrap = try app.action(.{ .text = "Wrap", .checkable = true });
    wrap.trigger();
    try std.testing.expect(wrap.checked);
    wrap.trigger();
    try std.testing.expect(!wrap.checked);
}

test "captions translate mnemonics and keep plain ampersands" {
    const w = zigui.widget;
    var buf: [32]u8 = undefined;
    try std.testing.expectEqualStrings("_Save", w.nativeCaption(&buf, "&Save", '_'));
    try std.testing.expectEqualStrings("Save", w.nativeCaption(&buf, "&Save", null));
    try std.testing.expectEqualStrings("Tom & Jerry", w.nativeCaption(&buf, "Tom & Jerry", '_'));
    try std.testing.expectEqualStrings("R&D a__b", w.nativeCaption(&buf, "R&&D a_b", '_'));
    try std.testing.expectEqual(null, w.mnemonicOf("Tom & Jerry"));
    try std.testing.expectEqual(null, w.mnemonicOf("R&&D"));
    try std.testing.expectEqual('x', w.mnemonicOf("E&xit").?);
}

test "chords, weekdays and ISO weeks" {
    const e = zigui.event;
    var buf: [32]u8 = undefined;
    try std.testing.expectEqualStrings("Ctrl+Shift+S", e.formatChord(.{ .code = 'S', .pressed = true, .ctrl = true, .shift = true }, &buf).?);
    try std.testing.expectEqualStrings("Alt+F4", e.formatChord(.{ .code = 0xffc1, .pressed = true, .alt = true }, &buf).?);
    try std.testing.expectEqual(null, e.formatChord(.{ .code = 0xffe1, .pressed = true, .shift = true }, &buf));
    try std.testing.expectEqual(7, zigui.widget.weekday(2026, 3, 1));
    try std.testing.expectEqual(4, zigui.widget.weekday(1970, 1, 1));
    // Year boundaries, where a naive week count goes wrong.
    try std.testing.expectEqual(53, zigui.widget.isoWeek(2021, 1, 1));
    try std.testing.expectEqual(1, zigui.widget.isoWeek(2024, 12, 30));
    try std.testing.expectEqual(53, zigui.widget.isoWeek(2026, 12, 31));
}

test "editable dropdown keeps text and selection together" {
    const app = try zigui.App.create(std.testing.allocator, .{});
    defer app.destroy();
    const win = try app.createWindow(.{});
    var hits: u32 = 0;
    const menu = try win.dropdown(.{ .items = &.{ "one", "two" }, .editable = true, .on_change = countIndex, .ctx = &hits });
    menu.setSelected(1);
    try std.testing.expectEqualStrings("two", menu.text);
    menu.typeText("other");
    menu.select(1);
    try std.testing.expectEqualStrings("two", menu.text);
    try std.testing.expectEqual(2, hits);
    menu.select(1);
    try std.testing.expectEqual(2, hits);
}

test "wizard, focus frame, status and what's this" {
    const app = try zigui.App.create(std.testing.allocator, .{});
    defer app.destroy();
    const win = try app.createWindow(.{});
    var done: u32 = 0;
    const a = try win.button(.{ .label = "a", .whats_this = "Explains a" });
    const b = try win.button(.{ .label = "b" });
    const wizard = try win.wizard(&.{ .{ .button = a }, .{ .button = b } });
    wizard.on_finish = countHit;
    wizard.ctx = &done;
    wizard.finish();
    try std.testing.expectEqual(0, done);
    wizard.next();
    wizard.finish();
    wizard.finish();
    try std.testing.expectEqual(1, done);

    const frame = try win.focusFrame();
    win.setContent(.{ .wizard = wizard });
    b.setFocus();
    try std.testing.expect(frame.target.?.button == b);
    win.notifyFocused(.{ .button = a });
    try std.testing.expect(a.focused and !b.focused);
    try std.testing.expect(frame.target.?.button == a);

    try std.testing.expectEqual(null, win.takeWhatsThis(.{ .button = a }));
    win.whats_this_mode = true;
    try std.testing.expectEqualStrings("Explains a", win.takeWhatsThis(.{ .button = a }).?);
    try std.testing.expect(!win.whats_this_mode);

    const status = try win.statusBar("ready");
    status.showMessage("saving");
    try std.testing.expectEqualStrings("saving", status.currentText());
    status.clearMessage();
    try std.testing.expectEqualStrings("ready", status.currentText());
}
