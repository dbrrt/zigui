//! Peers for controls GTK has no widget for, drawn with cairo.

const std = @import("std");
const c = @import("c.zig");
const input = @import("input.zig");
const widgets = @import("widgets.zig");
const extra = @import("../../extra.zig");
const cast = widgets.cast;
const connect = widgets.connect;
const pi = std.math.pi;

fn area(w: anytype, width: c_int, height: c_int, comptime T: type, comptime paint: fn (*T, *c.Widget, *c.Cairo, f64, f64) void) *c.Widget {
    const g = c.gtk_drawing_area_new();
    c.gtk_widget_set_size_request(g, width, height);
    c.gtk_drawing_area_set_draw_func(g, &struct {
        fn draw(self: *c.Widget, cr: *c.Cairo, wide: c_int, high: c_int, data: ?*anyopaque) callconv(.c) void {
            paint(cast(T, data), self, cr, @floatFromInt(wide), @floatFromInt(high));
        }
    }.draw, w, null);
    w.native = g;
    return g;
}

/// The widget's text color, so drawings follow the theme.
fn ink(g: *c.Widget, cr: *c.Cairo, alpha: f64) void {
    var color: c.Rgba = undefined;
    c.gtk_widget_get_color(g, &color);
    c.cairo_set_source_rgba(cr, color.r, color.g, color.b, color.a * alpha);
}

fn accent(cr: *c.Cairo) void {
    c.cairo_set_source_rgba(cr, 0.21, 0.52, 0.89, 1);
}

fn dot(cr: *c.Cairo, x: f64, y: f64, radius: f64) void {
    c.cairo_new_path(cr);
    c.cairo_arc(cr, x, y, radius, 0, 2 * pi);
    c.cairo_fill(cr);
}

/// A bar with round ends, along its longer side.
fn capsule(cr: *c.Cairo, x: f64, y: f64, width: f64, height: f64) void {
    if (width <= 0 or height <= 0) return;
    const r = @min(width, height) / 2;
    c.cairo_new_path(cr);
    if (width >= height) {
        c.cairo_arc(cr, x + r, y + r, r, 0.5 * pi, 1.5 * pi);
        c.cairo_arc(cr, x + width - r, y + r, r, 1.5 * pi, 2.5 * pi);
    } else {
        c.cairo_arc(cr, x + r, y + r, r, pi, 2 * pi);
        c.cairo_arc(cr, x + r, y + height - r, r, 0, pi);
    }
    c.cairo_fill(cr);
}

/// The white handle of a slider, with its shadow.
fn knob(cr: *c.Cairo, x: f64, y: f64, radius: f64) void {
    for ([_]f64{ 1.5, 1, 0.5 }) |spread| {
        c.cairo_set_source_rgba(cr, 0, 0, 0, 0.1);
        dot(cr, x, y + 0.5, radius + spread);
    }
    c.cairo_set_source_rgba(cr, 1, 1, 1, 1);
    dot(cr, x, y, radius);
}

fn fraction(value: f64, min: f64, max: f64) f64 {
    return if (max > min) std.math.clamp((value - min) / (max - min), 0, 1) else 0;
}

fn focusOnPress(g: *c.Widget) void {
    c.gtk_widget_set_focusable(g, c.yes);
}

// --- Dial -----------------------------------------------------------------

/// The scale is a 270 degree arc open at the bottom.
const dial_start = 0.75 * pi;
const dial_sweep = 1.5 * pi;

pub fn dial(w: *extra.Dial) *c.Widget {
    const g = area(w, 64, 64, extra.Dial, paintDial);
    c.gtk_widget_set_halign(g, 1);
    focusOnPress(g);
    const drag = c.gtk_gesture_drag_new();
    connect(drag, "drag-begin", @ptrCast(&onDialPress), w);
    connect(drag, "drag-update", @ptrCast(&onDialDrag), w);
    c.gtk_widget_add_controller(g, drag);
    const scroll = c.gtk_event_controller_scroll_new(input.scroll_steps);
    connect(scroll, "scroll", @ptrCast(&onDialScroll), w);
    c.gtk_widget_add_controller(g, scroll);
    return g;
}

fn paintDial(w: *extra.Dial, g: *c.Widget, cr: *c.Cairo, width: f64, height: f64) void {
    const x = width / 2;
    const y = height / 2;
    const radius = @min(x, y) - 7;
    const angle = dial_start + dial_sweep * fraction(w.value, w.min, w.max);
    const round_cap = 1;
    c.cairo_set_line_width(cr, 5);
    c.cairo_set_line_cap(cr, round_cap);
    ink(g, cr, 0.12);
    c.cairo_new_path(cr);
    c.cairo_arc(cr, x, y, radius, dial_start, dial_start + dial_sweep);
    c.cairo_stroke(cr);
    accent(cr);
    c.cairo_new_path(cr);
    c.cairo_arc(cr, x, y, radius, dial_start, angle);
    c.cairo_stroke(cr);
    knob(cr, x + @cos(angle) * radius, y + @sin(angle) * radius, 5);
}

fn turnDial(w: *extra.Dial, value: f64) void {
    const stepped = if (w.step > 0) w.min + @round((value - w.min) / w.step) * w.step else value;
    w.slide(stepped);
    if (w.native) |g| c.gtk_widget_queue_draw(@ptrCast(g));
}

/// Value under a point, given relative to the center.
pub fn dialValue(min: f64, max: f64, x: f64, y: f64) f64 {
    const angle = @mod(std.math.atan2(y, x) - dial_start, 2 * pi);
    // In the gap at the bottom the nearer end wins.
    const swept: f64 = if (angle <= dial_sweep) angle else if (angle < dial_sweep + 0.25 * pi) dial_sweep else 0;
    return min + (max - min) * swept / dial_sweep;
}

fn dialTo(w: *extra.Dial, x: f64, y: f64) void {
    const g: *c.Widget = @ptrCast(w.native.?);
    const cx = @as(f64, @floatFromInt(c.gtk_widget_get_width(g))) / 2;
    const cy = @as(f64, @floatFromInt(c.gtk_widget_get_height(g))) / 2;
    turnDial(w, dialValue(w.min, w.max, x - cx, y - cy));
}

fn onDialPress(_: *c.Controller, x: f64, y: f64, data: ?*anyopaque) callconv(.c) void {
    const w = cast(extra.Dial, data);
    _ = c.gtk_widget_grab_focus(@ptrCast(w.native.?));
    dialTo(w, x, y);
}

fn onDialDrag(gesture: *c.Controller, dx: f64, dy: f64, data: ?*anyopaque) callconv(.c) void {
    var x: f64 = 0;
    var y: f64 = 0;
    if (c.gtk_gesture_drag_get_start_point(gesture, &x, &y) == c.no) return;
    dialTo(cast(extra.Dial, data), x + dx, y + dy);
}

fn onDialScroll(_: *c.Controller, _: f64, dy: f64, data: ?*anyopaque) callconv(.c) c.gboolean {
    const w = cast(extra.Dial, data);
    turnDial(w, w.value - dy * w.step);
    return c.yes;
}

// --- RangeSlider ----------------------------------------------------------

const track_inset: f64 = 10;

pub fn rangeSlider(w: *extra.RangeSlider) *c.Widget {
    const g = area(w, 120, 28, extra.RangeSlider, paintRange);
    focusOnPress(g);
    const drag = c.gtk_gesture_drag_new();
    connect(drag, "drag-begin", @ptrCast(&onRangePress), w);
    connect(drag, "drag-update", @ptrCast(&onRangeDrag), w);
    c.gtk_widget_add_controller(g, drag);
    return g;
}

fn paintRange(w: *extra.RangeSlider, g: *c.Widget, cr: *c.Cairo, width: f64, height: f64) void {
    const length = width - 2 * track_inset;
    const y = height / 2;
    const a = track_inset + length * fraction(w.first, w.min, w.max);
    const b = track_inset + length * fraction(w.second, w.min, w.max);
    ink(g, cr, 0.12);
    capsule(cr, track_inset, y - 2, length, 4);
    accent(cr);
    capsule(cr, a, y - 2, b - a, 4);
    knob(cr, a, y, 8);
    knob(cr, b, y, 8);
}

fn rangeValue(w: *extra.RangeSlider, x: f64) f64 {
    const width: f64 = @floatFromInt(c.gtk_widget_get_width(@ptrCast(w.native.?)));
    return w.min + (w.max - w.min) * std.math.clamp((x - track_inset) / @max(1, width - 2 * track_inset), 0, 1);
}

fn moveHandle(w: *extra.RangeSlider, x: f64) void {
    const g: *c.Widget = @ptrCast(w.native.?);
    const value = rangeValue(w, x);
    // A handle stops at the other one instead of trading places with it.
    if (c.g_object_get_data(g, "zigui-second") == null) {
        w.slide(@min(value, w.second), w.second);
    } else {
        w.slide(w.first, @max(value, w.first));
    }
    c.gtk_widget_queue_draw(g);
}

fn onRangePress(_: *c.Controller, x: f64, _: f64, data: ?*anyopaque) callconv(.c) void {
    const w = cast(extra.RangeSlider, data);
    const g: *c.Widget = @ptrCast(w.native.?);
    _ = c.gtk_widget_grab_focus(g);
    const value = rangeValue(w, x);
    const to_first = @abs(value - w.first);
    const to_second = @abs(value - w.second);
    const second = to_second < to_first or (to_second == to_first and value > w.second);
    c.g_object_set_data(g, "zigui-second", if (second) g else null);
    moveHandle(w, x);
}

fn onRangeDrag(gesture: *c.Controller, dx: f64, _: f64, data: ?*anyopaque) callconv(.c) void {
    var x: f64 = 0;
    var y: f64 = 0;
    if (c.gtk_gesture_drag_get_start_point(gesture, &x, &y) == c.no) return;
    moveHandle(cast(extra.RangeSlider, data), x + dx);
}

// --- Indicators -----------------------------------------------------------

pub fn scrollIndicator(w: *extra.ScrollIndicator) *c.Widget {
    const tall = w.orientation == .vertical;
    const g = area(w, if (tall) 6 else 80, if (tall) 80 else 6, extra.ScrollIndicator, paintIndicator);
    if (tall) c.gtk_widget_set_halign(g, 1) else c.gtk_widget_set_valign(g, 3);
    return g;
}

fn paintIndicator(w: *extra.ScrollIndicator, g: *c.Widget, cr: *c.Cairo, width: f64, height: f64) void {
    ink(g, cr, 0.08);
    capsule(cr, 0, 0, width, height);
    ink(g, cr, 0.45);
    const from = w.position * (1 - w.size);
    if (w.orientation == .vertical) {
        capsule(cr, 0, height * from, width, height * w.size);
    } else {
        capsule(cr, width * from, 0, width * w.size, height);
    }
}

pub fn pageIndicator(w: *extra.PageIndicator) *c.Widget {
    const g = area(w, @intCast(@max(1, w.count) * 16), 16, extra.PageIndicator, paintDots);
    c.gtk_widget_set_halign(g, 1);
    return g;
}

fn paintDots(w: *extra.PageIndicator, g: *c.Widget, cr: *c.Cairo, _: f64, height: f64) void {
    for (0..w.count) |i| {
        ink(g, cr, if (i == w.current) 0.85 else 0.2);
        dot(cr, @as(f64, @floatFromInt(i)) * 16 + 8, height / 2, 4);
    }
}

// --- SizeGrip -------------------------------------------------------------

pub fn sizeGrip(w: *extra.SizeGrip) *c.Widget {
    const g = area(w, 16, 16, extra.SizeGrip, paintGrip);
    c.gtk_widget_set_halign(g, 2);
    c.gtk_widget_set_valign(g, 2);
    c.gtk_widget_set_cursor_from_name(g, "se-resize");
    const click = c.gtk_gesture_click_new();
    connect(click, "pressed", @ptrCast(&onGrip), w);
    c.gtk_widget_add_controller(g, click);
    return g;
}

fn paintGrip(_: *extra.SizeGrip, g: *c.Widget, cr: *c.Cairo, width: f64, height: f64) void {
    ink(g, cr, 0.5);
    c.cairo_set_line_width(cr, 1.5);
    for ([_]f64{ 4, 8, 12 }) |inset| {
        c.cairo_move_to(cr, width - inset, height - 1);
        c.cairo_line_to(cr, width - 1, height - inset);
    }
    c.cairo_stroke(cr);
}

fn onGrip(gesture: *c.Controller, _: c_int, x: f64, y: f64, data: ?*anyopaque) callconv(.c) void {
    const w = cast(extra.SizeGrip, data);
    const g: *c.Widget = @ptrCast(w.native.?);
    const window = c.gtk_widget_get_native(g) orelse return;
    const surface = c.gtk_native_get_surface(window) orelse return;
    const ev = c.gtk_event_controller_get_current_event(gesture) orelse return;
    var at: c.Point = undefined;
    if (c.gtk_widget_compute_point(g, window, &.{ .x = @floatCast(x), .y = @floatCast(y) }, &at) == c.no) return;
    var dx: f64 = 0;
    var dy: f64 = 0;
    c.gtk_native_get_surface_transform(window, &dx, &dy);
    const south_east: c_int = 7;
    c.gdk_toplevel_begin_resize(
        surface,
        south_east,
        c.gdk_event_get_device(ev),
        @intCast(c.gtk_gesture_single_get_current_button(gesture)),
        at.x + dx,
        at.y + dy,
        c.gdk_event_get_time(ev),
    );
}

// --- GraphicsView ---------------------------------------------------------

pub fn graphicsView(w: *extra.GraphicsView) *c.Widget {
    const g = area(w, 200, 120, extra.GraphicsView, paintScene);
    const drag = c.gtk_gesture_drag_new();
    connect(drag, "drag-begin", @ptrCast(&onPanStart), w);
    connect(drag, "drag-update", @ptrCast(&onPan), w);
    c.gtk_widget_add_controller(g, drag);
    const scroll = c.gtk_event_controller_scroll_new(input.scroll_steps);
    connect(scroll, "scroll", @ptrCast(&onZoom), w);
    c.gtk_widget_add_controller(g, scroll);
    return g;
}

fn paintScene(w: *extra.GraphicsView, g: *c.Widget, cr: *c.Cairo, _: f64, _: f64) void {
    c.cairo_translate(cr, w.offset_x, w.offset_y);
    if (w.scale > 0) c.cairo_scale(cr, w.scale, w.scale);
    ink(g, cr, 1);
    c.cairo_set_line_width(cr, 1);
    for (w.scene.items) |item| {
        c.cairo_new_path(cr);
        switch (item.kind) {
            .rect => {
                c.cairo_rectangle(cr, item.x, item.y, item.w, item.h);
                c.cairo_stroke(cr);
            },
            .ellipse => {
                if (item.w <= 0 or item.h <= 0) continue;
                c.cairo_save(cr);
                c.cairo_translate(cr, item.x + item.w / 2, item.y + item.h / 2);
                c.cairo_scale(cr, item.w / 2, item.h / 2);
                c.cairo_arc(cr, 0, 0, 1, 0, 2 * pi);
                // Stroke with the scale undone, or the pen would be stretched.
                c.cairo_restore(cr);
                c.cairo_stroke(cr);
            },
            .line => {
                c.cairo_move_to(cr, item.x, item.y);
                c.cairo_line_to(cr, item.x2, item.y2);
                c.cairo_stroke(cr);
            },
            .text => {
                c.cairo_set_font_size(cr, 14);
                c.cairo_move_to(cr, item.x, item.y + 14);
                c.cairo_show_text(cr, item.text.ptr);
            },
            .pixmap => {
                const image = c.cairo_image_surface_create_from_png(item.path.ptr);
                defer c.cairo_surface_destroy(image);
                if (c.cairo_surface_status(image) != 0) continue;
                c.cairo_save(cr);
                c.cairo_set_source_surface(cr, image, item.x, item.y);
                c.cairo_paint(cr);
                c.cairo_restore(cr);
            },
        }
    }
}

fn onPanStart(gesture: *c.Controller, _: f64, _: f64, data: ?*anyopaque) callconv(.c) void {
    const w = cast(extra.GraphicsView, data);
    const g = c.gtk_event_controller_get_widget(gesture);
    // Whole pixels are enough to pan by.
    c.g_object_set_data(g, "zigui-x", @ptrFromInt(@as(usize, @bitCast(@as(isize, @intFromFloat(w.offset_x))))));
    c.g_object_set_data(g, "zigui-y", @ptrFromInt(@as(usize, @bitCast(@as(isize, @intFromFloat(w.offset_y))))));
}

fn onPan(gesture: *c.Controller, dx: f64, dy: f64, data: ?*anyopaque) callconv(.c) void {
    const g = c.gtk_event_controller_get_widget(gesture);
    const x: isize = @bitCast(@intFromPtr(c.g_object_get_data(g, "zigui-x")));
    const y: isize = @bitCast(@intFromPtr(c.g_object_get_data(g, "zigui-y")));
    cast(extra.GraphicsView, data).setOffset(@as(f64, @floatFromInt(x)) + dx, @as(f64, @floatFromInt(y)) + dy);
}

fn onZoom(_: *c.Controller, _: f64, dy: f64, data: ?*anyopaque) callconv(.c) c.gboolean {
    const w = cast(extra.GraphicsView, data);
    w.setScale(std.math.clamp(w.scale * std.math.pow(f64, 1.1, -dy), 0.05, 40));
    return c.yes;
}
