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
