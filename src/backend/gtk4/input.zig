//! Turns GTK input into the widget event callbacks: keys, focus, pointer,
//! wheel, drag and drop, gestures, context menus and "What's this?" help.

const std = @import("std");
const c = @import("c.zig");
const widgets = @import("widgets.zig");
const Window = @import("../../window.zig").Window;
const widget = @import("../../widget.zig");
const extra = @import("../../extra.zig");
const event = @import("../../event.zig");
const cast = widgets.cast;
const connect = widgets.connect;

/// GTK_EVENT_CONTROLLER_SCROLL_BOTH_AXES | _DISCRETE.
pub const scroll_steps: c_uint = 1 | 2 | 4;

/// GDK_KEY_ISO_Left_Tab, which is what Shift+Tab sends.
const key_back_tab: c_uint = 0xfe20;

pub fn attach(node: widget.Widget, g: *c.Widget) void {
    // A container would claim the focus and keys of whatever is inside it.
    if (widget.isContainer(node)) return;
    switch (node) {
        inline else => |w| {
            const T = @TypeOf(w.*);
            if (@hasDecl(T, "notifyKey")) attachInteractive(T, w, g);
            if (T == widget.Label) attachLabel(w, g);
        },
    }
}

fn attachInteractive(comptime T: type, w: *T, g: *c.Widget) void {
    const H = Handlers(T);
    // Capture: an entry would otherwise swallow the keys it types.
    const key = c.gtk_event_controller_key_new();
    c.gtk_event_controller_set_propagation_phase(key, c.capture);
    connect(key, "key-pressed", @ptrCast(&H.pressed), w);
    connect(key, "key-released", @ptrCast(&H.released), w);
    c.gtk_widget_add_controller(g, key);

    const focus = c.gtk_event_controller_focus_new();
    connect(focus, "enter", @ptrCast(&H.enter), w);
    connect(focus, "leave", @ptrCast(&H.leave), w);
    c.gtk_widget_add_controller(g, focus);

    // Raw events rather than a click gesture: a button claims its clicks, and
    // a gesture that lost the claim never hears about the release.
    const pointer = c.gtk_event_controller_legacy_new();
    c.gtk_event_controller_set_propagation_phase(pointer, c.capture);
    connect(pointer, "event", @ptrCast(&H.raw), w);
    c.gtk_widget_add_controller(g, pointer);
}

fn keyEvent(keyval: c_uint, state: c_uint, pressed: bool, buf: *[4]u8) event.Key {
    const point = c.gdk_keyval_to_unicode(keyval);
    var text: []const u8 = "";
    if (point >= 0x20 and point != 0x7f and point <= 0x10ffff) {
        if (std.unicode.utf8Encode(@intCast(point), buf)) |len| text = buf[0..len] else |_| {}
    }
    return .{
        .code = if (keyval == key_back_tab) event.key_tab else keyval,
        .text = text,
        .pressed = pressed,
        .shift = state & 1 != 0,
        .ctrl = state & 4 != 0,
        .alt = state & 8 != 0,
    };
}

fn Handlers(comptime T: type) type {
    return struct {
        fn pressed(_: *c.Controller, keyval: c_uint, _: c_uint, state: c_uint, data: ?*anyopaque) callconv(.c) c.gboolean {
            const w = cast(T, data);
            var buf: [4]u8 = undefined;
            const key = keyEvent(keyval, state, true, &buf);
            w.notifyKey(key);
            if (T == extra.KeySequenceEdit) return c.boolean(recordChord(w, key));
            return c.no;
        }

        fn released(_: *c.Controller, keyval: c_uint, _: c_uint, state: c_uint, data: ?*anyopaque) callconv(.c) void {
            var buf: [4]u8 = undefined;
            cast(T, data).notifyKey(keyEvent(keyval, state, false, &buf));
        }

        fn enter(_: *c.Controller, data: ?*anyopaque) callconv(.c) void {
            widget.nativeFocused(widget.from(T, cast(T, data)));
        }

        fn leave(_: *c.Controller, data: ?*anyopaque) callconv(.c) void {
            cast(T, data).notifyFocus(false);
        }

        fn raw(controller: *c.Controller, ev: *c.Event, data: ?*anyopaque) callconv(.c) c.gboolean {
            const w = cast(T, data);
            const kind: event.PointerKind = switch (c.gdk_event_get_event_type(ev)) {
                c.event_motion => .move,
                c.event_press => .press,
                c.event_release => .release,
                else => return c.no,
            };
            const g = c.gtk_event_controller_get_widget(controller);
            const at = positionIn(g, ev) orelse return c.no;
            const button: u8 = if (kind == .move) 0 else @truncate(c.gdk_button_event_get_button(ev));

            if (kind == .press and button == 1) {
                if (helpFor(widget.from(T, w))) |text| {
                    showHelp(g, text);
                    return c.yes;
                }
            }
            w.pointer(.{ .kind = kind, .button = button, .x = at[0], .y = at[1] });
            if (T == extra.DelayButton and button == 1) {
                if (kind == .press) widgets.startHold(w) else if (kind == .release) widgets.endHold(w);
            }
            if (@hasField(T, "context_menu")) {
                if (kind == .press and button == 3) if (w.context_menu) |menu| {
                    openMenu(g, menu, at);
                    return c.yes;
                };
            }
            return c.no;
        }
    };
}

/// Pointer position in the widget's own coordinates.
fn positionIn(g: *c.Widget, ev: *c.Event) ?[2]i32 {
    var x: f64 = 0;
    var y: f64 = 0;
    if (c.gdk_event_get_position(ev, &x, &y) == c.no) return null;
    const native = c.gtk_widget_get_native(g) orelse return null;
    var dx: f64 = 0;
    var dy: f64 = 0;
    c.gtk_native_get_surface_transform(native, &dx, &dy);
    var out: c.Point = undefined;
    if (c.gtk_widget_compute_point(native, g, &.{ .x = @floatCast(x - dx), .y = @floatCast(y - dy) }, &out) == c.no) return null;
    return .{ @intFromFloat(out.x), @intFromFloat(out.y) };
}

fn openMenu(g: *c.Widget, menu: *extra.Menu, at: [2]i32) void {
    const popover = widgets.menuPopover(menu);
    showAt(g, popover, .{ .x = at[0], .y = at[1], .width = 1, .height = 1 });
}

/// Pops `popover` up over `g` and drops it once it closes.
fn showAt(g: *c.Widget, popover: *c.Widget, rect: ?c.Rectangle) void {
    c.gtk_widget_set_parent(popover, g);
    if (rect) |r| c.gtk_popover_set_pointing_to(popover, &r);
    connect(popover, "closed", @ptrCast(&onTransientClosed), null);
    c.gtk_popover_popup(popover);
}

fn onTransientClosed(popover: *c.Widget, _: ?*anyopaque) callconv(.c) void {
    // Later, because GTK is still closing it.
    _ = c.g_idle_add(&struct {
        fn drop(data: ?*anyopaque) callconv(.c) c.gboolean {
            const w: *c.Widget = @ptrCast(data.?);
            if (c.gtk_widget_get_parent(w) != null) c.gtk_widget_unparent(w);
            c.g_object_unref(w);
            return c.no;
        }
    }.drop, c.g_object_ref(popover));
}

fn helpFor(node: widget.Widget) ?[:0]const u8 {
    const host = widget.hostOf(node) orelse return null;
    const read = host.help orelse return null;
    return read(host.ctx, node);
}

fn showHelp(g: *c.Widget, text: [:0]const u8) void {
    const popover = c.gtk_popover_new();
    const label = c.gtk_label_new(text.ptr);
    c.gtk_label_set_wrap(label, c.yes);
    c.gtk_popover_set_child(popover, label);
    showAt(g, popover, null);
}

fn recordChord(w: *extra.KeySequenceEdit, key: event.Key) bool {
    const plain = !key.ctrl and !key.alt;
    // Tab still leaves the field.
    if (key.code == event.key_tab and plain) return false;
    if (key.code == event.key_backspace and plain and !key.shift) {
        w.record("");
    } else {
        var buf: [48]u8 = undefined;
        w.record(event.formatChord(key, &buf) orelse return false);
    }
    widgets.push(.{ .key_sequence = w });
    return true;
}

// --- Labels: wheel, drag and drop, gestures -------------------------------

fn attachLabel(w: *widget.Label, g: *c.Widget) void {
    const scroll = c.gtk_event_controller_scroll_new(scroll_steps);
    connect(scroll, "scroll", @ptrCast(&onWheel), w);
    c.gtk_widget_add_controller(g, scroll);

    if (w.on_drop != null) {
        const copy: c_uint = 1;
        const target = c.gtk_drop_target_new(c.type_string, copy);
        connect(target, "drop", @ptrCast(&onDrop), w);
        c.gtk_widget_add_controller(g, target);
    }
    if (w.drag_text.len > 0) {
        const source = c.gtk_drag_source_new();
        const content = c.gdk_content_provider_new_typed(c.type_string, w.drag_text.ptr);
        defer c.g_object_unref(content);
        c.gtk_drag_source_set_content(source, content);
        c.gtk_widget_add_controller(g, source);
    }
    if (w.on_gesture != null) {
        const tap = c.gtk_gesture_click_new();
        connect(tap, "released", @ptrCast(&onTap), w);
        c.gtk_widget_add_controller(g, tap);
        const swipe = c.gtk_gesture_swipe_new();
        connect(swipe, "swipe", @ptrCast(&onSwipe), w);
        c.gtk_widget_add_controller(g, swipe);
        const zoom = c.gtk_gesture_zoom_new();
        connect(zoom, "scale-changed", @ptrCast(&onPinch), w);
        c.gtk_widget_add_controller(g, zoom);
    }
}

fn onWheel(_: *c.Controller, dx: f64, dy: f64, data: ?*anyopaque) callconv(.c) c.gboolean {
    const w = cast(widget.Label, data);
    if (w.on_wheel == null) return c.no;
    // GTK counts down as positive; the slider convention is up.
    w.wheel(.{ .delta_x = @intFromFloat(dx), .delta_y = @intFromFloat(-dy) });
    return c.yes;
}

fn onDrop(_: *c.Controller, value: *const c.Value, _: f64, _: f64, data: ?*anyopaque) callconv(.c) c.gboolean {
    const text = c.g_value_get_string(value) orelse return c.no;
    cast(widget.Label, data).drop(std.mem.span(text));
    return c.yes;
}

fn onTap(_: *c.Controller, _: c_int, _: f64, _: f64, data: ?*anyopaque) callconv(.c) void {
    cast(widget.Label, data).gesture(.{ .kind = .tap });
}

fn onSwipe(_: *c.Controller, vx: f64, vy: f64, data: ?*anyopaque) callconv(.c) void {
    // Every release ends in a swipe; a slow one is a tap or a drag.
    if (@max(@abs(vx), @abs(vy)) < 200) return;
    const limit = 1_000_000;
    cast(widget.Label, data).gesture(.{
        .kind = .swipe,
        .delta_x = @intFromFloat(std.math.clamp(vx, -limit, limit)),
        .delta_y = @intFromFloat(std.math.clamp(vy, -limit, limit)),
    });
}

fn onPinch(_: *c.Controller, scale: f64, data: ?*anyopaque) callconv(.c) void {
    cast(widget.Label, data).gesture(.{ .kind = .pinch, .scale = scale });
}

// --- Window ---------------------------------------------------------------

pub fn attachWindow(win: *Window, g: *c.Widget) void {
    // Bubble: a widget that uses the key gets it first.
    const key = c.gtk_event_controller_key_new();
    connect(key, "key-pressed", @ptrCast(&onWindowKey), win);
    c.gtk_widget_add_controller(g, key);
    // Capture: GTK moves focus on Tab before the bubble phase.
    const tab = c.gtk_event_controller_key_new();
    c.gtk_event_controller_set_propagation_phase(tab, c.capture);
    connect(tab, "key-pressed", @ptrCast(&onWindowTab), win);
    c.gtk_widget_add_controller(g, tab);
}

fn onWindowKey(_: *c.Controller, keyval: c_uint, _: c_uint, state: c_uint, data: ?*anyopaque) callconv(.c) c.gboolean {
    const win = cast(Window, data);
    var buf: [4]u8 = undefined;
    const key = keyEvent(keyval, state, true, &buf);
    if (win.triggerShortcut(key)) return c.yes;
    if (key.code == event.key_escape) return c.boolean(win.activateCancel());
    return c.no;
}

fn onWindowTab(_: *c.Controller, keyval: c_uint, _: c_uint, state: c_uint, data: ?*anyopaque) callconv(.c) c.gboolean {
    const win = cast(Window, data);
    const modifiers: c_uint = 1 | 4 | 8;
    // GTK's own order is tree order, which is already the default.
    if (win.tab_order.len == 0 or keyval != event.key_tab or state & modifiers != 0) return c.no;
    win.tab();
    return c.yes;
}
