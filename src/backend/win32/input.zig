//! Turns window messages into the widget event callbacks, and runs menus and
//! the message loop.

const std = @import("std");
const c = @import("c.zig");
const widgets = @import("widgets.zig");
const Window = @import("../../window.zig").Window;
const widget = @import("../../widget.zig");
const extra = @import("../../extra.zig");
const event = @import("../../event.zig");
const Peer = widgets.Peer;
const Env = widgets.Env;

pub fn pointOf(lp: isize) c.Point {
    const bits: u32 = @truncate(@as(usize, @bitCast(lp)));
    return .{ .x = @as(i16, @bitCast(@as(u16, @truncate(bits)))), .y = @as(i16, @bitCast(@as(u16, @truncate(bits >> 16)))) };
}

pub fn wheelDelta(wp: usize) i32 {
    return @as(i16, @bitCast(@as(u16, @truncate(wp >> 16))));
}

/// Focus, pointer and wheel of a widget. A result means the message is done.
pub fn handle(p: *Peer, node: widget.Widget, hwnd: c.Hwnd, msg: u32, wp: usize, lp: isize) ?isize {
    switch (msg) {
        c.wm_setfocus => if (!widget.isContainer(node)) {
            widget.nativeFocused(node);
            if (node == .text_input and node.text_input.echo == .password_on_edit) mask(p, 0);
            return null;
        },
        c.wm_killfocus => if (!widget.isContainer(node)) switch (node) {
            inline else => |w| if (@hasDecl(@TypeOf(w.*), "notifyFocus")) w.notifyFocus(false),
        },
        c.wm_setcursor => {
            // The control's own shape for text and arrow.
            const shape: usize = switch (cursorOf(node)) {
                .hand => 32649,
                .wait => 32514,
                else => return null,
            };
            const in_client = 1;
            if (@as(u16, @truncate(@as(usize, @bitCast(lp)))) != in_client or widget.isContainer(node)) return null;
            _ = c.SetCursor(c.LoadCursorW(null, @ptrFromInt(shape)));
            return 1;
        },
        c.wm_mousewheel, c.wm_mousehwheel => if (node == .label) {
            const w = node.label;
            if (w.on_wheel == null) return null;
            const steps = @divTrunc(wheelDelta(wp), 120);
            w.wheel(if (msg == c.wm_mousewheel) .{ .delta_y = steps } else .{ .delta_x = steps });
            return 0;
        },
        c.wm_mousemove, c.wm_lbuttondown, c.wm_lbuttonup, c.wm_rbuttondown, c.wm_rbuttonup, c.wm_mbuttondown, c.wm_mbuttonup => {
            if (!widget.isContainer(node)) return pointer(p, node, hwnd, msg, lp);
        },
        else => {},
    }
    if (msg == c.wm_killfocus and node == .text_input and node.text_input.echo == .password_on_edit) mask(p, 0x25CF);
    return null;
}

fn mask(p: *Peer, char: usize) void {
    _ = c.SendMessageW(p.hwnd, 0xCC, char, 0);
    p.repaint();
}

fn cursorOf(node: widget.Widget) @import("../../kind.zig").Cursor {
    return switch (node) {
        inline else => |w| if (@hasField(@TypeOf(w.*), "cursor")) w.cursor else .arrow,
    };
}

fn pointer(p: *Peer, node: widget.Widget, hwnd: c.Hwnd, msg: u32, lp: isize) ?isize {
    // A part of a composite reports in the composite's coordinates.
    var at = [1]c.Point{pointOf(lp)};
    if (hwnd != p.hwnd) _ = c.MapWindowPoints(hwnd, p.hwnd, &at, 1);
    const ev: event.Pointer = .{
        .kind = switch (msg) {
            c.wm_mousemove => .move,
            c.wm_lbuttondown, c.wm_rbuttondown, c.wm_mbuttondown => .press,
            else => .release,
        },
        .button = switch (msg) {
            c.wm_lbuttondown, c.wm_lbuttonup => 1,
            c.wm_mbuttondown, c.wm_mbuttonup => 2,
            c.wm_rbuttondown, c.wm_rbuttonup => 3,
            else => 0,
        },
        .x = at[0].x,
        .y = at[0].y,
    };
    if (msg == c.wm_lbuttondown) if (help(node)) |text| {
        const copy = widgets.wide(p.env.gpa, text);
        defer widgets.freeWide(p.env.gpa, copy);
        const information = 0x40;
        _ = c.MessageBoxW(p.hwnd, copy.ptr, widgets.L("Help"), information);
        return 0;
    };
    switch (node) {
        inline else => |w| {
            const T = @TypeOf(w.*);
            if (@hasDecl(T, "pointer")) w.pointer(ev);
            if (@hasField(T, "context_menu") and msg == c.wm_rbuttonup) if (w.context_menu) |menu| {
                openMenu(p.env, p.hwnd, menu, at[0]);
                return 0;
            };
            if (T == widget.Label and msg == c.wm_lbuttonup) w.gesture(.{ .kind = .tap });
        },
    }
    return null;
}

fn help(node: widget.Widget) ?[:0]const u8 {
    const host = widget.hostOf(node) orelse return null;
    const read = host.help orelse return null;
    return read(host.ctx, node);
}

// --- Keys -----------------------------------------------------------------

fn down(vk: i32) bool {
    return c.GetKeyState(vk) < 0;
}

/// zigui key codes are X11 keysyms, as on GTK.
fn keysym(vk: usize, shift: bool) u32 {
    return switch (vk) {
        c.vk_back => 0xff08,
        c.vk_tab => event.key_tab,
        c.vk_return => 0xff0d,
        c.vk_escape => event.key_escape,
        0x21 => 0xff55,
        0x22 => 0xff56,
        0x23 => 0xff57,
        0x24 => 0xff50,
        0x25 => 0xff51,
        0x26 => 0xff52,
        0x27 => 0xff53,
        0x28 => 0xff54,
        0x2D => 0xff63,
        0x2E => 0xffff,
        0x70...0x7B => 0xffbe + @as(u32, @intCast(vk - 0x70)),
        'A'...'Z' => if (shift) @intCast(vk) else @as(u32, @intCast(vk)) + 32,
        '0'...'9', ' ' => @intCast(vk),
        c.vk_shift => 0xffe1,
        c.vk_control => 0xffe3,
        c.vk_menu => 0xffe9,
        else => 0,
    };
}

fn keyEvent(msg: *const c.Msg, buf: *[4]u8) event.Key {
    const shift = down(c.vk_shift);
    const ctrl = down(c.vk_control);
    const alt = down(c.vk_menu);
    var text: []const u8 = "";
    var state: [256]u8 = undefined;
    var units: [4]u16 = undefined;
    const keep_state = 4;
    if (!ctrl and !alt and c.GetKeyboardState(&state) != 0) {
        const scan: u32 = @truncate(@as(usize, @bitCast(msg.lp)) >> 16 & 0xFF);
        const count = c.ToUnicode(@intCast(msg.wp), scan, &state, &units, units.len, keep_state);
        if (count == 1 and units[0] >= 0x20 and units[0] != 0x7f) {
            if (std.unicode.utf8Encode(units[0], buf)) |length| text = buf[0..length] else |_| {}
        }
    }
    var code = keysym(msg.wp, shift);
    if (code == 0 and text.len > 0) code = std.unicode.utf8Decode(text) catch 0;
    return .{
        .code = code,
        .text = text,
        .pressed = msg.message == c.wm_keydown or msg.message == c.wm_syskeydown,
        .shift = shift,
        .ctrl = ctrl,
        .alt = alt,
    };
}

/// Gives a key to the focused widget, then to the window. True if the key is
/// used up and Windows should not see it.
fn key(win: ?*Window, msg: *const c.Msg) bool {
    var buf: [4]u8 = undefined;
    const ev = keyEvent(msg, &buf);
    const focused = msg.hwnd orelse return false;
    const p = widgets.peerOf(focused);
    if (p) |peer| if (peer.node) |node| {
        // The cell editor of a table has keys of its own.
        if (node == .table and peer.inner == focused) return false;
        switch (node) {
            inline else => |w| if (@hasDecl(@TypeOf(w.*), "notifyKey")) w.notifyKey(ev),
        }
        if (node == .key_sequence and ev.pressed and record(node.key_sequence, ev)) return true;
    };
    const window = win orelse return false;
    if (window.triggerShortcut(ev)) return true;
    if (!ev.pressed) return false;
    const plain = !ev.shift and !ev.ctrl and !ev.alt;
    switch (msg.wp) {
        c.vk_escape => return window.activateCancel(),
        c.vk_tab => if (plain and window.tab_order.len > 0) {
            window.tab();
            return true;
        },
        c.vk_return => {
            const node = (p orelse return false).node orelse return false;
            const single_line = node == .text_input or node == .search_field or node == .spin_box or node == .double_spin_box;
            if (!single_line) return false;
            const button = window.defaultButton() orelse return false;
            if (button.enabled) button.click();
            return true;
        },
        else => {},
    }
    return false;
}

fn record(w: *extra.KeySequenceEdit, ev: event.Key) bool {
    const plain = !ev.ctrl and !ev.alt;
    if (ev.code == event.key_tab and plain) return false;
    const backspace = 0xff08;
    if (ev.code == backspace and plain and !ev.shift) {
        w.record("");
    } else {
        var buf: [48]u8 = undefined;
        w.record(event.formatChord(ev, &buf) orelse return false);
    }
    widgets.push(.{ .key_sequence = w });
    return true;
}

/// Handles messages until `WM_QUIT`, or until `done` turns true.
pub fn loop(done: ?*const bool) void {
    var msg: c.Msg = .{};
    while (done == null or !done.?.*) {
        if (c.GetMessageW(&msg, null, 0, 0) <= 0) {
            // Not ours to swallow: the outer loop has to end too.
            if (done != null) c.PostQuitMessage(0);
            return;
        }
        dispatch(&msg);
    }
}

pub fn dispatch(msg: *c.Msg) void {
    const root = if (msg.hwnd) |hwnd| c.GetAncestor(hwnd, 2) else null;
    switch (msg.message) {
        c.wm_keydown, c.wm_keyup, c.wm_syskeydown, c.wm_syskeyup => {
            if (key(if (root) |r| windowOf(r) else null, msg)) return;
        },
        else => {},
    }
    // Tab, arrow keys between radio buttons, and mnemonics.
    if (root) |r| if (c.IsDialogMessageW(r, msg) != 0) return;
    _ = c.TranslateMessage(msg);
    _ = c.DispatchMessageW(msg);
}

/// The zigui window behind a top-level HWND, or behind the owner of a popup.
pub fn windowOf(root: c.Hwnd) ?*Window {
    const raw = c.SendMessageW(root, msg_window, 0, 0);
    return if (raw == 0) null else @ptrFromInt(@as(usize, @bitCast(raw)));
}
/// Asks a top-level window of ours for its `Window`.
pub const msg_window = c.wm_app + 100;

// --- Menus ----------------------------------------------------------------

/// Shows `menu` at `at` (client coordinates), or below `hwnd`.
pub fn openMenu(env: *Env, hwnd: c.Hwnd, menu: *extra.Menu, at: ?c.Point) void {
    var items: std.ArrayList(*extra.MenuItem) = .empty;
    defer items.deinit(env.gpa);
    const native = build(env, menu, &items) orelse return;
    defer _ = c.DestroyMenu(native);
    menu.open_flag = true;
    const chosen = track(hwnd, native, at);
    menu.open_flag = false;
    if (chosen > 0) items.items[@intCast(chosen - 1)].activate();
}

/// Runs a menu and returns the id picked, or 0.
pub fn track(hwnd: c.Hwnd, menu: *anyopaque, at: ?c.Point) i32 {
    var rect: c.Rect = .{};
    _ = c.GetClientRect(hwnd, &rect);
    var point = [1]c.Point{at orelse .{ .y = rect.bottom }};
    _ = c.MapWindowPoints(hwnd, null, &point, 1);
    const return_command = 0x100;
    return c.TrackPopupMenu(menu, return_command, point[0].x, point[0].y, 0, c.GetAncestor(hwnd, 2) orelse hwnd, null);
}

fn build(env: *Env, menu: *extra.Menu, items: *std.ArrayList(*extra.MenuItem)) ?*anyopaque {
    const native = c.CreatePopupMenu() orelse return null;
    const mf_grayed = 0x1;
    const mf_checked = 0x8;
    const mf_popup = 0x10;
    const mf_separator = 0x800;
    for (menu.items) |*item| {
        if (item.separator) {
            _ = c.AppendMenuW(native, mf_separator, 0, null);
            continue;
        }
        var buf: [300]u8 = undefined;
        var flags: u32 = 0;
        var text: []const u8 = item.text;
        if (item.action) |action| {
            if (text.len == 0) text = action.text;
            if (!action.enabled) flags |= mf_grayed;
            if (action.checkable and action.checked) flags |= mf_checked;
            if (action.shortcut.len > 0) text = std.fmt.bufPrint(&buf, "{s}\t{s}", .{ text, action.shortcut }) catch text;
        }
        if (item.submenu) |sub| {
            const child = build(env, sub, items) orelse continue;
            const copy = widgets.wide(env.gpa, if (text.len > 0) text else sub.title);
            defer widgets.freeWide(env.gpa, copy);
            // The submenu is destroyed with its parent.
            _ = c.AppendMenuW(native, mf_popup | flags, @intFromPtr(child), copy.ptr);
            continue;
        }
        items.append(env.gpa, item) catch continue;
        const copy = widgets.wide(env.gpa, text);
        defer widgets.freeWide(env.gpa, copy);
        _ = c.AppendMenuW(native, flags, items.items.len, copy.ptr);
    }
    return native;
}
