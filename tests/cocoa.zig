//! Native tests for the Cocoa backend: `zig build test-cocoa -Dbackend=cocoa`
//! on a Mac.
//!
//! The headless tests cover the model. These cover the peers: they act on the
//! controls the way a user would, check what reached the zigui widget, then
//! push from zigui and read the controls back.

const std = @import("std");
const zigui = @import("zigui");
const o = @import("objc");
const send = o.send;
const Obj = o.Obj;
const Id = o.Id;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

extern const NSDefaultRunLoopMode: Id;
extern const NSModalPanelRunLoopMode: Id;
extern const NSEventTrackingRunLoopMode: Id;

fn nsApp() Obj {
    return send(Id, o.class("NSApplication"), "sharedApplication", .{}).?;
}

/// Handles events and timers for a while.
fn settle(ms: u64) void {
    const until = send(Id, o.class("NSDate"), "dateWithTimeIntervalSinceNow:", .{@as(f64, @floatFromInt(ms)) / 1000});
    while (send(Id, nsApp(), "nextEventMatchingMask:untilDate:inMode:dequeue:", .{ @as(u64, std.math.maxInt(u32)), until, NSDefaultRunLoopMode, true })) |ev| {
        send(void, nsApp(), "sendEvent:", .{ev});
    }
}

/// Runs `call` once after `ms`, also while a dialog or a menu is up.
fn later(ms: u64, call: *const fn () void) void {
    const helper = o.make("ZigUITestTimer");
    o.setContext(helper, "ZigUITestTimer", @ptrCast(@constCast(call)));
    const timer = send(Id, o.class("NSTimer"), "timerWithTimeInterval:target:selector:userInfo:repeats:", .{ @as(f64, @floatFromInt(ms)) / 1000, helper, o.sel("fire:"), null, false });
    const loop = send(Id, o.class("NSRunLoop"), "currentRunLoop", .{});
    for ([_]Id{ NSDefaultRunLoopMode, NSModalPanelRunLoopMode, NSEventTrackingRunLoopMode }) |mode| send(void, loop, "addTimer:forMode:", .{ timer, mode });
}

fn onTimer(self: Obj, _: o.Sel, _: Obj) callconv(.c) void {
    const raw = o.getContext(anyopaque, self, "ZigUITestTimer") orelse return;
    // A timer in several modes can fire again from a loop inside `call`.
    o.setContext(self, "ZigUITestTimer", null);
    const call: *const fn () void = @ptrCast(@alignCast(raw));
    call();
}

fn peer(w: anytype) Obj {
    return w.native.?;
}

fn nativeOf(node: zigui.Widget) Obj {
    return zigui.widget.nativeOf(node).?;
}

/// Text or title of a control.
fn textOf(view: Id) []const u8 {
    const v = view orelse return "";
    if (o.isKind(v, "NSScrollView")) return textOf(send(Id, v, "documentView", .{}));
    if (o.isKind(v, "NSText")) return o.slice(send(Id, v, "string", .{}));
    if (o.isKind(v, "NSButton") and !o.isKind(v, "NSPopUpButton") or o.isKind(v, "NSWindow")) return o.slice(send(Id, v, "title", .{}));
    if (o.isKind(v, "NSControl") and o.responds(v, "stringValue")) return o.slice(send(Id, v, "stringValue", .{}));
    return "";
}

/// Descendant (or `root` itself) of a class, skipping `skip` others.
fn find(root: Obj, class: [*:0]const u8, skip: usize) Obj {
    var left = skip;
    return search(root, class, &left) orelse std.debug.panic("no {s} #{d}", .{ class, skip });
}

fn search(root: Obj, class: [*:0]const u8, left: *usize) Id {
    if (o.isKind(root, class)) {
        if (left.* == 0) return root;
        left.* -= 1;
    }
    var kids = children(root);
    while (kids.next()) |kid| if (search(kid, class, left)) |found| return found;
    return null;
}

const Children = struct {
    list: Id,
    at: u64 = 0,

    fn next(c: *Children) Id {
        if (c.at >= send(u64, c.list, "count", .{})) return null;
        defer c.at += 1;
        return send(Id, c.list, "objectAtIndex:", .{c.at});
    }
};

fn children(view: Obj) Children {
    return .{ .list = send(Id, view, "subviews", .{}) };
}

/// A visible descendant with this text.
fn withText(root: Obj, text: []const u8) Id {
    if (send(bool, root, "isHidden", .{})) return null;
    if (std.mem.eql(u8, textOf(root), text)) return root;
    var kids = children(root);
    while (kids.next()) |kid| if (withText(kid, text)) |found| return found;
    return null;
}

fn visible(view: Obj) bool {
    return !send(bool, view, "isHiddenOrHasHiddenAncestor", .{});
}

fn enabled(view: Obj) bool {
    return send(bool, view, "isEnabled", .{});
}

fn click(button: Id) void {
    send(void, button, "performClick:", .{null});
}

/// Reports what was just set on a control, as a user's change would be.
fn report(view: Obj) void {
    _ = send(bool, view, "sendAction:to:", .{ send(o.Sel, view, "action", .{}), send(Id, view, "target", .{}) });
}

fn choose(view: Obj, index: i64) void {
    send(void, view, "selectItemAtIndex:", .{index});
    report(view);
}

/// Replaces the text of a field or a text view as typing would.
fn typeText(view: Obj, text: []const u8) void {
    const inside = if (o.isKind(view, "NSScrollView")) send(Id, view, "documentView", .{}).? else view;
    _ = send(bool, send(Id, inside, "window", .{}), "makeFirstResponder:", .{inside});
    const editor = if (o.isKind(inside, "NSText")) inside else send(Id, inside, "currentEditor", .{}).?;
    send(void, editor, "selectAll:", .{null});
    send(void, editor, "insertText:", .{o.string(text)});
}

const down = 1;
const up = 2;
const dragged = 6;

fn mouseEvent(view: Obj, kind: u64, x: f64, y: f64, clicks: i64) Obj {
    const window = send(Id, view, "window", .{});
    return send(Id, o.class("NSEvent"), "mouseEventWithType:location:modifierFlags:timestamp:windowNumber:context:eventNumber:clickCount:pressure:", .{
        kind,                                   send(o.Point, view, "convertPoint:toView:", .{ o.Point{ .x = x, .y = y }, null }),
        @as(u64, 0),                            0.0,
        send(i64, window, "windowNumber", .{}), null,
        0,                                      clicks,
        @as(f32, 1),
    }).?;
}

/// A mouse event at a point of `view`, through its window.
fn mouse(view: Obj, kind: u64, x: f64, y: f64) void {
    send(void, send(Id, view, "window", .{}), "sendEvent:", .{mouseEvent(view, kind, x, y, 1)});
}

/// Queued, as real clicks are: controls wait for the release inside the press.
fn pressTimes(view: Obj, x: f64, y: f64, clicks: i64) void {
    for ([_]u64{ down, up }) |kind| send(void, nsApp(), "postEvent:atStart:", .{ mouseEvent(view, kind, x, y, clicks), false });
    settle(15);
}

fn press(view: Obj, x: f64, y: f64) void {
    pressTimes(view, x, y, 1);
}

/// Frame in window coordinates that grow downwards.
fn frameOf(view: Obj) o.Rect {
    const content = send(Id, send(Id, view, "window", .{}), "contentView", .{});
    return send(o.Rect, view, "convertRect:toView:", .{ send(o.Rect, view, "bounds", .{}), content });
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
        settle(20);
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
    .{ .name = "label alignment", .run = labelAlignment },
    .{ .name = "icons and drops", .run = iconsAndDrops },
    .{ .name = "windows", .run = windows },
    .{ .name = "keys", .run = keys },
};

var failures: u32 = 0;
var fixture: Fixture = undefined;

fn runCases() void {
    // The first click may do no more than activate the application.
    press(peer(fixture.win.content.?.label), 2, 2);
    for (cases) |case| {
        hits = 0;
        const result = case.run(fixture);
        settle(10);
        if (result) |_| {
            std.debug.print("ok   {s}\n", .{case.name});
        } else |err| {
            if (@errorReturnTrace()) |trace| std.debug.dumpErrorReturnTrace(trace);
            std.debug.print("FAIL {s}: {t}\n", .{ case.name, err });
            failures += 1;
        }
    }
    fixture.app.quit();
}

pub fn main() !void {
    var debug_alloc: std.heap.DebugAllocator(.{}) = .init;
    const app = try zigui.App.create(debug_alloc.allocator(), .{ .id = "org.zigui.test" });
    o.subclass("NSObject", "ZigUITestTimer", &.{.{ "fire:", &onTimer, "v@:@" }});
    const win = try app.createWindow(.{ .title = "zigui cocoa test", .size = .{ .width = 480, .height = 700 } });
    const start = try win.label(.{ .text = "start" });
    win.setContent(.{ .label = start });
    win.show();
    fixture = .{ .app = app, .win = win };
    later(50, &runCases);
    try app.run();
    // Handles are dropped with the native windows, so this must be harmless.
    if (start.native != null or win.native != null) failures += 1;
    start.setText("after run");
    win.setTitle("after run");
    app.destroy();
    if (debug_alloc.deinit() == .leak) failures += 1;
    if (failures > 0) std.process.exit(1);
}

var pointer_log: [8]zigui.event.Pointer = undefined;
var pointer_count: usize = 0;
fn logPointer(_: ?*anyopaque, ev: zigui.event.Pointer) void {
    if (pointer_count < pointer_log.len) pointer_log[pointer_count] = ev;
    pointer_count += 1;
}

fn textAndButtons(f: Fixture) !void {
    const w = f.win;
    const label = try w.label(.{ .text = "Tom & Jerry", .tooltip = "tip" });
    const button = try w.button(.{ .label = "&Save", .on_click = hit, .on_pointer = logPointer });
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

    try expectEqualStrings("Tom & Jerry", textOf(peer(label)));
    try expectEqualStrings("tip", o.slice(send(Id, peer(label), "toolTip", .{})));
    label.setText("new");
    try expectEqualStrings("new", textOf(peer(label)));
    try expectEqualStrings("Save", textOf(peer(button)));

    for ([_]Obj{ peer(button), peer(tool), peer(link), peer(round) }) |b| click(b);
    try expectEqual(4, fired());
    // With the mouse: AppKit keeps the release to itself.
    pointer_count = 0;
    press(peer(button), 12, 10);
    try expectEqual(1, fired());
    try expectEqual(2, pointer_count);
    try expectEqual(.press, pointer_log[0].kind);
    try expectEqual(.release, pointer_log[1].kind);
    button.setEnabled(false);
    try expect(!enabled(peer(button)));

    typeText(peer(input), "alp");
    try expect(fired() > 0);
    try expectEqualStrings("alpha", input.value);
    try expect(input.focused);
    area.setFocus();
    try expect(area.focused and !input.focused);
    _ = fired();
    input.setText("quiet");
    try expectEqual(0, fired());
    try expectEqualStrings("quiet", textOf(peer(input)));
    typeText(peer(input), "far too long");
    try expectEqualStrings("far t", input.value);
    _ = fired();

    area.setText("one\ntwo");
    try expectEqual(0, fired());
    try expectEqualStrings("one\ntwo", textOf(peer(area)));
    typeText(peer(area), "three\nfour");
    try expectEqualStrings("three\nfour", area.value);
    typeText(peer(search_field), "query");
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

    click(peer(check));
    try expect(check.checked);
    try expectEqual(1, fired());
    check.setChecked(false);
    try expectEqual(0, send(i64, peer(check), "state", .{}));

    click(radios.option_natives[2]);
    try expectEqual(2, radios.selected.?);
    try expectEqual(1, fired());
    radios.setSelected(0);
    try expectEqual(0, fired());
    try expectEqual(1, send(i64, radios.option_natives[0], "state", .{}));
    try expectEqual(0, send(i64, radios.option_natives[2], "state", .{}));

    choose(peer(menu), 1);
    try expectEqualStrings("two", menu.selectedItem());
    try expectEqual(1, fired());
    menu.setSelected(0);
    try expectEqual(0, send(i64, peer(menu), "indexOfSelectedItem", .{}));

    typeText(peer(combo), "green");
    try expectEqualStrings("green", combo.text);
    combo.setSelected(1);
    try expectEqualStrings("blue", textOf(peer(combo)));
    send(void, peer(combo), "selectItemAtIndex:", .{0});
    try expectEqual(0, combo.selected);
    _ = fired();

    const toggle = find(peer(sw), "NSSwitch", 0);
    send(void, toggle, "setState:", .{1});
    report(toggle);
    try expect(sw.checked);
    try expectEqual(1, fired());
    choose(peer(fonts), 1);
    try expectEqualStrings("Mono", fonts.selectedFamily());
    _ = fired();

    const size = frameOf(peer(wheel));
    press(peer(wheel), 10, size.h - 4);
    try expectEqual(1, wheel.current);
    try expectEqual(1, fired());
    press(peer(wheel), 10, 4);
    try expectEqual(0, wheel.current);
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
    const delay = try w.delayButton(.{ .label = "Hold", .delay_ms = 60, .on_activate = hit });
    f.show(.{ .box = try w.box(.{ .children = &.{
        .{ .slider = slider },       .{ .spin_box = spin },         .{ .double_spin_box = real }, .{ .progress_bar = progress },
        .{ .scroll_bar = bar },      .{ .lcd_number = lcd },        .{ .dial = dial },            .{ .range_slider = range },
        .{ .page_indicator = dots }, .{ .scroll_indicator = mark }, .{ .busy_indicator = busy },  .{ .delay_button = delay },
    } }) });

    send(void, peer(slider), "setDoubleValue:", .{10.0});
    report(peer(slider));
    try expectEqual(10, slider.value);
    try expectEqual(1, fired());
    slider.setValue(1);
    try expectEqual(0, fired());
    try expectEqual(1, send(f64, peer(slider), "doubleValue", .{}));

    const spin_edit = find(peer(spin), "NSTextField", 0);
    typeText(spin_edit, "7");
    try expectEqual(7, spin.value);
    const stepper = find(peer(spin), "NSStepper", 0);
    send(void, stepper, "setDoubleValue:", .{1.0});
    report(stepper);
    try expectEqual(8, spin.value);
    try expectEqualStrings("8", textOf(spin_edit));
    const real_edit = find(peer(real), "NSTextField", 0);
    typeText(real_edit, "1.25");
    try expectEqual(1.25, real.value);
    try expect(fired() >= 3);
    slider.setFocus();
    spin.setValue(3);
    real.setValue(2.5);
    try expectEqual(0, fired());
    try expectEqualStrings("3", textOf(spin_edit));
    try expect(std.mem.startsWith(u8, textOf(real_edit), "2.5"));

    send(void, peer(bar), "setDoubleValue:", .{1.0});
    report(peer(bar));
    try expectEqual(bar.max, bar.value);
    bar.setValue(50);
    try std.testing.expectApproxEqAbs(0.5, send(f64, peer(bar), "doubleValue", .{}), 0.001);
    _ = fired();

    try expectEqual(25, send(f64, peer(progress), "doubleValue", .{}));
    progress.setIndeterminate(true);
    settle(20);
    progress.setIndeterminate(false);
    progress.setValue(50);
    try expectEqual(50, send(f64, peer(progress), "doubleValue", .{}));

    // Straight up is the middle of the dial's travel.
    press(peer(dial), frameOf(peer(dial)).w / 2, 2);
    try std.testing.expectApproxEqAbs(0.5 * (dial.min + dial.max), dial.value, 0.02 * (dial.max - dial.min));
    try expectEqual(1, fired());
    dial.setValue(10);
    range.setRange(10, 20);
    // Far right moves the nearer, second handle and leaves the first.
    press(peer(range), frameOf(peer(range)).w - 12, 10);
    try expectEqual(10, range.first);
    try expect(range.second > 95);
    dots.setCurrent(2);
    mark.setPosition(0.5);
    busy.setRunning(false);
    lcd.setValue(123456);
    try expect(lcd.overflow);
    try expectEqual(0, fired());

    mouse(peer(delay), down, 5, 5);
    settle(20);
    mouse(peer(delay), up, 5, 5);
    try expectEqual(0, fired());
    mouse(peer(delay), down, 5, 5);
    settle(150);
    mouse(peer(delay), up, 5, 5);
    try expectEqual(1, fired());
}

fn dateOf(year: i64, month: i64, day: i64, hour: i64, minute: i64) Id {
    const parts = o.make("NSDateComponents");
    send(void, parts, "setYear:", .{year});
    send(void, parts, "setMonth:", .{month});
    send(void, parts, "setDay:", .{day});
    send(void, parts, "setHour:", .{hour});
    send(void, parts, "setMinute:", .{minute});
    return send(Id, send(Id, o.class("NSCalendar"), "currentCalendar", .{}), "dateFromComponents:", .{parts});
}

fn shows(picker: Obj, date: Id) bool {
    return send(bool, send(Id, picker, "dateValue", .{}), "isEqualToDate:", .{date});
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
    const picker = find(peer(date), "NSDatePicker", 0);
    try expect(shows(picker, dateOf(2026, 1, 31, 0, 0)));
    send(void, picker, "setDateValue:", .{dateOf(2027, 3, 9, 0, 0)});
    report(picker);
    try expectEqual(2027, date.year);
    try expectEqual(3, date.month);
    try expectEqual(9, date.day);
    try expectEqual(1, fired());
    date.setDate(2026, 2, 28);
    try expect(shows(picker, dateOf(2026, 2, 28, 0, 0)));
    try expectEqual(0, fired());

    time.setTime(13, 45, 0);
    try expect(shows(find(peer(time), "NSDatePicker", 0), dateOf(2000, 1, 1, 13, 45)));
    const clock = find(peer(both), "NSDatePicker", 0);
    send(void, clock, "setDateValue:", .{dateOf(2026, 1, 1, 5, 30)});
    report(clock);
    try expectEqual(5, both.hour);
    try expectEqual(30, both.minute);

    calendar.setDate(2026, 3, 20);
    try expect(shows(peer(calendar), dateOf(2026, 3, 20, 0, 0)));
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
    try expect(withText(peer(box), "safe after removal") != null);
    try expect(frameOf(peer(a)).y > frameOf(peer(b)).y);

    form.remove(0);
    try expect(withText(peer(form), "x") == null);
    try form.append(.{ .label = "late", .field = .{ .text_input = late } });
    const top = [_]f64{ frameOf(peer(y)).y, frameOf(peer(z)).y, frameOf(peer(late)).y };
    try expect(top[0] < top[1] and top[1] < top[2]);
    // Captions share a column, fields take the rest of the width.
    try expectEqual(frameOf(peer(y)).x, frameOf(peer(late)).x);
    try expect(frameOf(peer(y)).w > 300);
}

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
    const group = try w.groupBox(.{ .title = "Group", .checkable = true, .child = .{ .button = try w.button(.{ .label = "in group" }) }, .on_toggle = hitBool });
    const t0 = try text(w, "t0");
    const t1 = try text(w, "t1");
    const box = try w.toolBox(.{ .titles = &.{ "T0", "T1" }, .pages = &.{ t0, t1 }, .on_change = hitIndex });
    const left = try text(w, "left");
    const split = try w.splitter(.{ .first = left, .second = try text(w, "right"), .position = 0.25, .on_change = hitValue });
    const inside = try text(w, "drawer");
    const drawer = try w.drawer(.{ .child = inside });
    const popup = try w.popup(.{ .child = try text(w, "popup") });
    const frame = try w.frame(.{ .child = try text(w, "framed") });
    const pane = try w.pane(.{ .child = try text(w, "pane"), .margin = 4 });
    const grid = try w.grid(.{ .cells = &.{.{ .row = 0, .column = 0, .child = try text(w, "cell") }} });
    const first = try text(w, "1");
    const scroll = try w.scrollArea(.{ .child = .{ .box = try w.box(.{ .spacing = 40, .children = &.{
        first,            try text(w, "2"),  try text(w, "3"),  try text(w, "4"),
        try text(w, "5"), try text(w, "6"),  try text(w, "7"),  try text(w, "8"),
        try text(w, "9"), try text(w, "10"), try text(w, "11"), try text(w, "12"),
    } }) } });
    f.show(.{ .box = try w.box(.{ .children = &.{
        .{ .tab_widget = tabs }, .{ .group_box = group },    .{ .tool_box = box },                  .{ .splitter = split },
        .{ .drawer = drawer },   .{ .popup = popup },        .{ .frame = frame },                   .{ .pane = pane },
        .{ .grid = grid },       .{ .scroll_area = scroll }, .{ .size_grip = try w.sizeGrip(.{}) }, .{ .spacer = try w.spacer(.{}) },
    } }) });

    send(void, peer(bar), "setSelectedSegment:", .{1});
    report(peer(bar));
    try expectEqual(1, bar.current);
    try expectEqual(1, stack.current);
    try expectEqual(1, fired());
    try expect(visible(nativeOf(p1)) and !visible(nativeOf(p0)));
    tabs.setCurrent(0);
    try expectEqual(0, send(i64, peer(bar), "selectedSegment", .{}));
    try expect(visible(nativeOf(p0)));
    try expectEqual(0, fired());

    click(withText(peer(group), "Group"));
    try expect(!group.checked);
    try expect(!enabled(nativeOf(group.child.?)));
    try expectEqual(1, fired());

    click(withText(peer(box), "T1"));
    try expectEqual(1, box.current);
    try expect(!visible(nativeOf(t0)) and visible(nativeOf(t1)));
    try expectEqual(1, fired());

    const whole = frameOf(peer(split)).w;
    try expect(@abs(frameOf(nativeOf(left)).w - whole / 4) < 6);
    const bar_at = frameOf(nativeOf(left)).w + 3;
    mouse(peer(split), down, bar_at, 3);
    mouse(peer(split), dragged, whole / 2, 3);
    mouse(peer(split), up, whole / 2, 3);
    try std.testing.expectApproxEqAbs(0.5, split.position, 0.02);
    try expect(fired() >= 1);

    try expect(!visible(nativeOf(inside)));
    drawer.open();
    try expect(visible(nativeOf(inside)));
    popup.open();
    settle(20);
    try expect(popup.open_flag);
    popup.close();
    settle(20);
    try expect(!popup.open_flag);

    const before = frameOf(nativeOf(first)).y;
    scroll.setOffset(0, 30);
    try expectEqual(30, scroll.offset_y);
    try expect(frameOf(nativeOf(first)).y < before);
}

fn tableIn(view: Obj, skip: usize) Obj {
    return find(view, "NSTableView", skip);
}

fn select(table: Obj, row: u64, add: bool) void {
    const rows = send(Id, o.class("NSIndexSet"), "indexSetWithIndex:", .{row});
    send(void, table, "selectRowIndexes:byExtendingSelection:", .{ rows, add });
}

fn isSelected(table: Obj, row: i64) bool {
    return send(bool, table, "isRowSelected:", .{row});
}

fn source(table: Obj) Id {
    return send(Id, table, "dataSource", .{});
}

fn columnOf(table: Obj, index: i64) Id {
    return send(Id, send(Id, table, "tableColumns", .{}), "objectAtIndex:", .{@as(u64, @intCast(index))});
}

fn valueAt(table: Obj, row: i64, column: i64) Id {
    return send(Id, source(table), "tableView:objectValueForTableColumn:row:", .{ table, columnOf(table, column), row });
}

fn number(value: i32) Id {
    return send(Id, o.class("NSNumber"), "numberWithInt:", .{@as(c_int, value)});
}

fn tick(table: Obj, row: i64) void {
    send(void, source(table), "tableView:setObjectValue:forTableColumn:row:", .{ table, number(1), columnOf(table, 0), row });
}

fn lists(f: Fixture) !void {
    const w = f.win;
    const model = try w.stringListModel(&.{ "ant", "bee", "cat" });
    const one = try w.list(.{ .model = model, .on_change = hitIndex });
    const many = try w.list(.{ .model = model, .mode = .multiple, .on_change = hitIndex });
    const checks = try w.list(.{ .model = model, .check_rows = true, .on_toggle = hitBool });
    const radio = try w.list(.{ .model = model, .radio_rows = true, .on_toggle = hitBool });
    f.show(.{ .box = try w.box(.{ .children = &.{ .{ .list = one }, .{ .list = many }, .{ .list = checks }, .{ .list = radio } } }) });

    const table = tableIn(peer(one), 0);
    select(table, 2, false);
    try expectEqual(2, one.selected.?);
    try expectEqual(1, fired());
    one.setSelected(0);
    try expect(isSelected(table, 0) and !isSelected(table, 2));
    try expectEqual(0, fired());

    const multiple = tableIn(peer(many), 0);
    select(multiple, 0, false);
    select(multiple, 2, true);
    try expect(many.isSelected(0) and many.isSelected(2) and !many.isSelected(1));
    _ = fired();

    tick(tableIn(peer(checks), 0), 1);
    try expect(checks.row_checked[1]);
    try expectEqual(1, fired());
    tick(tableIn(peer(radio), 0), 0);
    tick(tableIn(peer(radio), 0), 2);
    try expect(!radio.row_checked[0] and radio.row_checked[2]);
    try expect(!send(bool, valueAt(tableIn(peer(radio), 0), 0, 0), "boolValue", .{}));
    _ = fired();

    try model.setRows(&.{ "dog", "elk", "fox", "gnu" });
    try expectEqual(4, send(i64, table, "numberOfRows", .{}));
    try expectEqualStrings("gnu", o.slice(valueAt(table, 3, 0)));
}

fn tables(f: Fixture) !void {
    const w = f.win;
    const table = try w.table(3, 2);
    table.column_headers = &.{ "Name", "Kind" };
    table.on_cell = hitCell;
    for ([_][:0]const u8{ "pear", "apple", "mango" }, 0..) |name, i| table.setCell(i, 0, name);
    f.show(.{ .table = table });
    const view = tableIn(peer(table), 0);
    try expectEqualStrings("pear", o.slice(valueAt(view, 0, 0)));

    const delegate = send(Id, view, "delegate", .{});
    send(void, delegate, "tableView:didClickTableColumn:", .{ view, columnOf(view, 0) });
    try expectEqualStrings("apple", o.slice(valueAt(view, 0, 0)));
    send(void, delegate, "tableView:didClickTableColumn:", .{ view, columnOf(view, 0) });
    try expectEqualStrings("pear", o.slice(valueAt(view, 0, 0)));
    settle(10);

    const cell = send(o.Rect, view, "frameOfCellAtColumn:row:", .{ 0, 1 });
    press(view, cell.x + 5, cell.y + 5);
    try expect(table.isSelected(1, 0) and !table.isSelected(0, 0));
    _ = fired();

    const top = send(o.Rect, view, "frameOfCellAtColumn:row:", .{ 0, 0 });
    pressTimes(view, top.x + 5, top.y + 5, 1);
    pressTimes(view, top.x + 5, top.y + 5, 2);
    try expect(table.editing != null);
    const editor = send(Id, view, "currentEditor", .{}).?;
    send(void, editor, "selectAll:", .{null});
    send(void, editor, "insertText:", .{o.string("plum")});
    send(void, editor, "insertNewline:", .{null});
    settle(10);
    try expectEqualStrings("plum", table.cell(0, 0));
    try expectEqualStrings("plum", o.slice(valueAt(view, 0, 0)));
    try expectEqual(1, fired());

    try table.selectRect(0, 0, 1, 1);
    table.setFilter(0, "apple");
    try expectEqualStrings("apple", o.slice(valueAt(view, 0, 0)));
    try expectEqual(1, send(i64, view, "numberOfRows", .{}));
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
    const view = find(peer(tree), "NSOutlineView", 0);
    try expectEqual(4, send(i64, view, "numberOfRows", .{}));
    select(view, 2, false);
    try std.testing.expectEqualSlices(usize, &.{ 0, 1 }, tree.selected);
    try expectEqual(1, fired());
    const fig = send(Id, view, "itemAtRow:", .{2});
    send(void, source(view), "outlineView:setObjectValue:forTableColumn:byItem:", .{ view, number(1), columnOf(view, 0), fig });
    try expect(tree.nodeAt(&.{ 0, 1 }).?.checked);
    try expectEqual(1, fired());
    send(void, view, "collapseItem:", .{send(Id, view, "itemAtRow:", .{0})});
    try expect(!tree.nodeAt(&.{0}).?.expanded);
    try expectEqual(2, send(i64, view, "numberOfRows", .{}));
    tree.expand(&.{0});
    try expectEqual(4, send(i64, view, "numberOfRows", .{}));

    select(tableIn(peer(columns), 0), 0, false);
    settle(20);
    const second = tableIn(peer(columns), 1);
    try expectEqual(2, send(i64, second, "numberOfRows", .{}));
    select(second, 1, false);
    settle(20);
    try std.testing.expectEqualSlices(usize, &.{ 0, 1 }, other.selected);
}

fn undo(f: Fixture) !void {
    const stack = try f.app.undoStack();
    const view = try f.win.undoView(stack);
    f.show(.{ .undo_view = view });
    try stack.push("type");
    try stack.push("bold");
    const table = tableIn(peer(view), 0);
    try expectEqual(3, send(i64, table, "numberOfRows", .{}));
    stack.undo();
    try expectEqual(1, send(i64, table, "selectedRow", .{}));
    select(table, 0, false);
    try expectEqual(0, stack.index);
}

fn menus(f: Fixture) !void {
    const w = f.win;
    var tools: [3]zigui.Widget = undefined;
    for (&tools) |*t| t.* = .{ .tool_button = try w.toolButton(.{ .label = "T" }) };
    const toolbar = try w.toolBar(&tools);
    const status = try w.statusBar("ready");
    var items = [_]zigui.MenuItem{.{ .text = "Open", .on_click = hit }};
    const bar = try w.menuBar(&.{try w.menu(.{ .title = "&File", .items = &items })});
    f.show(.{ .box = try w.box(.{ .children = &.{ .{ .menu_bar = bar }, .{ .tool_bar = toolbar }, .{ .status_bar = status } } }) });
    try expect(withText(peer(bar), "File") != null);
    try expect(visible(nativeOf(tools[2])));
    toolbar.setWidth(80);
    try expect(!visible(nativeOf(tools[2])));
    toolbar.setWidth(0);
    try expect(visible(nativeOf(tools[2])));
    status.showMessage("busy");
    try expectEqualStrings("busy", textOf(peer(status)));
    status.clearMessage();
    try expectEqualStrings("ready", textOf(peer(status)));
}

fn docks(f: Fixture) !void {
    const w = f.win;
    const main_window = try w.mainWindow(.{ .central = .{ .label = try w.label(.{ .text = "central" }) } });
    const a = try w.dockWidget(.{ .title = "A", .child = .{ .label = try w.label(.{ .text = "dock a" }) } });
    const b = try w.dockWidget(.{ .title = "B", .child = .{ .label = try w.label(.{ .text = "dock b" }) } });
    try main_window.addDock(a);
    f.show(.{ .main_window = main_window });
    try expect(withText(peer(main_window), "central") != null and withText(peer(main_window), "dock a") != null);
    try main_window.addDock(b);
    try expect(withText(peer(main_window), "dock b") != null);
    main_window.tabify(a, b);
    const tabs = find(peer(main_window), "NSSegmentedControl", 0);
    try expect(withText(peer(main_window), "dock a") != null and withText(peer(main_window), "dock b") == null);
    send(void, tabs, "setSelectedSegment:", .{1});
    report(tabs);
    try expect(withText(peer(main_window), "dock a") == null and withText(peer(main_window), "dock b") != null);
    try expect(withText(peer(main_window), "central") != null);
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
    const v1: zigui.Widget = .{ .label = try w.label(.{ .text = "v1" }) };
    const swipe = try w.swipeView(&.{ .{ .label = try w.label(.{ .text = "v0" }) }, v1 });
    f.show(.{ .box = try w.box(.{ .children = &.{ .{ .wizard = wizard }, .{ .stack_view = stack }, .{ .swipe_view = swipe } } }) });
    click(withText(peer(wizard), "Next"));
    try expectEqual(1, wizard.current);
    try expect(withText(peer(wizard), "Next") == null and withText(peer(wizard), "p1") != null);
    click(withText(peer(wizard), "Finish"));
    try expect(wizard.finished);
    try expectEqual(1, fired());

    try stack.push(s1);
    try expect(withText(peer(stack), "s1") != null);
    stack.pop();
    try expect(withText(peer(stack), "s1") == null and withText(peer(stack), "s0") != null);
    try stack.push(s1);
    try expect(withText(peer(stack), "s1") != null);
    swipe.setCurrent(1);
    try expect(visible(nativeOf(v1)));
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
    settle(20);
    const window = peer(dialog);
    try expectEqualStrings("A dialog", textOf(window));
    mouse(peer(outside), down, 12, 10);
    mouse(peer(outside), up, 12, 10);
    try expectEqual(0, fired());
    click(withText(peer(inside), "OK"));
    try expectEqual(1, fired());
    send(void, window, "performClose:", .{null});
    settle(20);
    try expect(!dialog.open_flag);
    try expectEqual(1, fired());
    try expectEqual(null, dialog.native);
    press(peer(outside), 12, 10);
    try expectEqual(1, fired());
    dialog.open();
    settle(10);
    try expect(dialog.native != null);
    dialog.close();
    settle(10);
    try expectEqual(null, dialog.native);
}

const Answer = struct {
    var button: []const u8 = "";
    var typed: ?[]const u8 = null;

    fn give() void {
        const box = send(Id, nsApp(), "modalWindow", .{}) orelse return later(30, &give);
        const content = send(Id, box, "contentView", .{}).?;
        if (typed) |text| {
            // The message of an alert is a field as well, but not editable.
            var skip: usize = 0;
            while (!send(bool, find(content, "NSTextField", skip), "isEditable", .{})) skip += 1;
            send(void, find(content, "NSTextField", skip), "setStringValue:", .{o.string(text)});
        }
        click(withText(content, button));
        wakes = 0;
        wake();
    }

    var wakes: u32 = 0;

    /// From a timer, stopping a modal loop shows at its next event. The loop
    /// may be about to sleep past the first one.
    fn wake() void {
        const app_defined = 15;
        const event = send(Id, o.class("NSEvent"), "otherEventWithType:location:modifierFlags:timestamp:windowNumber:context:subtype:data1:data2:", .{
            @as(u64, app_defined), o.Point{}, @as(u64, 0), 0.0, 0, null, @as(c_short, 0), 0, 0,
        });
        send(void, nsApp(), "postEvent:atStart:", .{ event, false });
        wakes += 1;
        if (wakes < 5) later(10, &wake);
    }

    fn with(title: []const u8, text: ?[]const u8) void {
        button = title;
        typed = text;
        later(30, &give);
    }
};

fn blockingDialogs(f: Fixture) !void {
    const app = f.app;
    f.show(.{ .label = try f.win.label(.{ .text = "blocking" }) });
    Answer.with("Yes", null);
    try expectEqual(.yes, app.messageBox(.question, "100% sure?"));
    Answer.with("No", null);
    try expectEqual(.no, app.messageBox(.question, "sure?"));
    Answer.with("Cancel", null);
    try expectEqual(.cancel, app.messageBox(.question, "sure?"));
    Answer.with("OK", null);
    try expectEqual(.ok, app.messageBox(.information, "done"));

    Answer.with("OK", "Ada");
    try expectEqualStrings("Ada", app.inputText("Name").?);
    Answer.with("Cancel", "Ada");
    try expectEqual(null, app.inputText("Name"));
    Answer.with("OK", null);
    try expectEqual(0, app.inputInt("Count").?);
    Answer.with("OK", "-12");
    try expectEqual(-12, app.inputInt("Count").?);
    Answer.with("OK", null);
    try expectEqual(0, app.inputItem(&.{ "a", "b" }).?);
    Answer.with("Cancel", null);
    try expectEqual(null, app.inputItem(&.{ "a", "b" }));
}

fn attributeAt(view: Obj, name: []const u8, at: u64) Id {
    const storage = send(Id, send(Id, view, "documentView", .{}), "textStorage", .{});
    return send(Id, storage, "attribute:atIndex:effectiveRange:", .{ o.string(name), at, null });
}

fn textViews(f: Fixture) !void {
    const w = f.win;
    const edit = try w.textEdit(.{ .value = "héllo world", .on_change = hitText });
    const browser = try w.textBrowser(.{ .html = "<h1>Hi</h1><p>See <a href='x:y'>this</a> & that", .on_link = hitText });
    f.show(.{ .box = try w.box(.{ .children = &.{ .{ .text_edit = edit }, .{ .text_browser = browser } } }) });
    edit.setBold(0, 6);
    const bold = attributeAt(peer(edit), "NSFont", 1);
    try expect(bold != attributeAt(peer(edit), "NSFont", 8));
    edit.setItalic(3, 99);
    edit.setText("short");
    try expectEqual(0, fired());
    try expectEqualStrings("short", edit.value);
    try expectEqualStrings("short", textOf(peer(edit)));
    typeText(peer(edit), "typed");
    try expectEqualStrings("typed", edit.value);
    _ = fired();
    try expect(std.mem.indexOf(u8, textOf(peer(browser)), "See this & that") != null);
    const inside = send(Id, peer(browser), "documentView", .{});
    const link = attributeAt(peer(browser), "NSLink", 7) orelse return error.NoLink;
    _ = send(bool, send(Id, inside, "delegate", .{}), "textView:clickedOnLink:atIndex:", .{ inside, link, @as(u64, 7) });
    try expectEqual(1, fired());
}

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
    const chord = try w.keySequenceEdit(.{});
    const source_label = try w.label(.{ .text = "tap me", .on_gesture = hitGesture });
    f.show(.{ .box = try w.box(.{ .children = &.{
        .{ .graphics_view = view }, .{ .mdi_area = mdi },       .{ .rubber_band = band },   .{ .focus_frame = frame },
        .{ .button = target },      .{ .key_sequence = chord }, .{ .label = source_label }, .{ .gpu_view = try w.gpuView(.{}) },
    } }) });
    view.setScale(2);
    mouse(peer(view), down, 10, 10);
    mouse(peer(view), dragged, 25, 30);
    mouse(peer(view), up, 25, 30);
    try expectEqual(15, view.offset_x);
    try expectEqual(20, view.offset_y);
    mouse(peer(source_label), down, 3, 3);
    mouse(peer(source_label), up, 3, 3);
    try expectEqual(1, fired());
    try scene.add(.{ .kind = .rect, .w = 5, .h = 5 });
    try mdi.addSubWindow("two", .{ .label = try w.label(.{ .text = "sub two" }) });
    mdi.cascade();
    try expect(withText(peer(mdi), "sub two") != null);
    band.setGeometry(.{ .origin = .{ .x = 2, .y = 2 }, .size = .{ .width = 30, .height = 20 } });
    band.show();
    try expect(visible(peer(band)));
    target.setFocus();
    try expectEqual(target, frame.target.?.button);
    chord.setSequence("Ctrl+K");
    try expectEqualStrings("Ctrl+K", textOf(peer(chord)));

    try f.app.setClipboard("copied é");
    try expectEqualStrings("copied é", f.app.clipboard());
    f.app.setPalette(.{ .accent = .{ .r = 200 } });
    settle(20);
    try expect(w.scale >= 1);

    var splash: zigui.SplashScreen = .{ .message = "Loading" };
    splash.show();
    try expect(splash.native != null);
    splash.finish();
    try expectEqual(null, splash.native);

    var tray: zigui.SystemTrayIcon = .{ .icon_path = icon_file, .tooltip = "zigui", .on_activate = hit };
    tray.show();
    const face = send(Id, tray.native, "button", .{}).?;
    try expect(send(Id, face, "image", .{}) != null);
    _ = fired();
    click(face);
    try expectEqual(1, fired());
    tray.hide();
    try expectEqual(null, tray.native);
}

/// The first and last row with ink in a picture of the view.
fn inkRows(view: Obj) struct { i64, i64 } {
    const area = send(o.Rect, view, "bounds", .{});
    const picture = send(Id, view, "bitmapImageRepForCachingDisplayInRect:", .{area}).?;
    send(void, view, "cacheDisplayInRect:toBitmapImageRep:", .{ area, picture });
    const scale = @divTrunc(send(i64, picture, "pixelsHigh", .{}), @as(i64, @intFromFloat(area.h)));
    var first: i64 = -1;
    var last: i64 = -1;
    var y: i64 = 0;
    while (y < send(i64, picture, "pixelsHigh", .{})) : (y += 1) {
        var x: i64 = 0;
        while (x < send(i64, picture, "pixelsWide", .{})) : (x += 1) {
            const color = send(Id, picture, "colorAtX:y:", .{ x, y });
            if (send(f64, color, "alphaComponent", .{}) < 0.5) continue;
            if (first < 0) first = y;
            last = y;
        }
    }
    return .{ @divTrunc(first, scale), @divTrunc(last, scale) };
}

fn labelAlignment(f: Fixture) !void {
    const w = f.win;
    const top = try w.label(.{ .text = "HHH", .v_align = .start });
    const middle = try w.label(.{ .text = "HHH" });
    const bottom = try w.label(.{ .text = "HHH", .v_align = .end });
    f.show(.{ .box = try w.box(.{ .children = &.{ .{ .label = top }, .{ .label = middle }, .{ .label = bottom } } }) });
    for ([_]*zigui.Label{ top, middle, bottom }) |label| send(void, peer(label), "setFrame:", .{o.Rect{ .w = 60, .h = 90 }});
    const a = inkRows(peer(top));
    const b = inkRows(peer(middle));
    const c = inkRows(peer(bottom));
    try expect(a[0] >= 0 and a[1] < 30);
    try expect(b[0] > 30 and b[1] < 60);
    try expect(c[0] > 60 and c[1] < 90);
}

/// Stands in for the object AppKit describes a drop with.
fn draggedBoard(_: Obj, _: o.Sel) callconv(.c) Id {
    return send(Id, o.class("NSPasteboard"), "generalPasteboard", .{});
}

var dropped: [16]u8 = undefined;
var dropped_len: usize = 0;
fn onDrop(_: ?*anyopaque, text: []const u8) void {
    dropped_len = @min(text.len, dropped.len);
    @memcpy(dropped[0..dropped_len], text[0..dropped_len]);
}

const icon_file = "docs/screenshots/label.png";

fn iconsAndDrops(f: Fixture) !void {
    const w = f.win;
    const save = try w.button(.{ .label = "Save", .icon_path = icon_file });
    const model = try w.stringListModel(&.{ "with", "without" });
    try model.setIcons(&.{icon_file});
    const list = try w.list(.{ .model = model });
    const checks = try w.list(.{ .model = model, .check_rows = true });
    const target = try w.label(.{ .text = "drop here", .on_drop = onDrop });
    f.show(.{ .box = try w.box(.{ .children = &.{ .{ .button = save }, .{ .list = list }, .{ .list = checks }, .{ .label = target } } }) });
    try expect(send(Id, peer(save), "image", .{}) != null);
    const table = tableIn(peer(list), 0);
    const cell = send(Id, columnOf(table, 0), "dataCell", .{});
    const delegate = send(Id, table, "delegate", .{});
    for ([_]bool{ true, false }, 0..) |has, row| {
        send(void, delegate, "tableView:willDisplayCell:forTableColumn:row:", .{ table, cell, columnOf(table, 0), @as(i64, @intCast(row)) });
        try expectEqual(has, send(Id, cell, "image", .{}) != null);
    }
    const check_table = tableIn(peer(checks), 0);
    const check_cell = send(Id, columnOf(check_table, 0), "dataCell", .{});
    for ([_]bool{ true, false }, 0..) |has, row| {
        send(void, delegate, "tableView:willDisplayCell:forTableColumn:row:", .{ check_table, check_cell, columnOf(check_table, 0), @as(i64, @intCast(row)) });
        const title = send(Id, check_cell, "attributedTitle", .{});
        try expectEqual(has, send(Id, title, "attribute:atIndex:effectiveRange:", .{ o.string("NSAttachment"), @as(u64, 0), null }) != null);
        try expect(std.mem.endsWith(u8, o.slice(send(Id, title, "string", .{})), model.rowText(row)));
    }

    try f.app.setClipboard("hello");
    o.subclass("NSObject", "ZigUITestDrop", &.{.{ "draggingPasteboard", &draggedBoard, "@@:" }});
    try expect(send(bool, peer(target), "performDragOperation:", .{o.make("ZigUITestDrop")}));
    try expectEqualStrings("hello", dropped[0..dropped_len]);
}

fn hitGesture(_: ?*anyopaque, _: zigui.event.Gesture) void {
    hits += 1;
}

fn windows(f: Fixture) !void {
    const second = try f.app.createWindow(.{ .title = "second", .maximizable = false, .resizable = false });
    second.setContent(.{ .label = try second.label(.{ .text = "hello" }) });
    second.show();
    settle(20);
    const handle = peer(second);
    try expect(withText(send(Id, handle, "contentView", .{}).?, "hello") != null);
    second.setTitle("renamed");
    try expectEqualStrings("renamed", textOf(handle));

    second.on_close = struct {
        fn refuse(_: *zigui.Window) bool {
            return false;
        }
    }.refuse;
    send(void, handle, "performClose:", .{null});
    try expect(second.visible and send(bool, handle, "isVisible", .{}));
    second.on_close = null;
    send(void, handle, "performClose:", .{null});
    try expect(!second.visible);
    try expect(!send(bool, handle, "isVisible", .{}));
    second.show();
    try expect(send(bool, handle, "isVisible", .{}));
    try expect(second.requestClose());
}

// --- Keys -----------------------------------------------------------------

var pressed_keys: u32 = 0;
var last_key: u32 = 0;
fn onKey(_: ?*anyopaque, ev: zigui.event.Key) void {
    if (!ev.pressed) return;
    pressed_keys += 1;
    last_key = ev.code;
}

fn typeKey(w: *zigui.Window, characters: []const u8, flags: u64) void {
    const window = peer(w);
    for ([_]u64{ 10, 11 }) |kind| {
        const ev = send(Id, o.class("NSEvent"), "keyEventWithType:location:modifierFlags:timestamp:windowNumber:context:characters:charactersIgnoringModifiers:isARepeat:keyCode:", .{
            kind,                                   o.Point{},   flags,                0.0,
            send(i64, window, "windowNumber", .{}), null,        o.string(characters), o.string(characters),
            false,                                  @as(u16, 0),
        });
        send(void, window, "sendEvent:", .{ev});
    }
}

fn keys(f: Fixture) !void {
    const w = f.win;
    const first = try w.textInput(.{ .on_key = onKey });
    const second = try w.textInput(.{});
    const chord = try w.keySequenceEdit(.{});
    const button = try w.button(.{ .label = "Default", .default = true, .on_click = hit });
    f.show(.{ .box = try w.box(.{ .children = &.{
        .{ .text_input = first }, .{ .text_input = second }, .{ .key_sequence = chord }, .{ .button = button },
    } }) });
    send(void, peer(w), "makeKeyAndOrderFront:", .{null});
    settle(20);
    first.setFocus();
    try expect(first.focused);
    typeKey(w, "a", 0);
    settle(10);
    try expectEqualStrings("a", first.value);
    try expectEqual(1, pressed_keys);
    try expectEqual('a', last_key);
    typeKey(w, "\r", 0);
    try expectEqual(1, fired());
    typeKey(w, "\t", 0);
    settle(10);
    try expect(second.focused and !first.focused);
    chord.setFocus();
    const command = 1 << 20;
    typeKey(w, "s", command);
    try expectEqualStrings("Ctrl+S", chord.sequence);
}
