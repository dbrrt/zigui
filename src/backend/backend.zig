//! Comptime backend selection. Every backend module must expose:
//!
//!   pub const name: []const u8
//!   pub const Context = struct {
//!       pub fn init(gpa: std.mem.Allocator, app_id: [:0]const u8) !Context
//!       pub fn deinit(self: *Context) void
//!       pub fn run(self: *Context, windows: []const *Window) !void
//!       pub fn quit(self: *Context) void
//!   };
//!
//! Plus property updates, called on realized widgets only (`native != null`).
//! The widget's own field is already updated when these are invoked, so a
//! backend that needs no native call can leave them empty:
//!
//!   pub fn setLabelText(label: *widget.Label, text: [:0]const u8) void
//!   pub fn setInputText(input: *widget.TextInput, text: [:0]const u8) void
//!   pub fn setCheckboxChecked(box: *widget.Checkbox, checked: bool) void
//!   pub fn setDropdownSelected(menu: *widget.Dropdown, index: usize) void
//!   pub fn setSliderValue(scale: *widget.Slider, value: f64) void
//!
//! In the other direction, a backend translates native signals into
//! `widget.notifyX` calls (`notifyChanged`, `notifyToggled`, ...), which
//! record the new state and fire the user's callback.
//!
//! The backend is chosen at build time via `-Dbackend=...` (see build.zig).

const build_options = @import("build_options");

pub const kind = build_options.backend;

pub const Impl = switch (kind) {
    .headless => @import("headless.zig"),
    .gtk4 => @import("gtk4.zig"),
    .win32 => @import("win32.zig"),
    .cocoa => @import("cocoa.zig"),
    .auto => @compileError("backend 'auto' must be resolved in build.zig"),
};
