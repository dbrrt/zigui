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

pub fn setCheckboxChecked(box: *widget.Checkbox, checked: bool) void {
    _ = box;
    _ = checked;
}

pub fn setDropdownSelected(menu: *widget.Dropdown, index: usize) void {
    _ = menu;
    _ = index;
}

pub fn setSliderValue(scale: *widget.Slider, value: f64) void {
    _ = scale;
    _ = value;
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
