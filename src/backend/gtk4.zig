//! GTK4 backend (Linux). Compiled only with `-Dbackend=gtk4`; requires the
//! GTK4 shared libraries at link time. GTK functions are declared as externs
//! directly instead of importing the C headers, so only the libraries are
//! needed, not the development headers.

const std = @import("std");
const Window = @import("../window.zig").Window;
const widget = @import("../widget.zig");
const extra = @import("../extra.zig");
const model = @import("../model.zig");
const kind = @import("../kind.zig");
const App = @import("../app.zig").App;
const event = @import("../event.zig");

pub const name = "gtk4";

const GtkApplication = opaque {};
const GtkWidget = opaque {};
const GtkTextBuffer = opaque {};
const GtkEventController = opaque {};
const GtkGesture = opaque {};

const gboolean = c_int;
const gtk_true: gboolean = 1;
const gtk_false: gboolean = 0;

const gtk_orientation_horizontal: c_int = 0;
const gtk_orientation_vertical: c_int = 1;

const GtkTextIter = extern struct {
    dummy1: ?*anyopaque = null,
    dummy2: ?*anyopaque = null,
    dummy3: c_int = 0,
    dummy4: c_int = 0,
    dummy5: c_int = 0,
    dummy6: c_int = 0,
    dummy7: c_int = 0,
    dummy8: c_int = 0,
    dummy9: ?*anyopaque = null,
    dummy10: ?*anyopaque = null,
    dummy11: c_int = 0,
    dummy12: c_int = 0,
    dummy13: c_int = 0,
    dummy14: ?*anyopaque = null,
};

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
extern fn g_free(mem: ?*anyopaque) void;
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
extern fn gtk_widget_set_visible(widget: *GtkWidget, visible: gboolean) void;

extern fn gtk_label_new(str: ?[*:0]const u8) *GtkWidget;
extern fn gtk_label_set_text(label: *GtkWidget, str: [*:0]const u8) void;
extern fn gtk_label_set_xalign(label: *GtkWidget, xalign: f32) void;

extern fn gtk_button_new_with_label(label: [*:0]const u8) *GtkWidget;

extern fn gtk_entry_new() *GtkWidget;
extern fn gtk_entry_set_placeholder_text(entry: *GtkWidget, text: ?[*:0]const u8) void;
extern fn gtk_entry_set_visibility(entry: *GtkWidget, visible: gboolean) void;
extern fn gtk_editable_set_text(editable: *GtkWidget, text: [*:0]const u8) void;
extern fn gtk_editable_get_text(editable: *GtkWidget) [*:0]const u8;

extern fn gtk_text_view_new() *GtkWidget;
extern fn gtk_text_view_get_buffer(view: *GtkWidget) *GtkTextBuffer;
extern fn gtk_text_view_set_wrap_mode(view: *GtkWidget, wrap: c_int) void;
extern fn gtk_text_buffer_set_text(buffer: *GtkTextBuffer, text: [*:0]const u8, len: c_int) void;
extern fn gtk_text_buffer_get_start_iter(buffer: *GtkTextBuffer, iter: *GtkTextIter) void;
extern fn gtk_text_buffer_get_end_iter(buffer: *GtkTextBuffer, iter: *GtkTextIter) void;
extern fn gtk_text_buffer_get_text(buffer: *GtkTextBuffer, start: *const GtkTextIter, end: *const GtkTextIter, hidden: gboolean) [*:0]u8;

extern fn gtk_scrolled_window_new() *GtkWidget;
extern fn gtk_scrolled_window_set_child(scrolled: *GtkWidget, child: ?*GtkWidget) void;
extern fn gtk_scrolled_window_get_child(scrolled: *GtkWidget) ?*GtkWidget;
extern fn gtk_scrolled_window_set_min_content_height(scrolled: *GtkWidget, height: c_int) void;

extern fn gtk_check_button_new_with_label(label: [*:0]const u8) *GtkWidget;
extern fn gtk_check_button_set_active(button: *GtkWidget, setting: gboolean) void;
extern fn gtk_check_button_get_active(button: *GtkWidget) gboolean;
extern fn gtk_check_button_set_group(button: *GtkWidget, group: ?*GtkWidget) void;

extern fn gtk_drop_down_new_from_strings(strings: [*:null]const ?[*:0]const u8) *GtkWidget;
extern fn gtk_drop_down_set_selected(drop_down: *GtkWidget, position: c_uint) void;
extern fn gtk_drop_down_get_selected(drop_down: *GtkWidget) c_uint;

extern fn gtk_scale_new_with_range(orientation: c_int, min: f64, max: f64, step: f64) *GtkWidget;
extern fn gtk_scale_set_draw_value(scale: *GtkWidget, draw_value: gboolean) void;
extern fn gtk_range_set_value(range: *GtkWidget, value: f64) void;
extern fn gtk_range_get_value(range: *GtkWidget) f64;

extern fn gtk_spin_button_new_with_range(min: f64, max: f64, step: f64) *GtkWidget;
extern fn gtk_spin_button_set_value(spin: *GtkWidget, value: f64) void;
extern fn gtk_spin_button_get_value(spin: *GtkWidget) f64;
extern fn gtk_spin_button_set_digits(spin: *GtkWidget, digits: c_uint) void;

extern fn gtk_progress_bar_new() *GtkWidget;
extern fn gtk_progress_bar_set_fraction(bar: *GtkWidget, fraction: f64) void;
extern fn gtk_progress_bar_pulse(bar: *GtkWidget) void;

extern fn gtk_scrollbar_new(orientation: c_int, adjustment: ?*anyopaque) *GtkWidget;
extern fn gtk_switch_new() *GtkWidget;
extern fn gtk_switch_set_active(sw: *GtkWidget, active: gboolean) void;
extern fn gtk_switch_get_active(sw: *GtkWidget) gboolean;
extern fn gtk_search_entry_new() *GtkWidget;
extern fn gtk_spinner_new() *GtkWidget;
extern fn gtk_spinner_start(spinner: *GtkWidget) void;
extern fn gtk_spinner_stop(spinner: *GtkWidget) void;
extern fn gtk_frame_new(label: ?[*:0]const u8) *GtkWidget;
extern fn gtk_frame_set_child(frame: *GtkWidget, child: ?*GtkWidget) void;
extern fn gtk_stack_new() *GtkWidget;
extern fn gtk_stack_add_child(stack: *GtkWidget, child: *GtkWidget) void;
extern fn gtk_stack_set_visible_child(stack: *GtkWidget, child: *GtkWidget) void;
extern fn gtk_paned_new(orientation: c_int) *GtkWidget;
extern fn gtk_paned_set_start_child(paned: *GtkWidget, child: ?*GtkWidget) void;
extern fn gtk_paned_set_end_child(paned: *GtkWidget, child: ?*GtkWidget) void;
extern fn gtk_list_box_new() *GtkWidget;
extern fn gtk_list_box_append(box: *GtkWidget, child: *GtkWidget) void;
extern fn gtk_window_set_resizable(window: *GtkWidget, resizable: gboolean) void;
extern fn gtk_label_set_wrap(label: *GtkWidget, wrap: gboolean) void;
extern fn gtk_label_set_justify(label: *GtkWidget, justify: c_int) void;
extern fn gtk_entry_set_max_length(entry: *GtkWidget, max: c_int) void;
extern fn gtk_editable_set_editable(editable: *GtkWidget, editable: gboolean) void;
extern fn gtk_widget_set_vexpand(w: *GtkWidget, expand: gboolean) void;
extern fn gtk_widget_set_size_request(w: *GtkWidget, width: c_int, height: c_int) void;
extern fn gtk_picture_new_for_filename(filename: [*:0]const u8) *GtkWidget;

extern fn gtk_box_new(orientation: c_int, spacing: c_int) *GtkWidget;
extern fn gtk_box_append(box: *GtkWidget, child: *GtkWidget) void;
extern fn gtk_box_remove(box: *GtkWidget, child: *GtkWidget) void;

extern fn gtk_grid_new() *GtkWidget;
extern fn gtk_grid_attach(grid: *GtkWidget, child: *GtkWidget, column: c_int, row: c_int, width: c_int, height: c_int) void;
extern fn gtk_grid_remove(grid: *GtkWidget, child: *GtkWidget) void;
extern fn gtk_grid_set_row_spacing(grid: *GtkWidget, spacing: c_uint) void;
extern fn gtk_grid_set_column_spacing(grid: *GtkWidget, spacing: c_uint) void;

extern fn gtk_widget_set_hexpand(w: *GtkWidget, expand: gboolean) void;
extern fn gtk_widget_set_margin_top(w: *GtkWidget, margin: c_int) void;
extern fn gtk_widget_set_margin_bottom(w: *GtkWidget, margin: c_int) void;
extern fn gtk_widget_set_margin_start(w: *GtkWidget, margin: c_int) void;
extern fn gtk_widget_set_margin_end(w: *GtkWidget, margin: c_int) void;
extern fn gtk_widget_set_sensitive(w: *GtkWidget, sensitive: gboolean) void;
extern fn gtk_widget_set_tooltip_text(w: *GtkWidget, text: ?[*:0]const u8) void;
extern fn gtk_widget_grab_focus(w: *GtkWidget) gboolean;
extern fn gtk_widget_add_css_class(w: *GtkWidget, class: [*:0]const u8) void;
extern fn gtk_widget_remove_css_class(w: *GtkWidget, class: [*:0]const u8) void;
extern fn gtk_widget_add_controller(w: *GtkWidget, controller: *GtkEventController) void;

extern fn gtk_event_controller_key_new() *GtkEventController;
extern fn gtk_gesture_click_new() *GtkGesture;

const gtk_wrap_word_char: c_int = 3;

pub fn setLabelText(label: *widget.Label, text: [:0]const u8) void {
    gtk_label_set_text(native(label), text.ptr);
}

pub fn setInputText(input: *widget.TextInput, text: [:0]const u8) void {
    gtk_editable_set_text(native(input), text.ptr);
}

pub fn setTextAreaText(area: *widget.TextArea, text: [:0]const u8) void {
    const view = textViewOf(area) orelse return;
    gtk_text_buffer_set_text(gtk_text_view_get_buffer(view), text.ptr, -1);
}

pub fn setCheckboxChecked(box: *widget.Checkbox, checked: bool) void {
    gtk_check_button_set_active(native(box), if (checked) gtk_true else gtk_false);
}

pub fn setRadioSelected(group: *widget.RadioGroup, index: usize) void {
    if (index >= group.option_natives.len) return;
    if (group.option_natives[index]) |handle| {
        gtk_check_button_set_active(@ptrCast(handle), gtk_true);
    }
}

pub fn setDropdownSelected(menu: *widget.Dropdown, index: usize) void {
    gtk_drop_down_set_selected(native(menu), @intCast(index));
}

pub fn setSliderValue(scale: *widget.Slider, value: f64) void {
    gtk_range_set_value(native(scale), value);
}

pub fn setDate(picker: *widget.DatePicker, year: u16, month: u8, day: u8) void {
    setSpin(picker.part_natives[0], year);
    setSpin(picker.part_natives[1], month);
    setSpin(picker.part_natives[2], day);
}

pub fn setTime(picker: *widget.TimePicker, hour: u8, minute: u8, second: u8) void {
    setSpin(picker.part_natives[0], hour);
    setSpin(picker.part_natives[1], minute);
    setSpin(picker.part_natives[2], second);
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
    setSpin(picker.part_natives[0], year);
    setSpin(picker.part_natives[1], month);
    setSpin(picker.part_natives[2], day);
    setSpin(picker.part_natives[3], hour);
    setSpin(picker.part_natives[4], minute);
    setSpin(picker.part_natives[5], second);
}

pub fn setSensitive(handle: *anyopaque, enabled: bool) void {
    gtk_widget_set_sensitive(@ptrCast(handle), if (enabled) gtk_true else gtk_false);
}

pub fn setValid(handle: *anyopaque, valid: bool) void {
    const w: *GtkWidget = @ptrCast(handle);
    if (valid) gtk_widget_remove_css_class(w, "error") else gtk_widget_add_css_class(w, "error");
}

pub fn setTooltip(handle: *anyopaque, tooltip: [:0]const u8) void {
    gtk_widget_set_tooltip_text(@ptrCast(handle), if (tooltip.len == 0) null else tooltip.ptr);
}

pub fn grabFocus(handle: *anyopaque) void {
    _ = gtk_widget_grab_focus(@ptrCast(handle));
}

pub fn hideWindow(win: *Window) void {
    if (win.native) |handle| gtk_widget_set_visible(@ptrCast(handle), gtk_false);
}

pub fn appendBoxChild(box: *widget.Box, child: widget.Widget) void {
    gtk_box_append(native(box), realize(child));
}

pub fn removeBoxChild(box: *widget.Box, child: widget.Widget) void {
    if (widget.nativeOf(child)) |handle| gtk_box_remove(native(box), @ptrCast(handle));
}

pub fn appendFormRow(form: *widget.Form, row: widget.Form.Row) void {
    const index = form.rows.len - 1;
    const caption = gtk_label_new(row.label.ptr);
    gtk_label_set_xalign(caption, 0.0);
    gtk_grid_attach(native(form), caption, 0, @intCast(index), 1, 1);
    if (index < form.caption_natives.len) form.caption_natives[index] = caption;
    const field = realize(row.field);
    gtk_widget_set_hexpand(field, gtk_true);
    gtk_grid_attach(native(form), field, 1, @intCast(index), 1, 1);
}

pub fn removeFormRow(form: *widget.Form, index: usize) void {
    if (index < form.caption_natives.len) {
        if (form.caption_natives[index]) |caption| gtk_grid_remove(native(form), @ptrCast(caption));
    }
    if (widget.nativeOf(form.rows[index].field)) |field| {
        gtk_grid_remove(native(form), @ptrCast(field));
    }
}

pub fn pushWidget(node: widget.Widget) void {
    switch (node) {
        .spin_box => |s| if (s.native) |h| gtk_spin_button_set_value(@ptrCast(h), @floatFromInt(s.value)),
        .double_spin_box => |s| if (s.native) |h| gtk_spin_button_set_value(@ptrCast(h), s.value),
        .progress_bar => |p| if (p.native) |h| {
            const span = p.max - p.min;
            const fraction = if (span == 0) 0 else (p.value - p.min) / span;
            gtk_progress_bar_set_fraction(@ptrCast(h), fraction);
        },
        .toggle_switch => |s| if (s.native) |h| gtk_switch_set_active(@ptrCast(h), if (s.checked) gtk_true else gtk_false),
        .busy_indicator => |b| if (b.native) |h| {
            if (b.running) gtk_spinner_start(@ptrCast(h)) else gtk_spinner_stop(@ptrCast(h));
        },
        .search_field => |s| if (s.native) |h| gtk_editable_set_text(@ptrCast(h), s.value.ptr),
        else => {},
    }
}

pub fn showDialog(dialog: *extra.Dialog) void {
    _ = dialog;
}
pub fn hideDialog(dialog: *extra.Dialog) void {
    _ = dialog;
}
pub fn setWindowTitle(win: *Window, title: [:0]const u8) void {
    if (win.native) |handle| gtk_window_set_title(@ptrCast(handle), title.ptr);
}
pub fn setWindowIcon(win: *Window, icon: [:0]const u8) void {
    _ = win;
    _ = icon;
}
pub fn setClipboard(text: []const u8) void {
    _ = text;
}
pub fn getClipboard(app: *App) ?[]const u8 {
    _ = app;
    return null;
}
pub fn setPalette(palette: model.Palette) void {
    _ = palette;
}
pub fn messageBox(kind_tag: kind.MessageKind, text: []const u8) kind.DialogButton {
    _ = text;
    return switch (kind_tag) {
        .question => .yes,
        else => .ok,
    };
}
pub fn inputText(prompt: []const u8) ?[]const u8 {
    _ = prompt;
    return null;
}
pub fn fileDialog(mode: kind.FileDialogMode) ?[:0]const u8 {
    _ = mode;
    return null;
}

fn native(w: anytype) *GtkWidget {
    return @ptrCast(w.native.?);
}

fn textViewOf(area: *widget.TextArea) ?*GtkWidget {
    const scrolled = area.native orelse return null;
    return gtk_scrolled_window_get_child(@ptrCast(scrolled));
}

fn setSpin(handle: ?*anyopaque, value: anytype) void {
    if (handle) |h| gtk_spin_button_set_value(@ptrCast(h), @floatFromInt(value));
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
        gtk_window_set_resizable(gwin, if (win.options.resizable) gtk_true else gtk_false);
        win.scale = 1;
        if (win.content) |root| {
            const child = realize(root);
            gtk_widget_set_margin_top(child, window_margin);
            gtk_widget_set_margin_bottom(child, window_margin);
            gtk_widget_set_margin_start(child, window_margin);
            gtk_widget_set_margin_end(child, window_margin);
            gtk_window_set_child(gwin, child);
        }
        win.native = gwin;
        _ = g_signal_connect_data(gwin, "close-request", @ptrCast(&onCloseRequest), win, null, 0);
        gtk_window_present(gwin);
    }
}

fn onCloseRequest(window: *GtkWidget, data: ?*anyopaque) callconv(.c) gboolean {
    _ = window;
    const win: *Window = @ptrCast(@alignCast(data.?));
    return if (win.requestClose()) gtk_false else gtk_true;
}

fn realize(node: widget.Widget) *GtkWidget {
    const g = switch (node) {
        .label => |l| blk: {
            if (l.image_path.len > 0 and l.text.len == 0) {
                const pic = gtk_picture_new_for_filename(l.image_path.ptr);
                l.native = pic;
                break :blk pic;
            }
            const w = gtk_label_new(l.text.ptr);
            if (l.wrap) gtk_label_set_wrap(w, gtk_true);
            gtk_label_set_xalign(w, switch (l.h_align) {
                .start => 0.0,
                .center => 0.5,
                .end => 1.0,
            });
            l.native = w;
            break :blk w;
        },
        .button => |b| blk: {
            const w = gtk_button_new_with_label(b.label.ptr);
            _ = g_signal_connect_data(w, "clicked", @ptrCast(&onButtonClicked), b, null, 0);
            b.native = w;
            break :blk w;
        },
        .text_input => |t| blk: {
            const w = gtk_entry_new();
            if (t.placeholder.len > 0) gtk_entry_set_placeholder_text(w, t.placeholder.ptr);
            if (t.password or t.echo == .password or t.echo == .no_echo) gtk_entry_set_visibility(w, gtk_false);
            if (t.max_length > 0) gtk_entry_set_max_length(w, @intCast(t.max_length));
            if (t.read_only) gtk_editable_set_editable(w, gtk_false);
            t.native = w;
            if (t.value.len > 0) gtk_editable_set_text(w, t.value.ptr);
            _ = g_signal_connect_data(w, "changed", @ptrCast(&onEntryChanged), t, null, 0);
            break :blk w;
        },
        .text_area => |t| blk: {
            const view = gtk_text_view_new();
            gtk_text_view_set_wrap_mode(view, gtk_wrap_word_char);
            const buffer = gtk_text_view_get_buffer(view);
            if (t.value.len > 0) gtk_text_buffer_set_text(buffer, t.value.ptr, -1);
            _ = g_signal_connect_data(buffer, "changed", @ptrCast(&onTextAreaChanged), t, null, 0);
            const scrolled = gtk_scrolled_window_new();
            gtk_scrolled_window_set_child(scrolled, view);
            gtk_scrolled_window_set_min_content_height(scrolled, 80);
            t.native = scrolled;
            break :blk scrolled;
        },
        .checkbox => |c| blk: {
            const w = gtk_check_button_new_with_label(c.label.ptr);
            c.native = w;
            if (c.checked) gtk_check_button_set_active(w, gtk_true);
            _ = g_signal_connect_data(w, "toggled", @ptrCast(&onCheckToggled), c, null, 0);
            break :blk w;
        },
        .radio_group => |group| blk: {
            const box = gtk_box_new(gtk_orientation_vertical, 4);
            var leader: ?*GtkWidget = null;
            for (group.items, 0..) |item, i| {
                const radio = gtk_check_button_new_with_label(item.ptr);
                if (leader) |first| gtk_check_button_set_group(radio, first) else leader = radio;
                if (group.selected) |selected| {
                    if (selected == i) gtk_check_button_set_active(radio, gtk_true);
                }
                group.option_natives[i] = radio;
                const slot = &group.option_natives[i];
                _ = slot;
                _ = g_signal_connect_data(radio, "toggled", @ptrCast(&onRadioToggled), group, null, 0);
                gtk_box_append(box, radio);
            }
            group.native = box;
            break :blk box;
        },
        .dropdown => |d| blk: {
            const w = gtk_drop_down_new_from_strings(d.items_c.ptr);
            d.native = w;
            if (d.selected != 0) gtk_drop_down_set_selected(w, @intCast(d.selected));
            _ = g_signal_connect_data(w, "notify::selected", @ptrCast(&onDropdownSelected), d, null, 0);
            break :blk w;
        },
        .slider => |s| blk: {
            const w = gtk_scale_new_with_range(gtk_orientation_horizontal, s.min, s.max, s.step);
            gtk_scale_set_draw_value(w, gtk_true);
            s.native = w;
            gtk_range_set_value(w, s.value);
            _ = g_signal_connect_data(w, "value-changed", @ptrCast(&onSliderChanged), s, null, 0);
            break :blk w;
        },
        .date_picker => |p| realizeDate(p),
        .time_picker => |p| realizeTime(p),
        .date_time_picker => |p| realizeDateTime(p),
        .box => |bx| blk: {
            const orientation = switch (bx.orientation) {
                .horizontal => gtk_orientation_horizontal,
                .vertical => gtk_orientation_vertical,
            };
            const w = gtk_box_new(orientation, @intCast(bx.spacing));
            for (bx.children) |child| gtk_box_append(w, realize(child));
            bx.native = w;
            break :blk w;
        },
        .form => |f| blk: {
            const w = gtk_grid_new();
            gtk_grid_set_row_spacing(w, f.row_spacing);
            gtk_grid_set_column_spacing(w, f.column_spacing);
            if (f.arena) |arena| {
                f.caption_natives = arena.alloc(?*anyopaque, f.rows.len) catch &.{};
                if (f.caption_natives.len == f.rows.len) @memset(f.caption_natives, null);
            }
            for (f.rows, 0..) |row, i| {
                const field = realize(row.field);
                gtk_widget_set_hexpand(field, gtk_true);
                if (row.span) {
                    gtk_grid_attach(w, field, 0, @intCast(i), 2, 1);
                } else {
                    const caption = gtk_label_new(row.label.ptr);
                    gtk_label_set_xalign(caption, 0.0);
                    gtk_grid_attach(w, caption, 0, @intCast(i), 1, 1);
                    if (i < f.caption_natives.len) f.caption_natives[i] = caption;
                    gtk_grid_attach(w, field, 1, @intCast(i), 1, 1);
                }
            }
            f.native = w;
            break :blk w;
        },
        .spin_box => |s| blk: {
            const w = gtk_spin_button_new_with_range(@floatFromInt(s.min), @floatFromInt(s.max), @floatFromInt(s.step));
            gtk_spin_button_set_value(w, @floatFromInt(s.value));
            s.native = w;
            break :blk w;
        },
        .double_spin_box => |s| blk: {
            const w = gtk_spin_button_new_with_range(s.min, s.max, s.step);
            gtk_spin_button_set_digits(w, s.decimals);
            gtk_spin_button_set_value(w, s.value);
            s.native = w;
            break :blk w;
        },
        .progress_bar => |p| blk: {
            const w = gtk_progress_bar_new();
            const span = p.max - p.min;
            gtk_progress_bar_set_fraction(w, if (span == 0) 0 else (p.value - p.min) / span);
            p.native = w;
            break :blk w;
        },
        .scroll_bar => |s| blk: {
            const orientation = switch (s.orientation) {
                .horizontal => gtk_orientation_horizontal,
                .vertical => gtk_orientation_vertical,
            };
            const w = gtk_scrollbar_new(orientation, null);
            s.native = w;
            break :blk w;
        },
        .toggle_switch => |s| blk: {
            const w = gtk_switch_new();
            gtk_switch_set_active(w, if (s.checked) gtk_true else gtk_false);
            s.native = w;
            break :blk w;
        },
        .search_field => |s| blk: {
            const w = gtk_search_entry_new();
            if (s.value.len > 0) gtk_editable_set_text(w, s.value.ptr);
            s.native = w;
            break :blk w;
        },
        .busy_indicator => |b| blk: {
            const w = gtk_spinner_new();
            if (b.running) gtk_spinner_start(w);
            b.native = w;
            break :blk w;
        },
        .grid => |g| blk: {
            const w = gtk_grid_new();
            gtk_grid_set_row_spacing(w, g.row_spacing);
            gtk_grid_set_column_spacing(w, g.column_spacing);
            for (g.cells) |cell| {
                gtk_grid_attach(w, realize(cell.child), @intCast(cell.column), @intCast(cell.row), @intCast(cell.column_span), @intCast(cell.row_span));
            }
            g.native = w;
            break :blk w;
        },
        .spacer => |s| blk: {
            const w = gtk_box_new(gtk_orientation_horizontal, 0);
            gtk_widget_set_hexpand(w, gtk_true);
            gtk_widget_set_vexpand(w, gtk_true);
            s.native = w;
            break :blk w;
        },
        .frame => |f| blk: {
            const w = gtk_frame_new(null);
            if (f.child) |child| gtk_frame_set_child(w, realize(child));
            f.native = w;
            break :blk w;
        },
        .group_box => |g| blk: {
            const w = gtk_frame_new(g.title.ptr);
            if (g.child) |child| gtk_frame_set_child(w, realize(child));
            g.native = w;
            break :blk w;
        },
        .pane => |p| blk: {
            const w = gtk_box_new(gtk_orientation_vertical, 0);
            gtk_widget_set_margin_top(w, @intCast(p.padding));
            gtk_widget_set_margin_bottom(w, @intCast(p.padding));
            gtk_widget_set_margin_start(w, @intCast(p.padding));
            gtk_widget_set_margin_end(w, @intCast(p.padding));
            if (p.child) |child| gtk_box_append(w, realize(child));
            p.native = w;
            break :blk w;
        },
        .stack => |s| blk: {
            const w = gtk_stack_new();
            for (s.children) |child| gtk_stack_add_child(w, realize(child));
            if (s.current < s.children.len) {
                if (widget.nativeOf(s.children[s.current])) |child| gtk_stack_set_visible_child(w, @ptrCast(child));
            }
            s.native = w;
            break :blk w;
        },
        .splitter => |s| blk: {
            const orientation = switch (s.orientation) {
                .horizontal => gtk_orientation_horizontal,
                .vertical => gtk_orientation_vertical,
            };
            const w = gtk_paned_new(orientation);
            gtk_paned_set_start_child(w, realize(s.first));
            gtk_paned_set_end_child(w, realize(s.second));
            s.native = w;
            break :blk w;
        },
        .scroll_area => |s| blk: {
            const w = gtk_scrolled_window_new();
            if (s.child) |child| gtk_scrolled_window_set_child(w, realize(child));
            s.native = w;
            break :blk w;
        },
        .list => |list| blk: {
            const w = gtk_list_box_new();
            var i: usize = 0;
            while (i < list.model.rowCount()) : (i += 1) {
                gtk_list_box_append(w, gtk_label_new(list.model.rowText(i).ptr));
            }
            list.native = w;
            break :blk w;
        },
        .gpu_view => |g| blk: {
            const w = gtk_box_new(gtk_orientation_vertical, 0);
            gtk_widget_set_size_request(w, @intCast(g.width), @intCast(g.height));
            g.native = w;
            break :blk w;
        },
        inline else => |w, tag| blk: {
            const box = gtk_box_new(gtk_orientation_vertical, 4);
            const title = gtk_label_new(@tagName(tag));
            gtk_box_append(box, title);
            if (@hasField(@TypeOf(w.*), "native")) w.native = box;
            const Ctx = struct {
                box: *GtkWidget,
                fn visit(b: *GtkWidget, child: widget.Widget) void {
                    gtk_box_append(b, realize(child));
                }
            };
            widget.forEachChild(widget.Widget.from(@TypeOf(w.*), w), box, Ctx.visit);
            break :blk box;
        },
    };
    applyChrome(node, g);
    attachInput(node, g);
    return g;
}

fn realizeDate(p: *widget.DatePicker) *GtkWidget {
    const box = gtk_box_new(gtk_orientation_horizontal, 4);
    p.part_natives[0] = addSpin(box, 1, 9999, p.year);
    p.part_natives[1] = addSpin(box, 1, 12, p.month);
    p.part_natives[2] = addSpin(box, 1, 31, p.day);
    p.native = box;
    connectSpins(p.part_natives[0..], p, onDateChanged);
    return box;
}

fn realizeTime(p: *widget.TimePicker) *GtkWidget {
    const box = gtk_box_new(gtk_orientation_horizontal, 4);
    p.part_natives[0] = addSpin(box, 0, 23, p.hour);
    p.part_natives[1] = addSpin(box, 0, 59, p.minute);
    p.part_natives[2] = addSpin(box, 0, 59, p.second);
    p.native = box;
    connectSpins(p.part_natives[0..], p, onTimeChanged);
    return box;
}

fn realizeDateTime(p: *widget.DateTimePicker) *GtkWidget {
    const box = gtk_box_new(gtk_orientation_horizontal, 4);
    p.part_natives[0] = addSpin(box, 1, 9999, p.year);
    p.part_natives[1] = addSpin(box, 1, 12, p.month);
    p.part_natives[2] = addSpin(box, 1, 31, p.day);
    p.part_natives[3] = addSpin(box, 0, 23, p.hour);
    p.part_natives[4] = addSpin(box, 0, 59, p.minute);
    p.part_natives[5] = addSpin(box, 0, 59, p.second);
    p.native = box;
    connectSpins(p.part_natives[0..], p, onDateTimeChanged);
    return box;
}

fn addSpin(box: *GtkWidget, min: f64, max: f64, value: anytype) *GtkWidget {
    const spin = gtk_spin_button_new_with_range(min, max, 1);
    gtk_spin_button_set_value(spin, @floatFromInt(value));
    gtk_box_append(box, spin);
    return spin;
}

fn connectSpins(parts: []?*anyopaque, data: anytype, handler: *const anyopaque) void {
    for (parts) |part| {
        if (part) |spin| {
            _ = g_signal_connect_data(@ptrCast(spin), "value-changed", handler, data, null, 0);
        }
    }
}

fn applyChrome(node: widget.Widget, g: *GtkWidget) void {
    const tip = widget.tooltipOf(node);
    if (tip.len > 0) gtk_widget_set_tooltip_text(g, tip.ptr);
    if (!widget.enabledOf(node)) gtk_widget_set_sensitive(g, gtk_false);
    switch (node) {
        .text_input => |t| if (!t.valid) gtk_widget_add_css_class(g, "error"),
        .text_area => |t| if (!t.valid) gtk_widget_add_css_class(g, "error"),
        else => {},
    }
}

fn attachInput(node: widget.Widget, g: *GtkWidget) void {
    switch (node) {
        .box, .form => {},
        .label => |w| attachWidgetInput(g, w, onLabelKey, onLabelPointer),
        .button => |w| attachWidgetInput(g, w, onButtonKey, onButtonPointer),
        .text_input => |w| attachWidgetInput(g, w, onTextInputKey, onTextInputPointer),
        .text_area => |w| attachWidgetInput(g, w, onTextAreaKey, onTextAreaPointer),
        .checkbox => |w| attachWidgetInput(g, w, onCheckboxKey, onCheckboxPointer),
        .radio_group => |w| attachWidgetInput(g, w, onRadioKey, onRadioPointer),
        .dropdown => |w| attachWidgetInput(g, w, onDropdownKey, onDropdownPointer),
        .slider => |w| attachWidgetInput(g, w, onSliderKey, onSliderPointer),
        .date_picker => |w| attachWidgetInput(g, w, onDateKey, onDatePointer),
        .time_picker => |w| attachWidgetInput(g, w, onTimeKey, onTimePointer),
        .date_time_picker => |w| attachWidgetInput(g, w, onDateTimeKey, onDateTimePointer),
        else => {},
    }
}

fn attachWidgetInput(g: *GtkWidget, data: anytype, key_handler: *const anyopaque, pointer_handler: *const anyopaque) void {
    const key = gtk_event_controller_key_new();
    _ = g_signal_connect_data(key, "key-pressed", key_handler, data, null, 0);
    gtk_widget_add_controller(g, key);
    const click = gtk_gesture_click_new();
    _ = g_signal_connect_data(click, "pressed", pointer_handler, data, null, 0);
    gtk_widget_add_controller(g, @ptrCast(click));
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

fn onTextAreaChanged(buffer: *GtkTextBuffer, data: ?*anyopaque) callconv(.c) void {
    const t: *widget.TextArea = @ptrCast(@alignCast(data.?));
    var start: GtkTextIter = .{};
    var end: GtkTextIter = .{};
    gtk_text_buffer_get_start_iter(buffer, &start);
    gtk_text_buffer_get_end_iter(buffer, &end);
    const text = gtk_text_buffer_get_text(buffer, &start, &end, gtk_false);
    defer g_free(text);
    t.notifyChanged(std.mem.span(text));
}

fn onCheckToggled(button: *GtkWidget, data: ?*anyopaque) callconv(.c) void {
    const c: *widget.Checkbox = @ptrCast(@alignCast(data.?));
    c.notifyToggled(gtk_check_button_get_active(button) != gtk_false);
}

fn onRadioToggled(button: *GtkWidget, data: ?*anyopaque) callconv(.c) void {
    const group: *widget.RadioGroup = @ptrCast(@alignCast(data.?));
    if (gtk_check_button_get_active(button) == gtk_false) return;
    for (group.option_natives, 0..) |slot, i| {
        if (slot) |handle| {
            if (@intFromPtr(handle) == @intFromPtr(button)) {
                group.notifySelected(i);
                return;
            }
        }
    }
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

fn onDateChanged(spin: *GtkWidget, data: ?*anyopaque) callconv(.c) void {
    _ = spin;
    const p: *widget.DatePicker = @ptrCast(@alignCast(data.?));
    const year: u16 = @intFromFloat(gtk_spin_button_get_value(@ptrCast(p.part_natives[0].?)));
    const month: u8 = @intFromFloat(gtk_spin_button_get_value(@ptrCast(p.part_natives[1].?)));
    const day: u8 = @intFromFloat(gtk_spin_button_get_value(@ptrCast(p.part_natives[2].?)));
    if (!widget.validDate(year, month, day)) {
        p.suppress_change = true;
        setDate(p, p.year, p.month, p.day);
        p.suppress_change = false;
        return;
    }
    p.notifyDate(year, month, day);
}

fn onTimeChanged(spin: *GtkWidget, data: ?*anyopaque) callconv(.c) void {
    _ = spin;
    const p: *widget.TimePicker = @ptrCast(@alignCast(data.?));
    const hour: u8 = @intFromFloat(gtk_spin_button_get_value(@ptrCast(p.part_natives[0].?)));
    const minute: u8 = @intFromFloat(gtk_spin_button_get_value(@ptrCast(p.part_natives[1].?)));
    const second: u8 = @intFromFloat(gtk_spin_button_get_value(@ptrCast(p.part_natives[2].?)));
    p.notifyTime(hour, minute, second);
}

fn onDateTimeChanged(spin: *GtkWidget, data: ?*anyopaque) callconv(.c) void {
    _ = spin;
    const p: *widget.DateTimePicker = @ptrCast(@alignCast(data.?));
    const year: u16 = @intFromFloat(gtk_spin_button_get_value(@ptrCast(p.part_natives[0].?)));
    const month: u8 = @intFromFloat(gtk_spin_button_get_value(@ptrCast(p.part_natives[1].?)));
    const day: u8 = @intFromFloat(gtk_spin_button_get_value(@ptrCast(p.part_natives[2].?)));
    const hour: u8 = @intFromFloat(gtk_spin_button_get_value(@ptrCast(p.part_natives[3].?)));
    const minute: u8 = @intFromFloat(gtk_spin_button_get_value(@ptrCast(p.part_natives[4].?)));
    const second: u8 = @intFromFloat(gtk_spin_button_get_value(@ptrCast(p.part_natives[5].?)));
    if (!widget.validDate(year, month, day)) {
        p.suppress_change = true;
        setDateTime(p, p.year, p.month, p.day, p.hour, p.minute, p.second);
        p.suppress_change = false;
        return;
    }
    p.notifyDateTime(year, month, day, hour, minute, second);
}

fn keyFromGtk(keyval: c_uint, state: c_uint) event.Key {
    return .{
        .code = keyval,
        .pressed = true,
        .shift = (state & 1) != 0,
        .ctrl = (state & 4) != 0,
        .alt = (state & 8) != 0,
    };
}

fn onLabelKey(_: *GtkEventController, keyval: c_uint, _: c_uint, state: c_uint, data: ?*anyopaque) callconv(.c) gboolean {
    const w: *widget.Label = @ptrCast(@alignCast(data.?));
    w.notifyFocus(true);
    w.notifyKey(keyFromGtk(keyval, state));
    return gtk_false;
}
fn onButtonKey(_: *GtkEventController, keyval: c_uint, _: c_uint, state: c_uint, data: ?*anyopaque) callconv(.c) gboolean {
    const w: *widget.Button = @ptrCast(@alignCast(data.?));
    w.notifyFocus(true);
    w.notifyKey(keyFromGtk(keyval, state));
    return gtk_false;
}
fn onTextInputKey(_: *GtkEventController, keyval: c_uint, _: c_uint, state: c_uint, data: ?*anyopaque) callconv(.c) gboolean {
    const w: *widget.TextInput = @ptrCast(@alignCast(data.?));
    w.notifyFocus(true);
    w.notifyKey(keyFromGtk(keyval, state));
    return gtk_false;
}
fn onTextAreaKey(_: *GtkEventController, keyval: c_uint, _: c_uint, state: c_uint, data: ?*anyopaque) callconv(.c) gboolean {
    const w: *widget.TextArea = @ptrCast(@alignCast(data.?));
    w.notifyFocus(true);
    w.notifyKey(keyFromGtk(keyval, state));
    return gtk_false;
}
fn onCheckboxKey(_: *GtkEventController, keyval: c_uint, _: c_uint, state: c_uint, data: ?*anyopaque) callconv(.c) gboolean {
    const w: *widget.Checkbox = @ptrCast(@alignCast(data.?));
    w.notifyFocus(true);
    w.notifyKey(keyFromGtk(keyval, state));
    return gtk_false;
}
fn onRadioKey(_: *GtkEventController, keyval: c_uint, _: c_uint, state: c_uint, data: ?*anyopaque) callconv(.c) gboolean {
    const w: *widget.RadioGroup = @ptrCast(@alignCast(data.?));
    w.notifyFocus(true);
    w.notifyKey(keyFromGtk(keyval, state));
    return gtk_false;
}
fn onDropdownKey(_: *GtkEventController, keyval: c_uint, _: c_uint, state: c_uint, data: ?*anyopaque) callconv(.c) gboolean {
    const w: *widget.Dropdown = @ptrCast(@alignCast(data.?));
    w.notifyFocus(true);
    w.notifyKey(keyFromGtk(keyval, state));
    return gtk_false;
}
fn onSliderKey(_: *GtkEventController, keyval: c_uint, _: c_uint, state: c_uint, data: ?*anyopaque) callconv(.c) gboolean {
    const w: *widget.Slider = @ptrCast(@alignCast(data.?));
    w.notifyFocus(true);
    w.notifyKey(keyFromGtk(keyval, state));
    return gtk_false;
}
fn onDateKey(_: *GtkEventController, keyval: c_uint, _: c_uint, state: c_uint, data: ?*anyopaque) callconv(.c) gboolean {
    const w: *widget.DatePicker = @ptrCast(@alignCast(data.?));
    w.notifyFocus(true);
    w.notifyKey(keyFromGtk(keyval, state));
    return gtk_false;
}
fn onTimeKey(_: *GtkEventController, keyval: c_uint, _: c_uint, state: c_uint, data: ?*anyopaque) callconv(.c) gboolean {
    const w: *widget.TimePicker = @ptrCast(@alignCast(data.?));
    w.notifyFocus(true);
    w.notifyKey(keyFromGtk(keyval, state));
    return gtk_false;
}
fn onDateTimeKey(_: *GtkEventController, keyval: c_uint, _: c_uint, state: c_uint, data: ?*anyopaque) callconv(.c) gboolean {
    const w: *widget.DateTimePicker = @ptrCast(@alignCast(data.?));
    w.notifyFocus(true);
    w.notifyKey(keyFromGtk(keyval, state));
    return gtk_false;
}

fn pointerPress(x: f64, y: f64) event.Pointer {
    return .{ .kind = .press, .button = 1, .x = @intFromFloat(x), .y = @intFromFloat(y) };
}

fn onLabelPointer(_: *GtkGesture, _: c_int, x: f64, y: f64, data: ?*anyopaque) callconv(.c) void {
    const w: *widget.Label = @ptrCast(@alignCast(data.?));
    w.pointer(pointerPress(x, y));
}
fn onButtonPointer(_: *GtkGesture, _: c_int, x: f64, y: f64, data: ?*anyopaque) callconv(.c) void {
    const w: *widget.Button = @ptrCast(@alignCast(data.?));
    w.pointer(pointerPress(x, y));
}
fn onTextInputPointer(_: *GtkGesture, _: c_int, x: f64, y: f64, data: ?*anyopaque) callconv(.c) void {
    const w: *widget.TextInput = @ptrCast(@alignCast(data.?));
    w.pointer(pointerPress(x, y));
}
fn onTextAreaPointer(_: *GtkGesture, _: c_int, x: f64, y: f64, data: ?*anyopaque) callconv(.c) void {
    const w: *widget.TextArea = @ptrCast(@alignCast(data.?));
    w.pointer(pointerPress(x, y));
}
fn onCheckboxPointer(_: *GtkGesture, _: c_int, x: f64, y: f64, data: ?*anyopaque) callconv(.c) void {
    const w: *widget.Checkbox = @ptrCast(@alignCast(data.?));
    w.pointer(pointerPress(x, y));
}
fn onRadioPointer(_: *GtkGesture, _: c_int, x: f64, y: f64, data: ?*anyopaque) callconv(.c) void {
    const w: *widget.RadioGroup = @ptrCast(@alignCast(data.?));
    w.pointer(pointerPress(x, y));
}
fn onDropdownPointer(_: *GtkGesture, _: c_int, x: f64, y: f64, data: ?*anyopaque) callconv(.c) void {
    const w: *widget.Dropdown = @ptrCast(@alignCast(data.?));
    w.pointer(pointerPress(x, y));
}
fn onSliderPointer(_: *GtkGesture, _: c_int, x: f64, y: f64, data: ?*anyopaque) callconv(.c) void {
    const w: *widget.Slider = @ptrCast(@alignCast(data.?));
    w.pointer(pointerPress(x, y));
}
fn onDatePointer(_: *GtkGesture, _: c_int, x: f64, y: f64, data: ?*anyopaque) callconv(.c) void {
    const w: *widget.DatePicker = @ptrCast(@alignCast(data.?));
    w.pointer(pointerPress(x, y));
}
fn onTimePointer(_: *GtkGesture, _: c_int, x: f64, y: f64, data: ?*anyopaque) callconv(.c) void {
    const w: *widget.TimePicker = @ptrCast(@alignCast(data.?));
    w.pointer(pointerPress(x, y));
}
fn onDateTimePointer(_: *GtkGesture, _: c_int, x: f64, y: f64, data: ?*anyopaque) callconv(.c) void {
    const w: *widget.DateTimePicker = @ptrCast(@alignCast(data.?));
    w.pointer(pointerPress(x, y));
}
