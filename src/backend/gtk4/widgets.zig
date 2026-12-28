//! Native peers. `realize` builds one for a widget and its children; `push`
//! redraws one from the widget's fields.
//!
//! `widget.native` is always the outermost GtkWidget, the one a parent holds.
//! When the control the user touches sits inside it, `setInner` records that.
//!
//! Peers whose rows come from a model (`List`, `Table`, `Tree`, ...) are
//! rebuilt from an idle callback, because a push often starts inside a signal
//! of a row the rebuild is about to destroy. Each keeps a hash of what it last
//! built, so a change of selection updates rows in place.

const std = @import("std");
const c = @import("c.zig");
const draw = @import("draw.zig");
const input = @import("input.zig");
const widget = @import("../../widget.zig");
const extra = @import("../../extra.zig");
const model = @import("../../model.zig");
const kind = @import("../../kind.zig");
const markup = @import("../../markup.zig");
const Widget = widget.Widget;

// --- Helpers --------------------------------------------------------------

pub fn cast(comptime T: type, data: ?*anyopaque) *T {
    return @ptrCast(@alignCast(data.?));
}

pub fn connect(instance: *anyopaque, signal: [*:0]const u8, handler: *const anyopaque, data: ?*anyopaque) void {
    _ = c.g_signal_connect_data(instance, signal, handler, data, null, 0);
}

fn native(w: anytype) *c.Widget {
    return @ptrCast(w.native.?);
}

pub fn innerOf(outer: *c.Widget) *c.Widget {
    return @ptrCast(c.g_object_get_data(outer, "zigui-inner") orelse return outer);
}

fn setInner(outer: *c.Widget, control: *c.Widget) void {
    c.g_object_set_data(outer, "zigui-inner", control);
}

fn inner(w: anytype) *c.Widget {
    return innerOf(native(w));
}

/// Stores a row or item number on a native widget; read back by `indexOf`.
fn setIndex(w: *c.Widget, index: usize) void {
    c.g_object_set_data(w, "zigui-index", @ptrFromInt(index + 1));
}

fn indexOf(w: *c.Widget) ?usize {
    const raw = @intFromPtr(c.g_object_get_data(w, "zigui-index"));
    return if (raw == 0) null else raw - 1;
}

/// While true, signals from children of `outer` are echoes of a push.
fn setBusy(outer: *c.Widget, busy: bool) void {
    c.g_object_set_data(outer, "zigui-busy", if (busy) outer else null);
}

fn isBusy(w: anytype) bool {
    const handle = w.native orelse return true;
    return c.g_object_get_data(handle, "zigui-busy") != null;
}

pub fn setMargin(w: *c.Widget, margin: c_int) void {
    c.gtk_widget_set_margin_top(w, margin);
    c.gtk_widget_set_margin_bottom(w, margin);
    c.gtk_widget_set_margin_start(w, margin);
    c.gtk_widget_set_margin_end(w, margin);
}

pub fn marginOf(node: Widget) u16 {
    return switch (node) {
        inline else => |w| if (@hasField(@TypeOf(w.*), "margin")) w.margin else 0,
    };
}

fn orient(orientation: widget.Orientation) c_int {
    return if (orientation == .horizontal) c.horizontal else c.vertical;
}

/// `&File` to `_File`, in a buffer that lives as long as the call needs it.
const Caption = struct {
    buf: [512]u8 = undefined,

    fn mnemonic(self: *Caption, text: [:0]const u8) [*:0]const u8 {
        return widget.nativeCaption(&self.buf, text, '_').ptr;
    }

    fn plain(self: *Caption, text: [:0]const u8) [*:0]const u8 {
        return widget.nativeCaption(&self.buf, text, null).ptr;
    }
};

/// Turns a method into a signal handler `fn (instance, data)`.
fn call(comptime T: type, comptime method: fn (*T) void) *const anyopaque {
    return @ptrCast(&struct {
        fn handler(_: *anyopaque, data: ?*anyopaque) callconv(.c) void {
            method(cast(T, data));
        }
    }.handler);
}

/// Turns a function of the instance and the widget into a signal handler.
fn callWith(comptime T: type, comptime function: fn (*c.Widget, *T) void) *const anyopaque {
    return @ptrCast(&struct {
        fn handler(instance: *c.Widget, data: ?*anyopaque) callconv(.c) void {
            function(instance, cast(T, data));
        }
    }.handler);
}

/// Same, for `notify::property`, which passes the property in between.
fn callNotify(comptime T: type, comptime function: fn (*c.Widget, *T) void) *const anyopaque {
    return @ptrCast(&struct {
        fn handler(instance: *c.Widget, _: ?*anyopaque, data: ?*anyopaque) callconv(.c) void {
            function(instance, cast(T, data));
        }
    }.handler);
}

/// Runs `rebuild` once from the main loop, however often it is asked for.
fn later(comptime T: type, w: *T, comptime rebuild: fn (*T) void) void {
    const outer = native(w);
    if (c.g_object_get_data(outer, "zigui-later") != null) return;
    c.g_object_set_data(outer, "zigui-later", outer);
    _ = c.g_idle_add(&struct {
        fn idle(data: ?*anyopaque) callconv(.c) c.gboolean {
            const self = cast(T, data);
            if (self.native) |handle| {
                c.g_object_set_data(handle, "zigui-later", null);
                rebuild(self);
            }
            return c.no;
        }
    }.idle, w);
}

/// Records `hash` as what `outer` now shows. False if it already did.
fn changedShape(outer: *c.Widget, hash: u64) bool {
    const value: ?*anyopaque = @ptrFromInt(@as(usize, @truncate(hash)) | 1);
    if (c.g_object_get_data(outer, "zigui-shape") == value) return false;
    c.g_object_set_data(outer, "zigui-shape", value);
    return true;
}

fn hashText(hasher: *std.hash.Wyhash, text: []const u8) void {
    hasher.update(std.mem.asBytes(&text.len));
    hasher.update(text);
}

fn clearBox(box: *c.Widget) void {
    while (c.gtk_widget_get_first_child(box)) |child| c.gtk_box_remove(box, child);
}

fn clearList(list: *c.Widget) void {
    while (c.gtk_list_box_get_row_at_index(list, 0)) |row| c.gtk_list_box_remove(list, row);
}

/// Forgets the native handles of `node` and its children, because the native
/// widgets are gone or about to be.
pub fn forget(node: Widget) void {
    switch (node) {
        .radio_group => |g| @memset(g.option_natives, null),
        .date_picker => |p| @memset(&p.part_natives, null),
        .time_picker => |p| @memset(&p.part_natives, null),
        .date_time_picker => |p| @memset(&p.part_natives, null),
        .form => |f| @memset(f.caption_natives, null),
        else => {},
    }
    switch (node) {
        inline else => |w| w.native = null,
    }
    const Visit = struct {
        fn visit(_: void, child: Widget) void {
            forget(child);
        }
    };
    widget.forEachChild(node, {}, Visit.visit);
}

/// A list box that scrolls once it is taller than a screenful of rows.
fn scrolledList() struct { *c.Widget, *c.Widget } {
    const list = c.gtk_list_box_new();
    const scrolled = c.gtk_scrolled_window_new();
    c.gtk_scrolled_window_set_propagate_natural_height(scrolled, c.yes);
    c.gtk_scrolled_window_set_propagate_natural_width(scrolled, c.yes);
    c.gtk_scrolled_window_set_max_content_height(scrolled, 320);
    c.gtk_scrolled_window_set_has_frame(scrolled, c.yes);
    c.gtk_scrolled_window_set_child(scrolled, list);
    setInner(scrolled, list);
    return .{ scrolled, list };
}

/// Button content: icon, then caption.
fn setButtonFace(target: *c.Widget, icon: [:0]const u8, caption: [:0]const u8) void {
    var buf: Caption = .{};
    const text = c.gtk_label_new(null);
    c.gtk_label_set_text_with_mnemonic(text, buf.mnemonic(caption));
    c.gtk_label_set_mnemonic_widget(text, target);
    if (icon.len == 0) return c.gtk_button_set_child(target, text);
    const face = c.gtk_box_new(c.horizontal, 6);
    c.gtk_widget_set_halign(face, 3);
    c.gtk_box_append(face, c.gtk_image_new_from_file(icon.ptr));
    if (caption.len > 0) c.gtk_box_append(face, text);
    c.gtk_button_set_child(target, face);
}

// --- Realize --------------------------------------------------------------

pub fn realize(node: Widget) *c.Widget {
    const g = switch (node) {
        .label => |w| label(w),
        .button => |w| button(w),
        .text_input => |w| textInput(w),
        .text_area => |w| textArea(w),
        .checkbox => |w| checkbox(w),
        .radio_group => |w| radioGroup(w),
        .dropdown => |w| dropdown(w),
        .slider => |w| slider(w),
        .date_picker => |w| spinRow(w, &.{ .{ 1, 9999 }, .{ 1, 12 }, .{ 1, 31 } }, &.{ w.year, w.month, w.day }, callWith(widget.DatePicker, onDate)),
        .time_picker => |w| spinRow(w, &.{ .{ 0, 23 }, .{ 0, 59 }, .{ 0, 59 } }, &.{ w.hour, w.minute, w.second }, callWith(widget.TimePicker, onTime)),
        .date_time_picker => |w| spinRow(
            w,
            &.{ .{ 1, 9999 }, .{ 1, 12 }, .{ 1, 31 }, .{ 0, 23 }, .{ 0, 59 }, .{ 0, 59 } },
            &.{ w.year, w.month, w.day, w.hour, w.minute, w.second },
            callWith(widget.DateTimePicker, onDateTime),
        ),
        .box => |w| linearBox(w),
        .form => |w| form(w),
        .spin_box => |w| spinBox(w),
        .double_spin_box => |w| doubleSpinBox(w),
        .progress_bar => |w| progressBar(w),
        .scroll_bar => |w| scrollBar(w),
        .dial => |w| draw.dial(w),
        .toggle_switch => |w| toggleSwitch(w),
        .tool_button => |w| toolButton(w),
        .command_link => |w| commandLink(w),
        .round_button => |w| roundButton(w),
        .delay_button => |w| delayButton(w),
        .lcd_number => |w| lcdNumber(w),
        .search_field => |w| searchField(w),
        .font_combo => |w| fontCombo(w),
        .key_sequence => |w| keySequence(w),
        .range_slider => |w| draw.rangeSlider(w),
        .scroll_indicator => |w| draw.scrollIndicator(w),
        .busy_indicator => |w| busyIndicator(w),
        .page_indicator => |w| draw.pageIndicator(w),
        .grid => |w| grid(w),
        .spacer => |w| spacer(w),
        .frame => |w| frame(w),
        .group_box => |w| groupBox(w),
        .pane => |w| pane(w),
        .stack => |w| pageStack(w, w.children, w.current, 0),
        .tab_bar => |w| tabBar(w),
        .tab_widget => |w| tabWidget(w),
        .tool_box => |w| toolBox(w),
        .splitter => |w| splitter(w),
        .scroll_area => |w| scrollArea(w),
        .size_grip => |w| draw.sizeGrip(w),
        .list => |w| listView(w),
        .table => |w| tableView(w),
        .tree => |w| treeView(w),
        .column_view => |w| columnView(w),
        .undo_view => |w| undoView(w),
        .dialog_button_box => |w| dialogButtons(w),
        .menu_bar => |w| menuBar(w),
        .menu => |w| menuButton(w),
        .tool_bar => |w| toolBar(w),
        .status_bar => |w| statusBar(w),
        .dock => |w| dock(w),
        .tab_button => |w| tabButton(w),
        .drawer => |w| drawer(w),
        .page => |w| page(w),
        .stack_view => |w| pageStack(w, w.pages, w.pages.len -| 1, 6),
        .swipe_view => |w| swipeView(w),
        .popup => |w| popup(w),
        .tumbler => |w| tumbler(w),
        .text_edit => |w| textEdit(w),
        .text_browser => |w| textBrowser(w),
        .calendar => |w| calendar(w),
        .month_grid => |w| monthGrid(w),
        .day_of_week_row => |w| dayOfWeekRow(w),
        .week_number_column => |w| weekNumbers(w),
        .rubber_band => |w| rubberBand(w),
        .mdi_area => |w| mdiArea(w),
        .focus_frame => |w| focusFrame(w),
        .graphics_view => |w| draw.graphicsView(w),
        .gpu_view => |w| gpuView(w),
        .main_window => |w| mainWindow(w),
        .wizard => |w| wizard(w),
    };
    applyChrome(node, g);
    input.attach(node, g);
    return g;
}

fn applyChrome(node: Widget, g: *c.Widget) void {
    const target = innerOf(g);
    switch (node) {
        inline else => |w| {
            const T = @TypeOf(w.*);
            if (w.tooltip.len > 0) c.gtk_widget_set_tooltip_text(g, w.tooltip.ptr);
            if (@hasField(T, "enabled") and !w.enabled) c.gtk_widget_set_sensitive(g, c.no);
            if (@hasField(T, "valid") and !w.valid) c.gtk_widget_add_css_class(g, "error");
            if (@hasField(T, "margin")) if (w.margin > 0) setMargin(g, w.margin);
            if (@hasField(T, "h_policy")) if (w.h_policy == .expand) c.gtk_widget_set_hexpand(g, c.yes);
            if (@hasField(T, "v_policy")) if (w.v_policy == .expand) c.gtk_widget_set_vexpand(g, c.yes);
            if (@hasField(T, "accessible_name")) if (w.accessible_name.len > 0) {
                const property_label: c_int = 4;
                c.gtk_accessible_update_property(target, property_label, w.accessible_name.ptr, @as(c_int, -1));
            };
            if (@hasField(T, "cursor")) switch (w.cursor) {
                .arrow => {},
                .hand => c.gtk_widget_set_cursor_from_name(target, "pointer"),
                // Text fields already have it, and only over the text.
                .text => {},
                .wait => c.gtk_widget_set_cursor_from_name(target, "wait"),
            };
        },
    }
}

// --- Push -----------------------------------------------------------------

pub fn push(node: Widget) void {
    switch (node) {
        .spin_box => |w| c.gtk_spin_button_set_value(native(w), @floatFromInt(w.value)),
        .double_spin_box => |w| c.gtk_spin_button_set_value(native(w), w.value),
        .progress_bar => |w| syncProgress(w),
        .scroll_bar => |w| configureScrollBar(w, c.gtk_scrollbar_get_adjustment(native(w))),
        .toggle_switch => |w| c.gtk_switch_set_active(inner(w), c.boolean(w.checked)),
        .busy_indicator => |w| if (w.running) c.gtk_spinner_start(native(w)) else c.gtk_spinner_stop(native(w)),
        .search_field => |w| c.gtk_editable_set_text(native(w), w.value.ptr),
        .key_sequence => |w| c.gtk_editable_set_text(native(w), w.sequence.ptr),
        .font_combo => |w| c.gtk_drop_down_set_selected(native(w), @intCast(w.selected)),
        .dial, .range_slider, .scroll_indicator, .page_indicator, .graphics_view => c.gtk_widget_queue_draw(@ptrCast(widget.nativeOf(node).?)),
        .lcd_number => |w| syncLcd(w),
        .group_box => |w| syncGroup(w),
        .stack => |w| showPage(native(w), w.children, w.current),
        .tab_bar => |w| syncTabs(w),
        .tool_box => |w| syncToolBox(w),
        .splitter => |w| placeSplit(native(w), w),
        .scroll_area => |w| syncScroll(w),
        .list => |w| later(extra.List, w, syncList),
        .table => |w| later(extra.Table, w, syncTable),
        .tree => |w| later(extra.Tree, w, syncTree),
        .column_view => |w| later(extra.ColumnView, w, syncColumns),
        .undo_view => |w| later(extra.UndoView, w, syncUndo),
        .tool_bar => |w| later(extra.ToolBar, w, syncToolBar),
        .status_bar => |w| c.gtk_label_set_text(native(w), w.currentText().ptr),
        .drawer => |w| c.gtk_revealer_set_reveal_child(native(w), c.boolean(w.open_flag)),
        .stack_view => |w| syncStackView(w),
        .swipe_view => |w| showPage(native(w), w.children, w.current),
        .popup => |w| syncPopup(w),
        .tumbler => |w| syncTumbler(w),
        .text_edit => |w| syncTextEdit(w),
        .calendar => |w| syncCalendar(w),
        .rubber_band => |w| syncBand(w),
        .mdi_area => |w| syncMdi(w),
        .focus_frame => |w| syncFocusFrame(w),
        .wizard => |w| syncWizard(w),
        .main_window => |w| later(extra.MainWindow, w, syncDocks),
        else => {},
    }
}

// --- Labels, buttons and fields -------------------------------------------

fn label(w: *widget.Label) *c.Widget {
    var buf: Caption = .{};
    const text = c.gtk_label_new(null);
    c.gtk_label_set_text_with_mnemonic(text, buf.mnemonic(w.text));
    if (w.wrap) c.gtk_label_set_wrap(text, c.yes);
    c.gtk_label_set_xalign(text, alignment(w.h_align));
    c.gtk_label_set_yalign(text, alignment(w.v_align));
    if (w.image_path.len == 0) {
        w.native = text;
        return text;
    }
    const box = c.gtk_box_new(c.vertical, 4);
    c.gtk_box_append(box, c.gtk_picture_new_for_filename(w.image_path.ptr));
    c.gtk_box_append(box, text);
    c.gtk_widget_set_visible(text, c.boolean(w.text.len > 0));
    setInner(box, text);
    w.native = box;
    return box;
}

fn alignment(a: kind.Align) f32 {
    return switch (a) {
        .start => 0,
        .center => 0.5,
        .end => 1,
    };
}

pub fn setLabelText(w: *widget.Label, text: [:0]const u8) void {
    var buf: Caption = .{};
    c.gtk_label_set_text_with_mnemonic(inner(w), buf.mnemonic(text));
    c.gtk_widget_set_visible(inner(w), c.boolean(text.len > 0 or w.image_path.len == 0));
}

fn button(w: *widget.Button) *c.Widget {
    const b = c.gtk_button_new();
    setButtonFace(b, w.icon_path, w.label);
    if (w.default) c.gtk_widget_add_css_class(b, "suggested-action");
    connect(b, "clicked", call(widget.Button, widget.Button.click), w);
    w.native = b;
    return b;
}

fn textInput(w: *widget.TextInput) *c.Widget {
    const entry = c.gtk_entry_new();
    w.native = entry;
    if (w.placeholder.len > 0) c.gtk_entry_set_placeholder_text(entry, w.placeholder.ptr);
    c.gtk_entry_set_visibility(entry, c.boolean(w.echo == .normal));
    if (w.echo == .no_echo) c.gtk_entry_set_invisible_char(entry, 0);
    if (w.max_length > 0) c.gtk_entry_set_max_length(entry, @intCast(w.max_length));
    c.gtk_editable_set_editable(entry, c.boolean(!w.read_only));
    c.gtk_entry_set_activates_default(entry, c.yes);
    if (w.value.len > 0) c.gtk_editable_set_text(entry, w.value.ptr);
    connect(entry, "changed", callWith(widget.TextInput, onEntryChanged), w);
    if (w.echo == .password_on_edit) {
        const focus = c.gtk_event_controller_focus_new();
        connect(focus, "enter", call(widget.TextInput, revealText), w);
        connect(focus, "leave", call(widget.TextInput, maskText), w);
        c.gtk_widget_add_controller(entry, focus);
    }
    if (w.completions.len > 0) {
        const popover = c.gtk_popover_new();
        c.gtk_popover_set_autohide(popover, c.no);
        c.gtk_popover_set_has_arrow(popover, c.no);
        attachPopover(entry, popover);
        c.g_object_set_data(entry, "zigui-popover", popover);
    }
    return entry;
}

fn revealText(w: *widget.TextInput) void {
    c.gtk_entry_set_visibility(native(w), c.yes);
}

fn maskText(w: *widget.TextInput) void {
    c.gtk_entry_set_visibility(native(w), c.no);
}

fn onEntryChanged(entry: *c.Widget, w: *widget.TextInput) void {
    const typed = !w.suppress_change;
    w.notifyChanged(std.mem.span(c.gtk_editable_get_text(entry)));
    if (typed and w.completions.len > 0) offerCompletions(entry, w);
}

fn offerCompletions(entry: *c.Widget, w: *widget.TextInput) void {
    const popover: *c.Widget = @ptrCast(c.g_object_get_data(entry, "zigui-popover") orelse return);
    const box = c.gtk_box_new(c.vertical, 0);
    var shown: usize = 0;
    for (w.completions, 0..) |item, i| {
        if (shown == 8) break;
        if (w.value.len == 0 or !std.mem.startsWith(u8, item, w.value) or item.len == w.value.len) continue;
        const row = c.gtk_button_new_with_label(item.ptr);
        c.gtk_widget_add_css_class(row, "flat");
        c.gtk_widget_set_focusable(row, c.no);
        setIndex(row, i);
        connect(row, "clicked", callWith(widget.TextInput, onCompletion), w);
        c.gtk_box_append(box, row);
        shown += 1;
    }
    c.gtk_popover_set_child(popover, box);
    if (shown > 0) c.gtk_popover_popup(popover) else c.gtk_popover_popdown(popover);
}

fn onCompletion(row: *c.Widget, w: *widget.TextInput) void {
    const index = indexOf(row) orelse return;
    const entry = native(w);
    if (c.g_object_get_data(entry, "zigui-popover")) |popover| c.gtk_popover_popdown(@ptrCast(popover));
    w.chooseCompletion(index);
    setInputText(w, w.value);
    c.gtk_editable_set_position(entry, -1);
}

pub fn setInputText(w: *widget.TextInput, text: [:0]const u8) void {
    const was = w.suppress_change;
    w.suppress_change = true;
    defer w.suppress_change = was;
    c.gtk_editable_set_text(native(w), text.ptr);
}

fn textArea(w: *widget.TextArea) *c.Widget {
    const view = c.gtk_text_view_new();
    const buffer = c.gtk_text_view_get_buffer(view);
    if (w.value.len > 0) c.gtk_text_buffer_set_text(buffer, w.value.ptr, -1);
    connect(buffer, "changed", @ptrCast(&bufferHandler(widget.TextArea)), w);
    w.native = scrolledText(view);
    return native(w);
}

fn scrolledText(view: *c.Widget) *c.Widget {
    const wrap_word_char: c_int = 3;
    c.gtk_text_view_set_wrap_mode(view, wrap_word_char);
    c.gtk_text_view_set_left_margin(view, 6);
    c.gtk_text_view_set_top_margin(view, 6);
    const scrolled = c.gtk_scrolled_window_new();
    c.gtk_scrolled_window_set_child(scrolled, view);
    c.gtk_scrolled_window_set_min_content_height(scrolled, 80);
    c.gtk_scrolled_window_set_has_frame(scrolled, c.yes);
    setInner(scrolled, view);
    return scrolled;
}

fn bufferHandler(comptime T: type) fn (*c.TextBuffer, ?*anyopaque) callconv(.c) void {
    return struct {
        fn handler(buffer: *c.TextBuffer, data: ?*anyopaque) callconv(.c) void {
            const text = bufferText(buffer);
            defer c.g_free(text);
            cast(T, data).notifyChanged(std.mem.span(text));
        }
    }.handler;
}

fn bufferText(buffer: *c.TextBuffer) [*:0]u8 {
    var start: c.TextIter = .{};
    var end: c.TextIter = .{};
    c.gtk_text_buffer_get_start_iter(buffer, &start);
    c.gtk_text_buffer_get_end_iter(buffer, &end);
    return c.gtk_text_buffer_get_text(buffer, &start, &end, c.no);
}

pub fn setTextAreaText(w: *widget.TextArea, text: [:0]const u8) void {
    c.gtk_text_buffer_set_text(c.gtk_text_view_get_buffer(inner(w)), text.ptr, -1);
}

fn checkbox(w: *widget.Checkbox) *c.Widget {
    var buf: Caption = .{};
    const b = c.gtk_check_button_new_with_mnemonic(buf.mnemonic(w.label));
    w.native = b;
    c.gtk_check_button_set_active(b, c.boolean(w.checked));
    connect(b, "toggled", callWith(widget.Checkbox, onChecked), w);
    return b;
}

fn onChecked(b: *c.Widget, w: *widget.Checkbox) void {
    w.notifyToggled(c.gtk_check_button_get_active(b) != c.no);
}

pub fn setCheckboxChecked(w: *widget.Checkbox, checked: bool) void {
    c.gtk_check_button_set_active(native(w), c.boolean(checked));
}

fn radioGroup(w: *widget.RadioGroup) *c.Widget {
    const box = c.gtk_box_new(c.vertical, 4);
    w.native = box;
    var leader: ?*c.Widget = null;
    for (w.items, 0..) |item, i| {
        const radio = c.gtk_check_button_new_with_label(item.ptr);
        if (leader) |first| c.gtk_check_button_set_group(radio, first) else leader = radio;
        if (w.selected == i) c.gtk_check_button_set_active(radio, c.yes);
        setIndex(radio, i);
        w.option_natives[i] = radio;
        connect(radio, "toggled", callWith(widget.RadioGroup, onRadio), w);
        c.gtk_box_append(box, radio);
    }
    return box;
}

fn onRadio(radio: *c.Widget, w: *widget.RadioGroup) void {
    if (c.gtk_check_button_get_active(radio) != c.no) w.notifySelected(indexOf(radio).?);
}

pub fn setRadioSelected(w: *widget.RadioGroup, index: usize) void {
    if (index >= w.option_natives.len) return;
    if (w.option_natives[index]) |handle| c.gtk_check_button_set_active(@ptrCast(handle), c.yes);
}

fn dropdown(w: *widget.Dropdown) *c.Widget {
    if (w.editable) return editableDropdown(w);
    const menu = c.gtk_drop_down_new_from_strings(w.items_c.ptr);
    w.native = menu;
    if (w.items.len > 0) c.gtk_drop_down_set_selected(menu, @intCast(w.selected));
    connect(menu, "notify::selected", callNotify(widget.Dropdown, onDropdown), w);
    return menu;
}

fn onDropdown(menu: *c.Widget, w: *widget.Dropdown) void {
    const selected = c.gtk_drop_down_get_selected(menu);
    if (selected != c.invalid_position) w.notifySelected(selected);
}

/// GtkDropDown cannot be typed into, so this is an entry with a menu.
fn editableDropdown(w: *widget.Dropdown) *c.Widget {
    const box = c.gtk_box_new(c.horizontal, 0);
    c.gtk_widget_add_css_class(box, "linked");
    const entry = c.gtk_entry_new();
    c.gtk_widget_set_hexpand(entry, c.yes);
    c.gtk_editable_set_text(entry, w.text.ptr);
    c.gtk_box_append(box, entry);
    const menu = c.gtk_menu_button_new();
    const popover = c.gtk_popover_new();
    const items = c.gtk_box_new(c.vertical, 0);
    for (w.items, 0..) |item, i| {
        const row = c.gtk_button_new_with_label(item.ptr);
        c.gtk_widget_add_css_class(row, "flat");
        setIndex(row, i);
        connect(row, "clicked", callWith(widget.Dropdown, onEditableItem), w);
        c.gtk_box_append(items, row);
    }
    c.gtk_popover_set_child(popover, items);
    c.gtk_menu_button_set_popover(menu, popover);
    c.gtk_box_append(box, menu);
    setInner(box, entry);
    w.native = box;
    connect(entry, "changed", callWith(widget.Dropdown, onDropdownTyped), w);
    return box;
}

fn onDropdownTyped(entry: *c.Widget, w: *widget.Dropdown) void {
    w.typeText(std.mem.span(c.gtk_editable_get_text(entry)));
}

fn onEditableItem(row: *c.Widget, w: *widget.Dropdown) void {
    popdownAncestors(row);
    const index = indexOf(row) orelse return;
    w.select(index);
    w.suppress_change = true;
    defer w.suppress_change = false;
    setDropdownSelected(w, index);
}

pub fn setDropdownSelected(w: *widget.Dropdown, index: usize) void {
    if (w.editable) return c.gtk_editable_set_text(inner(w), w.text.ptr);
    c.gtk_drop_down_set_selected(native(w), @intCast(index));
}

fn slider(w: *widget.Slider) *c.Widget {
    const scale = c.gtk_scale_new_with_range(c.horizontal, w.min, w.max, w.step);
    c.gtk_scale_set_draw_value(scale, c.yes);
    w.native = scale;
    c.gtk_range_set_value(scale, w.value);
    connect(scale, "value-changed", callWith(widget.Slider, onSlider), w);
    return scale;
}

fn onSlider(scale: *c.Widget, w: *widget.Slider) void {
    w.notifyValue(c.gtk_range_get_value(scale));
}

pub fn setSliderValue(w: *widget.Slider, value: f64) void {
    c.gtk_range_set_value(native(w), value);
}

// --- Dates and times ------------------------------------------------------

fn spinRow(w: anytype, ranges: []const [2]f64, values: []const u16, handler: *const anyopaque) *c.Widget {
    const box = c.gtk_box_new(c.horizontal, 4);
    w.native = box;
    for (ranges, values, 0..) |range, value, i| {
        const spin = c.gtk_spin_button_new_with_range(range[0], range[1], 1);
        c.gtk_spin_button_set_value(spin, @floatFromInt(value));
        c.gtk_box_append(box, spin);
        w.part_natives[i] = spin;
    }
    // Connected last: every part exists by the time one reports a change.
    for (w.part_natives) |spin| connect(spin.?, "value-changed", handler, w);
    return box;
}

fn part(comptime T: type, parts: []const ?*anyopaque, index: usize) T {
    return @intFromFloat(c.gtk_spin_button_get_value(@ptrCast(parts[index].?)));
}

fn setParts(parts: []const ?*anyopaque, values: []const u16) void {
    for (parts, values) |handle, value| {
        if (handle) |spin| c.gtk_spin_button_set_value(@ptrCast(spin), @floatFromInt(value));
    }
}

fn onDate(_: *c.Widget, w: *widget.DatePicker) void {
    if (w.suppress_change) return;
    const p = &w.part_natives;
    const year = part(u16, p, 0);
    const month = part(u8, p, 1);
    const day = part(u8, p, 2);
    if (widget.validDate(year, month, day)) return w.notifyDate(year, month, day);
    w.suppress_change = true;
    defer w.suppress_change = false;
    setDate(w, w.year, w.month, w.day);
}

fn onTime(_: *c.Widget, w: *widget.TimePicker) void {
    const p = &w.part_natives;
    w.notifyTime(part(u8, p, 0), part(u8, p, 1), part(u8, p, 2));
}

fn onDateTime(_: *c.Widget, w: *widget.DateTimePicker) void {
    if (w.suppress_change) return;
    const p = &w.part_natives;
    const year = part(u16, p, 0);
    const month = part(u8, p, 1);
    const day = part(u8, p, 2);
    if (widget.validDate(year, month, day)) {
        return w.notifyDateTime(year, month, day, part(u8, p, 3), part(u8, p, 4), part(u8, p, 5));
    }
    w.suppress_change = true;
    defer w.suppress_change = false;
    setDateTime(w, w.year, w.month, w.day, w.hour, w.minute, w.second);
}

pub fn setDate(w: *widget.DatePicker, year: u16, month: u8, day: u8) void {
    setParts(&w.part_natives, &.{ year, month, day });
}

pub fn setTime(w: *widget.TimePicker, hour: u8, minute: u8, second: u8) void {
    setParts(&w.part_natives, &.{ hour, minute, second });
}

pub fn setDateTime(w: *widget.DateTimePicker, year: u16, month: u8, day: u8, hour: u8, minute: u8, second: u8) void {
    setParts(&w.part_natives, &.{ year, month, day, hour, minute, second });
}

// --- Box and Form ---------------------------------------------------------

fn linearBox(w: *widget.Box) *c.Widget {
    const box = c.gtk_box_new(orient(w.orientation), w.spacing);
    w.native = box;
    for (w.children) |child| c.gtk_box_append(box, realize(child));
    return box;
}

pub fn appendBoxChild(w: *widget.Box, child: Widget) void {
    c.gtk_box_append(native(w), realize(child));
}

pub fn removeBoxChild(w: *widget.Box, child: Widget) void {
    const handle = widget.nativeOf(child) orelse return;
    forget(child);
    c.gtk_box_remove(native(w), @ptrCast(handle));
}

fn form(w: *widget.Form) *c.Widget {
    const g = c.gtk_grid_new();
    c.gtk_grid_set_row_spacing(g, w.row_spacing);
    c.gtk_grid_set_column_spacing(g, w.column_spacing);
    w.native = g;
    if (w.arena) |arena| {
        w.caption_natives = arena.alloc(?*anyopaque, w.rows.len) catch &.{};
        @memset(w.caption_natives, null);
    }
    for (w.rows, 0..) |row, i| attachFormRow(w, row, i);
    return g;
}

fn attachFormRow(w: *widget.Form, row: widget.Form.Row, index: usize) void {
    const g = native(w);
    const field = realize(row.field);
    c.gtk_widget_set_hexpand(field, c.yes);
    if (row.span) return c.gtk_grid_attach(g, field, 0, @intCast(index), 2, 1);
    var buf: Caption = .{};
    const caption = c.gtk_label_new(null);
    c.gtk_label_set_text_with_mnemonic(caption, buf.mnemonic(row.label));
    c.gtk_label_set_mnemonic_widget(caption, innerOf(field));
    c.gtk_label_set_xalign(caption, 0);
    c.gtk_grid_attach(g, caption, 0, @intCast(index), 1, 1);
    c.gtk_grid_attach(g, field, 1, @intCast(index), 1, 1);
    if (index < w.caption_natives.len) w.caption_natives[index] = caption;
}

pub fn appendFormRow(w: *widget.Form, row: widget.Form.Row) void {
    attachFormRow(w, row, w.rows.len - 1);
}

pub fn removeFormRow(w: *widget.Form, index: usize) void {
    forget(w.rows[index].field);
    // Closes the gap too, so grid rows keep matching `rows`.
    c.gtk_grid_remove_row(native(w), @intCast(index));
}

// --- Basic controls -------------------------------------------------------

fn spinBox(w: *extra.SpinBox) *c.Widget {
    const spin = c.gtk_spin_button_new_with_range(@floatFromInt(w.min), @floatFromInt(w.max), @floatFromInt(w.step));
    c.gtk_spin_button_set_value(spin, @floatFromInt(w.value));
    w.native = spin;
    connect(spin, "value-changed", callWith(extra.SpinBox, onSpin), w);
    return spin;
}

fn onSpin(spin: *c.Widget, w: *extra.SpinBox) void {
    w.notifyValue(@intFromFloat(@round(c.gtk_spin_button_get_value(spin))));
}

fn doubleSpinBox(w: *extra.DoubleSpinBox) *c.Widget {
    const spin = c.gtk_spin_button_new_with_range(w.min, w.max, w.step);
    c.gtk_spin_button_set_digits(spin, w.decimals);
    c.gtk_spin_button_set_value(spin, w.value);
    w.native = spin;
    connect(spin, "value-changed", callWith(extra.DoubleSpinBox, onDoubleSpin), w);
    return spin;
}

fn onDoubleSpin(spin: *c.Widget, w: *extra.DoubleSpinBox) void {
    w.notifyValue(c.gtk_spin_button_get_value(spin));
}

fn progressBar(w: *extra.ProgressBar) *c.Widget {
    const bar = c.gtk_progress_bar_new();
    c.gtk_widget_set_valign(bar, 3);
    w.native = bar;
    syncProgress(w);
    return bar;
}

fn syncProgress(w: *extra.ProgressBar) void {
    const bar = native(w);
    if (!w.indeterminate) {
        const span = w.max - w.min;
        return c.gtk_progress_bar_set_fraction(bar, if (span == 0) 0 else (w.value - w.min) / span);
    }
    if (c.g_object_get_data(bar, "zigui-pulse") != null) return;
    c.g_object_set_data(bar, "zigui-pulse", bar);
    _ = c.g_timeout_add(100, &pulse, w);
}

fn pulse(data: ?*anyopaque) callconv(.c) c.gboolean {
    const w = cast(extra.ProgressBar, data);
    const handle = w.native orelse return c.no;
    if (w.indeterminate) {
        c.gtk_progress_bar_pulse(@ptrCast(handle));
        return c.yes;
    }
    c.g_object_set_data(handle, "zigui-pulse", null);
    syncProgress(w);
    return c.no;
}

fn scrollBar(w: *extra.ScrollBar) *c.Widget {
    const adjustment = c.gtk_adjustment_new(0, 0, 0, 0, 0, 0);
    const bar = c.gtk_scrollbar_new(orient(w.orientation), adjustment);
    if (w.orientation == .vertical) {
        c.gtk_widget_set_size_request(bar, -1, 80);
    } else {
        c.gtk_widget_set_size_request(bar, 80, -1);
        c.gtk_widget_set_valign(bar, 3);
    }
    w.native = bar;
    configureScrollBar(w, adjustment);
    connect(adjustment, "value-changed", @ptrCast(&onScrollBar), w);
    return bar;
}

fn configureScrollBar(w: *extra.ScrollBar, adjustment: *c.Adjustment) void {
    // GTK stops at `upper - page`; ours runs the full min..max.
    const step = @max((w.max - w.min) / 100, 0.01);
    c.gtk_adjustment_configure(adjustment, w.value, w.min, w.max + w.page, step, @max(w.page, step), w.page);
}

fn onScrollBar(adjustment: *c.Adjustment, data: ?*anyopaque) callconv(.c) void {
    cast(extra.ScrollBar, data).notifyValue(c.gtk_adjustment_get_value(adjustment));
}

fn toggleSwitch(w: *extra.Switch) *c.Widget {
    const sw = c.gtk_switch_new();
    c.gtk_switch_set_active(sw, c.boolean(w.checked));
    c.gtk_widget_set_valign(sw, 3);
    c.gtk_widget_set_halign(sw, 1);
    connect(sw, "notify::active", callNotify(extra.Switch, onSwitch), w);
    const box = c.gtk_box_new(c.horizontal, 8);
    c.gtk_box_append(box, sw);
    if (w.label.len > 0) {
        var buf: Caption = .{};
        const text = c.gtk_label_new(null);
        c.gtk_label_set_text_with_mnemonic(text, buf.mnemonic(w.label));
        c.gtk_label_set_mnemonic_widget(text, sw);
        c.gtk_box_append(box, text);
    }
    setInner(box, sw);
    w.native = box;
    return box;
}

fn onSwitch(sw: *c.Widget, w: *extra.Switch) void {
    w.notifyToggled(c.gtk_switch_get_active(sw) != c.no);
}

fn toolButton(w: *extra.ToolButton) *c.Widget {
    const b = c.gtk_button_new();
    setButtonFace(b, w.icon_path, w.label);
    c.gtk_widget_add_css_class(b, "flat");
    connect(b, "clicked", call(extra.ToolButton, extra.ToolButton.click), w);
    w.native = b;
    return b;
}

fn commandLink(w: *extra.CommandLinkButton) *c.Widget {
    const b = c.gtk_button_new();
    const box = c.gtk_box_new(c.vertical, 2);
    const title = c.gtk_label_new(w.title.ptr);
    c.gtk_label_set_xalign(title, 0);
    c.gtk_widget_add_css_class(title, "zigui-current");
    c.gtk_box_append(box, title);
    if (w.description.len > 0) {
        const description = c.gtk_label_new(w.description.ptr);
        c.gtk_label_set_xalign(description, 0);
        c.gtk_label_set_wrap(description, c.yes);
        c.gtk_widget_add_css_class(description, "zigui-dim");
        c.gtk_box_append(box, description);
    }
    c.gtk_button_set_child(b, box);
    c.gtk_widget_add_css_class(b, "flat");
    connect(b, "clicked", call(extra.CommandLinkButton, extra.CommandLinkButton.click), w);
    w.native = b;
    return b;
}

fn roundButton(w: *extra.RoundButton) *c.Widget {
    const b = c.gtk_button_new_with_label(w.label.ptr);
    c.gtk_widget_add_css_class(b, "circular");
    c.gtk_widget_set_halign(b, 1);
    connect(b, "clicked", call(extra.RoundButton, extra.RoundButton.click), w);
    w.native = b;
    return b;
}

/// The hold is timed from the raw press and release (see `input.zig`); this
/// only shows the progress.
fn delayButton(w: *extra.DelayButton) *c.Widget {
    const b = c.gtk_button_new();
    const box = c.gtk_box_new(c.vertical, 4);
    c.gtk_box_append(box, c.gtk_label_new(w.label.ptr));
    const bar = c.gtk_progress_bar_new();
    c.gtk_box_append(box, bar);
    c.gtk_button_set_child(b, box);
    c.g_object_set_data(b, "zigui-bar", bar);
    w.native = b;
    return b;
}

pub fn startHold(w: *extra.DelayButton) void {
    const handle = w.native orelse return;
    if (!w.enabled or c.g_object_get_data(handle, "zigui-hold") != null) return;
    // Milliseconds are plenty, and fit a pointer on 32-bit targets too.
    const now: usize = @truncate(@as(u64, @intCast(@divTrunc(c.g_get_monotonic_time(), 1000))));
    c.g_object_set_data(handle, "zigui-hold", @ptrFromInt(now | 1));
    _ = c.g_timeout_add(16, &holdTick, w);
}

pub fn endHold(w: *extra.DelayButton) void {
    const handle = w.native orelse return;
    c.g_object_set_data(handle, "zigui-hold", null);
    w.release();
    w.progress = 0;
    showHold(w, handle);
}

fn holdTick(data: ?*anyopaque) callconv(.c) c.gboolean {
    const w = cast(extra.DelayButton, data);
    const handle = w.native orelse return c.no;
    const started = @intFromPtr(c.g_object_get_data(handle, "zigui-hold") orelse return c.no);
    const now: usize = @truncate(@as(u64, @intCast(@divTrunc(c.g_get_monotonic_time(), 1000))));
    w.hold(@truncate(now -% started));
    showHold(w, handle);
    return c.boolean(w.progress < 1);
}

fn showHold(w: *extra.DelayButton, handle: *anyopaque) void {
    if (c.g_object_get_data(handle, "zigui-bar")) |bar| c.gtk_progress_bar_set_fraction(@ptrCast(bar), w.progress);
}

fn lcdNumber(w: *extra.LCDNumber) *c.Widget {
    const text = c.gtk_label_new(null);
    c.gtk_label_set_xalign(text, 1);
    c.gtk_widget_add_css_class(text, "zigui-lcd");
    c.gtk_widget_set_halign(text, 1);
    w.native = text;
    syncLcd(w);
    return text;
}

fn syncLcd(w: *extra.LCDNumber) void {
    var number: [400]u8 = undefined;
    var cells: [260]u8 = undefined;
    const digits: usize = w.digits;
    @memset(cells[0..digits], if (w.overflow) '-' else ' ');
    cells[digits] = 0;
    var text: [:0]const u8 = cells[0..digits :0];
    if (!w.overflow) {
        const written = std.fmt.bufPrintZ(&number, "{d}", .{w.value}) catch return;
        if (written.len >= digits) {
            // A fraction that does not fit loses its last places.
            const cut = @max(std.mem.indexOfScalar(u8, written, '.') orelse written.len, @min(digits, written.len));
            number[cut] = 0;
            text = number[0..cut :0];
        } else {
            @memcpy(cells[digits - written.len ..][0..written.len], written);
        }
    }
    c.gtk_label_set_text(native(w), text.ptr);
}

fn searchField(w: *extra.SearchField) *c.Widget {
    const entry = c.gtk_search_entry_new();
    if (w.placeholder.len > 0) c.gtk_search_entry_set_placeholder_text(entry, w.placeholder.ptr);
    if (w.value.len > 0) c.gtk_editable_set_text(entry, w.value.ptr);
    w.native = entry;
    // Not "search-changed", which GTK delays to batch keystrokes.
    connect(entry, "changed", callWith(extra.SearchField, onSearch), w);
    return entry;
}

fn onSearch(entry: *c.Widget, w: *extra.SearchField) void {
    w.notifyChanged(std.mem.span(c.gtk_editable_get_text(entry)));
}

fn fontCombo(w: *extra.FontComboBox) *c.Widget {
    // GTK copies the strings, so the array only has to outlive this call.
    var names: [512]?[*:0]const u8 = undefined;
    const count = @min(w.families.len, names.len - 1);
    for (w.families[0..count], 0..) |family, i| names[i] = family.ptr;
    names[count] = null;
    const menu = c.gtk_drop_down_new_from_strings(names[0..count :null].ptr);
    w.native = menu;
    if (count > 0) c.gtk_drop_down_set_selected(menu, @intCast(w.selected));
    connect(menu, "notify::selected", callNotify(extra.FontComboBox, onFont), w);
    return menu;
}

fn onFont(menu: *c.Widget, w: *extra.FontComboBox) void {
    const selected = c.gtk_drop_down_get_selected(menu);
    if (selected != c.invalid_position) w.notifySelected(selected);
}

/// Keys are recorded in `input.zig`.
fn keySequence(w: *extra.KeySequenceEdit) *c.Widget {
    const entry = c.gtk_entry_new();
    c.gtk_editable_set_editable(entry, c.no);
    c.gtk_entry_set_placeholder_text(entry, "Press a shortcut");
    c.gtk_editable_set_text(entry, w.sequence.ptr);
    w.native = entry;
    return entry;
}

fn busyIndicator(w: *extra.BusyIndicator) *c.Widget {
    const spinner = c.gtk_spinner_new();
    c.gtk_widget_set_size_request(spinner, 24, 24);
    c.gtk_widget_set_halign(spinner, 1);
    if (w.running) c.gtk_spinner_start(spinner);
    w.native = spinner;
    return spinner;
}

fn tumbler(w: *extra.Tumbler) *c.Widget {
    const box = c.gtk_box_new(c.vertical, 0);
    c.gtk_widget_set_halign(box, 1);
    // The items around the current one, which sits in the middle.
    for (0..3) |i| {
        const row = c.gtk_button_new_with_label("");
        c.gtk_widget_add_css_class(row, "flat");
        c.gtk_widget_add_css_class(row, if (i == 1) "zigui-current" else "zigui-dim");
        setIndex(row, i);
        connect(row, "clicked", callWith(extra.Tumbler, onTumblerRow), w);
        c.gtk_box_append(box, row);
    }
    const scroll = c.gtk_event_controller_scroll_new(input.scroll_steps);
    connect(scroll, "scroll", @ptrCast(&onTumblerScroll), w);
    c.gtk_widget_add_controller(box, scroll);
    w.native = box;
    syncTumbler(w);
    return box;
}

fn syncTumbler(w: *extra.Tumbler) void {
    var row = c.gtk_widget_get_first_child(native(w));
    var i: usize = 0;
    while (row) |r| : ({
        row = c.gtk_widget_get_next_sibling(r);
        i += 1;
    }) {
        const at = w.current + i;
        const has = at >= 1 and at - 1 < w.items.len;
        const text = c.gtk_label_new(if (has) w.items[at - 1].ptr else "");
        c.gtk_button_set_child(r, text);
        c.gtk_widget_set_sensitive(r, c.boolean(has));
    }
}

fn turnTumbler(w: *extra.Tumbler, delta: isize) void {
    const next = @as(isize, @intCast(w.current)) + delta;
    if (next < 0) return;
    w.select(@intCast(next));
    syncTumbler(w);
}

fn onTumblerRow(row: *c.Widget, w: *extra.Tumbler) void {
    turnTumbler(w, @as(isize, @intCast(indexOf(row).?)) - 1);
}

fn onTumblerScroll(_: *c.Controller, _: f64, dy: f64, data: ?*anyopaque) callconv(.c) c.gboolean {
    const w = cast(extra.Tumbler, data);
    if (dy != 0) turnTumbler(w, if (dy > 0) 1 else -1);
    return c.yes;
}

// --- Containers -----------------------------------------------------------

fn grid(w: *extra.Grid) *c.Widget {
    const g = c.gtk_grid_new();
    c.gtk_grid_set_row_spacing(g, w.row_spacing);
    c.gtk_grid_set_column_spacing(g, w.column_spacing);
    w.native = g;
    for (w.cells) |cell| c.gtk_grid_attach(g, realize(cell.child), cell.column, cell.row, cell.column_span, cell.row_span);
    return g;
}

fn spacer(w: *extra.Spacer) *c.Widget {
    const box = c.gtk_box_new(orient(w.orientation), 0);
    // Only along its own axis: a horizontal spacer must not make the row tall.
    if (w.orientation == .horizontal) w.v_policy = .fixed else w.h_policy = .fixed;
    w.native = box;
    return box;
}

fn frame(w: *extra.Frame) *c.Widget {
    const f = c.gtk_frame_new(null);
    w.native = f;
    if (w.child) |child| c.gtk_frame_set_child(f, padded(child, 8));
    return f;
}

/// Realizes `child` inside a box with padding, leaving the child's own margin
/// alone.
fn padded(child: Widget, padding: u16) *c.Widget {
    const box = c.gtk_box_new(c.vertical, 0);
    setMargin(box, padding);
    const g = realize(child);
    c.gtk_widget_set_vexpand(g, c.yes);
    c.gtk_box_append(box, g);
    return box;
}

fn groupBox(w: *extra.GroupBox) *c.Widget {
    var buf: Caption = .{};
    const f = c.gtk_frame_new(if (w.checkable) null else buf.plain(w.title));
    w.native = f;
    if (w.child) |child| {
        const content = padded(child, 8);
        c.gtk_frame_set_child(f, content);
        c.g_object_set_data(f, "zigui-content", content);
    }
    if (w.checkable) {
        const check = c.gtk_check_button_new_with_mnemonic(buf.mnemonic(w.title));
        c.gtk_frame_set_label_widget(f, check);
        c.g_object_set_data(f, "zigui-check", check);
        syncGroup(w);
        connect(check, "toggled", callWith(extra.GroupBox, onGroupToggled), w);
    }
    return f;
}

fn onGroupToggled(check: *c.Widget, w: *extra.GroupBox) void {
    w.notifyToggled(c.gtk_check_button_get_active(check) != c.no);
    syncGroup(w);
}

fn syncGroup(w: *extra.GroupBox) void {
    if (!w.checkable) return;
    if (c.g_object_get_data(native(w), "zigui-check")) |check| c.gtk_check_button_set_active(@ptrCast(check), c.boolean(w.checked));
    if (c.g_object_get_data(native(w), "zigui-content")) |content| c.gtk_widget_set_sensitive(@ptrCast(content), c.boolean(w.checked));
}

fn pane(w: *extra.Pane) *c.Widget {
    const outer = c.gtk_box_new(c.vertical, 0);
    w.native = outer;
    if (w.child) |child| c.gtk_box_append(outer, padded(child, w.padding));
    return outer;
}

/// Pages of which one shows. `transition` is a GtkStackTransitionType.
fn pageStack(w: anytype, pages: []const Widget, current: usize, transition: c_int) *c.Widget {
    const s = c.gtk_stack_new();
    c.gtk_stack_set_transition_type(s, transition);
    w.native = s;
    for (pages) |child| _ = c.gtk_stack_add_child(s, realize(child));
    showPage(s, pages, current);
    return s;
}

fn showPage(s: *c.Widget, pages: []const Widget, current: usize) void {
    if (current >= pages.len) return;
    if (widget.nativeOf(pages[current])) |child| c.gtk_stack_set_visible_child(s, @ptrCast(child));
}

fn syncStackView(w: *extra.StackView) void {
    const s = native(w);
    const top = w.current() orelse return;
    if (widget.nativeOf(top) == null) _ = c.gtk_stack_add_child(s, realize(top));
    showPage(s, w.pages, w.pages.len - 1);
    const popped = w.popped orelse return;
    const handle = widget.nativeOf(popped) orelse return;
    forget(popped);
    c.gtk_stack_remove(s, @ptrCast(handle));
}

fn swipeView(w: *extra.SwipeView) *c.Widget {
    const s = pageStack(w, w.children, w.current, 6);
    const swipe = c.gtk_gesture_swipe_new();
    connect(swipe, "swipe", @ptrCast(&onPageSwipe), w);
    c.gtk_widget_add_controller(s, swipe);
    return s;
}

fn onPageSwipe(_: *c.Controller, vx: f64, vy: f64, data: ?*anyopaque) callconv(.c) void {
    if (@abs(vx) < 200 or @abs(vx) < @abs(vy)) return;
    const w = cast(extra.SwipeView, data);
    w.swipe(if (vx < 0) 1 else -1);
    showPage(native(w), w.children, w.current);
}

fn tabBar(w: *extra.TabBar) *c.Widget {
    const box = c.gtk_box_new(c.horizontal, 0);
    c.gtk_widget_add_css_class(box, "linked");
    c.gtk_widget_set_halign(box, 1);
    w.native = box;
    var leader: ?*c.Widget = null;
    for (w.tabs, 0..) |title, i| {
        const tab = c.gtk_toggle_button_new_with_label(title.ptr);
        if (leader) |first| c.gtk_toggle_button_set_group(tab, first) else leader = tab;
        if (i == w.current) c.gtk_toggle_button_set_active(tab, c.yes);
        setIndex(tab, i);
        connect(tab, "toggled", callWith(extra.TabBar, onTab), w);
        c.gtk_box_append(box, tab);
    }
    return box;
}

fn onTab(tab: *c.Widget, w: *extra.TabBar) void {
    if (c.gtk_toggle_button_get_active(tab) != c.no) w.notifyCurrent(indexOf(tab).?);
}

fn syncTabs(w: *extra.TabBar) void {
    var tab = c.gtk_widget_get_first_child(native(w));
    while (tab) |t| : (tab = c.gtk_widget_get_next_sibling(t)) {
        if (indexOf(t) == w.current) c.gtk_toggle_button_set_active(t, c.yes);
    }
}

fn tabButton(w: *extra.TabButton) *c.Widget {
    const b = c.gtk_button_new_with_label(w.label.ptr);
    connect(b, "clicked", call(extra.TabButton, onTabButton), w);
    w.native = b;
    return b;
}

fn onTabButton(w: *extra.TabButton) void {
    w.click();
    const bar = w.bar orelse return;
    if (bar.native == null) return;
    bar.suppress_change = true;
    defer bar.suppress_change = false;
    syncTabs(bar);
}

fn tabWidget(w: *extra.TabWidget) *c.Widget {
    const box = c.gtk_box_new(c.vertical, 8);
    w.native = box;
    c.gtk_box_append(box, realize(.{ .tab_bar = w.bar }));
    const pages = realize(.{ .stack = w.stack });
    c.gtk_widget_set_vexpand(pages, c.yes);
    c.gtk_box_append(box, pages);
    return box;
}

fn toolBox(w: *extra.ToolBox) *c.Widget {
    const box = c.gtk_box_new(c.vertical, 2);
    w.native = box;
    for (w.pages, 0..) |child, i| {
        const title = c.gtk_button_new_with_label(if (i < w.titles.len) w.titles[i].ptr else "");
        setIndex(title, i);
        connect(title, "clicked", callWith(extra.ToolBox, onToolBoxTitle), w);
        c.gtk_box_append(box, title);
        c.gtk_box_append(box, realize(child));
    }
    syncToolBox(w);
    return box;
}

fn onToolBoxTitle(title: *c.Widget, w: *extra.ToolBox) void {
    w.open(indexOf(title).?);
    syncToolBox(w);
}

fn syncToolBox(w: *extra.ToolBox) void {
    for (w.pages, 0..) |child, i| {
        if (widget.nativeOf(child)) |handle| c.gtk_widget_set_visible(@ptrCast(handle), c.boolean(i == w.current));
    }
}

fn splitter(w: *extra.Splitter) *c.Widget {
    const paned = c.gtk_paned_new(orient(w.orientation));
    w.native = paned;
    c.gtk_paned_set_start_child(paned, realize(w.first));
    c.gtk_paned_set_end_child(paned, realize(w.second));
    connect(paned, "notify::max-position", callNotify(extra.Splitter, placeSplit), w);
    connect(paned, "notify::position", callNotify(extra.Splitter, onSplit), w);
    return paned;
}

fn splitLength(paned: *c.Widget, w: *const extra.Splitter) f64 {
    return @floatFromInt(if (w.orientation == .horizontal) c.gtk_widget_get_width(paned) else c.gtk_widget_get_height(paned));
}

/// `position` is a fraction, so the handle moves whenever the size changes.
fn placeSplit(paned: *c.Widget, w: *extra.Splitter) void {
    const length = splitLength(paned, w);
    if (length <= 0) return;
    w.suppress_change = true;
    defer w.suppress_change = false;
    c.gtk_paned_set_position(paned, @intFromFloat(@round(w.position * length)));
    c.g_object_set_data(paned, "zigui-placed", paned);
}

fn onSplit(paned: *c.Widget, w: *extra.Splitter) void {
    if (w.suppress_change or c.g_object_get_data(paned, "zigui-placed") == null) return;
    const length = splitLength(paned, w);
    if (length <= 0) return;
    const position = @as(f64, @floatFromInt(c.gtk_paned_get_position(paned)));
    // Rounding to a pixel is not a move.
    if (@abs(position - w.position * length) < 1.5) return;
    w.notifyPosition(position / length);
}

fn scrollArea(w: *extra.ScrollArea) *c.Widget {
    const scrolled = c.gtk_scrolled_window_new();
    w.native = scrolled;
    c.gtk_widget_set_vexpand(scrolled, c.yes);
    c.gtk_widget_set_hexpand(scrolled, c.yes);
    c.gtk_scrolled_window_set_min_content_height(scrolled, 80);
    if (w.child) |child| c.gtk_scrolled_window_set_child(scrolled, realize(child));
    for ([_]*c.Adjustment{ c.gtk_scrolled_window_get_hadjustment(scrolled), c.gtk_scrolled_window_get_vadjustment(scrolled) }) |a| {
        connect(a, "value-changed", @ptrCast(&onScrolled), w);
    }
    // An offset only sticks once the child has a size.
    if (w.offset_x != 0 or w.offset_y != 0) later(extra.ScrollArea, w, syncScroll);
    return scrolled;
}

fn syncScroll(w: *extra.ScrollArea) void {
    const x: f64 = @floatFromInt(w.offset_x);
    const y: f64 = @floatFromInt(w.offset_y);
    c.gtk_adjustment_set_value(c.gtk_scrolled_window_get_hadjustment(native(w)), x);
    c.gtk_adjustment_set_value(c.gtk_scrolled_window_get_vadjustment(native(w)), y);
}

fn onScrolled(_: *c.Adjustment, data: ?*anyopaque) callconv(.c) void {
    const w = cast(extra.ScrollArea, data);
    w.offset_x = @intFromFloat(c.gtk_adjustment_get_value(c.gtk_scrolled_window_get_hadjustment(native(w))));
    w.offset_y = @intFromFloat(c.gtk_adjustment_get_value(c.gtk_scrolled_window_get_vadjustment(native(w))));
}

fn drawer(w: *extra.Drawer) *c.Widget {
    const revealer = c.gtk_revealer_new();
    c.gtk_revealer_set_transition_type(revealer, switch (w.side) {
        .left => 2,
        .right => 3,
        .bottom => 4,
        .top => 5,
    });
    w.native = revealer;
    if (w.child) |child| c.gtk_revealer_set_child(revealer, realize(child));
    c.gtk_revealer_set_reveal_child(revealer, c.boolean(w.open_flag));
    return revealer;
}

fn page(w: *extra.Page) *c.Widget {
    const box = c.gtk_box_new(c.vertical, 8);
    w.native = box;
    if (w.title.len > 0) {
        const title = c.gtk_label_new(w.title.ptr);
        c.gtk_widget_add_css_class(title, "zigui-title");
        c.gtk_label_set_xalign(title, 0);
        c.gtk_box_append(box, title);
    }
    if (w.header) |child| c.gtk_box_append(box, realize(child));
    if (w.content) |child| {
        const content = realize(child);
        c.gtk_widget_set_vexpand(content, c.yes);
        c.gtk_box_append(box, content);
    }
    if (w.footer) |child| c.gtk_box_append(box, realize(child));
    return box;
}

/// Hangs a popover off `parent` and takes it down with it. Some parents
/// unparent every child they have and some only their own, hence the check
/// and the reference that keeps the popover alive for it.
pub fn attachPopover(parent: *c.Widget, popover: *c.Widget) void {
    c.gtk_widget_set_parent(popover, parent);
    _ = c.g_object_ref(popover);
    connect(parent, "destroy", @ptrCast(&onPopoverParentDestroyed), popover);
}

fn onPopoverParentDestroyed(_: *c.Widget, data: ?*anyopaque) callconv(.c) void {
    const popover: *c.Widget = @ptrCast(data.?);
    if (c.gtk_widget_get_parent(popover) != null) c.gtk_widget_unparent(popover);
    c.g_object_unref(popover);
}

pub fn popdownAncestors(start: *c.Widget) void {
    const kind_popover = c.gtk_popover_get_type();
    var at = c.gtk_widget_get_ancestor(start, kind_popover);
    while (at) |popover| {
        c.gtk_popover_popdown(popover);
        at = c.gtk_widget_get_ancestor(c.gtk_widget_get_parent(popover) orelse return, kind_popover);
    }
}

fn popup(w: *extra.Popup) *c.Widget {
    const anchor = c.gtk_box_new(c.horizontal, 0);
    const popover = c.gtk_popover_new();
    attachPopover(anchor, popover);
    c.g_object_set_data(anchor, "zigui-popover", popover);
    w.native = anchor;
    if (w.child) |child| c.gtk_popover_set_child(popover, realize(child));
    connect(popover, "closed", call(extra.Popup, onPopupClosed), w);
    if (w.open_flag) later(extra.Popup, w, syncPopup);
    return anchor;
}

fn onPopupClosed(w: *extra.Popup) void {
    w.open_flag = false;
}

fn syncPopup(w: *extra.Popup) void {
    const popover: *c.Widget = @ptrCast(c.g_object_get_data(native(w), "zigui-popover") orelse return);
    if (w.open_flag) c.gtk_popover_popup(popover) else c.gtk_popover_popdown(popover);
}

// --- Item views -----------------------------------------------------------

fn selectionMode(mode: kind.SelectionMode) c_int {
    return switch (mode) {
        .none => 0,
        .single => 1,
        .multiple => 3,
    };
}

fn listView(w: *extra.List) *c.Widget {
    const outer, const list = scrolledList();
    c.gtk_list_box_set_selection_mode(list, selectionMode(w.mode));
    w.native = outer;
    connect(list, "selected-rows-changed", callWith(extra.List, onListSelection), w);
    syncList(w);
    return outer;
}

fn onListSelection(list: *c.Widget, w: *extra.List) void {
    if (isBusy(w)) return;
    var i: usize = 0;
    while (c.gtk_list_box_get_row_at_index(list, @intCast(i))) |row| : (i += 1) {
        const chosen = c.gtk_list_box_row_is_selected(row) != c.no;
        if (chosen == w.isSelected(i)) continue;
        // In single mode only the row gained counts; losing one is implied.
        if (chosen or w.mode == .multiple) w.notifySelected(i);
    }
}

fn syncList(w: *extra.List) void {
    const outer = native(w);
    const list = innerOf(outer);
    setBusy(outer, true);
    defer setBusy(outer, false);

    var hasher: std.hash.Wyhash = .init(0);
    hasher.update(std.mem.asBytes(&w.model.rowCount()));
    for (0..w.model.rowCount()) |i| {
        hashText(&hasher, w.model.rowText(i));
        hashText(&hasher, w.model.iconPath(i));
    }
    if (changedShape(outer, hasher.final())) {
        clearList(list);
        for (0..w.model.rowCount()) |i| c.gtk_list_box_append(list, listRow(w, i));
    }

    for (0..w.model.rowCount()) |i| {
        const row = c.gtk_list_box_get_row_at_index(list, @intCast(i)) orelse break;
        if (w.isSelected(i)) c.gtk_list_box_select_row(list, row) else c.gtk_list_box_unselect_row(list, row);
        const face = c.gtk_widget_get_first_child(row) orelse continue;
        const checked = c.boolean(i < w.row_checked.len and w.row_checked[i]);
        if (c.g_object_get_data(face, "zigui-check")) |check| c.gtk_check_button_set_active(@ptrCast(check), checked);
        if (c.g_object_get_data(face, "zigui-switch")) |sw| c.gtk_switch_set_active(@ptrCast(sw), checked);
        if (c.g_object_get_data(face, "zigui-action")) |action| c.gtk_revealer_set_reveal_child(@ptrCast(action), c.boolean(w.swipe_open == i));
    }
}

fn listRow(w: *extra.List, index: usize) *c.Widget {
    const face = c.gtk_box_new(c.horizontal, 8);
    setMargin(face, 4);
    setIndex(face, index);
    if (w.check_rows or w.radio_rows) {
        const check = c.gtk_check_button_new();
        setIndex(check, index);
        if (w.radio_rows) {
            // GTK draws a radio mark for a grouped button. The model keeps the
            // choice exclusive, so each row can have a hidden group of its own.
            const partner = c.gtk_check_button_new();
            c.gtk_widget_set_visible(partner, c.no);
            c.gtk_box_append(face, partner);
            c.gtk_check_button_set_group(check, partner);
        }
        connect(check, "toggled", callWith(extra.List, onRowChecked), w);
        c.gtk_box_append(face, check);
        c.g_object_set_data(face, "zigui-check", check);
    }
    const icon = w.model.iconPath(index);
    if (icon.len > 0) c.gtk_box_append(face, c.gtk_image_new_from_file(icon.ptr));
    const text = w.model.rowText(index);
    if (w.delegate == .button) {
        const b = c.gtk_button_new_with_label(text.ptr);
        setIndex(b, index);
        connect(b, "clicked", callWith(extra.List, onRowButton), w);
        c.gtk_box_append(face, b);
    } else {
        const caption = c.gtk_label_new(text.ptr);
        c.gtk_label_set_xalign(caption, 0);
        c.gtk_widget_set_hexpand(caption, c.yes);
        c.gtk_box_append(face, caption);
    }
    if (w.switch_rows) {
        const sw = c.gtk_switch_new();
        setIndex(sw, index);
        c.gtk_widget_set_valign(sw, 3);
        connect(sw, "notify::active", callNotify(extra.List, onRowSwitched), w);
        c.gtk_box_append(face, sw);
        c.g_object_set_data(face, "zigui-switch", sw);
    }
    if (w.swipe_rows) {
        const revealer = c.gtk_revealer_new();
        c.gtk_revealer_set_transition_type(revealer, 3);
        const action = c.gtk_button_new_with_label(w.swipe_label.ptr);
        connect(action, "clicked", call(extra.List, extra.List.activateSwipe), w);
        c.gtk_revealer_set_child(revealer, action);
        c.gtk_box_append(face, revealer);
        c.g_object_set_data(face, "zigui-action", revealer);
        const swipe = c.gtk_gesture_swipe_new();
        connect(swipe, "swipe", @ptrCast(&onRowSwipe), w);
        c.gtk_widget_add_controller(face, swipe);
    }
    return face;
}

fn onRowChecked(check: *c.Widget, w: *extra.List) void {
    if (!isBusy(w)) w.notifyRowToggled(indexOf(check).?, c.gtk_check_button_get_active(check) != c.no);
}

fn onRowSwitched(sw: *c.Widget, w: *extra.List) void {
    if (!isBusy(w)) w.notifyRowToggled(indexOf(sw).?, c.gtk_switch_get_active(sw) != c.no);
}

fn onRowButton(b: *c.Widget, w: *extra.List) void {
    w.select(indexOf(b).?);
    push(.{ .list = w });
}

fn onRowSwipe(gesture: *c.Controller, vx: f64, vy: f64, data: ?*anyopaque) callconv(.c) void {
    if (@abs(vx) < @abs(vy)) return;
    const index = indexOf(c.gtk_event_controller_get_widget(gesture)) orelse return;
    cast(extra.List, data).swipe(index);
}

fn tableView(w: *extra.Table) *c.Widget {
    const g = c.gtk_grid_new();
    const scrolled = c.gtk_scrolled_window_new();
    c.gtk_scrolled_window_set_propagate_natural_height(scrolled, c.yes);
    c.gtk_scrolled_window_set_propagate_natural_width(scrolled, c.yes);
    c.gtk_scrolled_window_set_max_content_height(scrolled, 320);
    c.gtk_scrolled_window_set_has_frame(scrolled, c.yes);
    c.gtk_scrolled_window_set_child(scrolled, g);
    setInner(scrolled, g);
    w.native = scrolled;
    const drag = c.gtk_gesture_drag_new();
    c.gtk_event_controller_set_propagation_phase(drag, c.capture);
    connect(drag, "drag-end", @ptrCast(&onTableDrag), w);
    c.gtk_widget_add_controller(g, drag);
    syncTable(w);
    return scrolled;
}

fn syncTable(w: *extra.Table) void {
    const outer = native(w);
    const g = innerOf(outer);
    setBusy(outer, true);
    defer setBusy(outer, false);

    var hasher: std.hash.Wyhash = .init(0);
    hasher.update(std.mem.asBytes(&[_]usize{ w.rows, w.columns, w.sort_column orelse std.math.maxInt(usize), @intFromBool(w.sort_ascending) }));
    for (0..w.rows) |row| hasher.update(&.{@intFromBool(w.rowVisible(row))});
    for (w.column_headers) |title| hashText(&hasher, title);
    for (w.row_headers) |title| hashText(&hasher, title);
    if (changedShape(outer, hasher.final())) buildTable(w, g);

    var child = c.gtk_widget_get_first_child(g);
    while (child) |cell| : (child = c.gtk_widget_get_next_sibling(cell)) {
        const at = indexOf(cell) orelse continue;
        const row = at / w.columns;
        const column = at % w.columns;
        if (c.gtk_editable_label_get_editing(cell) == c.no) {
            const text = w.cell(row, column);
            if (!std.mem.eql(u8, text, std.mem.span(c.gtk_editable_get_text(cell)))) c.gtk_editable_set_text(cell, text.ptr);
        }
        if (w.isSelected(row, column)) {
            c.gtk_widget_add_css_class(cell, "zigui-selected");
        } else {
            c.gtk_widget_remove_css_class(cell, "zigui-selected");
        }
    }
}

fn buildTable(w: *extra.Table, g: *c.Widget) void {
    while (c.gtk_widget_get_first_child(g)) |child| c.gtk_grid_remove(g, child);
    for (0..w.columns) |column| {
        if (w.column_headers.len == 0) break;
        var buf: [256]u8 = undefined;
        const arrow = if (w.sort_column != column) "" else if (w.sort_ascending) " ▲" else " ▼";
        const title = std.fmt.bufPrintZ(&buf, "{s}{s}", .{ w.columnTitle(column), arrow }) catch w.columnTitle(column);
        const header = c.gtk_button_new_with_label(title.ptr);
        c.gtk_widget_add_css_class(header, "flat");
        c.gtk_widget_add_css_class(header, "zigui-header");
        c.g_object_set_data(header, "zigui-column", @ptrFromInt(column + 1));
        connect(header, "clicked", callWith(extra.Table, onTableHeader), w);
        c.gtk_grid_attach(g, header, @intCast(column + 1), 0, 1, 1);
    }
    for (0..w.rows) |row| {
        if (!w.rowVisible(row)) continue;
        if (w.row_headers.len > 0) {
            const title = c.gtk_label_new(w.rowTitle(row).ptr);
            c.gtk_widget_add_css_class(title, "zigui-header");
            c.gtk_widget_add_css_class(title, "zigui-cell");
            c.gtk_grid_attach(g, title, 0, @intCast(row + 1), 1, 1);
        }
        for (0..w.columns) |column| {
            // Double-click or F2 edits, Enter commits, Escape cancels.
            const cell = c.gtk_editable_label_new(w.cell(row, column).ptr);
            c.gtk_widget_add_css_class(cell, "zigui-cell");
            c.gtk_widget_set_hexpand(cell, c.yes);
            setIndex(cell, row * w.columns + column);
            connect(cell, "notify::editing", callNotify(extra.Table, onCellEditing), w);
            c.gtk_grid_attach(g, cell, @intCast(column + 1), @intCast(row + 1), 1, 1);
        }
    }
}

fn onTableHeader(header: *c.Widget, w: *extra.Table) void {
    const column = @intFromPtr(c.g_object_get_data(header, "zigui-column")) - 1;
    w.sortBy(column, w.sort_column != column or !w.sort_ascending);
}

fn onCellEditing(cell: *c.Widget, w: *extra.Table) void {
    if (isBusy(w)) return;
    const at = indexOf(cell).?;
    const row = at / w.columns;
    const column = at % w.columns;
    if (c.gtk_editable_label_get_editing(cell) != c.no) return w.beginEdit(row, column);
    const text = std.mem.span(c.gtk_editable_get_text(cell));
    if (std.mem.eql(u8, text, w.cell(row, column))) return w.cancelEdit();
    const arena = w.arena orelse return w.cancelEdit();
    w.commitEdit(arena.dupeZ(u8, text) catch return w.cancelEdit());
}

fn cellAt(g: *c.Widget, x: f64, y: f64) ?usize {
    var at = c.gtk_widget_pick(g, x, y, 0);
    while (at) |w| : (at = c.gtk_widget_get_parent(w)) {
        if (w == g) return null;
        if (indexOf(w)) |index| return index;
    }
    return null;
}

fn onTableDrag(gesture: *c.Controller, dx: f64, dy: f64, data: ?*anyopaque) callconv(.c) void {
    const w = cast(extra.Table, data);
    var x: f64 = 0;
    var y: f64 = 0;
    if (c.gtk_gesture_drag_get_start_point(gesture, &x, &y) == c.no) return;
    const g = c.gtk_event_controller_get_widget(gesture);
    const from = cellAt(g, x, y) orelse return;
    const to = cellAt(g, x + dx, y + dy) orelse from;
    w.selectRect(from / w.columns, from % w.columns, to / w.columns, to % w.columns) catch {};
}

fn treeView(w: *extra.Tree) *c.Widget {
    const outer, const list = scrolledList();
    c.gtk_list_box_set_selection_mode(list, 1);
    w.native = outer;
    connect(list, "row-selected", @ptrCast(&onTreeSelected), w);
    syncTree(w);
    return outer;
}

fn hashNodes(hasher: *std.hash.Wyhash, nodes: []const extra.Tree.Node) void {
    for (nodes) |node| {
        hashText(hasher, node.text);
        hasher.update(&.{ @intFromBool(node.expanded), @intFromBool(node.checkable), @intFromBool(node.checked), @intFromBool(node.children.len > 0) });
        if (node.expanded) hashNodes(hasher, node.children);
        hasher.update("^");
    }
}

fn syncTree(w: *extra.Tree) void {
    const outer = native(w);
    const list = innerOf(outer);
    setBusy(outer, true);
    defer setBusy(outer, false);

    var hasher: std.hash.Wyhash = .init(0);
    hashNodes(&hasher, w.roots);
    const rebuild = changedShape(outer, hasher.final());
    if (rebuild) clearList(list);
    var chosen: ?usize = null;
    var row: usize = 0;
    var buf: [extra.Tree.max_depth]usize = undefined;
    while (w.pathOfRow(row, &buf)) |path| : (row += 1) {
        if (rebuild) c.gtk_list_box_append(list, treeRow(w, path, row));
        if (std.mem.eql(usize, path, w.selected)) chosen = row;
    }
    c.gtk_list_box_select_row(list, if (chosen) |i| c.gtk_list_box_get_row_at_index(list, @intCast(i)) else null);
}

fn treeRow(w: *extra.Tree, path: []const usize, row: usize) *c.Widget {
    const node = w.nodeAt(path).?;
    const face = c.gtk_box_new(c.horizontal, 4);
    c.gtk_widget_set_margin_start(face, @intCast(4 + 18 * (path.len - 1)));
    const arrow = c.gtk_button_new_with_label(if (node.expanded) "▾" else "▸");
    c.gtk_widget_add_css_class(arrow, "flat");
    c.gtk_widget_add_css_class(arrow, "zigui-arrow");
    setIndex(arrow, row);
    // Kept in place on a leaf so captions line up.
    if (node.children.len == 0) {
        c.gtk_button_set_child(arrow, c.gtk_label_new(" "));
        c.gtk_widget_set_sensitive(arrow, c.no);
    }
    connect(arrow, "clicked", callWith(extra.Tree, onTreeArrow), w);
    c.gtk_box_append(face, arrow);
    if (node.checkable) {
        const check = c.gtk_check_button_new();
        c.gtk_check_button_set_active(check, c.boolean(node.checked));
        setIndex(check, row);
        connect(check, "toggled", callWith(extra.Tree, onTreeCheck), w);
        c.gtk_box_append(face, check);
    }
    c.gtk_box_append(face, c.gtk_label_new(node.text.ptr));
    return face;
}

fn onTreeArrow(arrow: *c.Widget, w: *extra.Tree) void {
    var buf: [extra.Tree.max_depth]usize = undefined;
    const path = w.pathOfRow(indexOf(arrow).?, &buf) orelse return;
    if (w.nodeAt(path).?.expanded) w.collapse(path) else w.expand(path);
}

fn onTreeCheck(check: *c.Widget, w: *extra.Tree) void {
    if (isBusy(w)) return;
    var buf: [extra.Tree.max_depth]usize = undefined;
    const path = w.pathOfRow(indexOf(check).?, &buf) orelse return;
    w.notifyChecked(path, c.gtk_check_button_get_active(check) != c.no);
}

fn onTreeSelected(_: *c.Widget, row: ?*c.Widget, data: ?*anyopaque) callconv(.c) void {
    const w = cast(extra.Tree, data);
    if (isBusy(w)) return;
    var buf: [extra.Tree.max_depth]usize = undefined;
    const index = c.gtk_list_box_row_get_index(row orelse return);
    w.select(w.pathOfRow(@intCast(index), &buf) orelse return);
}

fn columnView(w: *extra.ColumnView) *c.Widget {
    const box = c.gtk_box_new(c.horizontal, 4);
    w.native = box;
    syncColumns(w);
    return box;
}

/// One list for the roots, then one per level of the selected path.
fn syncColumns(w: *extra.ColumnView) void {
    const box = native(w);
    var hasher: std.hash.Wyhash = .init(0);
    hasher.update(std.mem.sliceAsBytes(w.tree.selected));
    hashNodes(&hasher, w.tree.roots);
    if (!changedShape(box, hasher.final())) return;
    setBusy(box, true);
    defer setBusy(box, false);
    clearBox(box);
    var nodes: []const extra.Tree.Node = w.tree.roots;
    var level: usize = 0;
    while (nodes.len > 0) : (level += 1) {
        const outer, const list = scrolledList();
        c.gtk_widget_set_hexpand(outer, c.yes);
        for (nodes) |node| {
            const caption = c.gtk_label_new(node.text.ptr);
            c.gtk_label_set_xalign(caption, 0);
            c.gtk_list_box_append(list, caption);
        }
        setIndex(list, level);
        c.gtk_box_append(box, outer);
        const chosen: ?usize = if (level < w.tree.selected.len) w.tree.selected[level] else null;
        if (chosen) |i| c.gtk_list_box_select_row(list, c.gtk_list_box_get_row_at_index(list, @intCast(i)));
        connect(list, "row-selected", @ptrCast(&onColumnSelected), w);
        nodes = if (chosen) |i| nodes[i].children else &.{};
    }
}

fn onColumnSelected(list: *c.Widget, row: ?*c.Widget, data: ?*anyopaque) callconv(.c) void {
    const w = cast(extra.ColumnView, data);
    if (isBusy(w)) return;
    const index = c.gtk_list_box_row_get_index(row orelse return);
    w.select(indexOf(list).?, @intCast(index)) catch {};
}

fn undoView(w: *extra.UndoView) *c.Widget {
    const outer, const list = scrolledList();
    c.gtk_list_box_set_selection_mode(list, 1);
    w.native = outer;
    connect(list, "row-selected", @ptrCast(&onUndoSelected), w);
    syncUndo(w);
    return outer;
}

/// Row 0 is the state before the first command, as in Qt.
fn syncUndo(w: *extra.UndoView) void {
    const outer = native(w);
    const list = innerOf(outer);
    setBusy(outer, true);
    defer setBusy(outer, false);
    var hasher: std.hash.Wyhash = .init(0);
    for (w.stack.commands) |text| hashText(&hasher, text);
    if (changedShape(outer, hasher.final())) {
        clearList(list);
        for (0..w.stack.commands.len + 1) |i| {
            const text = c.gtk_label_new(if (i == 0) "<empty>" else w.stack.commands[i - 1].ptr);
            c.gtk_label_set_xalign(text, 0);
            c.gtk_list_box_append(list, text);
        }
    }
    c.gtk_list_box_select_row(list, c.gtk_list_box_get_row_at_index(list, @intCast(w.stack.index)));
}

fn onUndoSelected(_: *c.Widget, row: ?*c.Widget, data: ?*anyopaque) callconv(.c) void {
    const w = cast(extra.UndoView, data);
    if (isBusy(w)) return;
    w.stack.moveTo(@intCast(c.gtk_list_box_row_get_index(row orelse return)));
}

// --- Dialog parts and window chrome ---------------------------------------

fn dialogButtons(w: *extra.DialogButtonBox) *c.Widget {
    const B = extra.DialogButtonBox;
    const box = c.gtk_box_new(c.horizontal, 8);
    c.gtk_widget_set_halign(box, 2);
    w.native = box;
    const parts = .{
        .{ w.ok, "_OK", B.clickOk },
        .{ w.cancel, "_Cancel", B.clickCancel },
        .{ w.apply, "_Apply", B.clickApply },
    };
    inline for (parts) |p| if (p[0]) {
        const b = c.gtk_button_new_with_mnemonic(p[1]);
        connect(b, "clicked", call(B, p[2]), w);
        c.gtk_box_append(box, b);
    };
    return box;
}

fn wizard(w: *extra.Wizard) *c.Widget {
    const W = extra.Wizard;
    const box = c.gtk_box_new(c.vertical, 12);
    w.native = box;
    const pages = c.gtk_stack_new();
    c.gtk_widget_set_vexpand(pages, c.yes);
    for (w.pages) |child| _ = c.gtk_stack_add_child(pages, realize(child));
    c.gtk_box_append(box, pages);
    c.g_object_set_data(box, "zigui-pages", pages);
    const row = c.gtk_box_new(c.horizontal, 8);
    c.gtk_widget_set_halign(row, 2);
    inline for (.{
        .{ "_Back", "zigui-back", W.back },
        .{ "_Next", "zigui-next", W.next },
        .{ "_Finish", "zigui-finish", W.finish },
    }) |p| {
        const b = c.gtk_button_new_with_mnemonic(p[0]);
        connect(b, "clicked", call(W, p[2]), w);
        c.g_object_set_data(box, p[1], b);
        c.gtk_box_append(row, b);
    }
    c.gtk_box_append(box, row);
    syncWizard(w);
    return box;
}

fn syncWizard(w: *extra.Wizard) void {
    const box = native(w);
    const get = struct {
        fn get(b: *c.Widget, key: [*:0]const u8) *c.Widget {
            return @ptrCast(c.g_object_get_data(b, key).?);
        }
    }.get;
    showPage(get(box, "zigui-pages"), w.pages, w.current);
    const last = w.current + 1 >= w.pages.len;
    c.gtk_widget_set_sensitive(get(box, "zigui-back"), c.boolean(w.current > 0 and !w.finished));
    c.gtk_widget_set_visible(get(box, "zigui-next"), c.boolean(!last));
    c.gtk_widget_set_visible(get(box, "zigui-finish"), c.boolean(last));
    c.gtk_widget_set_sensitive(get(box, "zigui-finish"), c.boolean(!w.finished));
}

fn menuButton(w: *extra.Menu) *c.Widget {
    const b = menuOpener(w, w.title);
    w.native = b;
    return b;
}

/// A button that builds the menu each time it opens, so the items show the
/// current state of their actions.
fn menuOpener(menu: *extra.Menu, caption: [:0]const u8) *c.Widget {
    var buf: Caption = .{};
    const b = c.gtk_menu_button_new();
    c.gtk_menu_button_set_label(b, buf.mnemonic(caption));
    c.gtk_menu_button_set_use_underline(b, c.yes);
    c.gtk_menu_button_set_has_frame(b, c.no);
    c.gtk_menu_button_set_create_popup_func(b, &struct {
        fn create(opener: *c.Widget, data: ?*anyopaque) callconv(.c) void {
            c.gtk_menu_button_set_popover(opener, menuPopover(cast(extra.Menu, data)));
        }
    }.create, menu, null);
    return b;
}

pub fn menuPopover(menu: *extra.Menu) *c.Widget {
    const popover = c.gtk_popover_new();
    c.gtk_popover_set_has_arrow(popover, c.no);
    const box = c.gtk_box_new(c.vertical, 0);
    for (menu.items) |*item| c.gtk_box_append(box, menuItem(item));
    c.gtk_popover_set_child(popover, box);
    menu.open_flag = true;
    connect(popover, "closed", call(extra.Menu, onMenuClosed), menu);
    return popover;
}

fn onMenuClosed(menu: *extra.Menu) void {
    menu.open_flag = false;
}

fn menuItem(item: *extra.MenuItem) *c.Widget {
    if (item.separator) return c.gtk_separator_new(c.horizontal);
    if (item.submenu) |sub| {
        const b = menuOpener(sub, if (item.text.len > 0) item.text else sub.title);
        const arrow_right: c_int = 3;
        c.gtk_menu_button_set_direction(b, arrow_right);
        return b;
    }
    const b = c.gtk_button_new();
    c.gtk_widget_add_css_class(b, "flat");
    const face = c.gtk_box_new(c.horizontal, 8);
    const action = item.action;
    if (action) |a| if (a.checkable) c.gtk_box_append(face, c.gtk_label_new(if (a.checked) "✓" else "   "));
    const icon = if (item.icon_path.len > 0) item.icon_path else if (action) |a| a.icon_path else "";
    if (icon.len > 0) c.gtk_box_append(face, c.gtk_image_new_from_file(icon.ptr));
    var buf: Caption = .{};
    const caption = c.gtk_label_new(null);
    c.gtk_label_set_text_with_mnemonic(caption, buf.mnemonic(if (item.text.len > 0) item.text else if (action) |a| a.text else ""));
    c.gtk_label_set_mnemonic_widget(caption, b);
    c.gtk_label_set_xalign(caption, 0);
    c.gtk_widget_set_hexpand(caption, c.yes);
    c.gtk_box_append(face, caption);
    if (action) |a| {
        if (a.shortcut.len > 0) {
            const shortcut = c.gtk_label_new(a.shortcut.ptr);
            c.gtk_widget_add_css_class(shortcut, "zigui-dim");
            c.gtk_box_append(face, shortcut);
        }
        c.gtk_widget_set_sensitive(b, c.boolean(a.enabled));
    }
    c.gtk_button_set_child(b, face);
    connect(b, "clicked", callWith(extra.MenuItem, onMenuItem), item);
    return b;
}

fn onMenuItem(b: *c.Widget, item: *extra.MenuItem) void {
    popdownAncestors(b);
    item.activate();
}

fn menuBar(w: *extra.MenuBar) *c.Widget {
    const box = c.gtk_box_new(c.horizontal, 0);
    w.native = box;
    for (w.menus) |menu| c.gtk_box_append(box, menuButton(menu));
    return box;
}

fn toolBar(w: *extra.ToolBar) *c.Widget {
    const box = c.gtk_box_new(c.horizontal, 4);
    w.native = box;
    const strip = c.gtk_box_new(c.horizontal, 4);
    c.gtk_box_append(box, strip);
    const more = c.gtk_menu_button_new();
    const popover = c.gtk_popover_new();
    const rest = c.gtk_box_new(c.vertical, 4);
    c.gtk_popover_set_child(popover, rest);
    c.gtk_menu_button_set_popover(more, popover);
    c.gtk_menu_button_set_has_frame(more, c.no);
    c.gtk_box_append(box, more);
    c.g_object_set_data(box, "zigui-strip", strip);
    c.g_object_set_data(box, "zigui-rest", rest);
    c.g_object_set_data(box, "zigui-more", more);
    for (w.children) |child| c.gtk_box_append(strip, realize(child));
    syncToolBar(w);
    return box;
}

/// Moves children between the strip and the overflow menu.
fn syncToolBar(w: *extra.ToolBar) void {
    const box = native(w);
    const strip: *c.Widget = @ptrCast(c.g_object_get_data(box, "zigui-strip").?);
    const rest: *c.Widget = @ptrCast(c.g_object_get_data(box, "zigui-rest").?);
    for (w.children, 0..) |child, i| {
        const g: *c.Widget = @ptrCast(widget.nativeOf(child) orelse continue);
        // Taking each one out and putting it back keeps the order.
        _ = c.g_object_ref(g);
        defer c.g_object_unref(g);
        if (c.gtk_widget_get_parent(g)) |parent| c.gtk_box_remove(parent, g);
        c.gtk_box_append(if (i < w.visible_count) strip else rest, g);
    }
    c.gtk_widget_set_visible(@ptrCast(c.g_object_get_data(box, "zigui-more").?), c.boolean(w.visible_count < w.children.len));
}

fn statusBar(w: *extra.StatusBar) *c.Widget {
    const text = c.gtk_label_new(w.currentText().ptr);
    c.gtk_label_set_xalign(text, 0);
    c.gtk_widget_add_css_class(text, "zigui-status");
    w.native = text;
    return text;
}

fn dock(w: *extra.DockWidget) *c.Widget {
    const f = c.gtk_frame_new(w.title.ptr);
    w.native = f;
    c.gtk_frame_set_child(f, padded(w.child, 6));
    return f;
}

fn mainWindow(w: *extra.MainWindow) *c.Widget {
    const box = c.gtk_box_new(c.vertical, 6);
    w.native = box;
    if (w.menu) |bar| c.gtk_box_append(box, realize(.{ .menu_bar = bar }));
    if (w.toolbar) |bar| c.gtk_box_append(box, realize(.{ .tool_bar = bar }));

    const middle = c.gtk_box_new(c.horizontal, 6);
    const column = c.gtk_box_new(c.vertical, 6);
    c.gtk_widget_set_vexpand(middle, c.yes);
    c.gtk_widget_set_hexpand(column, c.yes);
    const central = realize(w.central);
    c.gtk_widget_set_vexpand(central, c.yes);
    const sides = .{ .{ column, kind.DockSide.top }, .{ column, null }, .{ column, kind.DockSide.bottom }, .{ middle, kind.DockSide.left }, .{ middle, null }, .{ middle, kind.DockSide.right } };
    inline for (sides) |entry| {
        const parent = entry[0];
        if (@as(?kind.DockSide, entry[1])) |side| {
            const area = c.gtk_box_new(if (side == .left or side == .right) c.vertical else c.horizontal, 6);
            c.g_object_set_data(box, dockKey(side), area);
            c.gtk_box_append(parent, area);
        } else {
            c.gtk_box_append(parent, if (parent == column) central else column);
        }
    }
    c.gtk_box_append(box, middle);
    if (w.status) |bar| c.gtk_box_append(box, realize(.{ .status_bar = bar }));
    syncDocks(w);
    return box;
}

fn dockKey(side: kind.DockSide) [*:0]const u8 {
    return switch (side) {
        .left => "zigui-dock-left",
        .right => "zigui-dock-right",
        .top => "zigui-dock-top",
        .bottom => "zigui-dock-bottom",
    };
}

fn syncDocks(w: *extra.MainWindow) void {
    const box = native(w);
    for (std.enums.values(kind.DockSide)) |side| clearBox(@ptrCast(c.g_object_get_data(box, dockKey(side)).?));
    for (w.docks) |slot| forget(.{ .dock = slot.dock });
    for (w.docks) |slot| {
        if (slot.tabbed_with != null) continue;
        const area: *c.Widget = @ptrCast(c.g_object_get_data(box, dockKey(slot.dock.side)).?);
        var tabbed = false;
        for (w.docks) |other| if (other.tabbed_with == slot.dock) {
            tabbed = true;
        };
        if (!tabbed) {
            c.gtk_box_append(area, realize(.{ .dock = slot.dock }));
            continue;
        }
        const book = c.gtk_notebook_new();
        _ = c.gtk_notebook_append_page(book, realize(.{ .dock = slot.dock }), c.gtk_label_new(slot.dock.title.ptr));
        for (w.docks) |other| if (other.tabbed_with == slot.dock) {
            _ = c.gtk_notebook_append_page(book, realize(.{ .dock = other.dock }), c.gtk_label_new(other.dock.title.ptr));
        };
        c.gtk_notebook_set_current_page(book, @intCast(w.dock_tab));
        connect(book, "switch-page", @ptrCast(&onDockTab), w);
        c.gtk_box_append(area, book);
    }
}

fn onDockTab(_: *c.Widget, _: *c.Widget, index: c_uint, data: ?*anyopaque) callconv(.c) void {
    cast(extra.MainWindow, data).dock_tab = index;
}

// --- Rich text, calendar, extras ------------------------------------------

fn textEdit(w: *extra.TextEdit) *c.Widget {
    const view = c.gtk_text_view_new();
    const buffer = c.gtk_text_view_get_buffer(view);
    const end: ?*anyopaque = null;
    _ = c.gtk_text_buffer_create_tag(buffer, "bold", "weight", @as(c_int, 700), end);
    _ = c.gtk_text_buffer_create_tag(buffer, "italic", "style", @as(c_int, 2), end);
    w.native = scrolledText(view);
    syncTextEdit(w);
    connect(buffer, "changed", @ptrCast(&bufferHandler(extra.TextEdit)), w);
    return native(w);
}

fn syncTextEdit(w: *extra.TextEdit) void {
    const buffer = c.gtk_text_view_get_buffer(inner(w));
    const shown = bufferText(buffer);
    defer c.g_free(shown);
    // Setting equal text would move the cursor.
    if (!std.mem.eql(u8, std.mem.span(shown), w.value)) c.gtk_text_buffer_set_text(buffer, w.value.ptr, -1);
    var start: c.TextIter = .{};
    var end: c.TextIter = .{};
    c.gtk_text_buffer_get_start_iter(buffer, &start);
    c.gtk_text_buffer_get_end_iter(buffer, &end);
    c.gtk_text_buffer_remove_all_tags(buffer, &start, &end);
    applySpan(buffer, "bold", w.value, w.bold_start, w.bold_end);
    applySpan(buffer, "italic", w.value, w.italic_start, w.italic_end);
}

/// Spans are byte ranges; GTK counts characters.
fn applySpan(buffer: *c.TextBuffer, tag: [*:0]const u8, text: []const u8, from: usize, to: usize) void {
    if (from >= to or from >= text.len) return;
    var start: c.TextIter = .{};
    var end: c.TextIter = .{};
    c.gtk_text_buffer_get_iter_at_offset(buffer, &start, charCount(text[0..from]));
    c.gtk_text_buffer_get_iter_at_offset(buffer, &end, charCount(text[0..@min(to, text.len)]));
    c.gtk_text_buffer_apply_tag_by_name(buffer, tag, &start, &end);
}

fn charCount(text: []const u8) c_int {
    var n: c_int = 0;
    for (text) |byte| if (byte & 0xc0 != 0x80) {
        n += 1;
    };
    return n;
}

fn textBrowser(w: *extra.TextBrowser) *c.Widget {
    const text = c.gtk_label_new(null);
    c.gtk_label_set_wrap(text, c.yes);
    c.gtk_label_set_xalign(text, 0);
    c.gtk_label_set_selectable(text, c.yes);
    w.native = text;
    const allocator = std.heap.c_allocator;
    if (markup.fromHtml(allocator, w.html)) |converted| {
        defer allocator.free(converted);
        c.gtk_label_set_markup(text, converted.ptr);
    } else |_| c.gtk_label_set_text(text, w.html.ptr);
    connect(text, "activate-link", @ptrCast(&onLink), w);
    return text;
}

fn onLink(_: *c.Widget, href: [*:0]const u8, data: ?*anyopaque) callconv(.c) c.gboolean {
    cast(extra.TextBrowser, data).activateLink(std.mem.span(href));
    // Handled: the caller decides whether to open anything.
    return c.yes;
}

fn calendar(w: *extra.CalendarWidget) *c.Widget {
    const g = c.gtk_calendar_new();
    w.native = g;
    syncCalendar(w);
    connect(g, "day-selected", callWith(extra.CalendarWidget, onDay), w);
    return g;
}

fn syncCalendar(w: *extra.CalendarWidget) void {
    const date = c.g_date_time_new_local(w.year, w.month, w.day, 12, 0, 0) orelse return;
    defer c.g_date_time_unref(date);
    c.gtk_calendar_select_day(native(w), date);
}

fn onDay(g: *c.Widget, w: *extra.CalendarWidget) void {
    const date = c.gtk_calendar_get_date(g);
    defer c.g_date_time_unref(date);
    var year: c_int = 0;
    var month: c_int = 0;
    var day: c_int = 0;
    c.g_date_time_get_ymd(date, &year, &month, &day);
    w.notifyDate(@intCast(year), @intCast(month), @intCast(day));
}

fn dayCell(g: *c.Widget, text: []const u8, column: usize, row: usize, dim: bool) void {
    var buf: [16]u8 = undefined;
    const cell = c.gtk_label_new((std.fmt.bufPrintZ(&buf, "{s}", .{text}) catch return).ptr);
    c.gtk_widget_add_css_class(cell, "zigui-day");
    if (dim) c.gtk_widget_add_css_class(cell, "zigui-dim");
    c.gtk_widget_set_size_request(cell, 36, -1);
    c.gtk_grid_attach(g, cell, @intCast(column), @intCast(row), 1, 1);
}

fn monthGrid(w: *extra.MonthGrid) *c.Widget {
    const g = c.gtk_grid_new();
    w.native = g;
    const first = widget.weekday(w.year, w.month, 1) - 1;
    for (0..w.dayCount()) |i| {
        var buf: [4]u8 = undefined;
        const at = first + i;
        dayCell(g, std.fmt.bufPrint(&buf, "{d}", .{i + 1}) catch unreachable, at % 7, at / 7, false);
    }
    return g;
}

fn dayOfWeekRow(w: *extra.DayOfWeekRow) *c.Widget {
    const names = [_][]const u8{ "Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun" };
    const g = c.gtk_grid_new();
    w.native = g;
    for (0..7) |i| dayCell(g, names[(i + w.week_start + 6) % 7], i, 0, true);
    return g;
}

fn weekNumbers(w: *extra.WeekNumberColumn) *c.Widget {
    const g = c.gtk_grid_new();
    w.native = g;
    var day: usize = 1;
    var row: usize = 0;
    while (day <= widget.daysInMonth(w.year, w.month)) : (row += 1) {
        var buf: [4]u8 = undefined;
        dayCell(g, std.fmt.bufPrint(&buf, "{d}", .{w.weekNumber(@intCast(day))}) catch unreachable, 0, row, true);
        // On to the next Monday.
        day += 8 - widget.weekday(w.year, w.month, @intCast(day));
    }
    return g;
}

fn rubberBand(w: *extra.RubberBand) *c.Widget {
    const box = c.gtk_box_new(c.horizontal, 0);
    c.gtk_widget_add_css_class(box, "zigui-band");
    c.gtk_widget_set_halign(box, 1);
    c.gtk_widget_set_valign(box, 1);
    w.native = box;
    syncBand(w);
    return box;
}

fn syncBand(w: *extra.RubberBand) void {
    const box = native(w);
    const r = w.geometry;
    c.gtk_widget_set_margin_start(box, @intCast(@max(0, r.origin.x)));
    c.gtk_widget_set_margin_top(box, @intCast(@max(0, r.origin.y)));
    c.gtk_widget_set_size_request(box, @intCast(r.size.width), @intCast(r.size.height));
    c.gtk_widget_set_visible(box, c.boolean(w.visible));
}

fn mdiArea(w: *extra.MdiArea) *c.Widget {
    const fixed = c.gtk_fixed_new();
    c.gtk_widget_set_size_request(fixed, 240, 160);
    w.native = fixed;
    syncMdi(w);
    return fixed;
}

fn syncMdi(w: *extra.MdiArea) void {
    const fixed = native(w);
    var shown = c.gtk_widget_get_first_child(fixed);
    for (w.windows, 0..) |*sub, i| {
        if (shown) |existing| {
            c.gtk_fixed_move(fixed, existing, @floatFromInt(sub.x), @floatFromInt(sub.y));
            shown = c.gtk_widget_get_next_sibling(existing);
            continue;
        }
        const f = c.gtk_frame_new(null);
        c.gtk_widget_add_css_class(f, "zigui-sub");
        const box = c.gtk_box_new(c.vertical, 0);
        const title = c.gtk_label_new(sub.title.ptr);
        c.gtk_label_set_xalign(title, 0);
        c.gtk_widget_add_css_class(title, "zigui-sub-title");
        setIndex(title, i);
        const drag = c.gtk_gesture_drag_new();
        connect(drag, "drag-update", @ptrCast(&onSubDrag), w);
        c.gtk_widget_add_controller(title, drag);
        c.gtk_box_append(box, title);
        c.gtk_box_append(box, padded(sub.child, 6));
        c.gtk_frame_set_child(f, box);
        c.gtk_fixed_put(fixed, f, @floatFromInt(sub.x), @floatFromInt(sub.y));
    }
}

fn onSubDrag(gesture: *c.Controller, dx: f64, dy: f64, data: ?*anyopaque) callconv(.c) void {
    const w = cast(extra.MdiArea, data);
    const index = indexOf(c.gtk_event_controller_get_widget(gesture)) orelse return;
    if (index >= w.windows.len) return;
    // Offsets are relative to the title, which moves along with each step.
    const sub = &w.windows[index];
    sub.x = @max(0, sub.x + @as(i32, @intFromFloat(dx)));
    sub.y = @max(0, sub.y + @as(i32, @intFromFloat(dy)));
    syncMdi(w);
}

/// Draws nothing itself: the outline goes on the widget it tracks.
fn focusFrame(w: *extra.FocusFrame) *c.Widget {
    const box = c.gtk_box_new(c.horizontal, 0);
    w.native = box;
    return box;
}

fn syncFocusFrame(w: *extra.FocusFrame) void {
    const box = native(w);
    const root = c.gtk_widget_get_root(box) orelse return;
    unmark(root);
    const target = w.target orelse return;
    if (widget.nativeOf(target)) |handle| c.gtk_widget_add_css_class(@ptrCast(handle), "zigui-focus-frame");
}

fn unmark(w: *c.Widget) void {
    c.gtk_widget_remove_css_class(w, "zigui-focus-frame");
    var child = c.gtk_widget_get_first_child(w);
    while (child) |at| : (child = c.gtk_widget_get_next_sibling(at)) unmark(at);
}

fn gpuView(w: *extra.GpuView) *c.Widget {
    const area = c.gtk_gl_area_new();
    c.gtk_widget_set_size_request(area, @intCast(w.width), @intCast(w.height));
    w.native = area;
    return area;
}
