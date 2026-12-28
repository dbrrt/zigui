const std = @import("std");

/// Callback invoked when a button is activated. `ctx` is the user pointer
/// stored on the widget.
pub const ClickHandler = *const fn (ctx: ?*anyopaque) void;

/// Callback invoked when the text of an input changes.
pub const TextHandler = *const fn (ctx: ?*anyopaque, text: []const u8) void;

/// Callback invoked when a checkbox is toggled.
pub const ToggleHandler = *const fn (ctx: ?*anyopaque, checked: bool) void;

/// Callback invoked when a dropdown selection changes.
pub const SelectHandler = *const fn (ctx: ?*anyopaque, index: usize) void;

/// Callback invoked when a numeric control's value changes.
pub const ValueHandler = *const fn (ctx: ?*anyopaque, value: f64) void;

/// Callback invoked when a date picker's date changes.
pub const DateHandler = *const fn (ctx: ?*anyopaque, year: u16, month: u8, day: u8) void;

/// Callback invoked when a time picker's time changes.
pub const TimeHandler = *const fn (ctx: ?*anyopaque, hour: u8, minute: u8, second: u8) void;

/// Callback invoked when a date-time picker's value changes.
pub const DateTimeHandler = *const fn (
    ctx: ?*anyopaque,
    year: u16,
    month: u8,
    day: u8,
    hour: u8,
    minute: u8,
    second: u8,
) void;

/// Callback invoked when a widget gains or loses keyboard focus.
pub const FocusHandler = *const fn (ctx: ?*anyopaque, focused: bool) void;

/// Callback invoked when a focused widget receives a key press or release.
pub const KeyHandler = *const fn (ctx: ?*anyopaque, key: Key) void;

/// Callback invoked when a widget receives a pointer event.
pub const PointerHandler = *const fn (ctx: ?*anyopaque, pointer: Pointer) void;

/// Callback invoked when an integer control's value changes.
pub const IntHandler = *const fn (ctx: ?*anyopaque, value: i32) void;

/// Callback invoked when a range control's two handles change.
pub const RangeHandler = *const fn (ctx: ?*anyopaque, first: f64, second: f64) void;

/// Callback invoked when a delay button completes its hold.
pub const ActivateHandler = *const fn (ctx: ?*anyopaque) void;

/// Callback invoked when a text browser link is activated.
pub const LinkHandler = *const fn (ctx: ?*anyopaque, href: []const u8) void;

/// Callback invoked when a widget receives wheel motion.
pub const WheelHandler = *const fn (ctx: ?*anyopaque, wheel: Wheel) void;

/// Callback invoked when a widget accepts a text drop.
pub const DropHandler = *const fn (ctx: ?*anyopaque, text: []const u8) void;

/// Callback invoked when a widget receives a gesture.
pub const GestureHandler = *const fn (ctx: ?*anyopaque, gesture: Gesture) void;

/// Callback invoked when a table cell is committed.
pub const CellHandler = *const fn (ctx: ?*anyopaque, row: usize, column: usize, text: []const u8) void;

/// Callback invoked when a tree node is selected. `path` is the child-index
/// walk from the root.
pub const NodeHandler = *const fn (ctx: ?*anyopaque, path: []const usize) void;

pub const Wheel = struct {
    delta_x: i32 = 0,
    delta_y: i32 = 0,
    x: i32 = 0,
    y: i32 = 0,
};

pub const GestureKind = enum { tap, swipe, pinch };

pub const Gesture = struct {
    kind: GestureKind,
    delta_x: i32 = 0,
    delta_y: i32 = 0,
    scale: f64 = 1,
};

pub const Key = struct {
    code: u32,
    text: []const u8 = "",
    pressed: bool,
    shift: bool = false,
    ctrl: bool = false,
    alt: bool = false,
};

pub const PointerKind = enum { press, release, move };

pub const Pointer = struct {
    kind: PointerKind,
    button: u8 = 0,
    x: i32,
    y: i32,
};

/// Common key codes used by tests and backends. Printable keys also fill
/// `Key.text`.
pub const key_tab: u32 = 0xff09;
pub const key_escape: u32 = 0xff1b;
pub const key_return: u32 = 0xff0d;
pub const key_space: u32 = 0x20;
pub const key_backspace: u32 = 0xff08;

/// Writes a key press as a chord such as `"Ctrl+Shift+S"`, the format used by
/// `Action.shortcut` and `KeySequenceEdit.sequence`. Returns null for a key
/// that cannot end a chord, such as Shift on its own.
pub fn formatChord(key: Key, buf: []u8) ?[]const u8 {
    var name_buf: [4]u8 = undefined;
    const key_name: []const u8 = switch (key.code) {
        0x20 => "Space",
        0x21...0x7e => blk: {
            name_buf[0] = std.ascii.toUpper(@intCast(key.code));
            break :blk name_buf[0..1];
        },
        key_backspace => "Backspace",
        key_tab => "Tab",
        key_return => "Return",
        key_escape => "Esc",
        0xff50 => "Home",
        0xff51 => "Left",
        0xff52 => "Up",
        0xff53 => "Right",
        0xff54 => "Down",
        0xff55 => "PageUp",
        0xff56 => "PageDown",
        0xff57 => "End",
        0xff63 => "Insert",
        0xffff => "Delete",
        0xffbe...0xffc9 => std.fmt.bufPrint(&name_buf, "F{d}", .{key.code - 0xffbd}) catch return null,
        else => return null,
    };
    return std.fmt.bufPrint(buf, "{s}{s}{s}{s}", .{
        if (key.ctrl) "Ctrl+" else "",
        if (key.alt) "Alt+" else "",
        if (key.shift) "Shift+" else "",
        key_name,
    }) catch null;
}

/// True when `key` is the chord written in `sequence`, ignoring letter case.
pub fn matchesChord(key: Key, sequence: []const u8) bool {
    if (sequence.len == 0) return false;
    var buf: [48]u8 = undefined;
    const chord = formatChord(key, &buf) orelse return false;
    return std.ascii.eqlIgnoreCase(chord, sequence);
}
