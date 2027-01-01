//! GTK4, GLib and cairo declarations. Written out by hand so that building
//! needs only the shared libraries, not the development headers. Everything
//! here exists in GTK 4.10, the oldest version the backend supports.

const std = @import("std");

pub const Application = opaque {};
pub const Widget = opaque {};
pub const TextBuffer = opaque {};
pub const Controller = opaque {};
pub const Adjustment = opaque {};
pub const Cairo = opaque {};
pub const Surface = opaque {};
pub const MainLoop = opaque {};
pub const AsyncResult = opaque {};
pub const File = opaque {};
pub const DateTime = opaque {};
pub const Event = opaque {};
pub const CssProvider = opaque {};
pub const Display = opaque {};
pub const Clipboard = opaque {};
pub const Value = opaque {};
pub const PageSetup = opaque {};
pub const FontDescription = opaque {};

pub const gboolean = c_int;
pub const yes: gboolean = 1;
pub const no: gboolean = 0;

pub fn boolean(value: bool) gboolean {
    return if (value) yes else no;
}

pub const horizontal: c_int = 0;
pub const vertical: c_int = 1;

pub const Rgba = extern struct { r: f32, g: f32, b: f32, a: f32 };
pub const Rectangle = extern struct { x: c_int, y: c_int, width: c_int, height: c_int };
pub const Point = extern struct { x: f32, y: f32 };
pub const GError = extern struct { domain: u32, code: c_int, message: [*:0]const u8 };

/// Opaque to us; the layout only has to be as large as GTK's.
pub const TextIter = extern struct {
    p1: ?*anyopaque = null,
    p2: ?*anyopaque = null,
    ints1: [6]c_int = @splat(0),
    p3: ?*anyopaque = null,
    p4: ?*anyopaque = null,
    ints2: [3]c_int = @splat(0),
    p5: ?*anyopaque = null,
};

/// GTK_INVALID_LIST_POSITION: reported by a GtkDropDown with no selection.
pub const invalid_position: c_uint = std.math.maxInt(c_uint);

/// G_TYPE_STRING.
pub const type_string: usize = 16 << 2;

// GLib and GObject
pub extern fn g_object_unref(object: *anyopaque) void;
pub extern fn g_object_ref(object: *anyopaque) *anyopaque;
pub extern fn g_object_set_data(object: *anyopaque, key: [*:0]const u8, data: ?*anyopaque) void;
pub extern fn g_object_get_data(object: *anyopaque, key: [*:0]const u8) ?*anyopaque;
pub extern fn g_free(mem: ?*anyopaque) void;
pub extern fn g_error_free(err: *GError) void;
pub extern fn g_idle_add(function: *const fn (?*anyopaque) callconv(.c) gboolean, data: ?*anyopaque) c_uint;
pub extern fn g_timeout_add(ms: c_uint, function: *const fn (?*anyopaque) callconv(.c) gboolean, data: ?*anyopaque) c_uint;
pub extern fn g_source_remove(tag: c_uint) gboolean;
pub extern fn g_get_monotonic_time() i64;
pub extern fn g_main_context_iteration(context: ?*anyopaque, may_block: gboolean) gboolean;
pub extern fn g_main_loop_new(context: ?*anyopaque, running: gboolean) *MainLoop;
pub extern fn g_main_loop_run(loop: *MainLoop) void;
pub extern fn g_main_loop_quit(loop: *MainLoop) void;
pub extern fn g_main_loop_unref(loop: *MainLoop) void;
pub extern fn g_value_get_string(value: *const Value) ?[*:0]const u8;
pub extern fn g_date_time_new_local(year: c_int, month: c_int, day: c_int, hour: c_int, minute: c_int, seconds: f64) ?*DateTime;
pub extern fn g_date_time_get_ymd(date: *DateTime, year: *c_int, month: *c_int, day: *c_int) void;
pub extern fn g_date_time_unref(date: *DateTime) void;
pub extern fn g_file_get_path(file: *File) ?[*:0]u8;
pub extern fn g_signal_connect_data(
    instance: *anyopaque,
    signal: [*:0]const u8,
    handler: *const anyopaque,
    data: ?*anyopaque,
    destroy: ?*const anyopaque,
    flags: c_uint,
) c_ulong;

// Application and windows
pub extern fn g_application_run(app: *Application, argc: c_int, argv: ?[*][*:0]u8) c_int;
pub extern fn g_application_quit(app: *Application) void;
pub extern fn gtk_init_check() gboolean;
pub extern fn gtk_application_new(id: [*:0]const u8, flags: c_uint) ?*Application;
pub extern fn gtk_application_window_new(app: *Application) *Widget;
pub extern fn gtk_application_get_active_window(app: *Application) ?*Widget;
pub extern fn gtk_window_new() *Widget;
pub extern fn gtk_window_set_title(window: *Widget, title: [*:0]const u8) void;
pub extern fn gtk_window_set_icon_name(window: *Widget, name: ?[*:0]const u8) void;
pub extern fn gtk_window_set_default_size(window: *Widget, width: c_int, height: c_int) void;
pub extern fn gtk_window_set_resizable(window: *Widget, resizable: gboolean) void;
pub extern fn gtk_window_set_decorated(window: *Widget, decorated: gboolean) void;
pub extern fn gtk_window_set_modal(window: *Widget, modal: gboolean) void;
pub extern fn gtk_window_set_transient_for(window: *Widget, parent: ?*Widget) void;
pub extern fn gtk_window_set_default_widget(window: *Widget, widget: ?*Widget) void;
pub extern fn gtk_window_set_child(window: *Widget, child: ?*Widget) void;
pub extern fn gtk_window_set_titlebar(window: *Widget, bar: ?*Widget) void;
pub extern fn gtk_window_present(window: *Widget) void;
pub extern fn gtk_window_destroy(window: *Widget) void;
pub extern fn gtk_header_bar_new() *Widget;
pub extern fn gtk_header_bar_set_decoration_layout(bar: *Widget, layout: ?[*:0]const u8) void;

// Widget
pub extern fn gtk_widget_set_visible(w: *Widget, visible: gboolean) void;
pub extern fn gtk_widget_set_sensitive(w: *Widget, sensitive: gboolean) void;
pub extern fn gtk_widget_set_focusable(w: *Widget, focusable: gboolean) void;
pub extern fn gtk_widget_set_tooltip_text(w: *Widget, text: ?[*:0]const u8) void;
pub extern fn gtk_widget_set_hexpand(w: *Widget, expand: gboolean) void;
pub extern fn gtk_widget_set_vexpand(w: *Widget, expand: gboolean) void;
pub extern fn gtk_widget_set_halign(w: *Widget, alignment: c_int) void;
pub extern fn gtk_widget_set_valign(w: *Widget, alignment: c_int) void;
pub extern fn gtk_widget_set_size_request(w: *Widget, width: c_int, height: c_int) void;
pub extern fn gtk_widget_set_margin_top(w: *Widget, margin: c_int) void;
pub extern fn gtk_widget_set_margin_bottom(w: *Widget, margin: c_int) void;
pub extern fn gtk_widget_set_margin_start(w: *Widget, margin: c_int) void;
pub extern fn gtk_widget_set_margin_end(w: *Widget, margin: c_int) void;
pub extern fn gtk_widget_set_cursor_from_name(w: *Widget, name: ?[*:0]const u8) void;
pub extern fn gtk_widget_set_parent(w: *Widget, parent: *Widget) void;
pub extern fn gtk_widget_unparent(w: *Widget) void;
pub extern fn gtk_widget_get_parent(w: *Widget) ?*Widget;
pub extern fn gtk_widget_get_root(w: *Widget) ?*Widget;
pub extern fn gtk_widget_get_first_child(w: *Widget) ?*Widget;
pub extern fn gtk_widget_get_next_sibling(w: *Widget) ?*Widget;
pub extern fn gtk_widget_get_ancestor(w: *Widget, kind: usize) ?*Widget;
pub extern fn gtk_widget_get_width(w: *Widget) c_int;
pub extern fn gtk_widget_get_height(w: *Widget) c_int;
pub extern fn gtk_widget_get_scale_factor(w: *Widget) c_int;
pub extern fn gtk_widget_get_display(w: *Widget) *Display;
pub extern fn gtk_widget_get_color(w: *Widget, color: *Rgba) void;
pub extern fn gtk_widget_get_native(w: *Widget) ?*Widget;
pub extern fn gtk_widget_compute_point(w: *Widget, target: *Widget, point: *const Point, out: *Point) gboolean;
pub extern fn gtk_widget_pick(w: *Widget, x: f64, y: f64, flags: c_uint) ?*Widget;
pub extern fn gtk_widget_grab_focus(w: *Widget) gboolean;
pub extern fn gtk_widget_queue_draw(w: *Widget) void;
pub extern fn gtk_widget_add_css_class(w: *Widget, class: [*:0]const u8) void;
pub extern fn gtk_widget_remove_css_class(w: *Widget, class: [*:0]const u8) void;
pub extern fn gtk_widget_add_controller(w: *Widget, controller: *Controller) void;
pub extern fn gtk_accessible_update_property(w: *Widget, first: c_int, ...) void;
pub extern fn gtk_native_get_surface(native: *Widget) ?*Surface;
pub extern fn gtk_native_get_surface_transform(native: *Widget, x: *f64, y: *f64) void;

// Text and images
pub extern fn gtk_label_new(text: ?[*:0]const u8) *Widget;
pub extern fn gtk_label_set_text(label: *Widget, text: [*:0]const u8) void;
pub extern fn gtk_label_set_text_with_mnemonic(label: *Widget, text: [*:0]const u8) void;
pub extern fn gtk_label_set_markup(label: *Widget, text: [*:0]const u8) void;
pub extern fn gtk_label_set_mnemonic_widget(label: *Widget, target: ?*Widget) void;
pub extern fn gtk_label_set_xalign(label: *Widget, align_: f32) void;
pub extern fn gtk_label_set_yalign(label: *Widget, align_: f32) void;
pub extern fn gtk_label_set_wrap(label: *Widget, wrap: gboolean) void;
pub extern fn gtk_label_set_selectable(label: *Widget, selectable: gboolean) void;
pub extern fn gtk_picture_new_for_filename(path: [*:0]const u8) *Widget;
pub extern fn gtk_image_new_from_file(path: [*:0]const u8) *Widget;
pub extern fn gtk_entry_new() *Widget;
pub extern fn gtk_entry_set_placeholder_text(entry: *Widget, text: ?[*:0]const u8) void;
pub extern fn gtk_entry_set_visibility(entry: *Widget, visible: gboolean) void;
pub extern fn gtk_entry_set_invisible_char(entry: *Widget, ch: u32) void;
pub extern fn gtk_entry_set_max_length(entry: *Widget, max: c_int) void;
pub extern fn gtk_entry_set_activates_default(entry: *Widget, setting: gboolean) void;
pub extern fn gtk_editable_set_text(editable: *Widget, text: [*:0]const u8) void;
pub extern fn gtk_editable_get_text(editable: *Widget) [*:0]const u8;
pub extern fn gtk_editable_set_editable(editable: *Widget, editable: gboolean) void;
pub extern fn gtk_editable_set_position(editable: *Widget, position: c_int) void;
pub extern fn gtk_editable_label_new(text: [*:0]const u8) *Widget;
pub extern fn gtk_editable_label_get_editing(label: *Widget) gboolean;
pub extern fn gtk_search_entry_new() *Widget;
pub extern fn gtk_search_entry_set_placeholder_text(entry: *Widget, text: ?[*:0]const u8) void;
pub extern fn gtk_text_view_new() *Widget;
pub extern fn gtk_text_view_get_buffer(view: *Widget) *TextBuffer;
pub extern fn gtk_text_view_set_wrap_mode(view: *Widget, wrap: c_int) void;
pub extern fn gtk_text_view_set_left_margin(w: *Widget, margin: c_int) void;
pub extern fn gtk_text_view_set_top_margin(w: *Widget, margin: c_int) void;
pub extern fn gtk_text_buffer_set_text(buffer: *TextBuffer, text: [*:0]const u8, len: c_int) void;
pub extern fn gtk_text_buffer_get_start_iter(buffer: *TextBuffer, iter: *TextIter) void;
pub extern fn gtk_text_buffer_get_end_iter(buffer: *TextBuffer, iter: *TextIter) void;
pub extern fn gtk_text_buffer_get_iter_at_offset(buffer: *TextBuffer, iter: *TextIter, offset: c_int) void;
pub extern fn gtk_text_buffer_get_text(buffer: *TextBuffer, start: *const TextIter, end: *const TextIter, hidden: gboolean) [*:0]u8;
pub extern fn gtk_text_buffer_create_tag(buffer: *TextBuffer, name: [*:0]const u8, first: ?[*:0]const u8, ...) *anyopaque;
pub extern fn gtk_text_buffer_apply_tag_by_name(buffer: *TextBuffer, name: [*:0]const u8, start: *const TextIter, end: *const TextIter) void;
pub extern fn gtk_text_buffer_remove_all_tags(buffer: *TextBuffer, start: *const TextIter, end: *const TextIter) void;

// Buttons and values
pub extern fn gtk_button_new() *Widget;
pub extern fn gtk_button_new_with_label(label: [*:0]const u8) *Widget;
pub extern fn gtk_button_new_with_mnemonic(label: [*:0]const u8) *Widget;
pub extern fn gtk_button_set_child(button: *Widget, child: ?*Widget) void;
pub extern fn gtk_toggle_button_new_with_label(label: [*:0]const u8) *Widget;
pub extern fn gtk_toggle_button_set_group(button: *Widget, group: ?*Widget) void;
pub extern fn gtk_toggle_button_set_active(button: *Widget, active: gboolean) void;
pub extern fn gtk_toggle_button_get_active(button: *Widget) gboolean;
pub extern fn gtk_check_button_new() *Widget;
pub extern fn gtk_check_button_new_with_mnemonic(label: [*:0]const u8) *Widget;
pub extern fn gtk_check_button_new_with_label(label: [*:0]const u8) *Widget;
pub extern fn gtk_check_button_set_active(button: *Widget, setting: gboolean) void;
pub extern fn gtk_check_button_get_active(button: *Widget) gboolean;
pub extern fn gtk_check_button_set_group(button: *Widget, group: ?*Widget) void;
pub extern fn gtk_switch_new() *Widget;
pub extern fn gtk_switch_set_active(sw: *Widget, active: gboolean) void;
pub extern fn gtk_switch_get_active(sw: *Widget) gboolean;
pub extern fn gtk_drop_down_new_from_strings(strings: [*:null]const ?[*:0]const u8) *Widget;
pub extern fn gtk_drop_down_set_selected(menu: *Widget, position: c_uint) void;
pub extern fn gtk_drop_down_get_selected(menu: *Widget) c_uint;
pub extern fn gtk_menu_button_new() *Widget;
pub extern fn gtk_menu_button_set_label(button: *Widget, label: [*:0]const u8) void;
pub extern fn gtk_menu_button_set_use_underline(button: *Widget, use: gboolean) void;
pub extern fn gtk_menu_button_set_has_frame(button: *Widget, frame: gboolean) void;
pub extern fn gtk_menu_button_set_direction(button: *Widget, direction: c_int) void;
pub extern fn gtk_menu_button_set_popover(button: *Widget, popover: ?*Widget) void;
pub extern fn gtk_menu_button_popdown(button: *Widget) void;
pub extern fn gtk_menu_button_set_create_popup_func(button: *Widget, func: ?*const fn (*Widget, ?*anyopaque) callconv(.c) void, data: ?*anyopaque, destroy: ?*const anyopaque) void;
pub extern fn gtk_scale_new_with_range(orientation: c_int, min: f64, max: f64, step: f64) *Widget;
pub extern fn gtk_scale_set_draw_value(scale: *Widget, draw: gboolean) void;
pub extern fn gtk_range_set_value(range: *Widget, value: f64) void;
pub extern fn gtk_range_get_value(range: *Widget) f64;
pub extern fn gtk_spin_button_new_with_range(min: f64, max: f64, step: f64) *Widget;
pub extern fn gtk_spin_button_set_value(spin: *Widget, value: f64) void;
pub extern fn gtk_spin_button_get_value(spin: *Widget) f64;
pub extern fn gtk_spin_button_set_digits(spin: *Widget, digits: c_uint) void;
pub extern fn gtk_adjustment_new(value: f64, lower: f64, upper: f64, step: f64, page_step: f64, page: f64) *Adjustment;
pub extern fn gtk_adjustment_configure(a: *Adjustment, value: f64, lower: f64, upper: f64, step: f64, page_step: f64, page: f64) void;
pub extern fn gtk_adjustment_get_value(a: *Adjustment) f64;
pub extern fn gtk_adjustment_set_value(a: *Adjustment, value: f64) void;
pub extern fn gtk_scrollbar_new(orientation: c_int, adjustment: ?*Adjustment) *Widget;
pub extern fn gtk_scrollbar_get_adjustment(bar: *Widget) *Adjustment;
pub extern fn gtk_progress_bar_new() *Widget;
pub extern fn gtk_progress_bar_set_fraction(bar: *Widget, fraction: f64) void;
pub extern fn gtk_progress_bar_pulse(bar: *Widget) void;
pub extern fn gtk_spinner_new() *Widget;
pub extern fn gtk_spinner_start(spinner: *Widget) void;
pub extern fn gtk_spinner_stop(spinner: *Widget) void;
pub extern fn gtk_calendar_new() *Widget;
pub extern fn gtk_calendar_select_day(calendar: *Widget, date: *DateTime) void;
pub extern fn gtk_calendar_get_date(calendar: *Widget) *DateTime;

// Containers
pub extern fn gtk_box_new(orientation: c_int, spacing: c_int) *Widget;
pub extern fn gtk_box_append(box: *Widget, child: *Widget) void;
pub extern fn gtk_box_remove(box: *Widget, child: *Widget) void;
pub extern fn gtk_box_set_homogeneous(box: *Widget, homogeneous: gboolean) void;
pub extern fn gtk_grid_new() *Widget;
pub extern fn gtk_grid_attach(grid: *Widget, child: *Widget, column: c_int, row: c_int, width: c_int, height: c_int) void;
pub extern fn gtk_grid_remove(grid: *Widget, child: *Widget) void;
pub extern fn gtk_grid_remove_row(grid: *Widget, row: c_int) void;
pub extern fn gtk_grid_set_row_spacing(grid: *Widget, spacing: c_uint) void;
pub extern fn gtk_grid_set_column_spacing(grid: *Widget, spacing: c_uint) void;
pub extern fn gtk_frame_new(label: ?[*:0]const u8) *Widget;
pub extern fn gtk_frame_set_child(frame: *Widget, child: ?*Widget) void;
pub extern fn gtk_frame_set_label_widget(frame: *Widget, label: ?*Widget) void;
pub extern fn gtk_stack_new() *Widget;
pub extern fn gtk_stack_add_child(stack: *Widget, child: *Widget) *anyopaque;
pub extern fn gtk_stack_remove(stack: *Widget, child: *Widget) void;
pub extern fn gtk_stack_set_visible_child(stack: *Widget, child: *Widget) void;
pub extern fn gtk_stack_set_transition_type(stack: *Widget, transition: c_int) void;
pub extern fn gtk_notebook_new() *Widget;
pub extern fn gtk_notebook_append_page(book: *Widget, child: *Widget, tab: ?*Widget) c_int;
pub extern fn gtk_notebook_set_current_page(book: *Widget, page: c_int) void;
pub extern fn gtk_paned_new(orientation: c_int) *Widget;
pub extern fn gtk_paned_set_start_child(paned: *Widget, child: ?*Widget) void;
pub extern fn gtk_paned_set_end_child(paned: *Widget, child: ?*Widget) void;
pub extern fn gtk_paned_set_position(paned: *Widget, position: c_int) void;
pub extern fn gtk_paned_get_position(paned: *Widget) c_int;
pub extern fn gtk_scrolled_window_new() *Widget;
pub extern fn gtk_scrolled_window_set_child(scrolled: *Widget, child: ?*Widget) void;
pub extern fn gtk_scrolled_window_set_min_content_height(scrolled: *Widget, height: c_int) void;
pub extern fn gtk_scrolled_window_set_max_content_height(scrolled: *Widget, height: c_int) void;
pub extern fn gtk_scrolled_window_set_propagate_natural_height(scrolled: *Widget, propagate: gboolean) void;
pub extern fn gtk_scrolled_window_set_propagate_natural_width(scrolled: *Widget, propagate: gboolean) void;
pub extern fn gtk_scrolled_window_set_has_frame(scrolled: *Widget, frame: gboolean) void;
pub extern fn gtk_scrolled_window_get_hadjustment(scrolled: *Widget) *Adjustment;
pub extern fn gtk_scrolled_window_get_vadjustment(scrolled: *Widget) *Adjustment;
pub extern fn gtk_list_box_new() *Widget;
pub extern fn gtk_list_box_append(box: *Widget, child: *Widget) void;
pub extern fn gtk_list_box_remove(box: *Widget, child: *Widget) void;
pub extern fn gtk_list_box_set_selection_mode(box: *Widget, mode: c_int) void;
pub extern fn gtk_list_box_get_row_at_index(box: *Widget, index: c_int) ?*Widget;
pub extern fn gtk_list_box_select_row(box: *Widget, row: ?*Widget) void;
pub extern fn gtk_list_box_unselect_row(box: *Widget, row: *Widget) void;
pub extern fn gtk_list_box_row_get_index(row: *Widget) c_int;
pub extern fn gtk_list_box_row_is_selected(row: *Widget) gboolean;
pub extern fn gtk_revealer_new() *Widget;
pub extern fn gtk_revealer_set_child(revealer: *Widget, child: ?*Widget) void;
pub extern fn gtk_revealer_set_reveal_child(revealer: *Widget, reveal: gboolean) void;
pub extern fn gtk_revealer_set_transition_type(revealer: *Widget, transition: c_int) void;
pub extern fn gtk_popover_new() *Widget;
pub extern fn gtk_popover_get_type() usize;
pub extern fn gtk_popover_set_child(popover: *Widget, child: ?*Widget) void;
pub extern fn gtk_popover_set_autohide(popover: *Widget, autohide: gboolean) void;
pub extern fn gtk_popover_set_has_arrow(popover: *Widget, arrow: gboolean) void;
pub extern fn gtk_popover_set_pointing_to(popover: *Widget, rect: ?*const Rectangle) void;
pub extern fn gtk_popover_popup(popover: *Widget) void;
pub extern fn gtk_popover_popdown(popover: *Widget) void;
pub extern fn gtk_separator_new(orientation: c_int) *Widget;
pub extern fn gtk_fixed_new() *Widget;
pub extern fn gtk_fixed_put(fixed: *Widget, child: *Widget, x: f64, y: f64) void;
pub extern fn gtk_fixed_move(fixed: *Widget, child: *Widget, x: f64, y: f64) void;
pub extern fn gtk_fixed_remove(fixed: *Widget, child: *Widget) void;
pub extern fn gtk_gl_area_new() *Widget;
pub const DrawFunc = *const fn (*Widget, *Cairo, c_int, c_int, ?*anyopaque) callconv(.c) void;
pub extern fn gtk_drawing_area_new() *Widget;
pub extern fn gtk_drawing_area_set_draw_func(area: *Widget, func: DrawFunc, data: ?*anyopaque, destroy: ?*const anyopaque) void;

// Input
pub const capture: c_int = 1;
pub extern fn gtk_event_controller_set_propagation_phase(controller: *Controller, phase: c_int) void;
pub extern fn gtk_event_controller_get_widget(controller: *Controller) *Widget;
pub extern fn gtk_event_controller_key_new() *Controller;
pub extern fn gtk_event_controller_focus_new() *Controller;
pub extern fn gtk_event_controller_legacy_new() *Controller;
pub extern fn gtk_event_controller_scroll_new(flags: c_uint) *Controller;
pub extern fn gtk_gesture_drag_new() *Controller;
pub extern fn gtk_gesture_drag_get_start_point(gesture: *Controller, x: *f64, y: *f64) gboolean;
pub extern fn gtk_gesture_swipe_new() *Controller;
pub extern fn gtk_gesture_zoom_new() *Controller;
pub extern fn gtk_gesture_click_new() *Controller;
pub extern fn gtk_gesture_single_get_current_button(gesture: *Controller) c_uint;
pub extern fn gtk_event_controller_get_current_event(controller: *Controller) ?*Event;
pub extern fn gtk_drag_source_new() *Controller;
pub extern fn gtk_drag_source_set_content(source: *Controller, content: ?*anyopaque) void;
pub extern fn gtk_drop_target_new(kind: usize, actions: c_uint) *Controller;
pub extern fn gdk_content_provider_new_typed(kind: usize, ...) *anyopaque;
pub const event_motion: c_int = 1;
pub const event_press: c_int = 2;
pub const event_release: c_int = 3;
pub extern fn gdk_event_get_event_type(event: *Event) c_int;
pub extern fn gdk_event_get_position(event: *Event, x: *f64, y: *f64) gboolean;
pub extern fn gdk_event_get_device(event: *Event) ?*anyopaque;
pub extern fn gdk_event_get_time(event: *Event) u32;
pub extern fn gdk_button_event_get_button(event: *Event) c_uint;
pub extern fn gdk_keyval_to_unicode(keyval: c_uint) u32;
pub extern fn gdk_toplevel_begin_resize(toplevel: *Surface, edge: c_int, device: ?*anyopaque, button: c_int, x: f64, y: f64, time: u32) void;

// Display services
pub extern fn gdk_display_get_default() ?*Display;
pub extern fn gdk_display_get_clipboard(display: *Display) *Clipboard;
pub extern fn gdk_clipboard_set_text(clipboard: *Clipboard, text: [*:0]const u8) void;
pub extern fn gdk_clipboard_is_local(clipboard: *Clipboard) gboolean;
pub const AsyncCallback = *const fn (?*anyopaque, *AsyncResult, ?*anyopaque) callconv(.c) void;
pub extern fn gdk_clipboard_read_text_async(clipboard: *Clipboard, cancellable: ?*anyopaque, callback: AsyncCallback, data: ?*anyopaque) void;
pub extern fn gdk_clipboard_read_text_finish(clipboard: *Clipboard, result: *AsyncResult, err: ?*?*GError) ?[*:0]u8;
pub extern fn gtk_css_provider_new() *CssProvider;
pub extern fn gtk_css_provider_load_from_data(provider: *CssProvider, data: [*:0]const u8, len: isize) void;
pub extern fn gtk_style_context_add_provider_for_display(display: *Display, provider: *CssProvider, priority: c_uint) void;

// Dialogs
pub extern fn gtk_alert_dialog_new(format: [*:0]const u8, ...) *anyopaque;
pub extern fn gtk_alert_dialog_set_buttons(dialog: *anyopaque, labels: [*:null]const ?[*:0]const u8) void;
pub extern fn gtk_alert_dialog_set_cancel_button(dialog: *anyopaque, button: c_int) void;
pub extern fn gtk_alert_dialog_set_default_button(dialog: *anyopaque, button: c_int) void;
pub extern fn gtk_alert_dialog_choose(dialog: *anyopaque, parent: ?*Widget, cancellable: ?*anyopaque, callback: AsyncCallback, data: ?*anyopaque) void;
pub extern fn gtk_alert_dialog_choose_finish(dialog: *anyopaque, result: *AsyncResult, err: ?*?*GError) c_int;
pub extern fn gtk_file_dialog_new() *anyopaque;
pub extern fn gtk_file_dialog_open(dialog: *anyopaque, parent: ?*Widget, cancellable: ?*anyopaque, callback: AsyncCallback, data: ?*anyopaque) void;
pub extern fn gtk_file_dialog_open_finish(dialog: *anyopaque, result: *AsyncResult, err: ?*?*GError) ?*File;
pub extern fn gtk_file_dialog_save(dialog: *anyopaque, parent: ?*Widget, cancellable: ?*anyopaque, callback: AsyncCallback, data: ?*anyopaque) void;
pub extern fn gtk_file_dialog_save_finish(dialog: *anyopaque, result: *AsyncResult, err: ?*?*GError) ?*File;
pub extern fn gtk_file_dialog_select_folder(dialog: *anyopaque, parent: ?*Widget, cancellable: ?*anyopaque, callback: AsyncCallback, data: ?*anyopaque) void;
pub extern fn gtk_file_dialog_select_folder_finish(dialog: *anyopaque, result: *AsyncResult, err: ?*?*GError) ?*File;
pub extern fn gtk_color_dialog_new() *anyopaque;
pub extern fn gtk_color_dialog_set_with_alpha(dialog: *anyopaque, alpha: gboolean) void;
pub extern fn gtk_color_dialog_choose_rgba(dialog: *anyopaque, parent: ?*Widget, initial: ?*const Rgba, cancellable: ?*anyopaque, callback: AsyncCallback, data: ?*anyopaque) void;
pub extern fn gtk_color_dialog_choose_rgba_finish(dialog: *anyopaque, result: *AsyncResult, err: ?*?*GError) ?*Rgba;
pub extern fn gdk_rgba_free(color: *Rgba) void;
pub extern fn gtk_font_dialog_new() *anyopaque;
pub extern fn gtk_font_dialog_choose_font(dialog: *anyopaque, parent: ?*Widget, initial: ?*FontDescription, cancellable: ?*anyopaque, callback: AsyncCallback, data: ?*anyopaque) void;
pub extern fn gtk_font_dialog_choose_font_finish(dialog: *anyopaque, result: *AsyncResult, err: ?*?*GError) ?*FontDescription;
pub extern fn pango_font_description_get_family(desc: *FontDescription) ?[*:0]const u8;
pub extern fn pango_font_description_get_size(desc: *FontDescription) c_int;
pub extern fn pango_font_description_get_weight(desc: *FontDescription) c_int;
pub extern fn pango_font_description_get_style(desc: *FontDescription) c_int;
pub extern fn pango_font_description_free(desc: *FontDescription) void;
pub extern fn gtk_print_unix_dialog_new(title: ?[*:0]const u8, parent: ?*Widget) *Widget;
pub extern fn gtk_print_unix_dialog_get_page_setup(dialog: *Widget) ?*PageSetup;
pub extern fn gtk_page_setup_unix_dialog_new(title: ?[*:0]const u8, parent: ?*Widget) *Widget;
pub extern fn gtk_page_setup_unix_dialog_get_page_setup(dialog: *Widget) ?*PageSetup;
pub extern fn gtk_page_setup_new() *PageSetup;
pub extern fn gtk_page_setup_unix_dialog_set_page_setup(dialog: *Widget, setup: *PageSetup) void;
pub extern fn gtk_page_setup_get_paper_size(setup: *PageSetup) *anyopaque;
pub extern fn gtk_paper_size_get_display_name(size: *anyopaque) [*:0]const u8;

// cairo
pub extern fn cairo_save(cr: *Cairo) void;
pub extern fn cairo_restore(cr: *Cairo) void;
pub extern fn cairo_translate(cr: *Cairo, x: f64, y: f64) void;
pub extern fn cairo_scale(cr: *Cairo, x: f64, y: f64) void;
pub extern fn cairo_set_source_rgba(cr: *Cairo, r: f64, g: f64, b: f64, a: f64) void;
pub extern fn cairo_set_source_surface(cr: *Cairo, surface: *anyopaque, x: f64, y: f64) void;
pub extern fn cairo_set_line_width(cr: *Cairo, width: f64) void;
pub extern fn cairo_set_line_cap(cr: *Cairo, cap: c_int) void;
pub extern fn cairo_new_path(cr: *Cairo) void;
pub extern fn cairo_move_to(cr: *Cairo, x: f64, y: f64) void;
pub extern fn cairo_line_to(cr: *Cairo, x: f64, y: f64) void;
pub extern fn cairo_arc(cr: *Cairo, x: f64, y: f64, radius: f64, from: f64, to: f64) void;
pub extern fn cairo_rectangle(cr: *Cairo, x: f64, y: f64, w: f64, h: f64) void;
pub extern fn cairo_fill(cr: *Cairo) void;
pub extern fn cairo_stroke(cr: *Cairo) void;
pub extern fn cairo_paint(cr: *Cairo) void;
pub extern fn cairo_set_font_size(cr: *Cairo, size: f64) void;
pub extern fn cairo_show_text(cr: *Cairo, text: [*:0]const u8) void;
pub extern fn cairo_image_surface_create_from_png(path: [*:0]const u8) *anyopaque;
pub extern fn cairo_surface_status(surface: *anyopaque) c_int;
pub extern fn cairo_surface_destroy(surface: *anyopaque) void;
