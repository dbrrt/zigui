const std = @import("std");
const App = @import("app.zig").App;
const widget = @import("widget.zig");
const geometry = @import("geometry.zig");

pub const Window = struct {
    app: *App,
    options: Options,
    content: ?widget.Widget = null,
    /// Backend-owned handle, set when the window is realized.
    native: ?*anyopaque = null,
    visible: bool = false,

    pub const Options = struct {
        title: [:0]const u8 = "zigui",
        size: geometry.Size = .{ .width = 640, .height = 480 },
    };

    /// Default capacity of a `TextInput` buffer, in bytes (including the
    /// NUL terminator). Override per widget with `TextInput.Options.capacity`.
    pub const default_input_capacity = 256;

    pub fn setContent(self: *Window, root: widget.Widget) void {
        self.content = root;
    }

    /// Marks the window to be presented when the app's event loop starts.
    pub fn show(self: *Window) void {
        self.visible = true;
    }

    // Widget factories. Widgets are arena-allocated and owned by the App.

    pub fn label(self: *Window, opts: widget.Label) !*widget.Label {
        return self.create(widget.Label, opts);
    }

    pub fn button(self: *Window, opts: widget.Button) !*widget.Button {
        return self.create(widget.Button, opts);
    }

    pub fn checkbox(self: *Window, opts: widget.Checkbox) !*widget.Checkbox {
        return self.create(widget.Checkbox, opts);
    }

    pub fn slider(self: *Window, opts: widget.Slider) !*widget.Slider {
        var copy = opts;
        copy.value = std.math.clamp(opts.value, opts.min, opts.max);
        return self.create(widget.Slider, copy);
    }

    /// Seeds the input with `opts.value`, allocating backing storage of
    /// `default_input_capacity` unless the caller supplied its own `buffer`.
    pub fn textInput(self: *Window, opts: widget.TextInput) !*widget.TextInput {
        var copy = opts;
        if (opts.buffer.len == 0) {
            copy.buffer = try self.app.arena().alloc(u8, default_input_capacity);
        }
        copy.value = "";

        const input = try self.create(widget.TextInput, copy);
        if (opts.value.len > 0) input.setText(opts.value);
        return input;
    }

    /// Copies `opts.items` into the arena and builds the NULL-terminated
    /// mirror that C toolkits expect.
    pub fn dropdown(self: *Window, opts: widget.Dropdown) !*widget.Dropdown {
        const arena = self.app.arena();
        var copy = opts;
        copy.items = try arena.dupe([:0]const u8, opts.items);

        const items_c = try arena.allocSentinel(?[*:0]const u8, copy.items.len, null);
        for (copy.items, 0..) |item, i| items_c[i] = item.ptr;
        copy.items_c = items_c;

        if (copy.selected >= copy.items.len) copy.selected = 0;
        return self.create(widget.Dropdown, copy);
    }

    pub fn box(self: *Window, opts: widget.Box) !*widget.Box {
        var copy = opts;
        copy.children = try self.app.arena().dupe(widget.Widget, opts.children);
        return self.create(widget.Box, copy);
    }

    pub fn form(self: *Window, opts: widget.Form) !*widget.Form {
        var copy = opts;
        copy.rows = try self.app.arena().dupe(widget.Form.Row, opts.rows);
        return self.create(widget.Form, copy);
    }

    fn create(self: *Window, comptime T: type, value: T) !*T {
        const ptr = try self.app.arena().create(T);
        ptr.* = value;
        return ptr;
    }
};
