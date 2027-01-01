//! Controls the platform has none of, for the backends that paint them
//! themselves (Win32, Cocoa).
//!
//! `P` is the backend's peer (see `layout.zig`). Beyond that it offers
//! `extent()`, `repaint()`, `capture(on)`, `timer(on)` and `now()`. What
//! `paint` draws with is the backend's `Painter`.

const std = @import("std");
const layout = @import("layout.zig");
const widget = @import("../widget.zig");
const extra = @import("../extra.zig");
const Rect = layout.Rect;
const Point = layout.Point;

/// Cell of the calendar grids, before scaling.
pub const day_width = 34;
pub const day_height = 22;

pub const Font = enum { normal, bold, lcd };
pub const Align = enum { left, center, right, top_left };

/// Colors are 0xBBGGRR.
pub fn blend(over: u32, under: u32, percent: u32) u32 {
    var out: u32 = 0;
    for ([_]u5{ 0, 8, 16 }) |shift| {
        const a = over >> shift & 0xFF;
        const b = under >> shift & 0xFF;
        out |= (a * percent + b * (100 - percent)) / 100 << shift;
    }
    return out;
}

/// What the user did to a canvas.
pub const Action = union(enum) {
    press: Point,
    drag: Point,
    release,
    tick,
    /// In notches, up is positive.
    wheel: f64,
    /// 1 for up and right, -1 for down and left.
    arrow: i32,
};

fn fraction(value: f64, min: f64, max: f64) f64 {
    return if (max > min) std.math.clamp((value - min) / (max - min), 0, 1) else 0;
}

pub fn along(length: i32, part: f64) i32 {
    return @intFromFloat(@round(@as(f64, @floatFromInt(length)) * part));
}

fn round(value: f64) i32 {
    return std.math.lossyCast(i32, @round(value));
}

pub fn Canvas(comptime P: type) type {
    return struct {
        const dial_start = 0.75 * std.math.pi;
        const dial_sweep = 1.5 * std.math.pi;

        pub fn paint(p: *P, node: widget.Widget, g: P.Painter, rect: Rect) void {
            const env = p.env;
            g.clear(rect);
            const accent = env.accentColor();
            const middle = @divTrunc(rect.bottom, 2);
            switch (node) {
                .dial => |w| {
                    const x = @divTrunc(rect.right, 2);
                    const radius = @min(x, middle) - env.px(7);
                    const angle = dial_start + dial_sweep * fraction(w.value, w.min, w.max);
                    arc(g, x, middle, radius, dial_start, dial_start + dial_sweep, g.ink(12));
                    arc(g, x, middle, radius, dial_start, angle, accent);
                    g.knob(x + along(radius, @cos(angle)), middle + along(radius, @sin(angle)), env.px(5));
                },
                .range_slider => |w| {
                    const inset = env.px(10);
                    const length = rect.right - 2 * inset;
                    const a = inset + along(length, fraction(w.first, w.min, w.max));
                    const b = inset + along(length, fraction(w.second, w.min, w.max));
                    const half = env.px(2);
                    g.fillRound(.{ .left = inset, .right = inset + length, .top = middle - half, .bottom = middle + half }, half, g.ink(12));
                    g.fillRound(.{ .left = a, .right = b, .top = middle - half, .bottom = middle + half }, half, accent);
                    g.knob(a, middle, env.px(8));
                    g.knob(b, middle, env.px(8));
                },
                .scroll_indicator => |w| {
                    const end = @divTrunc(@min(rect.right, rect.bottom), 2);
                    g.fillRound(rect, end, g.ink(8));
                    const from = w.position * (1 - w.size);
                    g.fillRound(if (w.orientation == .vertical)
                        .{ .top = along(rect.bottom, from), .bottom = along(rect.bottom, from + w.size), .right = rect.right }
                    else
                        .{ .left = along(rect.right, from), .right = along(rect.right, from + w.size), .bottom = rect.bottom }, end, g.ink(45));
                },
                .page_indicator => |w| for (0..w.count) |i| {
                    g.dot(env.px(@as(i32, @intCast(i)) * 16 + 8), middle, env.px(4), g.ink(if (i == w.current) 85 else 20));
                },
                .lcd_number => |w| {
                    g.fillRound(rect, env.px(8), g.ink(4));
                    g.frameRound(rect, env.px(8), g.ink(12));
                    var buf: [400]u8 = undefined;
                    const digits: usize = w.digits;
                    const text: []const u8 = if (w.overflow) blk: {
                        @memset(buf[0..digits], '-');
                        break :blk buf[0..digits];
                    } else blk: {
                        const all = std.fmt.bufPrint(&buf, "{d}", .{w.value}) catch return;
                        const whole = std.mem.indexOfScalar(u8, all, '.') orelse all.len;
                        break :blk all[0..@max(whole, @min(digits, all.len))];
                    };
                    var area = rect;
                    area.right -= env.px(8);
                    g.text(.lcd, env.textColor(), text, area, .right);
                },
                .tumbler => |w| {
                    const row = @divTrunc(rect.bottom, 3);
                    g.fillRound(.{ .top = row, .bottom = 2 * row, .right = rect.right }, env.px(7), g.ink(9));
                    for (0..3) |i| {
                        const at = w.current + i;
                        if (at < 1 or at - 1 >= w.items.len) continue;
                        const top = row * @as(i32, @intCast(i));
                        const cell: Rect = .{ .top = top, .bottom = top + row, .right = rect.right };
                        g.text(if (i == 1) .bold else .normal, g.ink(if (i == 1) 100 else 40), w.items[at - 1], cell, .center);
                    }
                },
                .delay_button => |w| {
                    const label_color = g.buttonFace(rect, p.active, w.enabled);
                    const inset = env.px(10);
                    g.fillRound(.{ .left = inset, .right = inset + along(rect.right - 2 * inset, w.progress), .top = rect.bottom - env.px(7), .bottom = rect.bottom - env.px(4) }, env.px(1), accent);
                    g.text(.normal, label_color, w.label, rect, .center);
                },
                .month_grid => |w| {
                    const first: i32 = @as(i32, widget.weekday(w.year, w.month, 1)) - 1;
                    for (0..w.dayCount()) |i| {
                        const at = first + @as(i32, @intCast(i));
                        day(g, i + 1, @mod(at, 7), @divTrunc(at, 7), 100);
                    }
                },
                .day_of_week_row => |w| {
                    const names = [_][]const u8{ "Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun" };
                    for (0..7) |i| g.text(.normal, g.ink(60), names[(i + w.week_start + 6) % 7], dayRect(env, @intCast(i), 0), .center);
                },
                .week_number_column => |w| {
                    var date: usize = 1;
                    var row: i32 = 0;
                    while (date <= widget.daysInMonth(w.year, w.month)) : (row += 1) {
                        day(g, w.weekNumber(@intCast(date)), 0, row, 60);
                        date += 8 - widget.weekday(w.year, w.month, @intCast(date));
                    }
                },
                .rubber_band => |w| {
                    const r = w.geometry;
                    const x = env.px(@max(0, r.origin.x));
                    const y = env.px(@max(0, r.origin.y));
                    const band: Rect = .{ .left = x, .top = y, .right = x + env.px(@intCast(r.size.width)), .bottom = y + env.px(@intCast(r.size.height)) };
                    g.fillRound(band, env.px(4), blend(accent, env.windowColor(), 18));
                    g.frameRound(band, env.px(4), blend(accent, env.windowColor(), 70));
                },
                .graphics_view => |w| scene(g, w),
                else => {},
            }
        }

        fn dayRect(env: *const P.Env, column: i32, row: i32) Rect {
            const w = env.px(day_width);
            const h = env.px(day_height);
            return .{ .left = column * w, .right = (column + 1) * w, .top = row * h, .bottom = (row + 1) * h };
        }

        fn day(g: P.Painter, number: usize, column: i32, row: i32, strength: u32) void {
            var buf: [8]u8 = undefined;
            const text = std.fmt.bufPrint(&buf, "{d}", .{number}) catch return;
            g.text(.normal, g.ink(strength), text, dayRect(g.env, column, row), .center);
        }

        /// GDI's own arc only takes whole pixels for its ends, so draw segments.
        fn arc(g: P.Painter, x: i32, y: i32, radius: i32, from: f64, to: f64, color: u32) void {
            var points: [49]Point = undefined;
            for (&points, 0..) |*point, i| {
                const angle = from + (to - from) * @as(f64, @floatFromInt(i)) / (points.len - 1);
                point.* = .{ .x = x + along(radius, @cos(angle)), .y = y + along(radius, @sin(angle)) };
            }
            g.polyline(&points, g.env.px(5), color);
        }

        fn scene(g: P.Painter, w: *extra.GraphicsView) void {
            const Map = struct {
                view: *extra.GraphicsView,
                fn at(m: @This(), x: f64, y: f64) Point {
                    return .{ .x = round(m.view.offset_x + x * m.view.scale), .y = round(m.view.offset_y + y * m.view.scale) };
                }
            };
            const map: Map = .{ .view = w };
            for (w.scene.items) |item| {
                const a = map.at(item.x, item.y);
                const b = map.at(item.x + item.w, item.y + item.h);
                const box: Rect = .{ .left = a.x, .top = a.y, .right = b.x, .bottom = b.y };
                const color = g.env.textColor();
                switch (item.kind) {
                    .rect => g.frame(box, color),
                    .ellipse => g.ellipse(box, color),
                    .line => g.polyline(&.{ a, map.at(item.x2, item.y2) }, 1, color),
                    .text => g.text(.normal, color, item.text, .{ .left = a.x, .top = a.y, .right = a.x + 4000, .bottom = a.y + 4000 }, .top_left),
                    .pixmap => g.picture(item.path, a, w.scale),
                }
            }
        }

        /// Returns whether the widget takes the action.
        pub fn act(p: *P, node: widget.Widget, action: Action) bool {
            switch (action) {
                .press => |at| {
                    switch (node) {
                        .dial => |w| turnTo(p, w, at),
                        .range_slider => |w| {
                            const value = rangeValue(p, w, at.x);
                            const to_first = @abs(value - w.first);
                            const to_second = @abs(value - w.second);
                            p.active = to_second < to_first or (to_second == to_first and value > w.second);
                            moveHandle(p, w, at.x);
                        },
                        .graphics_view => |w| p.grab = .{ .x = at.x - round(w.offset_x), .y = at.y - round(w.offset_y) },
                        .tumbler => |w| {
                            turnTumbler(p, w, @divTrunc(at.y * 3, @max(1, p.extent().cy)) - 1);
                            return true;
                        },
                        .delay_button => |w| {
                            if (!w.enabled) return true;
                            p.active = true;
                            p.since = P.now();
                            p.timer(true);
                            p.repaint();
                        },
                        else => return false,
                    }
                    p.capture(true);
                    return true;
                },
                .drag => |at| {
                    switch (node) {
                        .dial => |w| turnTo(p, w, at),
                        .range_slider => |w| moveHandle(p, w, at.x),
                        .graphics_view => |w| w.setOffset(@floatFromInt(at.x - p.grab.x), @floatFromInt(at.y - p.grab.y)),
                        else => return false,
                    }
                    return true;
                },
                .release => {
                    p.capture(false);
                    if (node == .delay_button) endHold(p, node.delay_button);
                    return true;
                },
                .tick => {
                    if (node != .delay_button) return false;
                    const w = node.delay_button;
                    w.hold(@intCast(@min(std.math.maxInt(u32), P.now() - p.since)));
                    if (w.progress >= 1) p.timer(false);
                    p.repaint();
                    return true;
                },
                .wheel => |turns| {
                    switch (node) {
                        .dial => |w| turnDial(p, w, w.value + turns * w.step),
                        .tumbler => |w| turnTumbler(p, w, if (turns > 0) -1 else 1),
                        .graphics_view => |w| w.setScale(std.math.clamp(w.scale * std.math.pow(f64, 1.1, turns), 0.05, 40)),
                        else => return false,
                    }
                    return true;
                },
                .arrow => |direction| {
                    switch (node) {
                        .dial => |w| turnDial(p, w, w.value + w.step * @as(f64, @floatFromInt(direction))),
                        .tumbler => |w| turnTumbler(p, w, -direction),
                        else => return false,
                    }
                    return true;
                },
            }
        }

        fn endHold(p: *P, w: *extra.DelayButton) void {
            if (!p.active) return;
            p.active = false;
            p.timer(false);
            w.release();
            w.progress = 0;
            p.repaint();
        }

        fn turnDial(p: *P, w: *extra.Dial, value: f64) void {
            w.slide(if (w.step > 0) w.min + @round((value - w.min) / w.step) * w.step else value);
            p.repaint();
        }

        fn turnTo(p: *P, w: *extra.Dial, at: Point) void {
            const size = p.extent();
            const x = @as(f64, @floatFromInt(at.x)) - @as(f64, @floatFromInt(size.cx)) / 2;
            const y = @as(f64, @floatFromInt(at.y)) - @as(f64, @floatFromInt(size.cy)) / 2;
            const angle = @mod(std.math.atan2(y, x) - dial_start, 2 * std.math.pi);
            // In the gap at the bottom the nearer end wins.
            const swept: f64 = if (angle <= dial_sweep) angle else if (angle < dial_sweep + 0.25 * std.math.pi) dial_sweep else 0;
            turnDial(p, w, w.min + (w.max - w.min) * swept / dial_sweep);
        }

        fn rangeValue(p: *P, w: *extra.RangeSlider, x: i32) f64 {
            const size = p.extent();
            const inset = p.env.px(10);
            const part = @as(f64, @floatFromInt(x - inset)) / @as(f64, @floatFromInt(@max(1, size.cx - 2 * inset)));
            return w.min + (w.max - w.min) * std.math.clamp(part, 0, 1);
        }

        /// A handle stops at the other one instead of trading places with it.
        fn moveHandle(p: *P, w: *extra.RangeSlider, x: i32) void {
            const value = rangeValue(p, w, x);
            if (p.active) w.slide(w.first, @max(value, w.first)) else w.slide(@min(value, w.second), w.second);
            p.repaint();
        }

        fn turnTumbler(p: *P, w: *extra.Tumbler, delta: i32) void {
            const next = @as(isize, @intCast(w.current)) + delta;
            if (next < 0) return;
            w.select(@intCast(next));
            p.repaint();
        }
    };
}
