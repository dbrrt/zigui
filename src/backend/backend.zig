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
//!   pub fn setTextAreaText(area: *widget.TextArea, text: [:0]const u8) void
//!   pub fn setCheckboxChecked(box: *widget.Checkbox, checked: bool) void
//!   pub fn setRadioSelected(group: *widget.RadioGroup, index: usize) void
//!   pub fn setDropdownSelected(menu: *widget.Dropdown, index: usize) void
//!   pub fn setSliderValue(scale: *widget.Slider, value: f64) void
//!   pub fn setDate(picker: *widget.DatePicker, year: u16, month: u8, day: u8) void
//!   pub fn setTime(picker: *widget.TimePicker, hour: u8, minute: u8, second: u8) void
//!   pub fn setDateTime(...) void
//!   pub fn setSensitive(native: *anyopaque, enabled: bool) void
//!   pub fn setValid(native: *anyopaque, valid: bool) void
//!   pub fn setTooltip(native: *anyopaque, tooltip: [:0]const u8) void
//!   pub fn grabFocus(native: *anyopaque) void
//!   pub fn hideWindow(win: *Window) void
//!   pub fn appendBoxChild(box: *widget.Box, child: widget.Widget) void
//!   pub fn removeBoxChild(box: *widget.Box, child: widget.Widget) void
//!   pub fn appendFormRow(form: *widget.Form, row: widget.Form.Row) void
//!   pub fn removeFormRow(form: *widget.Form, index: usize) void
//!   pub fn pushWidget(node: widget.Widget) void
//!   pub fn showDialog(dialog: *extra.Dialog) void
//!   pub fn hideDialog(dialog: *extra.Dialog) void
//!   pub fn setWindowTitle(win: *Window, title: [:0]const u8) void
//!   pub fn setWindowIcon(win: *Window, icon: [:0]const u8) void
//!   pub fn presentWindow(win: *Window) void
//!   pub fn setWindowContent(win: *Window, previous: ?Widget) void
//!   pub fn showSplash(splash: *extra.SplashScreen) void
//!   pub fn hideSplash(splash: *extra.SplashScreen) void
//!   pub fn showTray(tray: *extra.SystemTrayIcon) void
//!   pub fn hideTray(tray: *extra.SystemTrayIcon) void
//!   pub fn setClipboard(app: *App, text: []const u8) void
//!   pub fn getClipboard(app: *App) ?[]const u8
//!   pub fn setPalette(app: *App, palette: model.Palette) void
//!
//! `pushWidget` redraws any widget without a dedicated setter from its fields.
//!
//! Dialogs block until the user answers. Null (or `.cancel`) means the user
//! cancelled or the backend cannot show that dialog; a backend never invents
//! an answer:
//!
//!   pub fn messageBox(app: *App, kind: kind.MessageKind, text: []const u8) kind.DialogButton
//!   pub fn inputText(app: *App, prompt: []const u8) ?[]const u8
//!   pub fn inputInt(app: *App, prompt: []const u8) ?i32
//!   pub fn inputItem(app: *App, items: []const [:0]const u8) ?usize
//!   pub fn fileDialog(app: *App, mode: kind.FileDialogMode) ?[:0]const u8
//!   pub fn colorDialog(app: *App) ?model.Color
//!   pub fn fontDialog(app: *App) ?model.FontChoice
//!   pub fn printDialog(app: *App) ?[:0]const u8
//!   pub fn pageSetupDialog(app: *App) ?[:0]const u8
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
