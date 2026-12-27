//! Cocoa backend stub. TODO: implement via the Objective-C runtime
//! (objc_msgSend against NSApplication/NSWindow/NSButton).

const std = @import("std");
const Window = @import("../window.zig").Window;
const widget = @import("../widget.zig");

pub const name = "cocoa";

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
    _ = win;
}
pub fn appendBoxChild(box: *widget.Box, child: widget.Widget) void {
    _ = box;
    _ = child;
}
pub fn removeBoxChild(box: *widget.Box, child: widget.Widget) void {
    _ = box;
    _ = child;
}
pub fn appendFormRow(form: *widget.Form, row: widget.Form.Row) void {
    _ = form;
    _ = row;
}
pub fn removeFormRow(form: *widget.Form, index: usize) void {
    _ = form;
    _ = index;
}

pub const Context = struct {
    pub fn init(gpa: std.mem.Allocator, app_id: [:0]const u8) !Context {
        _ = gpa;
        _ = app_id;
        return error.BackendNotImplemented;
    }

    pub fn deinit(self: *Context) void {
        _ = self;
    }

    pub fn run(self: *Context, windows: []const *Window) !void {
        _ = self;
        _ = windows;
        return error.BackendNotImplemented;
    }

    pub fn quit(self: *Context) void {
        _ = self;
    }
};
