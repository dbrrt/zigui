//! Headless backend: no OS dependency. It realizes the widget tree into
//! plain bookkeeping so the public API can be exercised in tests and on CI.
//! Events are driven manually (e.g. `Button.click()`), so `run` returns
//! immediately instead of blocking on an OS event loop.

const std = @import("std");
const Window = @import("../window.zig").Window;
const widget = @import("../widget.zig");
const extra = @import("../extra.zig");
const model = @import("../model.zig");
const kind = @import("../kind.zig");
const App = @import("../app.zig").App;

pub const name = "headless";

pub fn setLabelText(label: *widget.Label, text: [:0]const u8) void {
    _ = label;
    _ = text;
}
pub fn setInputText(input: *widget.TextInput, text: [:0]const u8) void {
    _ = input;
    _ = text;
}
pub fn setTextAreaText(area: *widget.TextArea, text: [:0]const u8) void {
    _ = area;
    _ = text;
}
pub fn setCheckboxChecked(box: *widget.Checkbox, checked: bool) void {
    _ = box;
    _ = checked;
}
pub fn setRadioSelected(group: *widget.RadioGroup, index: usize) void {
    _ = group;
    _ = index;
}
pub fn setDropdownSelected(menu: *widget.Dropdown, index: usize) void {
    _ = menu;
    _ = index;
}
pub fn setSliderValue(scale: *widget.Slider, value: f64) void {
    _ = scale;
    _ = value;
}
pub fn setDate(picker: *widget.DatePicker, year: u16, month: u8, day: u8) void {
    _ = picker;
    _ = year;
    _ = month;
    _ = day;
}
pub fn setTime(picker: *widget.TimePicker, hour: u8, minute: u8, second: u8) void {
    _ = picker;
    _ = hour;
    _ = minute;
    _ = second;
}
pub fn setDateTime(picker: *widget.DateTimePicker, year: u16, month: u8, day: u8, hour: u8, minute: u8, second: u8) void {
    _ = picker;
    _ = year;
    _ = month;
    _ = day;
    _ = hour;
    _ = minute;
    _ = second;
}
pub fn setSensitive(native: *anyopaque, enabled: bool) void {
    _ = native;
    _ = enabled;
}
pub fn setValid(native: *anyopaque, valid: bool) void {
    _ = native;
    _ = valid;
}
pub fn setTooltip(native: *anyopaque, tooltip: [:0]const u8) void {
    _ = native;
    _ = tooltip;
}
pub fn grabFocus(native: *anyopaque) void {
    _ = native;
}
pub fn hideWindow(win: *Window) void {
    win.native = null;
}
pub fn appendBoxChild(box: *widget.Box, child: widget.Widget) void {
    const ctx: *Context = @ptrCast(@alignCast(box.native.?));
    ctx.realize(child);
}
pub fn removeBoxChild(box: *widget.Box, child: widget.Widget) void {
    _ = box;
    clearNative(child);
}
pub fn appendFormRow(form: *widget.Form, row: widget.Form.Row) void {
    const ctx: *Context = @ptrCast(@alignCast(form.native.?));
    if (!row.span) ctx.realized_widgets += 1;
    ctx.realize(row.field);
}
pub fn removeFormRow(form: *widget.Form, index: usize) void {
    if (index >= form.rows.len) return;
    clearNative(form.rows[index].field);
}
pub fn pushWidget(node: widget.Widget) void {
    _ = node;
}
pub fn showDialog(dialog: *extra.Dialog) void {
    dialog.native = dialog;
}
pub fn hideDialog(dialog: *extra.Dialog) void {
    dialog.native = null;
}
pub fn setWindowTitle(win: *Window, title: [:0]const u8) void {
    _ = win;
    _ = title;
}
pub fn setWindowIcon(win: *Window, icon: [:0]const u8) void {
    _ = win;
    _ = icon;
}
pub fn presentWindow(win: *Window) void {
    _ = win;
}
pub fn setWindowContent(win: *Window, _: ?widget.Widget) void {
    _ = win;
}
pub fn showSplash(splash: *extra.SplashScreen) void {
    _ = splash;
}
pub fn hideSplash(splash: *extra.SplashScreen) void {
    _ = splash;
}
pub fn showTray(tray: *extra.SystemTrayIcon) void {
    _ = tray;
}
pub fn hideTray(tray: *extra.SystemTrayIcon) void {
    _ = tray;
}
pub fn setClipboard(app: *App, text: []const u8) void {
    _ = app;
    _ = text;
}
pub fn getClipboard(app: *App) ?[]const u8 {
    _ = app;
    return null;
}
pub fn inputInt(app: *App, prompt: []const u8) ?i32 {
    _ = app;
    _ = prompt;
    return null;
}
pub fn inputItem(app: *App, items: []const [:0]const u8) ?usize {
    _ = app;
    _ = items;
    return null;
}
pub fn colorDialog(app: *App) ?model.Color {
    _ = app;
    return null;
}
pub fn fontDialog(app: *App) ?model.FontChoice {
    _ = app;
    return null;
}
pub fn printDialog(app: *App) ?[:0]const u8 {
    _ = app;
    return null;
}
pub fn pageSetupDialog(app: *App) ?[:0]const u8 {
    _ = app;
    return null;
}
pub fn setPalette(app: *App, palette: model.Palette) void {
    _ = app;
    _ = palette;
}
pub fn messageBox(app: *App, kind_tag: kind.MessageKind, text: []const u8) kind.DialogButton {
    _ = app;
    _ = kind_tag;
    _ = text;
    return .cancel;
}
pub fn inputText(app: *App, prompt: []const u8) ?[]const u8 {
    _ = app;
    _ = prompt;
    return null;
}
pub fn fileDialog(app: *App, mode: kind.FileDialogMode) ?[:0]const u8 {
    _ = app;
    _ = mode;
    return null;
}

fn clearNative(node: widget.Widget) void {
    switch (node) {
        inline else => |w| {
            if (@hasField(@TypeOf(w.*), "native")) w.native = null;
        },
    }
    const Ctx = struct {
        fn visit(_: void, child: widget.Widget) void {
            clearNative(child);
        }
    };
    widget.forEachChild(node, {}, Ctx.visit);
}

pub const Context = struct {
    gpa: std.mem.Allocator,
    realized_widgets: u32 = 0,
    presented_windows: u32 = 0,
    running: bool = false,

    pub fn init(gpa: std.mem.Allocator, app_id: [:0]const u8) !Context {
        _ = app_id;
        return .{ .gpa = gpa };
    }

    pub fn deinit(self: *Context) void {
        _ = self;
    }

    pub fn run(self: *Context, windows: []const *Window) !void {
        self.running = true;
        for (windows) |win| {
            if (!win.visible) continue;
            if (win.content) |root| self.realize(root);
            win.native = self;
            win.scale = 1;
            self.presented_windows += 1;
        }
        self.running = false;
    }

    pub fn quit(self: *Context) void {
        self.running = false;
    }

    fn realize(self: *Context, node: widget.Widget) void {
        self.realized_widgets += 1;
        switch (node) {
            .radio_group => |g| {
                g.native = self;
                for (g.option_natives) |*slot| slot.* = self;
                self.realized_widgets += @intCast(g.items.len);
            },
            .form => |f| {
                f.native = self;
                for (f.rows) |row| {
                    if (!row.span) self.realized_widgets += 1;
                    self.realize(row.field);
                }
                return;
            },
            inline else => |w| {
                if (@hasField(@TypeOf(w.*), "native")) w.native = self;
            },
        }
        const Ctx = struct {
            ctx: *Context,
            fn visit(c: *Context, child: widget.Widget) void {
                c.realize(child);
            }
        };
        widget.forEachChild(node, self, Ctx.visit);
    }
};
