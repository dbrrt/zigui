//! Headless backend: no OS dependency. It realizes the widget tree into
//! plain bookkeeping so the public API can be exercised in tests and on CI.
//! Events are driven manually (e.g. `Button.click()`), so `run` returns
//! immediately instead of blocking on an OS event loop.

const std = @import("std");
const Window = @import("../window.zig").Window;
const widget = @import("../widget.zig");

pub const name = "headless";

// There is no native peer to push to: the widget's own field is the source of
// truth and the caller has already updated it. These exist to satisfy the
// backend contract.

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
        // No OS loop to pump; hand control straight back to the caller.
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
            .checkbox => |c| c.native = self,
            .dropdown => |d| d.native = self,
            .slider => |s| s.native = self,
            .box => |bx| {
                bx.native = self;
                for (bx.children) |child| self.realize(child);
            },
            .form => |f| {
                f.native = self;
                for (f.rows) |row| self.realize(row.field);
            },
        }
    }
};
