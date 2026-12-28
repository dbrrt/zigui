//! Turns NSEvents into the widget event callbacks, and runs menus.
//!
//! The window passes every event through here before AppKit acts on it, so
//! controls need no subclasses of their own.

const std = @import("std");
const o = @import("objc");
const widgets = @import("widgets.zig");
const layouts = @import("../layout.zig");
const Window = @import("../../window.zig").Window;
const widget = @import("../../widget.zig");
const extra = @import("../../extra.zig");
const event = @import("../../event.zig");
const Id = o.Id;
const Obj = o.Obj;
const send = o.send;
const Peer = widgets.Peer;
const Env = widgets.Env;

/// NSEventType
pub const Kind = enum(u64) {
    left_down = 1,
    left_up = 2,
    right_down = 3,
    right_up = 4,
    moved = 5,
    left_dragged = 6,
    right_dragged = 7,
    key_down = 10,
    key_up = 11,
    wheel = 22,
    other_down = 25,
    other_up = 26,
    other_dragged = 27,
    magnify = 30,
    swipe = 31,
    _,

    pub fn isKey(k: Kind) bool {
        return k == .key_down or k == .key_up;
    }

    pub fn isMouse(k: Kind) bool {
        return switch (k) {
            .key_down, .key_up, _ => false,
            else => true,
        };
    }
};

pub fn kindOf(ev: Obj) Kind {
    return @enumFromInt(send(u64, ev, "type", .{}));
}

/// The peer of the closest view at or above `view`.
fn nearest(env: *Env, view: Id) ?*Peer {
    var at = view;
    while (at) |v| : (at = send(Id, v, "superview", .{})) {
        if (widgets.peerOf(env, v)) |p| return p;
    }
    return null;
}

fn hit(env: *Env, window: Obj, ev: Obj) ?*Peer {
    const content = send(Id, window, "contentView", .{}) orelse return null;
    const above = send(Id, content, "superview", .{});
    const at = send(o.Point, ev, "locationInWindow", .{});
    const point = send(o.Point, above orelse content, "convertPoint:fromView:", .{ at, null });
    return nearest(env, send(Id, content, "hitTest:", .{point}));
}

fn locate(view: Obj, ev: Obj) o.Point {
    return send(o.Point, view, "convertPoint:fromView:", .{ send(o.Point, ev, "locationInWindow", .{}), null });
}

pub fn pointIn(view: Obj, ev: Obj) layouts.Point {
    const at = locate(view, ev);
    return .{ .x = std.math.lossyCast(i32, @floor(at.x)), .y = std.math.lossyCast(i32, @floor(at.y)) };
}

fn isLive(p: *Peer) bool {
    if (p.node) |node| if (!widget.enabledOf(node)) return false;
    return !o.isKind(p.control(), "NSControl") or send(bool, p.control(), "isEnabled", .{});
}

/// Before AppKit sees a mouse event. True if it should not see it at all.
pub fn mouse(env: *Env, window: Obj, ev: Obj) bool {
    const kind = kindOf(ev);
    const p = switch (kind) {
        .left_dragged, .left_up => widgets.peerOf(env, env.pressed),
        else => hit(env, window, ev),
    };
    if (kind == .left_up) env.pressed = null;
    if (kind == .moved) shape(env, p);
    const peer = p orelse return false;
    const node = peer.node orelse return false;
    if (kind == .left_down) env.pressed = peer.view;
    if (!isLive(peer) or widget.isContainer(node)) return false;
    if (kind == .wheel) {
        if (node != .label or node.label.on_wheel == null) return false;
        node.label.wheel(.{ .delta_x = notches(ev, "deltaX"), .delta_y = notches(ev, "deltaY") });
        return true;
    }
    if (kind == .magnify or kind == .swipe) {
        if (node != .label or node.label.on_gesture == null) return false;
        node.label.gesture(if (kind == .swipe)
            .{ .kind = .swipe, .delta_x = notches(ev, "deltaX"), .delta_y = notches(ev, "deltaY") }
        else
            .{ .kind = .pinch, .scale = 1 + send(f64, ev, "magnification", .{}) });
        return true;
    }
    if (kind == .left_dragged and node == .label and node.label.drag_text.len > 0) {
        // Until the drop, after which the release goes to nobody.
        env.pressed = null;
        dragText(peer, node.label.drag_text, ev);
        return true;
    }
    return pointer(peer, node, kind, ev);
}

fn dragText(p: *Peer, text: []const u8, ev: Obj) void {
    const size = widgets.measureText(p.env.font, text);
    const room: o.Size = .{ .w = @floatFromInt(size.cx), .h = @floatFromInt(size.cy) };
    const image = send(Id, send(Id, send(Id, o.class("NSImage"), "alloc", .{}), "initWithSize:", .{room}), "autorelease", .{});
    send(void, image, "lockFocus", .{});
    send(void, o.string(text), "drawAtPoint:withAttributes:", .{ o.Point{}, widgets.attributes(p.env.font, widgets.nsColor(p.env.textColor())) });
    send(void, image, "unlockFocus", .{});
    const board = send(Id, o.class("NSPasteboard"), "pasteboardWithName:", .{NSDragPboard});
    const types = send(Id, o.class("NSArray"), "arrayWithObject:", .{widgets.NSPasteboardTypeString});
    _ = send(i64, board, "declareTypes:owner:", .{ types, null });
    _ = send(bool, board, "setString:forType:", .{ o.string(text), widgets.NSPasteboardTypeString });
    send(void, p.view, "dragImage:at:offset:event:pasteboard:source:slideBack:", .{ image, locate(p.view, ev), o.Size{}, ev, board, p.env.target, true });
}
extern const NSDragPboard: Id;

fn notches(ev: Obj, axis: [*:0]const u8) i32 {
    const value = send(f64, ev, axis, .{});
    // Slow scrolling comes in fractions, which should still count.
    return std.math.lossyCast(i32, if (value > 0) @ceil(value) else @floor(value));
}

/// After AppKit has acted on a press. `view` is where it went down.
pub fn pressed(env: *Env, view: Obj, ev: Obj) void {
    // Controls track the mouse in a loop of their own until the button comes
    // up, and nobody else hears that it did.
    const last = send(Id, send(Id, o.class("NSApplication"), "sharedApplication", .{}), "currentEvent", .{});
    if (last) |up| if (up != ev and kindOf(up) == .left_up and env.pressed == view) {
        env.pressed = null;
        if (widgets.peerOf(env, view)) |p| if (p.node) |node| {
            if (!widget.isContainer(node)) _ = pointer(p, node, .left_up, up);
        };
    };
    // The callbacks may have rebuilt the content.
    const p = widgets.peerOf(env, view) orelse return;
    const node = p.node orelse return;
    if (node != .table or send(i64, ev, "clickCount", .{}) != 1) return;
    const shift = send(u64, ev, "modifierFlags", .{}) & flag_shift != 0;
    widgets.clickCell(p, node.table, locate(p.inner.?, ev), shift);
}

fn pointer(p: *Peer, node: widget.Widget, kind: Kind, ev: Obj) bool {
    // A part of a composite reports in the composite's coordinates.
    const at = pointIn(p.view, ev);
    const told: event.Pointer = .{
        .kind = switch (kind) {
            .moved, .left_dragged, .right_dragged, .other_dragged => .move,
            .left_down, .right_down, .other_down => .press,
            else => .release,
        },
        .button = switch (kind) {
            .left_down, .left_up => 1,
            .other_down, .other_up => 2,
            .right_down, .right_up => 3,
            else => 0,
        },
        .x = at.x,
        .y = at.y,
    };
    if (kind == .left_down) if (help(node)) |text| {
        const alert = o.make("NSAlert");
        send(void, alert, "setMessageText:", .{o.string("Help")});
        send(void, alert, "setInformativeText:", .{o.string(text)});
        _ = send(i64, alert, "runModal", .{});
        return true;
    };
    const env = p.env;
    const view = p.view;
    switch (node) {
        inline else => |w| {
            const T = @TypeOf(w.*);
            if (@hasDecl(T, "pointer")) w.pointer(told);
            if (T == widget.Label and kind == .left_up) w.gesture(.{ .kind = .tap });
            if (@hasField(T, "context_menu")) if (w.context_menu) |menu| {
                if (kind == .right_up) openMenu(env, view, menu, locate(view, ev));
                // Text views open a menu of their own on the press.
                return kind == .right_up or kind == .right_down;
            };
        },
    }
    // The callback may have taken the widget out.
    if (node == .list and kind == .right_up) if (widgets.peerOf(env, view)) |list| if (node.list.swipe_rows) {
        widgets.offerSwipe(list, node.list, locate(list.inner.?, ev));
        return true;
    };
    return false;
}

fn help(node: widget.Widget) ?[:0]const u8 {
    const host = widget.hostOf(node) orelse return null;
    const read = host.help orelse return null;
    return read(host.ctx, node);
}

/// Text and arrow shapes are left to the controls. AppKit has no busy pointer
/// to ask for: the system shows its own.
fn shape(env: *Env, p: ?*Peer) void {
    const hand = if (p) |peer| if (peer.node) |node| switch (node) {
        inline else => |w| @hasField(@TypeOf(w.*), "cursor") and !widget.isContainer(node) and w.cursor == .hand,
    } else false else false;
    if (!hand and !env.shaped) return;
    env.shaped = hand;
    send(void, send(Id, o.class("NSCursor"), if (hand) "pointingHandCursor" else "arrowCursor", .{}), "set", .{});
}

// --- Focus ----------------------------------------------------------------

/// Call whenever the first responder of `window` may have changed.
pub fn focusChanged(env: *Env, window: Obj) void {
    var responder = send(Id, window, "firstResponder", .{});
    // A field being edited lends its focus to the window's shared editor.
    if (o.isKind(responder, "NSText") and send(bool, responder, "isFieldEditor", .{})) responder = send(Id, responder, "delegate", .{});
    const p = if (o.isKind(responder, "NSView")) nearest(env, responder) else null;
    const now: ?Obj = if (p) |peer| peer.view else null;
    const before = env.focused;
    if (now == before) return;
    env.focused = now;
    if (widgets.peerOf(env, before)) |old| if (old.node) |node| if (!widget.isContainer(node)) switch (node) {
        inline else => |w| if (@hasDecl(@TypeOf(w.*), "notifyFocus")) w.notifyFocus(false),
    };
    if (widgets.peerOf(env, now)) |peer| if (peer.node) |node| {
        if (!widget.isContainer(node)) widget.nativeFocused(node);
    };
}

// --- Keys -----------------------------------------------------------------

const flag_shift = 1 << 17;
const flag_control = 1 << 18;
const flag_option = 1 << 19;
const flag_command = 1 << 20;

/// zigui key codes are X11 keysyms, as on GTK.
fn keysym(char: u21) u32 {
    return switch (char) {
        0x7F, 0x08 => event.key_backspace,
        0x09, 0x19 => event.key_tab,
        0x0D, 0x03 => event.key_return,
        0x1B => event.key_escape,
        0xF700 => 0xff52,
        0xF701 => 0xff54,
        0xF702 => 0xff51,
        0xF703 => 0xff53,
        0xF704...0xF70F => 0xffbe + @as(u32, char - 0xF704),
        0xF727 => 0xff63,
        0xF728 => 0xffff,
        0xF729 => 0xff50,
        0xF72B => 0xff57,
        0xF72C => 0xff55,
        0xF72D => 0xff56,
        else => char,
    };
}

fn firstChar(text: []const u8) u21 {
    var it = (std.unicode.Utf8View.init(text) catch return 0).iterator();
    return it.nextCodepoint() orelse 0;
}

fn keyEvent(ev: Obj) event.Key {
    const flags = send(u64, ev, "modifierFlags", .{});
    const typed = o.slice(send(Id, ev, "characters", .{}));
    // Command is what Ctrl is elsewhere, so "Ctrl+S" means either.
    const ctrl = flags & (flag_control | flag_command) != 0;
    const first = firstChar(typed);
    const printable = first >= 0x20 and first != 0x7F and (first < 0xF700 or first > 0xF8FF);
    return .{
        .code = keysym(firstChar(o.slice(send(Id, ev, "charactersIgnoringModifiers", .{})))),
        .text = if (printable and !ctrl) typed else "",
        .pressed = kindOf(ev) == .key_down,
        .shift = flags & flag_shift != 0,
        .ctrl = ctrl,
        .alt = flags & flag_option != 0,
    };
}

/// Gives a key to the focused widget, then to the window. True if the key is
/// used up and AppKit should not see it.
pub fn key(env: *Env, win: ?*Window, native: Obj) bool {
    const ev = keyEvent(native);
    const p = widgets.peerOf(env, env.focused);
    const node: ?widget.Widget = if (p) |peer| peer.node else null;
    if (node) |focused| {
        // The cell editor of a table has keys of its own.
        if (focused == .table and focused.table.editing != null) return false;
        switch (focused) {
            inline else => |w| if (@hasDecl(@TypeOf(w.*), "notifyKey")) w.notifyKey(ev),
        }
        if (focused == .key_sequence and ev.pressed and record(focused.key_sequence, ev)) return true;
    }
    const window = win orelse return false;
    if (window.triggerShortcut(ev)) return true;
    if (!ev.pressed) return false;
    const plain = !ev.shift and !ev.ctrl and !ev.alt;
    switch (ev.code) {
        event.key_escape => return window.activateCancel(),
        event.key_tab => if (plain and window.tab_order.len > 0) {
            window.tab();
            return true;
        },
        event.key_return => {
            const single_line = switch (node orelse return false) {
                .text_input, .search_field, .spin_box, .double_spin_box => true,
                else => false,
            };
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
    if (ev.code == event.key_backspace and plain and !ev.shift) {
        w.record("");
    } else {
        var buf: [48]u8 = undefined;
        w.record(event.formatChord(ev, &buf) orelse return false);
    }
    widgets.push(.{ .key_sequence = w });
    return true;
}

// --- Menus ----------------------------------------------------------------

/// Shows `menu` at `at` (in `view`), or below `view`.
pub fn openMenu(env: *Env, view: Obj, menu: *extra.Menu, at: ?o.Point) void {
    var items: std.ArrayList(*extra.MenuItem) = .empty;
    defer items.deinit(env.gpa);
    const native = build(env, menu, &items);
    menu.open_flag = true;
    const chosen = track(env, view, native, at);
    menu.open_flag = false;
    if (chosen) |index| items.items[index].activate();
}

/// Runs a menu and returns the tag of the entry picked.
pub fn track(env: *Env, view: Obj, menu: Obj, at: ?o.Point) ?usize {
    env.picked = -1;
    const bounds = send(o.Rect, view, "bounds", .{});
    const below: o.Point = .{ .y = if (send(bool, view, "isFlipped", .{})) bounds.h else 0 };
    const point = at orelse below;
    if (o.responds(menu, "popUpMenuPositioningItem:atLocation:inView:")) {
        _ = send(bool, menu, "popUpMenuPositioningItem:atLocation:inView:", .{ null, point, view });
    } else {
        // Before macOS 10.6, and on GNUstep.
        const window = send(Id, view, "window", .{});
        const press = send(Id, o.class("NSEvent"), "mouseEventWithType:location:modifierFlags:timestamp:windowNumber:context:eventNumber:clickCount:pressure:", .{
            @as(u64, @intFromEnum(Kind.left_down)), send(o.Point, view, "convertPoint:toView:", .{ point, null }), @as(u64, 0),
            0.0,                                    send(i64, window, "windowNumber", .{}),                        null,
            0,                                      1,                                                             @as(f32, 1),
        });
        send(void, o.class("NSMenu"), "popUpContextMenu:withEvent:forView:", .{ menu, press, view });
    }
    return if (env.picked < 0) null else @intCast(env.picked);
}

pub fn addEntry(env: *Env, menu: Obj, title: Obj, shortcut: []const u8, tag: i64) Obj {
    const chord = Chord.parse(shortcut);
    const entry = send(Id, menu, "addItemWithTitle:action:keyEquivalent:", .{ title, o.sel("pick:"), o.string(chord.key()) }).?;
    send(void, entry, "setTarget:", .{env.target});
    send(void, entry, "setTag:", .{tag});
    if (chord.length > 0) send(void, entry, "setKeyEquivalentModifierMask:", .{chord.flags});
    return entry;
}

/// Shown beside a menu entry. Named keys such as "F5" are left out.
const Chord = struct {
    char: u8 = 0,
    length: usize = 0,
    flags: u64 = 0,

    fn key(c: *const Chord) []const u8 {
        return @as([*]const u8, @ptrCast(&c.char))[0..c.length];
    }

    fn parse(text: []const u8) Chord {
        var chord: Chord = .{};
        var parts = std.mem.splitScalar(u8, text, '+');
        while (parts.next()) |part| {
            if (std.ascii.eqlIgnoreCase(part, "ctrl")) chord.flags |= flag_command;
            if (std.ascii.eqlIgnoreCase(part, "shift")) chord.flags |= flag_shift;
            if (std.ascii.eqlIgnoreCase(part, "alt")) chord.flags |= flag_option;
            if (part.len == 1) {
                chord.char = std.ascii.toLower(part[0]);
                chord.length = 1;
            }
        }
        return chord;
    }
};

fn build(env: *Env, menu: *extra.Menu, items: *std.ArrayList(*extra.MenuItem)) Obj {
    const native = o.make("NSMenu");
    send(void, native, "setAutoenablesItems:", .{false});
    for (menu.items) |*item| {
        if (item.separator) {
            send(void, native, "addItem:", .{send(Id, o.class("NSMenuItem"), "separatorItem", .{})});
            continue;
        }
        const action = item.action;
        var text: []const u8 = item.text;
        if (text.len == 0) if (action) |a| {
            text = a.text;
        };
        if (item.submenu) |sub| {
            const entry = send(Id, native, "addItemWithTitle:action:keyEquivalent:", .{ widgets.plain(env, if (text.len > 0) text else sub.title), null, o.string("") });
            send(void, native, "setSubmenu:forItem:", .{ build(env, sub, items), entry });
            continue;
        }
        items.append(env.gpa, item) catch continue;
        const entry = addEntry(env, native, widgets.plain(env, text), if (action) |a| a.shortcut else "", @intCast(items.items.len - 1));
        if (action) |a| {
            send(void, entry, "setEnabled:", .{a.enabled});
            send(void, entry, "setState:", .{@as(i64, @intFromBool(a.checkable and a.checked))});
        }
        const own_icon = item.icon_path.len > 0;
        const icon = if (own_icon) item.icon_path else if (action) |a| a.icon_path else "";
        if (widgets.loadIcon(icon)) |image| send(void, entry, "setImage:", .{image});
    }
    return native;
}
