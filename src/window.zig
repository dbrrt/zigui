const std = @import("std");
const App = @import("app.zig").App;
const widget = @import("widget.zig");
const geometry = @import("geometry.zig");
const event = @import("event.zig");
const backend = @import("backend/backend.zig");

pub const Window = struct {
    app: *App,
    options: Options,
    content: ?widget.Widget = null,
    /// Backend-owned handle, set when the window is realized.
    native: ?*anyopaque = null,
    visible: bool = false,
    on_close: ?CloseHandler = null,
    tab_order: []const widget.Widget = &.{},
    focused: ?widget.Widget = null,
    focus_host: widget.FocusHost = undefined,
    focus_host_ready: bool = false,

    pub const CloseHandler = *const fn (win: *Window) bool;

    pub const Options = struct {
        title: [:0]const u8 = "zigui",
        size: geometry.Size = .{ .width = 640, .height = 480 },
    };

    /// Default capacity of a `TextInput` buffer, in bytes (including the
    /// NUL terminator). Override per widget with a caller-supplied `buffer`.
    pub const default_input_capacity = 256;
    pub const default_textarea_capacity = 4096;

    pub fn setContent(self: *Window, root: widget.Widget) void {
        self.ensureHost();
        widget.setHost(root, &self.focus_host);
        self.content = root;
    }

    /// Marks the window to be presented when the app's event loop starts.
    pub fn show(self: *Window) void {
        self.visible = true;
    }

    pub fn setTabOrder(self: *Window, order: []const widget.Widget) !void {
        self.tab_order = try self.app.arena().dupe(widget.Widget, order);
    }

    pub fn focus(self: *Window, node: widget.Widget) void {
        if (!widget.enabledOf(node)) return;
        self.clearFocus();
        widget.applyFocus(node);
        self.focused = node;
    }

    pub fn clearFocus(self: *Window) void {
        if (self.content) |root| widget.clearFocus(root);
        self.focused = null;
    }

    /// Moves focus to the next enabled widget in tab order, wrapping at the end.
    pub fn tab(self: *Window) void {
        var list: std.ArrayList(widget.Widget) = .empty;
        defer list.deinit(self.app.gpa);
        self.fillTabList(&list) catch return;
        if (list.items.len == 0) return;

        var start: usize = 0;
        if (self.focused) |current| {
            for (list.items, 0..) |item, i| {
                if (sameWidget(item, current)) {
                    start = i + 1;
                    break;
                }
            }
        }
        var i: usize = 0;
        while (i < list.items.len) : (i += 1) {
            const node = list.items[(start + i) % list.items.len];
            if (widget.enabledOf(node)) {
                self.focus(node);
                return;
            }
        }
    }

    pub fn sendKey(self: *Window, key: event.Key) void {
        if (key.pressed and key.code == event.key_tab) {
            self.tab();
            return;
        }
        if (self.focused) |node| widget.deliverKey(node, key);
    }

    /// Asks to close the window. Returns true when the window closed.
    pub fn requestClose(self: *Window) bool {
        if (self.on_close) |handler| {
            if (!handler(self)) return false;
        }
        self.visible = false;
        if (self.native != null) backend.Impl.hideWindow(self);
        var any_visible = false;
        for (self.app.windows.items) |win| {
            if (win.visible) any_visible = true;
        }
        if (!any_visible) self.app.quit();
        return true;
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
        return self.makeText(widget.TextInput, opts, default_input_capacity);
    }

    pub fn textArea(self: *Window, opts: widget.TextArea) !*widget.TextArea {
        return self.makeText(widget.TextArea, opts, default_textarea_capacity);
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

    pub fn radioGroup(self: *Window, opts: widget.RadioGroup) !*widget.RadioGroup {
        const arena = self.app.arena();
        var copy = opts;
        copy.items = try arena.dupe([:0]const u8, opts.items);
        copy.option_natives = try arena.alloc(?*anyopaque, copy.items.len);
        @memset(copy.option_natives, null);
        if (copy.items.len == 0) {
            copy.selected = null;
        } else if (copy.selected) |index| {
            if (index >= copy.items.len) copy.selected = 0;
        } else {
            copy.selected = 0;
        }
        return self.create(widget.RadioGroup, copy);
    }

    pub fn datePicker(self: *Window, opts: widget.DatePicker) !*widget.DatePicker {
        var copy = opts;
        if (!widget.validDate(copy.year, copy.month, copy.day)) {
            copy.year = 1970;
            copy.month = 1;
            copy.day = 1;
        }
        return self.create(widget.DatePicker, copy);
    }

    pub fn timePicker(self: *Window, opts: widget.TimePicker) !*widget.TimePicker {
        var copy = opts;
        if (!widget.validTime(copy.hour, copy.minute, copy.second)) {
            copy.hour = 0;
            copy.minute = 0;
            copy.second = 0;
        }
        return self.create(widget.TimePicker, copy);
    }

    pub fn dateTimePicker(self: *Window, opts: widget.DateTimePicker) !*widget.DateTimePicker {
        var copy = opts;
        if (!widget.validDate(copy.year, copy.month, copy.day)) {
            copy.year = 1970;
            copy.month = 1;
            copy.day = 1;
        }
        if (!widget.validTime(copy.hour, copy.minute, copy.second)) {
            copy.hour = 0;
            copy.minute = 0;
            copy.second = 0;
        }
        return self.create(widget.DateTimePicker, copy);
    }

    pub fn box(self: *Window, opts: widget.Box) !*widget.Box {
        var copy = opts;
        copy.arena = self.app.arena();
        copy.children = try self.app.arena().dupe(widget.Widget, opts.children);
        const created = try self.create(widget.Box, copy);
        self.ensureHost();
        for (created.children) |child| widget.setHost(child, &self.focus_host);
        return created;
    }

    pub fn form(self: *Window, opts: widget.Form) !*widget.Form {
        var copy = opts;
        copy.arena = self.app.arena();
        copy.rows = try self.app.arena().dupe(widget.Form.Row, opts.rows);
        const created = try self.create(widget.Form, copy);
        self.ensureHost();
        for (created.rows) |row| widget.setHost(row.field, &self.focus_host);
        return created;
    }

    fn makeText(
        self: *Window,
        comptime T: type,
        opts: T,
        default_capacity: usize,
    ) !*T {
        var copy = opts;
        if (opts.buffer.len == 0) {
            copy.buffer = try self.app.arena().alloc(u8, default_capacity);
        }
        copy.value = "";
        const input = try self.create(T, copy);
        if (opts.value.len > 0) input.setText(opts.value);
        return input;
    }

    fn create(self: *Window, comptime T: type, value: T) !*T {
        const ptr = try self.app.arena().create(T);
        ptr.* = value;
        if (@hasField(T, "host")) {
            self.ensureHost();
            ptr.host = &self.focus_host;
        }
        return ptr;
    }

    fn ensureHost(self: *Window) void {
        if (self.focus_host_ready) return;
        self.focus_host = .{
            .ctx = self,
            .clear = clearFocusHost,
            .set = setFocusHost,
        };
        self.focus_host_ready = true;
    }

    fn fillTabList(self: *Window, list: *std.ArrayList(widget.Widget)) !void {
        if (self.tab_order.len > 0) {
            for (self.tab_order) |node| try list.append(self.app.gpa, node);
            return;
        }
        if (self.content) |root| try widget.collectFocusable(root, list, self.app.gpa);
    }
};

fn clearFocusHost(ctx: *anyopaque) void {
    const win: *Window = @ptrCast(@alignCast(ctx));
    win.clearFocus();
}

fn setFocusHost(ctx: *anyopaque, node: widget.Widget) void {
    const win: *Window = @ptrCast(@alignCast(ctx));
    win.focus(node);
}

fn sameWidget(a: widget.Widget, b: widget.Widget) bool {
    return switch (a) {
        inline else => |aw| switch (b) {
            inline else => |bw| @TypeOf(aw) == @TypeOf(bw) and aw == bw,
        },
    };
}
