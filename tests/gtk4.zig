//! Native tests for the GTK4 backend: `zig build test-gtk4`.
//!
//! The headless tests cover the model. These cover the peers: they act on the
//! GtkWidgets the way a user would (GTK emits the signals), check what reached
//! the zigui widget, then push from zigui and read the GtkWidgets back. They
//! need a display; `GDK_BACKEND=broadway` with `gtk4-broadwayd` will do.

const std = @import("std");
const zigui = @import("zigui");
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

const G = opaque {};
extern fn g_signal_emit_by_name(instance: *anyopaque, signal: [*:0]const u8, ...) void;
extern fn g_main_context_iteration(context: ?*anyopaque, may_block: c_int) c_int;
extern fn g_get_monotonic_time() i64;
extern fn g_idle_add(f: *const fn (?*anyopaque) callconv(.c) c_int, data: ?*anyopaque) c_uint;
extern fn g_timeout_add(ms: c_uint, f: *const fn (?*anyopaque) callconv(.c) c_int, data: ?*anyopaque) c_uint;
extern fn g_type_name_from_instance(instance: *anyopaque) [*:0]const u8;
extern fn g_log_set_writer_func(f: *const fn (c_uint, [*]const LogField, usize, ?*anyopaque) callconv(.c) c_int, data: ?*anyopaque, destroy: ?*anyopaque) void;
const LogField = extern struct { key: [*:0]const u8, value: ?*const anyopaque, length: isize };
extern fn gtk_widget_get_first_child(w: *G) ?*G;
extern fn gtk_widget_get_next_sibling(w: *G) ?*G;
extern fn gtk_widget_get_visible(w: *G) c_int;
extern fn gtk_widget_get_sensitive(w: *G) c_int;
extern fn gtk_widget_get_width(w: *G) c_int;
extern fn gtk_widget_has_css_class(w: *G, class: [*:0]const u8) c_int;
extern fn gtk_widget_get_mapped(w: *G) c_int;
extern fn gtk_widget_activate(w: *G) c_int;
extern fn gtk_window_list_toplevels() *List;
extern fn gtk_window_get_default_widget(w: *G) ?*G;
extern fn gtk_window_get_title(w: *G) ?[*:0]const u8;
extern fn gtk_window_close(w: *G) void;
const List = extern struct { data: ?*G, next: ?*List, prev: ?*List };
extern fn gtk_label_get_text(w: *G) [*:0]const u8;
extern fn gtk_button_get_label(w: *G) ?[*:0]const u8;
extern fn gtk_editable_get_text(w: *G) [*:0]const u8;
extern fn gtk_editable_set_text(w: *G, text: [*:0]const u8) void;
extern fn gtk_check_button_set_active(w: *G, on: c_int) void;
extern fn gtk_check_button_get_active(w: *G) c_int;
extern fn gtk_toggle_button_set_active(w: *G, on: c_int) void;
extern fn gtk_toggle_button_get_active(w: *G) c_int;
extern fn gtk_switch_set_active(w: *G, on: c_int) void;
extern fn gtk_switch_get_active(w: *G) c_int;
extern fn gtk_spin_button_set_value(w: *G, v: f64) void;
extern fn gtk_spin_button_get_value(w: *G) f64;
extern fn gtk_drop_down_set_selected(w: *G, i: c_uint) void;
extern fn gtk_drop_down_get_selected(w: *G) c_uint;
extern fn gtk_range_set_value(w: *G, v: f64) void;
extern fn gtk_scrollbar_get_adjustment(w: *G) *G;
extern fn gtk_adjustment_set_value(a: *G, v: f64) void;
extern fn gtk_adjustment_get_value(a: *G) f64;
extern fn gtk_paned_set_position(w: *G, p: c_int) void;
extern fn gtk_list_box_get_row_at_index(w: *G, i: c_int) ?*G;
extern fn gtk_list_box_select_row(w: *G, row: *G) void;
extern fn gtk_list_box_get_selected_row(w: *G) ?*G;
extern fn gtk_list_box_row_get_index(w: *G) c_int;
extern fn gtk_editable_label_start_editing(w: *G) void;
extern fn gtk_editable_label_stop_editing(w: *G, commit: c_int) void;
extern fn gtk_revealer_get_reveal_child(w: *G) c_int;
extern fn gtk_menu_button_popup(w: *G) void;
extern fn gtk_calendar_get_date(w: *G) *G;
extern fn g_date_time_get_day_of_month(d: *G) c_int;
extern fn g_date_time_unref(d: *G) void;
extern fn gtk_progress_bar_get_fraction(w: *G) f64;

var log_failures: u32 = 0;

/// GTK reports misuse as log messages. In a test each one is a failure.
fn onLog(level: c_uint, fields: [*]const LogField, count: usize, _: ?*anyopaque) callconv(.c) c_int {
    const warning_or_worse: c_uint = 4 | 8 | 16;
    if (level & warning_or_worse == 0) return 1;
    for (fields[0..count]) |field| {
        if (!std.mem.eql(u8, std.mem.span(field.key), "MESSAGE")) continue;
        const text: [*:0]const u8 = @ptrCast(field.value.?);
        // GTK's broadway backend logs this whenever any hidden window is shown
        // again, in a plain C program too.
        if (std.mem.indexOf(u8, std.mem.span(text), "without a current allocation") != null) continue;
        std.debug.print("  GTK: {s}\n", .{text});
        log_failures += 1;
    }
    return 1;
}

fn settle(ms: i64) void {
    const until = g_get_monotonic_time() + ms * 1000;
    while (g_get_monotonic_time() < until) {
        if (g_main_context_iteration(null, 0) == 0) std.Thread.yield() catch {};
    }
}

/// Runs the loop until GTK has given `w` a size. Without a client watching,
/// broadway draws only about one frame a second.
fn waitForLayout(w: *G) !void {
    const until = g_get_monotonic_time() + 5_000_000;
    while (gtk_widget_get_width(w) == 0) {
        if (g_get_monotonic_time() > until) return error.NoLayout;
        settle(10);
    }
}

fn peer(w: anytype) *G {
    return @ptrCast(w.native.?);
}

/// First descendant (or `root` itself) of a GTK type, skipping `skip` others.
fn find(root: *G, kind: []const u8, skip: usize) *G {
    var left = skip;
    return search(root, kind, &left) orelse std.debug.panic("no {s} #{d}", .{ kind, skip });
}

fn search(root: *G, kind: []const u8, left: *usize) ?*G {
    if (std.mem.eql(u8, std.mem.span(g_type_name_from_instance(root)), kind)) {
        if (left.* == 0) return root;
        left.* -= 1;
    }
    var child = gtk_widget_get_first_child(root);
    while (child) |w| : (child = gtk_widget_get_next_sibling(w)) {
        if (search(w, kind, left)) |found| return found;
    }
    return null;
}

fn hasLabel(root: *G, text: []const u8) bool {
    if (std.mem.eql(u8, std.mem.span(g_type_name_from_instance(root)), "GtkLabel") and
        std.mem.eql(u8, std.mem.span(gtk_label_get_text(root)), text)) return true;
    var child = gtk_widget_get_first_child(root);
    while (child) |w| : (child = gtk_widget_get_next_sibling(w)) {
        if (hasLabel(w, text)) return true;
    }
    return false;
}

fn click(button: *G) void {
    g_signal_emit_by_name(button, "clicked");
}

fn rowCount(list: *G) usize {
    var n: usize = 0;
    while (gtk_list_box_get_row_at_index(list, @intCast(n)) != null) n += 1;
    return n;
}

var hits: u32 = 0;
fn hit(_: ?*anyopaque) void {
    hits += 1;
}
fn hitText(_: ?*anyopaque, _: []const u8) void {
    hits += 1;
}
fn hitBool(_: ?*anyopaque, _: bool) void {
    hits += 1;
}
fn hitIndex(_: ?*anyopaque, _: usize) void {
    hits += 1;
}
fn hitInt(_: ?*anyopaque, _: i32) void {
    hits += 1;
}
fn hitValue(_: ?*anyopaque, _: f64) void {
    hits += 1;
}
fn hitCell(_: ?*anyopaque, _: usize, _: usize, _: []const u8) void {
    hits += 1;
}
fn hitPath(_: ?*anyopaque, _: []const usize) void {
    hits += 1;
}
fn hitDate(_: ?*anyopaque, _: u16, _: u8, _: u8) void {
    hits += 1;
}

/// Callbacks fired since the last call.
fn fired() u32 {
    defer hits = 0;
    return hits;
}

const Fixture = struct {
    app: *zigui.App,
    win: *zigui.Window,

    fn show(self: Fixture, root: zigui.Widget) void {
        self.win.setContent(root);
        settle(40);
        hits = 0;
    }
};

const Case = struct { name: []const u8, run: *const fn (Fixture) anyerror!void };
const cases = [_]Case{
    .{ .name = "text and buttons", .run = textAndButtons },
    .{ .name = "choices", .run = choices },
    .{ .name = "values", .run = values },
    .{ .name = "dates", .run = dates },
    .{ .name = "box and form edits", .run = layoutEdits },
    .{ .name = "containers", .run = containers },
    .{ .name = "list", .run = lists },
    .{ .name = "table", .run = tables },
    .{ .name = "tree and columns", .run = trees },
    .{ .name = "undo view", .run = undo },
    .{ .name = "menus and toolbar", .run = menus },
    .{ .name = "main window docks", .run = docks },
    .{ .name = "wizard and stack view", .run = pages },
    .{ .name = "dialogs", .run = dialogs },
    .{ .name = "blocking dialogs", .run = blockingDialogs },
    .{ .name = "text views", .run = textViews },
    .{ .name = "platform", .run = platform },
    .{ .name = "windows", .run = windows },
};

var failures: u32 = 0;

fn runCases(data: ?*anyopaque) callconv(.c) c_int {
    const f: *Fixture = @ptrCast(@alignCast(data.?));
    for (cases) |case| {
        log_failures = 0;
        hits = 0;
        const result = case.run(f.*);
        settle(20);
        if (result) |_| {} else |err| {
            if (@errorReturnTrace()) |trace| std.debug.dumpErrorReturnTrace(trace);
            std.debug.print("FAIL {s}: {t}\n", .{ case.name, err });
            failures += 1;
            continue;
        }
        if (log_failures > 0) failures += 1;
        std.debug.print("{s} {s}\n", .{ if (log_failures > 0) "FAIL" else "ok  ", case.name });
    }
    f.app.quit();
    return 0;
}

pub fn main() !void {
    g_log_set_writer_func(&onLog, null, null);
    var debug_alloc: std.heap.DebugAllocator(.{}) = .init;
    defer _ = debug_alloc.deinit();
    const app = try zigui.App.create(debug_alloc.allocator(), .{ .id = "org.zigui.test" });
    defer app.destroy();
    const win = try app.createWindow(.{ .title = "zigui gtk4 test", .size = .{ .width = 480, .height = 400 } });
    const start = try win.label(.{ .text = "start" });
    win.setContent(.{ .label = start });
    win.show();
    var fixture: Fixture = .{ .app = app, .win = win };
    _ = g_idle_add(&runCases, &fixture);
    try app.run();
    // Handles are dropped with the native windows, so this must be harmless.
    start.setText("after run");
    win.setTitle("after run");
    if (failures > 0) std.process.exit(1);
}

fn textAndButtons(f: Fixture) !void {
    const w = f.win;
    const label = try w.label(.{ .text = "Tom & Jerry", .tooltip = "tip" });
    const button = try w.button(.{ .label = "&Save", .on_click = hit, .default = true });
    const input = try w.textInput(.{ .value = "a", .max_length = 5, .on_change = hitText, .completions = &.{ "alpha", "beta" } });
    const frozen = try w.textInput(.{ .value = "fixed", .read_only = true });
    const area = try w.textArea(.{ .on_change = hitText });
    const search_field = try w.searchField(.{ .on_change = hitText });
    const tool = try w.toolButton(.{ .label = "Tool", .on_click = hit });
    const link = try w.commandLink(.{ .title = "Go", .description = "somewhere", .on_click = hit });
    const round = try w.roundButton(.{ .label = "R", .on_click = hit });
    f.show(.{ .box = try w.box(.{ .children = &.{
        .{ .label = label },        .{ .button = button },             .{ .text_input = input }, .{ .text_input = frozen },
        .{ .text_area = area },     .{ .search_field = search_field }, .{ .tool_button = tool }, .{ .command_link = link },
        .{ .round_button = round },
    } }) });

    try expectEqualStrings("Tom & Jerry", std.mem.span(gtk_label_get_text(peer(label))));
    label.setText("new");
    try expectEqualStrings("new", std.mem.span(gtk_label_get_text(peer(label))));
    try expect(hasLabel(peer(button), "Save"));
    try expectEqual(peer(button), gtk_window_get_default_widget(peer(w)).?);

    for ([_]*G{ peer(button), peer(tool), peer(link), peer(round) }) |b| click(b);
    try expectEqual(4, fired());
    button.setEnabled(false);
    try expectEqual(0, gtk_widget_get_sensitive(peer(button)));

    gtk_editable_set_text(peer(input), "alp");
    try expectEqualStrings("alp", input.value);
    try expect(fired() > 0);
    settle(30);
    click(find(peer(input), "GtkButton", 0));
    try expectEqualStrings("alpha", input.value);
    try expectEqualStrings("alpha", std.mem.span(gtk_editable_get_text(peer(input))));
    _ = fired();
    input.setText("quiet");
    try expectEqual(0, fired());
    try expectEqualStrings("quiet", std.mem.span(gtk_editable_get_text(peer(input))));
    input.setValid(false);
    try expect(gtk_widget_has_css_class(peer(input), "error") != 0);
    input.setFocus();
    settle(20);
    try expect(input.focused);
    area.setFocus();
    settle(20);
    try expect(area.focused and !input.focused);

    area.setText("one\ntwo");
    try expectEqual(0, fired());
    gtk_editable_set_text(peer(search_field), "query");
    try expectEqualStrings("query", search_field.value);
    try expect(fired() > 0);
}

fn choices(f: Fixture) !void {
    const w = f.win;
    const check = try w.checkbox(.{ .label = "Check", .on_toggle = hitBool });
    const radios = try w.radioGroup(.{ .items = &.{ "A", "B", "C" }, .on_change = hitIndex });
    const menu = try w.dropdown(.{ .items = &.{ "one", "two" }, .on_change = hitIndex });
    const combo = try w.dropdown(.{ .items = &.{ "red", "blue" }, .editable = true, .on_change = hitIndex });
    const sw = try w.toggleSwitch(.{ .label = "Switch", .on_toggle = hitBool });
    const fonts = try w.fontComboBox(.{ .families = &.{ "Sans", "Mono" }, .on_change = hitIndex });
    const wheel = try w.tumbler(.{ .items = &.{ "x", "y", "z" }, .on_change = hitIndex });
    f.show(.{ .box = try w.box(.{ .children = &.{
        .{ .checkbox = check },   .{ .radio_group = radios }, .{ .dropdown = menu }, .{ .dropdown = combo },
        .{ .toggle_switch = sw }, .{ .font_combo = fonts },   .{ .tumbler = wheel },
    } }) });

    gtk_check_button_set_active(peer(check), 1);
    try expect(check.checked);
    try expectEqual(1, fired());
    check.setChecked(false);
    try expectEqual(0, gtk_check_button_get_active(peer(check)));

    gtk_check_button_set_active(find(peer(radios), "GtkCheckButton", 2), 1);
    try expectEqual(2, radios.selected.?);
    try expectEqual(1, fired());
    radios.setSelected(0);
    try expectEqual(0, fired());
    try expectEqual(1, gtk_check_button_get_active(find(peer(radios), "GtkCheckButton", 0)));

    gtk_drop_down_set_selected(peer(menu), 1);
    try expectEqualStrings("two", menu.selectedItem());
    try expectEqual(1, fired());
    menu.setSelected(0);
    try expectEqual(0, gtk_drop_down_get_selected(peer(menu)));

    const entry = find(peer(combo), "GtkEntry", 0);
    gtk_editable_set_text(entry, "green");
    try expectEqualStrings("green", combo.text);
    combo.setSelected(1);
    try expectEqualStrings("blue", std.mem.span(gtk_editable_get_text(entry)));
    _ = fired();

    gtk_switch_set_active(find(peer(sw), "GtkSwitch", 0), 1);
    try expect(sw.checked);
    try expectEqual(1, fired());
    gtk_drop_down_set_selected(peer(fonts), 1);
    try expectEqualStrings("Mono", fonts.selectedFamily());
    _ = fired();

    click(find(peer(wheel), "GtkButton", 2));
    try expectEqual(1, wheel.current);
    try expectEqual(1, fired());
    try expect(hasLabel(find(peer(wheel), "GtkButton", 1), "y"));
}

fn values(f: Fixture) !void {
    const w = f.win;
    const slider = try w.slider(.{ .max = 10, .on_change = hitValue });
    const spin = try w.spinBox(.{ .on_change = hitInt });
    const real = try w.doubleSpinBox(.{ .on_change = hitValue });
    const progress = try w.progressBar(.{ .value = 25 });
    const bar = try w.scrollBar(.{ .on_change = hitValue });
    const lcd = try w.lcdNumber(.{ .digits = 4 });
    const dial = try w.dial(.{ .on_change = hitValue });
    const range = try w.rangeSlider(.{});
    const dots = try w.pageIndicator(.{ .count = 3 });
    const mark = try w.scrollIndicator(.{});
    const busy = try w.busyIndicator(.{ .running = true });
    const delay = try w.delayButton(.{ .label = "Hold" });
    f.show(.{ .box = try w.box(.{ .children = &.{
        .{ .slider = slider },       .{ .spin_box = spin },         .{ .double_spin_box = real }, .{ .progress_bar = progress },
        .{ .scroll_bar = bar },      .{ .lcd_number = lcd },        .{ .dial = dial },            .{ .range_slider = range },
        .{ .page_indicator = dots }, .{ .scroll_indicator = mark }, .{ .busy_indicator = busy },  .{ .delay_button = delay },
    } }) });

    gtk_range_set_value(peer(slider), 4);
    try expectEqual(4, slider.value);
    gtk_spin_button_set_value(peer(spin), 7);
    try expectEqual(7, spin.value);
    gtk_spin_button_set_value(peer(real), 1.25);
    try expectEqual(1.25, real.value);
    gtk_adjustment_set_value(gtk_scrollbar_get_adjustment(peer(bar)), 100);
    try expectEqual(100, bar.value);
    try expectEqual(4, fired());

    slider.setValue(1);
    spin.setValue(3);
    real.setValue(2.5);
    bar.setValue(50);
    dial.setValue(10);
    range.setRange(10, 20);
    dots.setCurrent(2);
    mark.setPosition(0.5);
    busy.setRunning(false);
    try expectEqual(0, fired());
    try expectEqual(3, gtk_spin_button_get_value(peer(spin)));
    try expectEqual(50, gtk_adjustment_get_value(gtk_scrollbar_get_adjustment(peer(bar))));
    try expectEqual(0.25, gtk_progress_bar_get_fraction(peer(progress)));
    progress.setValue(50);
    try expectEqual(0.5, gtk_progress_bar_get_fraction(peer(progress)));
    progress.setIndeterminate(true);
    settle(150);
    progress.setIndeterminate(false);
    settle(150);
    try expectEqual(0.5, gtk_progress_bar_get_fraction(peer(progress)));

    lcd.setValue(42);
    try expectEqualStrings("  42", std.mem.span(gtk_label_get_text(peer(lcd))));
    lcd.setValue(3.14159);
    try expectEqualStrings("3.14", std.mem.span(gtk_label_get_text(peer(lcd))));
    lcd.setValue(123456);
    try expectEqualStrings("----", std.mem.span(gtk_label_get_text(peer(lcd))));
}

fn dates(f: Fixture) !void {
    const w = f.win;
    const date = try w.datePicker(.{ .year = 2026, .month = 1, .day = 31, .on_change = hitDate });
    const time = try w.timePicker(.{});
    const both = try w.dateTimePicker(.{});
    const calendar = try w.calendar(.{ .year = 2026, .month = 3, .day = 1, .on_change = hitDate });
    f.show(.{ .box = try w.box(.{ .children = &.{
        .{ .date_picker = date },                .{ .time_picker = time },                        .{ .date_time_picker = both },                          .{ .calendar = calendar },
        .{ .month_grid = try w.monthGrid(.{}) }, .{ .day_of_week_row = try w.dayOfWeekRow(.{}) }, .{ .week_number_column = try w.weekNumberColumn(.{}) },
    } }) });
    const month = find(peer(date), "GtkSpinButton", 1);
    gtk_spin_button_set_value(month, 2);
    // 31 February does not exist, so the peer goes back.
    try expectEqual(1, date.month);
    try expectEqual(1, gtk_spin_button_get_value(month));
    try expectEqual(0, fired());
    gtk_spin_button_set_value(month, 3);
    try expectEqual(3, date.month);
    try expectEqual(1, fired());
    // More than one part changes; none of the steps may be rejected.
    date.setDate(2026, 2, 28);
    try expectEqual(2, gtk_spin_button_get_value(month));
    try expectEqual(28, gtk_spin_button_get_value(find(peer(date), "GtkSpinButton", 2)));
    try expectEqual(0, fired());

    gtk_spin_button_set_value(find(peer(both), "GtkSpinButton", 4), 30);
    try expectEqual(30, both.minute);

    calendar.setDate(2026, 3, 20);
    const shown = gtk_calendar_get_date(peer(calendar));
    defer g_date_time_unref(shown);
    try expectEqual(20, g_date_time_get_day_of_month(shown));
    try expectEqual(0, fired());
    g_signal_emit_by_name(peer(calendar), "day-selected");
    try expectEqual(0, fired());
}

fn layoutEdits(f: Fixture) !void {
    const w = f.win;
    const a = try w.label(.{ .text = "a" });
    const b = try w.label(.{ .text = "b" });
    const box = try w.box(.{ .children = &.{ .{ .label = a }, .{ .label = b } } });
    const x = try w.textInput(.{});
    const y = try w.textInput(.{});
    const z = try w.textInput(.{});
    const late = try w.textInput(.{});
    const form = try w.form(.{ .rows = &.{
        .{ .label = "x", .field = .{ .text_input = x } },
        .{ .label = "y", .field = .{ .text_input = y } },
        .{ .label = "z", .field = .{ .text_input = z } },
    } });
    f.show(.{ .box = try w.box(.{ .children = &.{ .{ .box = box }, .{ .form = form } } }) });
    box.remove(.{ .label = a });
    try expectEqual(null, a.native);
    a.setText("safe after removal");
    try box.append(.{ .label = a });
    try expect(hasLabel(peer(box), "safe after removal"));

    form.remove(0);
    try expect(!hasLabel(peer(form), "x"));
    try form.append(.{ .label = "late", .field = .{ .text_input = late } });
    try waitForLayout(peer(late));
    var top: [3]f32 = undefined;
    for ([_]*zigui.TextInput{ y, z, late }, &top) |field, *slot| {
        var at: [2]f32 = undefined;
        try expect(gtk_widget_compute_point(peer(field), peer(form), &.{ 0, 0 }, &at) != 0);
        slot.* = at[1];
    }
    try expect(top[0] < top[1] and top[1] < top[2]);
}
extern fn gtk_widget_compute_point(w: *G, target: *G, point: *const [2]f32, out: *[2]f32) c_int;

fn containers(f: Fixture) !void {
    const w = f.win;
    const text = struct {
        fn text(win: *zigui.Window, s: [:0]const u8) !zigui.Widget {
            return .{ .label = try win.label(.{ .text = s }) };
        }
    }.text;
    const bar = try w.tabBar(.{ .tabs = &.{ "One", "Two" }, .on_change = hitIndex });
    const p0 = try text(w, "p0");
    const p1 = try text(w, "p1");
    const stack = try w.stack(.{ .children = &.{ p0, p1 } });
    const tabs = try w.tabWidget(bar, stack);
    const group = try w.groupBox(.{ .title = "Group", .checkable = true, .child = try text(w, "in group"), .on_toggle = hitBool });
    const t0 = try text(w, "t0");
    const t1 = try text(w, "t1");
    const box = try w.toolBox(.{ .titles = &.{ "T0", "T1" }, .pages = &.{ t0, t1 }, .on_change = hitIndex });
    const split = try w.splitter(.{ .first = try text(w, "left"), .second = try text(w, "right"), .position = 0.25, .on_change = hitValue });
    const drawer = try w.drawer(.{ .child = try text(w, "drawer") });
    const popup = try w.popup(.{ .child = try text(w, "popup") });
    const frame = try w.frame(.{ .child = try text(w, "framed") });
    const pane = try w.pane(.{ .child = try text(w, "pane"), .margin = 4 });
    const grid = try w.grid(.{ .cells = &.{.{ .row = 0, .column = 0, .child = try text(w, "cell") }} });
    const scroll = try w.scrollArea(.{ .child = .{ .box = try w.box(.{ .children = &.{
        try text(w, "1"), try text(w, "2"),  try text(w, "3"),  try text(w, "4"),
        try text(w, "5"), try text(w, "6"),  try text(w, "7"),  try text(w, "8"),
        try text(w, "9"), try text(w, "10"), try text(w, "11"), try text(w, "12"),
    } }) } });
    f.show(.{ .box = try w.box(.{ .children = &.{
        .{ .tab_widget = tabs }, .{ .group_box = group },    .{ .tool_box = box },                  .{ .splitter = split },
        .{ .drawer = drawer },   .{ .popup = popup },        .{ .frame = frame },                   .{ .pane = pane },
        .{ .grid = grid },       .{ .scroll_area = scroll }, .{ .size_grip = try w.sizeGrip(.{}) }, .{ .spacer = try w.spacer(.{}) },
    } }) });

    gtk_toggle_button_set_active(find(peer(bar), "GtkToggleButton", 1), 1);
    try expectEqual(1, bar.current);
    try expectEqual(1, stack.current);
    try expectEqual(1, fired());
    settle(20);
    try expect(gtk_widget_get_mapped(@ptrCast(zigui.widget.nativeOf(p1).?)) != 0);
    tabs.setCurrent(0);
    try expectEqual(1, gtk_toggle_button_get_active(find(peer(bar), "GtkToggleButton", 0)));
    try expectEqual(0, fired());

    gtk_check_button_set_active(find(peer(group), "GtkCheckButton", 0), 0);
    try expect(!group.checked);
    try expectEqual(0, gtk_widget_get_sensitive(@ptrCast(zigui.widget.nativeOf(group.child.?).?)) & 0);
    try expectEqual(1, fired());

    click(find(peer(box), "GtkButton", 1));
    try expectEqual(1, box.current);
    try expectEqual(0, gtk_widget_get_visible(@ptrCast(zigui.widget.nativeOf(t0).?)));
    try expectEqual(1, gtk_widget_get_visible(@ptrCast(zigui.widget.nativeOf(t1).?)));
    try expectEqual(1, fired());

    try expectEqual(0.25, split.position);
    try waitForLayout(peer(split));
    const width: f64 = @floatFromInt(gtk_widget_get_width(peer(split)));
    gtk_paned_set_position(peer(split), @intFromFloat(width * 0.5));
    try std.testing.expectApproxEqAbs(0.5, split.position, 0.02);
    try expectEqual(1, fired());

    drawer.open();
    try expectEqual(1, gtk_revealer_get_reveal_child(peer(drawer)));
    popup.open();
    settle(40);
    try expect(popup.open_flag);
    popup.close();
    settle(40);
    try expect(!popup.open_flag);

    scroll.setOffset(0, 30);
    settle(20);
    try expectEqual(30, scroll.offset_y);
}

fn lists(f: Fixture) !void {
    const w = f.win;
    const model = try w.stringListModel(&.{ "ant", "bee", "cat" });
    const one = try w.list(.{ .model = model, .on_change = hitIndex });
    const many = try w.list(.{ .model = model, .mode = .multiple, .on_change = hitIndex });
    const checks = try w.list(.{ .model = model, .check_rows = true, .on_toggle = hitBool });
    const radio = try w.list(.{ .model = model, .radio_rows = true, .on_toggle = hitBool });
    const swipes = try w.list(.{ .model = model, .swipe_rows = true, .switch_rows = true, .on_swipe_action = hit });
    f.show(.{ .box = try w.box(.{ .children = &.{ .{ .list = one }, .{ .list = many }, .{ .list = checks }, .{ .list = radio }, .{ .list = swipes } } }) });

    const list = find(peer(one), "GtkListBox", 0);
    gtk_list_box_select_row(list, gtk_list_box_get_row_at_index(list, 2).?);
    try expectEqual(2, one.selected.?);
    try expectEqual(1, fired());
    one.setSelected(0);
    settle(20);
    try expectEqual(0, gtk_list_box_row_get_index(gtk_list_box_get_selected_row(list).?));
    try expectEqual(0, fired());

    const multi = find(peer(many), "GtkListBox", 0);
    gtk_list_box_select_row(multi, gtk_list_box_get_row_at_index(multi, 0).?);
    gtk_list_box_select_row(multi, gtk_list_box_get_row_at_index(multi, 2).?);
    try expect(many.isSelected(0) and many.isSelected(2) and !many.isSelected(1));
    _ = fired();

    gtk_check_button_set_active(find(peer(checks), "GtkCheckButton", 1), 1);
    try expect(checks.row_checked[1]);
    try expectEqual(1, fired());
    // Each radio row holds a hidden partner button before the visible one.
    gtk_check_button_set_active(find(peer(radio), "GtkCheckButton", 1), 1);
    gtk_check_button_set_active(find(peer(radio), "GtkCheckButton", 5), 1);
    settle(20);
    try expect(!radio.row_checked[0] and radio.row_checked[2]);
    try expectEqual(0, gtk_check_button_get_active(find(peer(radio), "GtkCheckButton", 1)));
    _ = fired();

    swipes.swipe(1);
    settle(20);
    try expectEqual(1, gtk_revealer_get_reveal_child(find(peer(swipes), "GtkRevealer", 1)));
    click(find(find(peer(swipes), "GtkRevealer", 1), "GtkButton", 0));
    try expectEqual(1, fired());

    try model.setRows(&.{ "dog", "elk", "fox", "gnu" });
    settle(20);
    try expectEqual(4, rowCount(list));
    try expect(hasLabel(list, "gnu") and !hasLabel(list, "ant"));
}

fn tables(f: Fixture) !void {
    const w = f.win;
    const table = try w.table(3, 2);
    table.column_headers = &.{ "Name", "Kind" };
    table.on_cell = hitCell;
    for ([_][:0]const u8{ "pear", "apple", "mango" }, 0..) |name, i| table.setCell(i, 0, name);
    f.show(.{ .table = table });
    const first = struct {
        fn first(t: *zigui.Table) []const u8 {
            return std.mem.span(gtk_editable_get_text(find(peer(t), "GtkEditableLabel", 0)));
        }
    }.first;
    try expectEqualStrings("pear", first(table));
    click(find(peer(table), "GtkButton", 0));
    settle(20);
    try expectEqualStrings("apple", first(table));
    click(find(peer(table), "GtkButton", 0));
    settle(20);
    try expectEqualStrings("pear", first(table));

    const cell = find(peer(table), "GtkEditableLabel", 0);
    gtk_editable_label_start_editing(cell);
    try expect(table.editing != null);
    gtk_editable_set_text(cell, "plum");
    gtk_editable_label_stop_editing(cell, 1);
    try expectEqualStrings("plum", table.cell(0, 0));
    try expectEqual(null, table.editing);
    try expectEqual(1, fired());
    gtk_editable_label_start_editing(cell);
    gtk_editable_set_text(cell, "dropped");
    gtk_editable_label_stop_editing(cell, 0);
    try expectEqualStrings("plum", table.cell(0, 0));
    try expectEqual(0, fired());

    try table.selectRect(0, 0, 1, 1);
    settle(20);
    try expect(gtk_widget_has_css_class(cell, "zigui-selected") != 0);
    table.setFilter(0, "apple");
    settle(20);
    try expectEqualStrings("apple", first(table));
}

fn trees(f: Fixture) !void {
    const w = f.win;
    const nodes: []const zigui.Tree.Node = &.{
        .{ .text = "fruit", .children = &.{ .{ .text = "pear" }, .{ .text = "fig", .checkable = true } } },
        .{ .text = "stone" },
    };
    const tree = try w.tree(nodes);
    tree.on_change = hitPath;
    tree.on_toggle = hitBool;
    const other = try w.tree(nodes);
    const columns = try w.columnView(other);
    f.show(.{ .box = try w.box(.{ .children = &.{ .{ .tree = tree }, .{ .column_view = columns } } }) });
    const list = find(peer(tree), "GtkListBox", 0);
    try expectEqual(4, rowCount(list));
    gtk_list_box_select_row(list, gtk_list_box_get_row_at_index(list, 2).?);
    try std.testing.expectEqualSlices(usize, &.{ 0, 1 }, tree.selected);
    try expectEqual(1, fired());
    gtk_check_button_set_active(find(list, "GtkCheckButton", 0), 1);
    try expect(tree.nodeAt(&.{ 0, 1 }).?.checked);
    try expectEqual(1, fired());
    settle(20);
    click(find(list, "GtkButton", 0));
    settle(20);
    try expectEqual(2, rowCount(list));

    const roots = find(peer(columns), "GtkListBox", 0);
    gtk_list_box_select_row(roots, gtk_list_box_get_row_at_index(roots, 0).?);
    settle(20);
    const second = find(peer(columns), "GtkListBox", 1);
    try expectEqual(2, rowCount(second));
    gtk_list_box_select_row(second, gtk_list_box_get_row_at_index(second, 1).?);
    settle(20);
    try std.testing.expectEqualSlices(usize, &.{ 0, 1 }, other.selected);
}

fn undo(f: Fixture) !void {
    const stack = try f.app.undoStack();
    const view = try f.win.undoView(stack);
    f.show(.{ .undo_view = view });
    try stack.push("type");
    try stack.push("bold");
    settle(20);
    const list = find(peer(view), "GtkListBox", 0);
    try expectEqual(3, rowCount(list));
    stack.undo();
    settle(20);
    try expectEqual(1, gtk_list_box_row_get_index(gtk_list_box_get_selected_row(list).?));
    gtk_list_box_select_row(list, gtk_list_box_get_row_at_index(list, 0).?);
    try expectEqual(0, stack.index);
}

fn menus(f: Fixture) !void {
    const w = f.win;
    const wrap = try f.app.action(.{ .text = "Wrap", .checkable = true, .shortcut = "Ctrl+W", .on_trigger = hit });
    var items = [_]zigui.MenuItem{ .{ .text = "Open", .on_click = hit }, .{ .separator = true }, .{ .action = wrap } };
    const menu = try w.menu(.{ .title = "&File", .items = &items });
    const bar = try w.menuBar(&.{menu});
    var tools: [3]zigui.Widget = undefined;
    for (&tools) |*t| t.* = .{ .tool_button = try w.toolButton(.{ .label = "T" }) };
    const toolbar = try w.toolBar(&tools);
    const status = try w.statusBar("ready");
    f.show(.{ .box = try w.box(.{ .children = &.{ .{ .menu_bar = bar }, .{ .tool_bar = toolbar }, .{ .status_bar = status } } }) });
    gtk_menu_button_popup(peer(menu));
    settle(40);
    try expect(menu.open_flag);
    try expect(hasLabel(peer(menu), "Ctrl+W"));
    const popover = find(peer(menu), "GtkPopover", 0);
    click(find(popover, "GtkButton", 1));
    try expect(wrap.checked);
    try expectEqual(1, fired());
    settle(300);
    try expect(!menu.open_flag);

    toolbar.setWidth(80);
    settle(20);
    try expectEqual(1, gtk_widget_get_visible(find(peer(toolbar), "GtkMenuButton", 0)));
    toolbar.setWidth(0);
    settle(20);
    try expectEqual(0, gtk_widget_get_visible(find(peer(toolbar), "GtkMenuButton", 0)));
    status.showMessage("busy");
    try expectEqualStrings("busy", std.mem.span(gtk_label_get_text(peer(status))));
    status.clearMessage();
    try expectEqualStrings("ready", std.mem.span(gtk_label_get_text(peer(status))));
}

fn docks(f: Fixture) !void {
    const w = f.win;
    const main_window = try w.mainWindow(.{ .central = .{ .label = try w.label(.{ .text = "central" }) } });
    const a = try w.dockWidget(.{ .title = "A", .child = .{ .label = try w.label(.{ .text = "dock a" }) } });
    const b = try w.dockWidget(.{ .title = "B", .child = .{ .label = try w.label(.{ .text = "dock b" }) } });
    try main_window.addDock(a);
    f.show(.{ .main_window = main_window });
    try expect(hasLabel(peer(main_window), "central") and hasLabel(peer(main_window), "dock a"));
    try main_window.addDock(b);
    settle(20);
    try expect(hasLabel(peer(main_window), "dock b"));
    main_window.tabify(a, b);
    settle(20);
    _ = find(peer(main_window), "GtkNotebook", 0);
}

fn pages(f: Fixture) !void {
    const w = f.win;
    const p0: zigui.Widget = .{ .label = try w.label(.{ .text = "p0" }) };
    const p1: zigui.Widget = .{ .label = try w.label(.{ .text = "p1" }) };
    const wizard = try w.wizard(&.{ p0, p1 });
    wizard.on_finish = hit;
    const s0: zigui.Widget = .{ .label = try w.label(.{ .text = "s0" }) };
    const s1: zigui.Widget = .{ .label = try w.label(.{ .text = "s1" }) };
    const stack = try w.stackView(s0);
    const swipe = try w.swipeView(&.{ .{ .label = try w.label(.{ .text = "v0" }) }, .{ .label = try w.label(.{ .text = "v1" }) } });
    f.show(.{ .box = try w.box(.{ .children = &.{ .{ .wizard = wizard }, .{ .stack_view = stack }, .{ .swipe_view = swipe } } }) });
    click(find(peer(wizard), "GtkButton", 1));
    try expectEqual(1, wizard.current);
    try expectEqual(0, gtk_widget_get_visible(find(peer(wizard), "GtkButton", 1)));
    click(find(peer(wizard), "GtkButton", 2));
    try expect(wizard.finished);
    try expectEqual(1, fired());

    try stack.push(s1);
    settle(20);
    try expect(hasLabel(peer(stack), "s1"));
    stack.pop();
    settle(20);
    try expect(!hasLabel(peer(stack), "s1"));
    try stack.push(s1);
    settle(20);
    try expect(hasLabel(peer(stack), "s1"));
    swipe.setCurrent(1);
}

fn windowTitled(title: []const u8) ?*G {
    var at: ?*List = gtk_window_list_toplevels();
    while (at) |node| : (at = node.next) {
        const text = gtk_window_get_title(node.data.?) orelse continue;
        if (std.mem.eql(u8, std.mem.span(text), title) and gtk_widget_get_visible(node.data.?) != 0) return node.data;
    }
    return null;
}

fn dialogs(f: Fixture) !void {
    const w = f.win;
    const outside = try w.button(.{ .label = "outside", .on_click = hit });
    f.show(.{ .button = outside });
    const inside = try w.dialogButtonBox(.{ .on_ok = hit });
    const dialog = try f.app.createDialog("A dialog", .{ .dialog_button_box = inside });
    dialog.modal = true;
    dialog.on_close = hit;
    dialog.open();
    settle(40);
    const window = windowTitled("A dialog").?;
    outside.click();
    try expectEqual(0, fired());
    click(find(window, "GtkButton", 0));
    try expectEqual(1, fired());
    gtk_window_close(window);
    settle(40);
    try expect(!dialog.open_flag);
    try expectEqual(1, fired());
    try expectEqual(null, windowTitled("A dialog"));
    dialog.open();
    settle(20);
    dialog.close();
    settle(20);
    try expectEqual(null, windowTitled("A dialog"));
}

/// What to press once a blocking dialog is up: the button with this caption,
/// or with null the window's close button.
var press: ?[]const u8 = null;
var typed: ?[*:0]const u8 = null;

fn answer(data: ?*anyopaque) callconv(.c) c_int {
    const main_window: *G = @ptrCast(data.?);
    var at: ?*List = gtk_window_list_toplevels();
    while (at) |node| : (at = node.next) {
        const window = node.data.?;
        if (window == main_window or gtk_widget_get_visible(window) == 0) continue;
        if (typed) |text| gtk_editable_set_text(find(window, "GtkEntry", 0), text);
        if (press) |caption| {
            var i: usize = 0;
            var left: usize = 0;
            while (true) : (i += 1) {
                left = i;
                const button = search(window, "GtkButton", &left) orelse return 1;
                if (hasLabel(button, caption)) {
                    click(button);
                    return 0;
                }
            }
        }
        gtk_window_close(window);
        return 0;
    }
    return 1;
}

fn willPress(f: Fixture, caption: ?[]const u8, text: ?[*:0]const u8) void {
    press = caption;
    typed = text;
    _ = g_timeout_add(60, &answer, peer(f.win));
}

fn blockingDialogs(f: Fixture) !void {
    const app = f.app;
    f.show(.{ .label = try f.win.label(.{ .text = "blocking" }) });
    willPress(f, "Yes", null);
    try expectEqual(.yes, app.messageBox(.question, "100% sure?"));
    willPress(f, "No", null);
    try expectEqual(.no, app.messageBox(.question, "sure?"));
    // Not by the close button: GTK 4.14 itself logs a critical for that.
    willPress(f, "Cancel", null);
    try expectEqual(.cancel, app.messageBox(.question, "sure?"));
    willPress(f, "OK", null);
    try expectEqual(.ok, app.messageBox(.information, "done"));

    willPress(f, "OK", "Ada");
    try expectEqualStrings("Ada", app.inputText("Name").?);
    willPress(f, "Cancel", "Ada");
    try expectEqual(null, app.inputText("Name"));
    willPress(f, "OK", null);
    try expectEqual(0, app.inputInt("Count").?);
    willPress(f, "OK", null);
    try expectEqual(0, app.inputItem(&.{ "a", "b" }).?);
    willPress(f, null, null);
    try expectEqual(null, app.inputItem(&.{ "a", "b" }));
}

fn textViews(f: Fixture) !void {
    const w = f.win;
    const edit = try w.textEdit(.{ .value = "héllo world", .on_change = hitText });
    const browser = try w.textBrowser(.{ .html = "<h1>Hi</h1><p>See <a href='x:y'>this</a> & that", .on_link = hitText });
    f.show(.{ .box = try w.box(.{ .children = &.{ .{ .text_edit = edit }, .{ .text_browser = browser } } }) });
    edit.setBold(0, 6);
    edit.setItalic(3, 99);
    edit.setText("short");
    try expectEqual(0, fired());
    try expectEqualStrings("short", edit.value);
    try expectEqualStrings("Hi\nSee this & that", std.mem.span(gtk_label_get_text(peer(browser))));
    var handled: c_int = 0;
    g_signal_emit_by_name(peer(browser), "activate-link", @as([*:0]const u8, "x:y"), &handled);
    try expectEqual(1, fired());
    try expectEqual(1, handled);
}

fn ignoreGesture(_: ?*anyopaque, _: zigui.event.Gesture) void {}

fn platform(f: Fixture) !void {
    const w = f.win;
    const scene = try f.app.graphicsScene();
    try scene.add(.{ .kind = .rect, .w = 20, .h = 10 });
    try scene.add(.{ .kind = .ellipse, .w = 20, .h = 10 });
    try scene.add(.{ .kind = .line, .x2 = 30, .y2 = 30 });
    try scene.add(.{ .kind = .text, .text = "scene" });
    try scene.add(.{ .kind = .pixmap, .path = "missing.png" });
    const view = try w.graphicsView(scene);
    const mdi = try w.mdiArea();
    try mdi.addSubWindow("one", .{ .label = try w.label(.{ .text = "sub one" }) });
    const band = try w.rubberBand(.{});
    const frame = try w.focusFrame();
    const target = try w.button(.{ .label = "target", .accessible_name = "Target", .cursor = .wait });
    const keys = try w.keySequenceEdit(.{});
    const source = try w.label(.{ .text = "drag me", .drag_text = "payload", .on_drop = hitText, .on_gesture = ignoreGesture });
    f.show(.{ .box = try w.box(.{ .children = &.{
        .{ .graphics_view = view }, .{ .mdi_area = mdi },      .{ .rubber_band = band }, .{ .focus_frame = frame },
        .{ .button = target },      .{ .key_sequence = keys }, .{ .label = source },     .{ .gpu_view = try w.gpuView(.{}) },
    } }) });
    view.setScale(2);
    try scene.add(.{ .kind = .rect, .w = 5, .h = 5 });
    try mdi.addSubWindow("two", .{ .label = try w.label(.{ .text = "sub two" }) });
    mdi.cascade();
    try expect(hasLabel(peer(mdi), "sub two"));
    band.setGeometry(.{ .origin = .{ .x = 2, .y = 2 }, .size = .{ .width = 30, .height = 20 } });
    band.show();
    try expectEqual(1, gtk_widget_get_visible(peer(band)));
    target.setFocus();
    try expect(gtk_widget_has_css_class(peer(target), "zigui-focus-frame") != 0);
    keys.setSequence("Ctrl+K");
    try expectEqualStrings("Ctrl+K", std.mem.span(gtk_editable_get_text(peer(keys))));

    try f.app.setClipboard("copied");
    try expectEqualStrings("copied", f.app.clipboard());
    f.app.setPalette(.{ .accent = .{ .r = 200 } });
    settle(20);
    try expect(w.scale >= 1);

    var splash: zigui.SplashScreen = .{ .message = "Loading" };
    splash.show();
    try expect(splash.native != null);
    splash.finish();
    try expectEqual(null, splash.native);
}

fn windows(f: Fixture) !void {
    const second = try f.app.createWindow(.{ .title = "second", .maximizable = false, .resizable = false });
    second.setContent(.{ .label = try second.label(.{ .text = "hello" }) });
    second.show();
    settle(40);
    try expect(windowTitled("second") != null);
    second.setTitle("renamed");
    try expect(windowTitled("renamed") != null);

    second.on_close = struct {
        fn refuse(_: *zigui.Window) bool {
            return false;
        }
    }.refuse;
    gtk_window_close(peer(second));
    settle(20);
    try expect(second.visible and windowTitled("renamed") != null);
    second.on_close = null;
    gtk_window_close(peer(second));
    settle(20);
    try expect(!second.visible);
    try expectEqual(null, windowTitled("renamed"));
    second.show();
    settle(20);
    try expect(windowTitled("renamed") != null);
    try expect(second.requestClose());
}
