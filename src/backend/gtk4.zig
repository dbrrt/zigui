//! GTK4 backend (Linux). Compiled only with `-Dbackend=gtk4`; requires the
//! GTK4 shared libraries at link time. GTK functions are declared as externs
//! directly instead of importing the C headers, so only the libraries are
//! needed, not the development headers.

const std = @import("std");
const Window = @import("../window.zig").Window;
const widget = @import("../widget.zig");

pub const name = "gtk4";

const GtkApplication = opaque {};
const GtkWidget = opaque {};

const gboolean = c_int;
const gtk_true: gboolean = 1;
const gtk_false: gboolean = 0;

const gtk_orientation_horizontal: c_int = 0;
const gtk_orientation_vertical: c_int = 1;

/// GTK_INVALID_LIST_POSITION: reported by a GtkDropDown with no selection.
const invalid_list_position: c_uint = std.math.maxInt(c_uint);

/// G_APPLICATION_NON_UNIQUE. Without it GApplication registers the app id on
/// the session bus and a second launch does not start its own UI: it asks the
/// already-running instance to activate and then exits. For a UI toolkit,
/// one process owning one set of windows is the predictable behaviour.
const g_application_non_unique: c_uint = 1 << 5;

/// Padding between the window edge and its content, in pixels.
const window_margin: c_int = 12;

extern fn gtk_application_new(application_id: [*:0]const u8, flags: c_uint) ?*GtkApplication;
extern fn g_application_run(app: *GtkApplication, argc: c_int, argv: ?[*][*:0]u8) c_int;
extern fn g_application_quit(app: *GtkApplication) void;
extern fn g_object_unref(object: *anyopaque) void;
extern fn g_signal_connect_data(
    instance: *anyopaque,
    detailed_signal: [*:0]const u8,
    c_handler: *const anyopaque,
    data: ?*anyopaque,
    destroy_data: ?*const anyopaque,
    connect_flags: c_uint,
) c_ulong;

extern fn gtk_application_window_new(app: *GtkApplication) *GtkWidget;
extern fn gtk_window_set_title(window: *GtkWidget, title: [*:0]const u8) void;
extern fn gtk_window_set_default_size(window: *GtkWidget, width: c_int, height: c_int) void;
extern fn gtk_window_set_child(window: *GtkWidget, child: ?*GtkWidget) void;
extern fn gtk_window_present(window: *GtkWidget) void;

extern fn gtk_label_new(str: ?[*:0]const u8) *GtkWidget;
extern fn gtk_label_set_text(label: *GtkWidget, str: [*:0]const u8) void;
extern fn gtk_label_set_xalign(label: *GtkWidget, xalign: f32) void;

extern fn gtk_button_new_with_label(label: [*:0]const u8) *GtkWidget;

extern fn gtk_entry_new() *GtkWidget;
extern fn gtk_entry_set_placeholder_text(entry: *GtkWidget, text: ?[*:0]const u8) void;
extern fn gtk_entry_set_visibility(entry: *GtkWidget, visible: gboolean) void;
extern fn gtk_editable_set_text(editable: *GtkWidget, text: [*:0]const u8) void;
extern fn gtk_editable_get_text(editable: *GtkWidget) [*:0]const u8;

extern fn gtk_check_button_new_with_label(label: [*:0]const u8) *GtkWidget;
extern fn gtk_check_button_set_active(button: *GtkWidget, setting: gboolean) void;
extern fn gtk_check_button_get_active(button: *GtkWidget) gboolean;

extern fn gtk_drop_down_new_from_strings(strings: [*:null]const ?[*:0]const u8) *GtkWidget;
extern fn gtk_drop_down_set_selected(drop_down: *GtkWidget, position: c_uint) void;
extern fn gtk_drop_down_get_selected(drop_down: *GtkWidget) c_uint;

extern fn gtk_scale_new_with_range(orientation: c_int, min: f64, max: f64, step: f64) *GtkWidget;
extern fn gtk_scale_set_draw_value(scale: *GtkWidget, draw_value: gboolean) void;
extern fn gtk_range_set_value(range: *GtkWidget, value: f64) void;
extern fn gtk_range_get_value(range: *GtkWidget) f64;

extern fn gtk_box_new(orientation: c_int, spacing: c_int) *GtkWidget;
extern fn gtk_box_append(box: *GtkWidget, child: *GtkWidget) void;

extern fn gtk_grid_new() *GtkWidget;
extern fn gtk_grid_attach(grid: *GtkWidget, child: *GtkWidget, column: c_int, row: c_int, width: c_int, height: c_int) void;
extern fn gtk_grid_set_row_spacing(grid: *GtkWidget, spacing: c_uint) void;
extern fn gtk_grid_set_column_spacing(grid: *GtkWidget, spacing: c_uint) void;

extern fn gtk_widget_set_hexpand(w: *GtkWidget, expand: gboolean) void;
extern fn gtk_widget_set_margin_top(w: *GtkWidget, margin: c_int) void;
extern fn gtk_widget_set_margin_bottom(w: *GtkWidget, margin: c_int) void;
extern fn gtk_widget_set_margin_start(w: *GtkWidget, margin: c_int) void;
extern fn gtk_widget_set_margin_end(w: *GtkWidget, margin: c_int) void;

// Property updates. Each widget's `native` is non-null when these are called.

pub fn setLabelText(label: *widget.Label, text: [:0]const u8) void {
    gtk_label_set_text(native(label), text.ptr);
}

/// GTK emits "changed" here; `TextInput.suppress_change` keeps that from
/// being reported back as a user edit.
pub fn setInputText(input: *widget.TextInput, text: [:0]const u8) void {
    gtk_editable_set_text(native(input), text.ptr);
}

pub fn setCheckboxChecked(box: *widget.Checkbox, checked: bool) void {
    gtk_check_button_set_active(native(box), if (checked) gtk_true else gtk_false);
}

pub fn setDropdownSelected(menu: *widget.Dropdown, index: usize) void {
    gtk_drop_down_set_selected(native(menu), @intCast(index));
}

pub fn setSliderValue(scale: *widget.Slider, value: f64) void {
    gtk_range_set_value(native(scale), value);
}

fn native(w: anytype) *GtkWidget {
    return @ptrCast(w.native.?);
}

pub const Context = struct {
    gpa: std.mem.Allocator,
    app: *GtkApplication,
    windows: []const *Window = &.{},

    pub fn init(gpa: std.mem.Allocator, app_id: [:0]const u8) !Context {
        const app = gtk_application_new(app_id.ptr, g_application_non_unique) orelse
            return error.GtkInitFailed;
        return .{ .gpa = gpa, .app = app };
    }

    pub fn deinit(self: *Context) void {
        g_object_unref(self.app);
    }

    pub fn run(self: *Context, windows: []const *Window) !void {
        self.windows = windows;
        _ = g_signal_connect_data(self.app, "activate", @ptrCast(&onActivate), self, null, 0);
        const status = g_application_run(self.app, 0, null);
        if (status != 0) return error.GtkRunFailed;
    }

    pub fn quit(self: *Context) void {
        g_application_quit(self.app);
    }
};

fn onActivate(app: *GtkApplication, data: ?*anyopaque) callconv(.c) void {
    _ = app;
    const self: *Context = @ptrCast(@alignCast(data.?));
    for (self.windows) |win| {
        if (!win.visible) continue;
        // "activate" can fire more than once. Realizing a second time would
        // build a duplicate window and repoint every widget's `native` at it,
        // so just re-present what already exists.
        if (win.native) |existing| {
            gtk_window_present(@ptrCast(existing));
            continue;
        }
        const gwin = gtk_application_window_new(self.app);
        gtk_window_set_title(gwin, win.options.title.ptr);
        gtk_window_set_default_size(
            gwin,
            @intCast(win.options.size.width),
            @intCast(win.options.size.height),
        );
        if (win.content) |root| {
            const child = realize(root);
            gtk_widget_set_margin_top(child, window_margin);
            gtk_widget_set_margin_bottom(child, window_margin);
            gtk_widget_set_margin_start(child, window_margin);
            gtk_widget_set_margin_end(child, window_margin);
            gtk_window_set_child(gwin, child);
        }
        win.native = gwin;
        gtk_window_present(gwin);
    }
}

fn realize(node: widget.Widget) *GtkWidget {
    switch (node) {
        .label => |l| {
            const g = gtk_label_new(l.text.ptr);
            l.native = g;
            return g;
        },
        .button => |b| {
            const g = gtk_button_new_with_label(b.label.ptr);
            _ = g_signal_connect_data(g, "clicked", @ptrCast(&onButtonClicked), b, null, 0);
            b.native = g;
            return g;
        },
        .text_input => |t| {
            const g = gtk_entry_new();
            if (t.placeholder.len > 0) gtk_entry_set_placeholder_text(g, t.placeholder.ptr);
            if (t.password) gtk_entry_set_visibility(g, gtk_false);
            t.native = g;
            // Seed the native peer before connecting, so the initial value
            // does not arrive as a user edit.
            if (t.value.len > 0) gtk_editable_set_text(g, t.value.ptr);
            _ = g_signal_connect_data(g, "changed", @ptrCast(&onEntryChanged), t, null, 0);
            return g;
        },
        .checkbox => |c| {
            const g = gtk_check_button_new_with_label(c.label.ptr);
            c.native = g;
            if (c.checked) gtk_check_button_set_active(g, gtk_true);
            _ = g_signal_connect_data(g, "toggled", @ptrCast(&onCheckToggled), c, null, 0);
            return g;
        },
        .dropdown => |d| {
            const g = gtk_drop_down_new_from_strings(d.items_c.ptr);
            d.native = g;
            if (d.selected != 0) gtk_drop_down_set_selected(g, @intCast(d.selected));
            _ = g_signal_connect_data(g, "notify::selected", @ptrCast(&onDropdownSelected), d, null, 0);
            return g;
        },
        .slider => |s| {
            const g = gtk_scale_new_with_range(gtk_orientation_horizontal, s.min, s.max, s.step);
            gtk_scale_set_draw_value(g, gtk_true);
            s.native = g;
            gtk_range_set_value(g, s.value);
            _ = g_signal_connect_data(g, "value-changed", @ptrCast(&onSliderChanged), s, null, 0);
            return g;
        },
        .box => |bx| {
            const orientation = switch (bx.orientation) {
                .horizontal => gtk_orientation_horizontal,
                .vertical => gtk_orientation_vertical,
            };
            const g = gtk_box_new(orientation, @intCast(bx.spacing));
            for (bx.children) |child| gtk_box_append(g, realize(child));
            bx.native = g;
            return g;
        },
        .form => |f| {
            const g = gtk_grid_new();
            gtk_grid_set_row_spacing(g, f.row_spacing);
            gtk_grid_set_column_spacing(g, f.column_spacing);
            for (f.rows, 0..) |row, i| {
                const caption = gtk_label_new(row.label.ptr);
                gtk_label_set_xalign(caption, 0.0);
                gtk_grid_attach(g, caption, 0, @intCast(i), 1, 1);

                const field = realize(row.field);
                gtk_widget_set_hexpand(field, gtk_true);
                gtk_grid_attach(g, field, 1, @intCast(i), 1, 1);
            }
            f.native = g;
            return g;
        },
    }
}

fn onButtonClicked(button: *GtkWidget, data: ?*anyopaque) callconv(.c) void {
    _ = button;
    const b: *widget.Button = @ptrCast(@alignCast(data.?));
    b.click();
}

fn onEntryChanged(entry: *GtkWidget, data: ?*anyopaque) callconv(.c) void {
    const t: *widget.TextInput = @ptrCast(@alignCast(data.?));
    t.notifyChanged(std.mem.span(gtk_editable_get_text(entry)));
}

fn onCheckToggled(button: *GtkWidget, data: ?*anyopaque) callconv(.c) void {
    const c: *widget.Checkbox = @ptrCast(@alignCast(data.?));
    c.notifyToggled(gtk_check_button_get_active(button) != gtk_false);
}

fn onDropdownSelected(drop_down: *GtkWidget, pspec: ?*anyopaque, data: ?*anyopaque) callconv(.c) void {
    _ = pspec;
    const d: *widget.Dropdown = @ptrCast(@alignCast(data.?));
    const selected = gtk_drop_down_get_selected(drop_down);
    if (selected == invalid_list_position) return;
    d.notifySelected(@intCast(selected));
}

fn onSliderChanged(range: *GtkWidget, data: ?*anyopaque) callconv(.c) void {
    const s: *widget.Slider = @ptrCast(@alignCast(data.?));
    s.notifyValue(gtk_range_get_value(range));
}
