//! Headless backend: no OS dependency. It realizes the widget tree into
//! plain bookkeeping so the public API can be exercised in tests and on CI.
//! Events are driven manually (e.g. `Button.click()`), so `run` returns
//! immediately instead of blocking on an OS event loop.

const std = @import("std");
const Window = @import("../window.zig").Window;
const widget = @import("../widget.zig");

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

pub fn setDateTime(
    picker: *widget.DateTimePicker,
    year: u16,
    month: u8,
    day: u8,
    hour: u8,
    minute: u8,
    second: u8,
) void {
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
    ctx.realized_widgets += 1; // caption
    ctx.realize(row.field);
}

pub fn removeFormRow(form: *widget.Form, index: usize) void {
    if (index >= form.rows.len) return;
    clearNative(form.rows[index].field);
}

fn clearNative(node: widget.Widget) void {
    switch (node) {
        .box => |b| {
            b.native = null;
            for (b.children) |child| clearNative(child);
        },
        .form => |f| {
            f.native = null;
            for (f.rows) |row| clearNative(row.field);
        },
        inline else => |w| w.native = null,
    }
}

pub const Context = struct {
    gpa: std.mem.Allocator,
    /// Number of widgets realized across all `run` calls; exposed for tests.
    realized_widgets: u32 = 0,
    /// Number of windows presented across all `run` calls; exposed for tests.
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
            .label => |l| l.native = self,
            .button => |b| b.native = self,
            .text_input => |t| t.native = self,
            .text_area => |t| t.native = self,
            .checkbox => |c| c.native = self,
            .radio_group => |g| {
                g.native = self;
                for (g.option_natives) |*slot| slot.* = self;
                self.realized_widgets += @intCast(g.items.len);
            },
            .dropdown => |d| d.native = self,
            .slider => |s| s.native = self,
            .date_picker => |p| p.native = self,
            .time_picker => |p| p.native = self,
            .date_time_picker => |p| p.native = self,
            .box => |bx| {
                bx.native = self;
                for (bx.children) |child| self.realize(child);
            },
            .form => |f| {
                f.native = self;
                for (f.rows) |row| {
                    self.realized_widgets += 1; // caption label
                    self.realize(row.field);
                }
            },
        }
    }
};
