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
