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
