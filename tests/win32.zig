//! Native tests for the Win32 backend: `zig build test-win32 -Dbackend=win32
//! -Dtarget=x86_64-windows`, on Windows or through Wine (`-fwine`).
//!
//! The headless tests cover the model. These cover the peers: they act on the
//! controls the way a user would, check what reached the zigui widget, then
//! push from zigui and read the controls back.

const std = @import("std");
const zigui = @import("zigui");
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

const H = *anyopaque;
const Msg = extern struct { hwnd: ?H, message: u32, wp: usize, lp: isize, time: u32, x: i32, y: i32, private: u32 };
const Rect = extern struct { left: i32, top: i32, right: i32, bottom: i32 };
const TimerProc = *const fn (?H, u32, usize, u32) callconv(.winapi) void;
extern "user32" fn SendMessageW(H, u32, usize, isize) callconv(.winapi) isize;
extern "user32" fn PostMessageW(?H, u32, usize, isize) callconv(.winapi) i32;
extern "user32" fn PeekMessageW(*Msg, ?H, u32, u32, u32) callconv(.winapi) i32;
extern "user32" fn TranslateMessage(*const Msg) callconv(.winapi) i32;
extern "user32" fn DispatchMessageW(*const Msg) callconv(.winapi) isize;
extern "user32" fn GetWindow(H, u32) callconv(.winapi) ?H;
extern "user32" fn GetParent(H) callconv(.winapi) ?H;
extern "user32" fn GetDlgCtrlID(H) callconv(.winapi) i32;
extern "user32" fn GetClassNameW(H, [*]u16, i32) callconv(.winapi) i32;
extern "user32" fn GetWindowTextW(H, [*]u16, i32) callconv(.winapi) i32;
extern "user32" fn GetWindowRect(H, *Rect) callconv(.winapi) i32;
extern "user32" fn IsWindowVisible(H) callconv(.winapi) i32;
extern "user32" fn IsWindowEnabled(H) callconv(.winapi) i32;
extern "user32" fn IsWindow(H) callconv(.winapi) i32;
extern "user32" fn FindWindowW(?[*:0]const u16, ?[*:0]const u16) callconv(.winapi) ?H;
extern "user32" fn SetTimer(?H, usize, u32, TimerProc) callconv(.winapi) usize;
extern "user32" fn KillTimer(?H, usize) callconv(.winapi) i32;
extern "user32" fn SetKeyboardState(*const [256]u8) callconv(.winapi) i32;
extern "user32" fn GetWindowLongPtrW(H, i32) callconv(.winapi) isize;
extern "kernel32" fn GetTickCount64() callconv(.winapi) u64;
extern "kernel32" fn Sleep(u32) callconv(.winapi) void;
const L = std.unicode.utf8ToUtf16LeStringLiteral;

const wm_close = 0x10;
const wm_command = 0x111;
const bm_click = 0xF5;

/// Handles queued messages for a while. The keys go through the backend's own
/// loop, which is running underneath, so posting them needs `typeKey`.
fn settle(ms: u64) void {
    const until = GetTickCount64() + ms;
    var msg: Msg = undefined;
    while (true) {
        while (PeekMessageW(&msg, null, 0, 0, 1) != 0) {
            _ = TranslateMessage(&msg);
            _ = DispatchMessageW(&msg);
        }
        if (GetTickCount64() >= until) return;
        Sleep(2);
    }
}

fn peer(w: anytype) H {
    return w.native.?;
}

fn nativeOf(node: zigui.Widget) H {
    return zigui.widget.nativeOf(node).?;
}

/// Text of a control, valid until the next few calls.
fn textOf(hwnd: H) []const u8 {
    const Store = struct {
        var buf: [4][1024]u8 = undefined;
        var next: usize = 0;
    };
    var units: [512]u16 = undefined;
    const get_text = 0xD;
    const n: usize = @intCast(SendMessageW(hwnd, get_text, units.len, @bitCast(@intFromPtr(&units))));
    Store.next = (Store.next + 1) % Store.buf.len;
    const out = &Store.buf[Store.next];
    return out[0 .. std.unicode.utf16LeToUtf8(out, units[0..n]) catch 0];
}

/// Replaces the text of an edit as typing would, notifications included.
fn typeText(edit: H, comptime text: []const u8) void {
    _ = SendMessageW(edit, 0xB1, 0, -1);
    _ = SendMessageW(edit, 0xC2, 1, @bitCast(@intFromPtr(L(text))));
}

fn isClass(hwnd: H, class: []const u8) bool {
    var units: [64]u16 = undefined;
    var buf: [128]u8 = undefined;
    const n: usize = @intCast(GetClassNameW(hwnd, &units, units.len));
    const len = std.unicode.utf16LeToUtf8(&buf, units[0..n]) catch 0;
    return std.ascii.eqlIgnoreCase(buf[0..len], class);
}

/// Descendant (or `root` itself) of a window class, skipping `skip` others.
/// Creation order, which is not the order on screen for every composite.
fn find(root: H, class: []const u8, skip: usize) H {
    var left = skip;
    return search(root, class, &left) orelse std.debug.panic("no {s} #{d}", .{ class, skip });
}

fn search(root: H, class: []const u8, left: *usize) ?H {
    if (isClass(root, class)) {
        if (left.* == 0) return root;
        left.* -= 1;
    }
    var child = GetWindow(root, 5);
    while (child) |w| : (child = GetWindow(w, 2)) {
        if (search(w, class, left)) |found| return found;
    }
    return null;
}

/// A visible descendant with this text.
fn withText(root: H, text: []const u8) ?H {
    if (IsWindowVisible(root) == 0) return null;
    if (std.mem.eql(u8, textOf(root), text)) return root;
    var child = GetWindow(root, 5);
    while (child) |w| : (child = GetWindow(w, 2)) {
        if (withText(w, text)) |found| return found;
    }
    return null;
}

fn click(button: H) void {
    _ = SendMessageW(button, bm_click, 0, 0);
}

/// Sets something a control only reports for user input, then reports it.
fn command(control: H, code: usize) void {
    _ = SendMessageW(GetParent(control).?, wm_command, code << 16 | @as(usize, @intCast(GetDlgCtrlID(control) & 0xFFFF)), @bitCast(@intFromPtr(control)));
}

fn at(x: i32, y: i32) isize {
    return @as(isize, @as(u16, @bitCast(@as(i16, @intCast(x))))) | @as(isize, @as(u16, @bitCast(@as(i16, @intCast(y))))) << 16;
}

fn mouse(hwnd: H, message: u32, x: i32, y: i32) void {
    _ = SendMessageW(hwnd, message, if (message == 0x202) 0 else 1, at(x, y));
}

fn press(hwnd: H, x: i32, y: i32) void {
    mouse(hwnd, 0x201, x, y);
    mouse(hwnd, 0x202, x, y);
}

/// Posted, because some controls wait for the release inside the press.
fn doubleClick(hwnd: H, x: i32, y: i32) void {
    for ([_]u32{ 0x201, 0x202, 0x203, 0x202 }) |message| _ = PostMessageW(hwnd, message, 0, at(x, y));
    settle(20);
}

fn sizeOf(hwnd: H) struct { w: i32, h: i32, x: i32, y: i32 } {
    var r: Rect = undefined;
    _ = GetWindowRect(hwnd, &r);
    return .{ .w = r.right - r.left, .h = r.bottom - r.top, .x = r.left, .y = r.top };
}

fn send(hwnd: H, message: u32, wp: usize, lp: isize) isize {
    return SendMessageW(hwnd, message, wp, lp);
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
    .{ .name = "icons", .run = icons },
    .{ .name = "windows", .run = windows },
};

var failures: u32 = 0;
var fixture: Fixture = undefined;

fn runCases(_: ?H, _: u32, id: usize, _: u32) callconv(.winapi) void {
    _ = KillTimer(null, id);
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
    startKeys();
}

pub fn main() !void {
    var debug_alloc: std.heap.DebugAllocator(.{}) = .init;
    const app = try zigui.App.create(debug_alloc.allocator(), .{ .id = "org.zigui.test" });
    const win = try app.createWindow(.{ .title = "zigui win32 test", .size = .{ .width = 480, .height = 400 } });
    const start = try win.label(.{ .text = "start" });
    win.setContent(.{ .label = start });
    win.show();
    fixture = .{ .app = app, .win = win };
    _ = SetTimer(null, 0, 10, &runCases);
    try app.run();
    // Handles are dropped with the native windows, so this must be harmless.
    if (start.native != null or win.native != null) failures += 1;
    start.setText("after run");
    win.setTitle("after run");
    app.destroy();
    if (debug_alloc.deinit() == .leak) failures += 1;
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

    try expectEqualStrings("Tom & Jerry", textOf(peer(label)));
    // SS_NOPREFIX, or Windows would underline the space instead.
    try expect(GetWindowLongPtrW(peer(label), -16) & 0x80 != 0);
    label.setText("new");
    try expectEqualStrings("new", textOf(peer(label)));
    try expectEqualStrings("&Save", textOf(peer(button)));

    for ([_]H{ peer(button), peer(tool), peer(link), peer(round) }) |b| click(b);
    try expectEqual(4, fired());
    button.setEnabled(false);
    try expectEqual(0, IsWindowEnabled(peer(button)));

    typeText(peer(input), "alp");
    try expect(fired() > 0);
    try expectEqualStrings("alpha", input.value);
    input.setText("quiet");
    try expectEqual(0, fired());
    try expectEqualStrings("quiet", textOf(peer(input)));
    typeText(peer(input), "far too long");
    try expectEqualStrings("far t", input.value);
    input.setFocus();
    try expect(input.focused);
    area.setFocus();
    try expect(area.focused and !input.focused);
    _ = fired();

    area.setText("one\ntwo");
    try expectEqual(0, fired());
    try expectEqualStrings("one\r\ntwo", textOf(peer(area)));
    typeText(peer(area), "three\r\nfour");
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
    const get_check = 0xF0;

    click(peer(check));
    try expect(check.checked);
    try expectEqual(1, fired());
    check.setChecked(false);
    try expectEqual(0, send(peer(check), get_check, 0, 0));

    click(radios.option_natives[2].?);
    try expectEqual(2, radios.selected.?);
    try expectEqual(1, fired());
    radios.setSelected(0);
    try expectEqual(0, fired());
    try expectEqual(1, send(radios.option_natives[0].?, get_check, 0, 0));
    try expectEqual(0, send(radios.option_natives[2].?, get_check, 0, 0));

    const set_selected = 0x14E;
    const get_selected = 0x147;
    const selection_changed = 1;
    const edit_changed = 5;
    _ = send(peer(menu), set_selected, 1, 0);
    command(peer(menu), selection_changed);
    try expectEqualStrings("two", menu.selectedItem());
    try expectEqual(1, fired());
    menu.setSelected(0);
    try expectEqual(0, send(peer(menu), get_selected, 0, 0));

    typeText(find(peer(combo), "Edit", 0), "green");
    command(peer(combo), edit_changed);
    try expectEqualStrings("green", combo.text);
    combo.setSelected(1);
    try expectEqualStrings("blue", textOf(peer(combo)));
    _ = fired();

    click(peer(sw));
    try expect(sw.checked);
    try expectEqual(1, fired());
    _ = send(peer(fonts), set_selected, 1, 0);
    command(peer(fonts), selection_changed);
    try expectEqualStrings("Mono", fonts.selectedFamily());
    _ = fired();

    const size = sizeOf(peer(wheel));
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

    const end_key = 0x23;
    _ = send(peer(slider), 0x100, end_key, 0);
    try expectEqual(10, slider.value);
    try expectEqual(1, fired());
    slider.setValue(1);
    try expectEqual(0, fired());
    try expectEqual(1, send(peer(slider), 0x400, 0, 0));

    const spin_edit = find(peer(spin), "Edit", 0);
    typeText(spin_edit, "7");
    command(spin_edit, 0x200); // the edit loses the focus
    try expectEqual(7, spin.value);
    const real_edit = find(peer(real), "Edit", 0);
    typeText(real_edit, "1.25");
    command(real_edit, 0x200);
    try expectEqual(1.25, real.value);
    try expectEqual(2, fired());
    spin.setValue(3);
    real.setValue(2.5);
    try expectEqual(0, fired());
    try expectEqualStrings("3", textOf(spin_edit));
    try expect(std.mem.startsWith(u8, textOf(real_edit), "2.5"));

    const to_end = 7;
    _ = send(GetParent(peer(bar)).?, 0x115, to_end, @bitCast(@intFromPtr(peer(bar))));
    try expectEqual(bar.max, bar.value);
    bar.setValue(50);
    _ = fired();

    try expectEqual(25, @divTrunc(send(peer(progress), 0x408, 0, 0) * 100, send(peer(progress), 0x407, 0, 0)));
    progress.setIndeterminate(true);
    settle(20);
    progress.setIndeterminate(false);
    progress.setValue(50);
    try expectEqual(50, @divTrunc(send(peer(progress), 0x408, 0, 0) * 100, send(peer(progress), 0x407, 0, 0)));

    // Straight up is the middle of the dial's travel.
    const size = sizeOf(peer(dial));
    press(peer(dial), @divTrunc(size.w, 2), 2);
    try std.testing.expectApproxEqAbs(0.5 * (dial.min + dial.max), dial.value, 0.02 * (dial.max - dial.min));
    try expectEqual(1, fired());
    dial.setValue(10);
    range.setRange(10, 20);
    // Far right moves the nearer, second handle and leaves the first.
    press(peer(range), sizeOf(peer(range)).w - 12, 10);
    try expectEqual(10, range.first);
    try expect(range.second > 95);
    dots.setCurrent(2);
    mark.setPosition(0.5);
    busy.setRunning(false);
    lcd.setValue(123456);
    try expect(lcd.overflow);
    try expectEqual(0, fired());

    mouse(peer(delay), 0x201, 5, 5);
    settle(20);
    mouse(peer(delay), 0x202, 5, 5);
    try expectEqual(0, fired());
    mouse(peer(delay), 0x201, 5, 5);
    settle(150);
    mouse(peer(delay), 0x202, 5, 5);
    try expectEqual(1, fired());
}

const SystemTime = extern struct { year: u16, month: u16, weekday: u16 = 0, day: u16, hour: u16 = 0, minute: u16 = 0, second: u16 = 0, ms: u16 = 0 };

fn pickerTime(hwnd: H) SystemTime {
    var time: SystemTime = undefined;
    _ = send(hwnd, 0x1001, 0, @bitCast(@intFromPtr(&time)));
    return time;
}

/// Changes a date picker and reports it, as its drop-down does.
fn pick(hwnd: H, time: SystemTime) void {
    const Change = extern struct { from: H, id: usize, code: u32, flags: u32 = 0, time: SystemTime };
    _ = send(hwnd, 0x1002, 0, @bitCast(@intFromPtr(&time)));
    const changed: u32 = @bitCast(@as(i32, -759));
    const n: Change = .{ .from = hwnd, .id = 0, .code = changed, .time = time };
    _ = send(GetParent(hwnd).?, 0x4E, 0, @bitCast(@intFromPtr(&n)));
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
    const picker = find(peer(date), "SysDateTimePick32", 0);
    try expectEqual(31, pickerTime(picker).day);
    pick(picker, .{ .year = 2027, .month = 3, .day = 9 });
    try expectEqual(2027, date.year);
    try expectEqual(3, date.month);
    try expectEqual(9, date.day);
    try expectEqual(1, fired());
    date.setDate(2026, 2, 28);
    try expectEqual(2, pickerTime(picker).month);
    try expectEqual(28, pickerTime(picker).day);
    try expectEqual(0, fired());

    time.setTime(13, 45, 0);
    try expectEqual(13, pickerTime(find(peer(time), "SysDateTimePick32", 0)).hour);
    const clock = find(peer(both), "SysDateTimePick32", 1);
    pick(clock, .{ .year = 2026, .month = 1, .day = 1, .hour = 5, .minute = 30 });
    try expectEqual(5, both.hour);
    try expectEqual(30, both.minute);

    calendar.setDate(2026, 3, 20);
    var shown: SystemTime = undefined;
    _ = send(peer(calendar), 0x1001, 0, @bitCast(@intFromPtr(&shown)));
    try expectEqual(20, shown.day);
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
    try expect(sizeOf(peer(a)).y > sizeOf(peer(b)).y);

    form.remove(0);
    try expect(withText(peer(form), "x") == null);
    try form.append(.{ .label = "late", .field = .{ .text_input = late } });
    const top = [_]i32{ sizeOf(peer(y)).y, sizeOf(peer(z)).y, sizeOf(peer(late)).y };
    try expect(top[0] < top[1] and top[1] < top[2]);
    // Captions share a column, fields take the rest of the width.
    try expectEqual(sizeOf(peer(y)).x, sizeOf(peer(late)).x);
    try expect(sizeOf(peer(y)).w > 300);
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
    const group = try w.groupBox(.{ .title = "Group", .checkable = true, .child = try text(w, "in group"), .on_toggle = hitBool });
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
    const scroll = try w.scrollArea(.{ .child = .{ .box = try w.box(.{ .children = &.{
        first,            try text(w, "2"),  try text(w, "3"),  try text(w, "4"),
        try text(w, "5"), try text(w, "6"),  try text(w, "7"),  try text(w, "8"),
        try text(w, "9"), try text(w, "10"), try text(w, "11"), try text(w, "12"),
    } }) } });
    f.show(.{ .box = try w.box(.{ .children = &.{
        .{ .tab_widget = tabs }, .{ .group_box = group },    .{ .tool_box = box },                  .{ .splitter = split },
        .{ .drawer = drawer },   .{ .popup = popup },        .{ .frame = frame },                   .{ .pane = pane },
        .{ .grid = grid },       .{ .scroll_area = scroll }, .{ .size_grip = try w.sizeGrip(.{}) }, .{ .spacer = try w.spacer(.{}) },
    } }) });

    const focus_tab = 0x1330;
    _ = send(peer(bar), focus_tab, 1, 0);
    try expectEqual(1, bar.current);
    try expectEqual(1, stack.current);
    try expectEqual(1, fired());
    try expect(IsWindowVisible(nativeOf(p1)) != 0 and IsWindowVisible(nativeOf(p0)) == 0);
    tabs.setCurrent(0);
    try expectEqual(0, send(peer(bar), 0x130B, 0, 0));
    try expect(IsWindowVisible(nativeOf(p0)) != 0);
    try expectEqual(0, fired());

    click(find(peer(group), "Button", 0));
    try expect(!group.checked);
    try expectEqual(0, IsWindowEnabled(nativeOf(group.child.?)));
    try expectEqual(1, fired());

    click(withText(peer(box), "T1").?);
    try expectEqual(1, box.current);
    try expect(IsWindowVisible(nativeOf(t0)) == 0 and IsWindowVisible(nativeOf(t1)) != 0);
    try expectEqual(1, fired());

    const whole = sizeOf(peer(split));
    const quarter = @divTrunc(whole.w, 4);
    try expect(@abs(sizeOf(nativeOf(left)).w - quarter) < 6);
    mouse(peer(split), 0x201, quarter, 3);
    mouse(peer(split), 0x200, @divTrunc(whole.w, 2), 3);
    mouse(peer(split), 0x202, @divTrunc(whole.w, 2), 3);
    try std.testing.expectApproxEqAbs(0.5, split.position, 0.02);
    try expect(fired() >= 1);

    try expectEqual(0, IsWindowVisible(nativeOf(inside)));
    drawer.open();
    try expect(IsWindowVisible(nativeOf(inside)) != 0);
    popup.open();
    settle(20);
    try expect(popup.open_flag);
    popup.close();
    settle(20);
    try expect(!popup.open_flag);

    const before = sizeOf(nativeOf(first)).y;
    scroll.setOffset(0, 30);
    try expectEqual(30, scroll.offset_y);
    try expect(sizeOf(nativeOf(first)).y < before);
}

const LvItem = extern struct { mask: u32 = 0, item: i32 = 0, sub: i32 = 0, state: u32 = 0, state_mask: u32 = 0, text: ?*anyopaque = null, text_max: i32 = 0, image: i32 = 0, param: isize = 0, indent: i32 = 0, group: i32 = 0, columns: u32 = 0, column_list: ?*anyopaque = null, formats: ?*anyopaque = null, group_index: i32 = 0 };

fn setItemState(list: H, row: usize, state: u32, mask: u32) void {
    const item: LvItem = .{ .state = state, .state_mask = mask };
    _ = send(list, 0x102B, row, @bitCast(@intFromPtr(&item)));
}

fn itemState(list: H, row: usize, mask: isize) isize {
    return send(list, 0x102C, row, mask);
}

fn itemText(list: H, row: usize, column: i32) []const u8 {
    const Store = struct {
        var buf: [256]u8 = undefined;
    };
    var units: [128]u16 = undefined;
    const item: LvItem = .{ .sub = column, .text = &units, .text_max = units.len };
    const n: usize = @intCast(send(list, 0x1073, row, @bitCast(@intFromPtr(&item))));
    return Store.buf[0 .. std.unicode.utf16LeToUtf8(&Store.buf, units[0..n]) catch 0];
}

const selected_state = 0x2;
const checked_state = 0x2000;
const check_mask = 0xF000;

fn lists(f: Fixture) !void {
    const w = f.win;
    const model = try w.stringListModel(&.{ "ant", "bee", "cat" });
    const one = try w.list(.{ .model = model, .on_change = hitIndex });
    const many = try w.list(.{ .model = model, .mode = .multiple, .on_change = hitIndex });
    const checks = try w.list(.{ .model = model, .check_rows = true, .on_toggle = hitBool });
    const radio = try w.list(.{ .model = model, .radio_rows = true, .on_toggle = hitBool });
    f.show(.{ .box = try w.box(.{ .children = &.{ .{ .list = one }, .{ .list = many }, .{ .list = checks }, .{ .list = radio } } }) });

    setItemState(peer(one), 2, selected_state, selected_state);
    try expectEqual(2, one.selected.?);
    try expectEqual(1, fired());
    one.setSelected(0);
    try expect(itemState(peer(one), 0, selected_state) != 0);
    try expect(itemState(peer(one), 2, selected_state) == 0);
    try expectEqual(0, fired());

    setItemState(peer(many), 0, selected_state, selected_state);
    setItemState(peer(many), 2, selected_state, selected_state);
    try expect(many.isSelected(0) and many.isSelected(2) and !many.isSelected(1));
    _ = fired();

    setItemState(peer(checks), 1, checked_state, check_mask);
    try expect(checks.row_checked[1]);
    try expectEqual(1, fired());
    setItemState(peer(radio), 0, checked_state, check_mask);
    setItemState(peer(radio), 2, checked_state, check_mask);
    try expect(!radio.row_checked[0] and radio.row_checked[2]);
    try expect(itemState(peer(radio), 0, check_mask) != checked_state);
    _ = fired();

    try model.setRows(&.{ "dog", "elk", "fox", "gnu" });
    try expectEqual(4, send(peer(one), 0x1004, 0, 0));
    try expectEqualStrings("gnu", itemText(peer(one), 3, 0));
}

fn tables(f: Fixture) !void {
    const w = f.win;
    const table = try w.table(3, 2);
    table.column_headers = &.{ "Name", "Kind" };
    table.on_cell = hitCell;
    for ([_][:0]const u8{ "pear", "apple", "mango" }, 0..) |name, i| table.setCell(i, 0, name);
    f.show(.{ .table = table });
    const list = find(peer(table), "SysListView32", 0);
    try expectEqualStrings("pear", itemText(list, 0, 0));

    const Click = extern struct { from: H, id: usize, code: u32, item: i32 = -1, sub: i32 = 0, new_state: u32 = 0, old_state: u32 = 0, changed: u32 = 0, x: i32 = 0, y: i32 = 0, param: isize = 0, key: u32 = 0 };
    const column_click: u32 = @bitCast(@as(i32, -108));
    const header: Click = .{ .from = list, .id = 0, .code = column_click };
    _ = send(GetParent(list).?, 0x4E, 0, @bitCast(@intFromPtr(&header)));
    try expectEqualStrings("apple", itemText(list, 0, 0));
    _ = send(GetParent(list).?, 0x4E, 0, @bitCast(@intFromPtr(&header)));
    try expectEqualStrings("pear", itemText(list, 0, 0));

    var row: Rect = .{ .left = 0, .top = 0, .right = 0, .bottom = 0 };
    _ = send(list, 0x100E, 0, @bitCast(@intFromPtr(&row)));
    doubleClick(list, 20, row.top + 4);
    try expect(table.editing != null);
    var editor = find(list, "Edit", 0);
    typeText(editor, "plum");
    _ = send(editor, 0x100, 0x0D, 0);
    settle(10);
    try expectEqualStrings("plum", table.cell(0, 0));
    try expectEqualStrings("plum", itemText(list, 0, 0));
    try expectEqual(null, table.editing);
    try expectEqual(1, fired());
    doubleClick(list, 20, row.top + 4);
    editor = find(list, "Edit", 0);
    typeText(editor, "dropped");
    _ = send(editor, 0x100, 0x1B, 0);
    settle(10);
    try expectEqualStrings("plum", table.cell(0, 0));
    try expectEqual(0, fired());

    try table.selectRect(0, 0, 1, 1);
    table.setFilter(0, "apple");
    try expectEqualStrings("apple", itemText(list, 0, 0));
    try expectEqual(1, send(list, 0x1004, 0, 0));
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
    const view = peer(tree);
    try expectEqual(4, send(view, 0x1105, 0, 0));
    const next_item = 0x110A;
    const root = send(view, next_item, 0, 0);
    const pear = send(view, next_item, 4, root);
    const fig = send(view, next_item, 1, pear);
    _ = send(view, 0x110B, 9, fig);
    try std.testing.expectEqualSlices(usize, &.{ 0, 1 }, tree.selected);
    try expectEqual(1, fired());
    var row: extern union { item: isize, rect: Rect } = .{ .item = fig };
    const text_only = 1;
    _ = send(view, 0x1104, text_only, @bitCast(@intFromPtr(&row)));
    for ([_]u32{ 0x201, 0x202 }) |message| _ = PostMessageW(view, message, 0, at(row.rect.left - 10, row.rect.top + 5));
    settle(20);
    try expect(tree.nodeAt(&.{ 0, 1 }).?.checked);
    try expectEqual(1, fired());

    const roots = find(peer(columns), "ListBox", 0);
    _ = send(roots, 0x186, 0, 0);
    command(roots, 1);
    settle(10);
    const second = find(peer(columns), "ListBox", 1);
    try expectEqual(2, send(second, 0x18B, 0, 0));
    _ = send(second, 0x186, 1, 0);
    command(second, 1);
    settle(10);
    try std.testing.expectEqualSlices(usize, &.{ 0, 1 }, other.selected);
}

fn undo(f: Fixture) !void {
    const stack = try f.app.undoStack();
    const view = try f.win.undoView(stack);
    f.show(.{ .undo_view = view });
    try stack.push("type");
    try stack.push("bold");
    const list = find(peer(view), "ListBox", 0);
    try expectEqual(3, send(list, 0x18B, 0, 0));
    stack.undo();
    try expectEqual(1, send(list, 0x188, 0, 0));
    _ = send(list, 0x186, 0, 0);
    command(list, 1);
    try expectEqual(0, stack.index);
}

/// Picks the entry with this mnemonic position once a menu is open.
fn pickSecond(_: ?H, _: u32, id: usize, _: u32) callconv(.winapi) void {
    _ = KillTimer(null, id);
    const menu = FindWindowW(@ptrFromInt(32768), null) orelse {
        std.debug.print("no menu opened\n", .{});
        return;
    };
    for ([_]usize{ 0x28, 0x28, 0x0D }) |key| _ = PostMessageW(menu, 0x100, key, 0);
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
    _ = SetTimer(null, 0, 80, &pickSecond);
    click(peer(menu));
    try expect(wrap.checked);
    try expectEqual(1, fired());
    try expect(!menu.open_flag);

    try expect(IsWindowVisible(nativeOf(tools[2])) != 0);
    toolbar.setWidth(80);
    try expect(IsWindowVisible(nativeOf(tools[2])) == 0);
    toolbar.setWidth(0);
    try expect(IsWindowVisible(nativeOf(tools[2])) != 0);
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
    const tabs = find(peer(main_window), "SysTabControl32", 0);
    try expect(withText(peer(main_window), "dock a") != null and withText(peer(main_window), "dock b") == null);
    _ = send(tabs, 0x1330, 1, 0);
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
    click(withText(peer(wizard), "&Next").?);
    try expectEqual(1, wizard.current);
    try expect(withText(peer(wizard), "&Next") == null and withText(peer(wizard), "p1") != null);
    click(withText(peer(wizard), "&Finish").?);
    try expect(wizard.finished);
    try expectEqual(1, fired());

    try stack.push(s1);
    try expect(withText(peer(stack), "s1") != null);
    stack.pop();
    try expect(withText(peer(stack), "s1") == null and withText(peer(stack), "s0") != null);
    try stack.push(s1);
    try expect(withText(peer(stack), "s1") != null);
    swipe.setCurrent(1);
    try expect(IsWindowVisible(nativeOf(v1)) != 0);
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
    const window = FindWindowW(null, L("A dialog")).?;
    try expectEqual(0, IsWindowEnabled(peer(w)));
    outside.click();
    try expectEqual(0, fired());
    click(find(window, "Button", 0));
    try expectEqual(1, fired());
    _ = send(window, wm_close, 0, 0);
    settle(20);
    try expect(!dialog.open_flag);
    try expectEqual(1, fired());
    try expectEqual(0, IsWindow(window));
    try expect(IsWindowEnabled(peer(w)) != 0);
    dialog.open();
    settle(10);
    try expect(dialog.native != null);
    dialog.close();
    settle(10);
    try expectEqual(null, dialog.native);
}

const Answer = struct {
    var id: usize = 0;
    var typed: ?[*:0]const u16 = null;

    fn give(_: ?H, _: u32, timer: usize, _: u32) callconv(.winapi) void {
        // A message box, or a prompt of the backend.
        const box = FindWindowW(@ptrFromInt(32770), null) orelse FindWindowW(L("zigui.prompt"), null) orelse return;
        _ = KillTimer(null, timer);
        if (typed) |text| _ = SendMessageW(find(box, "Edit", 0), 0xC, 0, @bitCast(@intFromPtr(text)));
        _ = PostMessageW(box, wm_command, id, 0);
    }

    fn with(button: usize, text: ?[*:0]const u16) void {
        id = button;
        typed = text;
        _ = SetTimer(null, 0, 30, &give);
    }
};

fn blockingDialogs(f: Fixture) !void {
    const app = f.app;
    f.show(.{ .label = try f.win.label(.{ .text = "blocking" }) });
    const ok = 1;
    const cancel = 2;
    Answer.with(6, null);
    try expectEqual(.yes, app.messageBox(.question, "100% sure?"));
    Answer.with(7, null);
    try expectEqual(.no, app.messageBox(.question, "sure?"));
    Answer.with(cancel, null);
    try expectEqual(.cancel, app.messageBox(.question, "sure?"));
    Answer.with(ok, null);
    try expectEqual(.ok, app.messageBox(.information, "done"));

    Answer.with(ok, L("Ada"));
    try expectEqualStrings("Ada", app.inputText("Name").?);
    Answer.with(cancel, L("Ada"));
    try expectEqual(null, app.inputText("Name"));
    Answer.with(ok, null);
    try expectEqual(0, app.inputInt("Count").?);
    Answer.with(ok, L("-12"));
    try expectEqual(-12, app.inputInt("Count").?);
    Answer.with(ok, null);
    try expectEqual(0, app.inputItem(&.{ "a", "b" }).?);
    Answer.with(cancel, null);
    try expectEqual(null, app.inputItem(&.{ "a", "b" }));
    try expect(IsWindowEnabled(peer(f.win)) != 0);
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
    try expectEqualStrings("short", textOf(peer(edit)));
    typeText(peer(edit), "typed");
    settle(10);
    try expectEqualStrings("typed", edit.value);
    _ = fired();
    try expect(std.mem.indexOf(u8, textOf(peer(browser)), "See this & that") != null);
}

fn ignoreGesture(_: ?*anyopaque, _: zigui.event.Gesture) void {}

fn platform(f: Fixture) !void {
    const w = f.win;
    const scene = try f.app.graphicsScene();
    try scene.add(.{ .kind = .rect, .w = 20, .h = 10 });
    try scene.add(.{ .kind = .ellipse, .w = 20, .h = 10 });
    try scene.add(.{ .kind = .line, .x2 = 30, .y2 = 30 });
    try scene.add(.{ .kind = .text, .text = "scene" });
    try scene.add(.{ .kind = .pixmap, .path = "missing.bmp" });
    const view = try w.graphicsView(scene);
    const mdi = try w.mdiArea();
    try mdi.addSubWindow("one", .{ .label = try w.label(.{ .text = "sub one" }) });
    const band = try w.rubberBand(.{});
    const frame = try w.focusFrame();
    const target = try w.button(.{ .label = "target", .accessible_name = "Target", .cursor = .wait });
    const chord = try w.keySequenceEdit(.{});
    const source = try w.label(.{ .text = "tap me", .on_gesture = ignoreGesture });
    f.show(.{ .box = try w.box(.{ .children = &.{
        .{ .graphics_view = view }, .{ .mdi_area = mdi },       .{ .rubber_band = band }, .{ .focus_frame = frame },
        .{ .button = target },      .{ .key_sequence = chord }, .{ .label = source },     .{ .gpu_view = try w.gpuView(.{}) },
    } }) });
    view.setScale(2);
    mouse(peer(view), 0x201, 10, 10);
    mouse(peer(view), 0x200, 25, 30);
    mouse(peer(view), 0x202, 25, 30);
    try expectEqual(15, view.offset_x);
    try expectEqual(20, view.offset_y);
    try scene.add(.{ .kind = .rect, .w = 5, .h = 5 });
    try mdi.addSubWindow("two", .{ .label = try w.label(.{ .text = "sub two" }) });
    mdi.cascade();
    try expect(withText(peer(mdi), "sub two") != null);
    band.setGeometry(.{ .origin = .{ .x = 2, .y = 2 }, .size = .{ .width = 30, .height = 20 } });
    band.show();
    try expect(IsWindowVisible(peer(band)) != 0);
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
}

extern fn fopen([*:0]const u8, [*:0]const u8) callconv(.c) ?*anyopaque;
extern fn fwrite(*const anyopaque, usize, usize, *anyopaque) callconv(.c) usize;
extern fn fclose(*anyopaque) callconv(.c) i32;
extern fn remove([*:0]const u8) callconv(.c) i32;

fn icons(f: Fixture) !void {
    // A 16 × 16 bitmap with 24 bits a pixel.
    const path = "zigui-test-icon.bmp";
    const pixels = 16 * 16 * 3;
    var file: [54 + pixels]u8 = @splat(0x60);
    @memset(file[0..54], 0);
    @memcpy(file[0..2], "BM");
    std.mem.writeInt(u32, file[2..6], file.len, .little);
    file[10] = 54;
    file[14] = 40;
    file[18] = 16;
    file[22] = 16;
    file[26] = 1;
    file[28] = 24;
    const out = fopen(path, "wb") orelse return error.NoFile;
    _ = fwrite(&file, 1, file.len, out);
    _ = fclose(out);
    defer _ = remove(path);

    const w = f.win;
    const save = try w.button(.{ .label = "Save", .icon_path = path });
    const bare = try w.button(.{ .label = "Save", .icon_path = "missing.bmp" });
    const model = try w.stringListModel(&.{ "with", "without" });
    try model.setIcons(&.{path});
    const list = try w.list(.{ .model = model });
    f.show(.{ .box = try w.box(.{ .children = &.{ .{ .button = save }, .{ .button = bare }, .{ .list = list } } }) });
    const get_image = 0xF6;
    try expect(send(peer(save), get_image, 0, 0) != 0);
    try expectEqual(0, send(peer(bare), get_image, 0, 0));
    for ([_]i32{ 0, -2 }, 0..) |image, row| {
        var item: LvItem = .{ .mask = 2, .item = @intCast(row) };
        _ = send(peer(list), 0x104B, 0, @bitCast(@intFromPtr(&item)));
        try expectEqual(image, item.image);
    }
    const small = 1;
    try expect(send(peer(list), 0x1002, small, 0) != 0);
    // A second push replaces the pictures.
    try model.setIcons(&.{ path, path });
}

fn windows(f: Fixture) !void {
    const second = try f.app.createWindow(.{ .title = "second", .maximizable = false, .resizable = false, .stay_on_top = true });
    second.setContent(.{ .label = try second.label(.{ .text = "hello" }) });
    second.show();
    settle(20);
    const handle = peer(second);
    const topmost = 0x8;
    try expect(GetWindowLongPtrW(handle, -20) & topmost != 0);
    try expect(withText(handle, "hello") != null);
    second.setTitle("renamed");
    try expectEqualStrings("renamed", textOf(handle));

    second.on_close = struct {
        fn refuse(_: *zigui.Window) bool {
            return false;
        }
    }.refuse;
    _ = send(handle, wm_close, 0, 0);
    try expect(second.visible and IsWindowVisible(handle) != 0);
    second.on_close = null;
    _ = send(handle, wm_close, 0, 0);
    try expect(!second.visible);
    try expectEqual(0, IsWindowVisible(handle));
    second.show();
    try expect(IsWindowVisible(handle) != 0);
    try expect(second.requestClose());
}

// --- Keys -----------------------------------------------------------------
//
// These have to pass through the backend's own message loop, so the test
// returns to it: keys are posted, and a timer looks at the result later.

var keys: struct {
    first: *zigui.TextInput = undefined,
    second: *zigui.TextInput = undefined,
    chord: *zigui.KeySequenceEdit = undefined,
    pressed: u32 = 0,
    last: u32 = 0,
    step: u8 = 0,
} = .{};

fn onKey(_: ?*anyopaque, ev: zigui.event.Key) void {
    if (!ev.pressed) return;
    keys.pressed += 1;
    keys.last = ev.code;
}

fn startKeys() void {
    const w = fixture.win;
    setUpKeys(w) catch |err| {
        std.debug.print("FAIL keys: {t}\n", .{err});
        failures += 1;
        fixture.app.quit();
        return;
    };
    _ = SetTimer(null, 0, 60, &keyStep);
}

fn setUpKeys(w: *zigui.Window) !void {
    keys.first = try w.textInput(.{ .on_key = onKey });
    keys.second = try w.textInput(.{});
    keys.chord = try w.keySequenceEdit(.{});
    const button = try w.button(.{ .label = "Default", .default = true, .on_click = hit });
    fixture.show(.{ .box = try w.box(.{ .children = &.{
        .{ .text_input = keys.first }, .{ .text_input = keys.second }, .{ .key_sequence = keys.chord }, .{ .button = button },
    } }) });
}

fn post(target: H, vk: usize) void {
    _ = PostMessageW(target, 0x100, vk, 1);
    _ = PostMessageW(target, 0x101, vk, 1);
}

fn holdCtrl(on: bool) void {
    var state: [256]u8 = @splat(0);
    if (on) state[0x11] = 0x80;
    _ = SetKeyboardState(&state);
}

fn keyStep(_: ?H, _: u32, id: usize, _: u32) callconv(.winapi) void {
    defer keys.step += 1;
    const result: anyerror!void = switch (keys.step) {
        0 => {
            keys.first.setFocus();
            post(peer(keys.first), 'A');
        },
        1 => blk: {
            expectEqualStrings("a", keys.first.value) catch |err| break :blk err;
            expectEqual(1, keys.pressed) catch |err| break :blk err;
            expectEqual('a', keys.last) catch |err| break :blk err;
            post(peer(keys.first), 0x0D);
        },
        2 => blk: {
            expectEqual(1, fired()) catch |err| break :blk err;
            post(peer(keys.first), 0x09);
        },
        3 => blk: {
            expect(keys.second.focused and !keys.first.focused) catch |err| break :blk err;
            keys.chord.setFocus();
            holdCtrl(true);
            post(peer(keys.chord), 'S');
        },
        4 => blk: {
            holdCtrl(false);
            expectEqualStrings("Ctrl+S", keys.chord.sequence) catch |err| break :blk err;
            std.debug.print("ok   keys\n", .{});
            _ = KillTimer(null, id);
            fixture.app.quit();
        },
        else => {},
    };
    result catch |err| {
        std.debug.print("FAIL keys, step {d}: {t}\n", .{ keys.step, err });
        failures += 1;
        _ = KillTimer(null, id);
        fixture.app.quit();
    };
}
