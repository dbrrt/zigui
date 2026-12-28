//! Controls Windows does not have, painted with GDI, and container chrome.

const std = @import("std");
const c = @import("c.zig");
const input = @import("input.zig");
const widgets = @import("widgets.zig");
const widget = @import("../../widget.zig");
const extra = @import("../../extra.zig");
const Peer = widgets.Peer;
const Env = widgets.Env;

/// Cell of the calendar grids, at 96 dpi.
pub const day_width = 34;
pub const day_height = 22;

/// Centered, on one line, "&" shown as it is.
const dt_center = 0x1 | 0x4 | 0x20 | 0x800;
const dt_left = 0x4 | 0x20 | 0x800;

/// A device context with a pen, a brush and a font of its own.
const Painter = struct {
    dc: c.Hdc,
    env: *Env,

    fn fill(g: Painter, rect: c.Rect, color: u32) void {
        const brush = c.CreateSolidBrush(color) orelse return;
        defer _ = c.DeleteObject(brush);
        _ = c.FillRect(g.dc, &rect, brush);
    }

    fn frame(g: Painter, rect: c.Rect, color: u32) void {
        const brush = c.CreateSolidBrush(color) orelse return;
        defer _ = c.DeleteObject(brush);
        _ = c.FrameRect(g.dc, &rect, brush);
    }

    /// Runs `paint` with a pen, and a brush unless `inside` is null.
    fn with(g: Painter, pen_width: i32, color: u32, inside: ?u32, ctx: anytype, comptime stroke: fn (c.Hdc, @TypeOf(ctx)) void) void {
        const pen = c.CreatePen(0, pen_width, color) orelse return;
        defer _ = c.DeleteObject(pen);
        const hollow_brush = 5;
        const brush = if (inside) |value| c.CreateSolidBrush(value) else null;
        defer if (brush) |b| {
            _ = c.DeleteObject(b);
        };
        const old_pen = c.SelectObject(g.dc, pen);
        const old_brush = c.SelectObject(g.dc, brush orelse c.GetStockObject(hollow_brush) orelse return);
        stroke(g.dc, ctx);
        if (old_pen) |old| _ = c.SelectObject(g.dc, old);
        if (old_brush) |old| _ = c.SelectObject(g.dc, old);
    }

    fn dot(g: Painter, x: i32, y: i32, radius: i32, color: u32) void {
        g.with(1, color, color, c.Rect{ .left = x - radius, .top = y - radius, .right = x + radius + 1, .bottom = y + radius + 1 }, ellipse);
    }

    fn text(g: Painter, font: ?c.Gdi, color: u32, value: []const u8, rect: c.Rect, flags: u32) void {
        const copy = widgets.wide(g.env.gpa, value);
        defer widgets.freeWide(g.env.gpa, copy);
        const old = if (font) |f| c.SelectObject(g.dc, f) else null;
        _ = c.SetBkMode(g.dc, 1);
        _ = c.SetTextColor(g.dc, color);
        var area = rect;
        _ = c.DrawTextW(g.dc, copy.ptr, @intCast(copy.len), &area, flags);
        if (old) |o| _ = c.SelectObject(g.dc, o);
    }

    /// The text color at `percent` strength over the background.
    fn ink(g: Painter, percent: u32) u32 {
        return blend(g.env.textColor(), g.env.windowColor(), percent);
    }
};

fn ellipse(dc: c.Hdc, r: c.Rect) void {
    _ = c.Ellipse(dc, r.left, r.top, r.right, r.bottom);
}

fn rectangle(dc: c.Hdc, r: c.Rect) void {
    _ = c.Rectangle(dc, r.left, r.top, r.right, r.bottom);
}

fn line(dc: c.Hdc, points: [2]c.Point) void {
    _ = c.MoveToEx(dc, points[0].x, points[0].y, null);
    _ = c.LineTo(dc, points[1].x, points[1].y);
}

fn blend(over: u32, under: u32, percent: u32) u32 {
    var out: u32 = 0;
    for ([_]u5{ 0, 8, 16 }) |shift| {
        const a = over >> shift & 0xFF;
        const b = under >> shift & 0xFF;
        out |= (a * percent + b * (100 - percent)) / 100 << shift;
    }
    return out;
}

/// Background, border and caption of a container, plus the focus frame.
pub fn panel(p: *Peer, dc: c.Hdc) void {
    const env = p.env;
    const g: Painter = .{ .dc = dc, .env = env };
    var rect: c.Rect = .{};
    _ = c.GetClientRect(p.hwnd, &rect);
    g.fill(rect, env.windowColor());
    if (p.border) {
        var edge = rect;
        edge.top += @divTrunc(p.top, 2);
        g.frame(edge, g.ink(25));
    }
    const caption: []const u8 = if (p.node) |node| switch (node) {
        .group_box => |w| if (w.checkable) "" else w.title,
        .dock => |w| w.title,
        else => "",
    } else "";
    if (caption.len > 0) {
        const size = widgets.measureText(env, env.font, caption, 0);
        const at: c.Rect = .{ .left = env.px(8), .right = env.px(12) + size.cx, .bottom = p.top };
        g.fill(at, env.windowColor());
        g.text(env.font, env.textColor(), caption, .{ .left = env.px(10), .right = at.right, .bottom = p.top }, dt_left);
    }
    const node = p.node orelse return;
    if (p.layout == .split) {
        const a = p.kids.items[0].handle;
        var first = [2]c.Point{ .{}, .{} };
        var bounds: c.Rect = .{};
        _ = c.GetWindowRect(a, &bounds);
        first[0] = .{ .x = bounds.right, .y = bounds.bottom };
        _ = c.MapWindowPoints(null, p.hwnd, &first, 1);
        const middle = env.px(2);
        const bar: c.Rect = if (node.splitter.orientation == .horizontal)
            .{ .left = first[0].x + middle, .right = first[0].x + middle + 1, .bottom = rect.bottom }
        else
            .{ .top = first[0].y + middle, .bottom = first[0].y + middle + 1, .right = rect.right };
        g.fill(bar, g.ink(30));
    }
    focusFrame(p, g);
}

/// A `FocusFrame` outlines another widget. That widget's own window clips
/// what is drawn around it, so the container it sits in paints the outline.
fn focusFrame(p: *Peer, g: Painter) void {
    for (p.kids.items) |kid| {
        if (g.env.framed != kid.handle) continue;
        var rect: c.Rect = .{};
        _ = c.GetWindowRect(kid.handle, &rect);
        _ = c.MapWindowPoints(null, p.hwnd, @ptrCast(&rect), 2);
        const by = 2;
        for (0..2) |i| {
            const grow = by - @as(i32, @intCast(i));
            g.frame(.{ .left = rect.left - grow, .top = rect.top - grow, .right = rect.right + grow, .bottom = rect.bottom + grow }, g.env.accentColor());
        }
    }
}

pub fn canvasProc(hwnd: c.Hwnd, msg: u32, wp: usize, lp: isize) callconv(.winapi) isize {
    if (msg == c.wm_nccreate) {
        const create: *const c.CreateStruct = @ptrFromInt(@as(usize, @bitCast(lp)));
        const made: *Peer = @ptrCast(@alignCast(create.param.?));
        made.hwnd = hwnd;
        _ = c.SetWindowLongPtrW(hwnd, -21, @bitCast(@intFromPtr(made)));
        return c.DefWindowProcW(hwnd, msg, wp, lp);
    }
    const p = widgets.peerOf(hwnd) orelse return c.DefWindowProcW(hwnd, msg, wp, lp);
    const node = p.node.?;
    switch (msg) {
        c.wm_ncdestroy => {
            _ = c.SetWindowLongPtrW(hwnd, -21, 0);
            widgets.release(p);
            return c.DefWindowProcW(hwnd, msg, wp, lp);
        },
        c.wm_erase => return 1,
        c.wm_printclient => {
            var rect: c.Rect = .{};
            _ = c.GetClientRect(hwnd, &rect);
            paint(p, node, .{ .dc = @ptrFromInt(wp), .env = p.env }, rect);
            return 0;
        },
        c.wm_paint => if (node != .gpu_view) {
            paintBuffered(p, node);
            return 0;
        },
        c.wm_setfocus, c.wm_killfocus => p.repaint(),
        c.wm_getdlgcode => return if (node == .dial or node == .range_slider or node == .tumbler) 0x1 else 0,
        else => {},
    }
    if (input.handle(p, node, hwnd, msg, wp, lp)) |result| return result;
    if (interact(p, node, msg, wp, lp)) return 0;
    return c.DefWindowProcW(hwnd, msg, wp, lp);
}

fn paintBuffered(p: *Peer, node: widget.Widget) void {
    var ps: c.PaintStruct = undefined;
    const dc = c.BeginPaint(p.hwnd, &ps) orelse return;
    defer _ = c.EndPaint(p.hwnd, &ps);
    var rect: c.Rect = .{};
    _ = c.GetClientRect(p.hwnd, &rect);
    const memory = c.CreateCompatibleDC(dc) orelse return;
    defer _ = c.DeleteDC(memory);
    const bitmap = c.CreateCompatibleBitmap(dc, @max(1, rect.right), @max(1, rect.bottom)) orelse return;
    defer _ = c.DeleteObject(bitmap);
    const old = c.SelectObject(memory, bitmap);
    paint(p, node, .{ .dc = memory, .env = p.env }, rect);
    const copy = 0x00CC0020;
    _ = c.BitBlt(dc, 0, 0, rect.right, rect.bottom, memory, 0, 0, copy);
    if (old) |o| _ = c.SelectObject(memory, o);
}

fn fraction(value: f64, min: f64, max: f64) f64 {
    return if (max > min) std.math.clamp((value - min) / (max - min), 0, 1) else 0;
}

fn along(length: i32, part: f64) i32 {
    return @intFromFloat(@round(@as(f64, @floatFromInt(length)) * part));
}

const dial_start = 0.75 * std.math.pi;
const dial_sweep = 1.5 * std.math.pi;

fn paint(p: *Peer, node: widget.Widget, g: Painter, rect: c.Rect) void {
    const env = p.env;
    g.fill(rect, env.windowColor());
    const accent = env.accentColor();
    const middle = @divTrunc(rect.bottom, 2);
    switch (node) {
        .dial => |w| {
            const x = @divTrunc(rect.right, 2);
            const radius = @min(x, middle) - env.px(5);
            const angle = dial_start + dial_sweep * fraction(w.value, w.min, w.max);
            arc(g, x, middle, radius, dial_start, dial_start + dial_sweep, g.ink(25));
            arc(g, x, middle, radius, dial_start, angle, accent);
            g.dot(x + along(radius, @cos(angle) * 0.6), middle + along(radius, @sin(angle) * 0.6), env.px(3), g.ink(90));
        },
        .range_slider => |w| {
            const inset = env.px(10);
            const length = rect.right - 2 * inset;
            const a = inset + along(length, fraction(w.first, w.min, w.max));
            const b = inset + along(length, fraction(w.second, w.min, w.max));
            const half = env.px(2);
            g.fill(.{ .left = inset, .right = inset + length, .top = middle - half, .bottom = middle + half }, g.ink(25));
            g.fill(.{ .left = a, .right = b, .top = middle - half, .bottom = middle + half }, accent);
            g.dot(a, middle, env.px(7), accent);
            g.dot(b, middle, env.px(7), accent);
        },
        .scroll_indicator => |w| {
            g.fill(rect, g.ink(12));
            const from = w.position * (1 - w.size);
            g.fill(if (w.orientation == .vertical)
                .{ .top = along(rect.bottom, from), .bottom = along(rect.bottom, from + w.size), .right = rect.right }
            else
                .{ .left = along(rect.right, from), .right = along(rect.right, from + w.size), .bottom = rect.bottom }, g.ink(60));
        },
        .page_indicator => |w| for (0..w.count) |i| {
            g.dot(env.px(@as(i32, @intCast(i)) * 16 + 8), middle, env.px(4), g.ink(if (i == w.current) 90 else 30));
        },
        .lcd_number => |w| {
            g.frame(rect, g.ink(30));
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
            const right = 0x2 | 0x4 | 0x20;
            g.text(env.lcd, env.textColor(), text, area, right);
        },
        .tumbler => |w| {
            const row = @divTrunc(rect.bottom, 3);
            for (0..3) |i| {
                const at = w.current + i;
                if (at < 1 or at - 1 >= w.items.len) continue;
                const top = row * @as(i32, @intCast(i));
                const cell: c.Rect = .{ .top = top, .bottom = top + row, .right = rect.right };
                g.text(if (i == 1) env.bold else env.font, g.ink(if (i == 1) 100 else 50), w.items[at - 1], cell, dt_center);
            }
            g.frame(.{ .top = row, .bottom = 2 * row, .right = rect.right }, g.ink(20));
        },
        .delay_button => |w| {
            var face = rect;
            const push = 0x10 | @as(u32, if (p.active) 0x200 else 0) | @as(u32, if (w.enabled) 0 else 0x100);
            _ = c.DrawFrameControl(g.dc, &face, 4, push);
            const color_button_text = 18;
            const inset = env.px(6);
            g.fill(.{ .left = inset, .right = inset + along(rect.right - 2 * inset, w.progress), .top = rect.bottom - env.px(7), .bottom = rect.bottom - env.px(4) }, accent);
            g.text(env.font, c.GetSysColor(color_button_text), w.label, rect, dt_center);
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
            for (0..7) |i| g.text(env.font, g.ink(60), names[(i + w.week_start + 6) % 7], dayRect(env, @intCast(i), 0), dt_center);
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
            const band: c.Rect = .{ .left = x, .top = y, .right = x + env.px(@intCast(r.size.width)), .bottom = y + env.px(@intCast(r.size.height)) };
            g.fill(band, blend(accent, env.windowColor(), 25));
            g.frame(band, accent);
        },
        .graphics_view => |w| scene(g, w),
        else => {},
    }
}

fn dayRect(env: *const Env, column: i32, row: i32) c.Rect {
    const w = env.px(day_width);
    const h = env.px(day_height);
    return .{ .left = column * w, .right = (column + 1) * w, .top = row * h, .bottom = (row + 1) * h };
}

fn day(g: Painter, number: usize, column: i32, row: i32, strength: u32) void {
    var buf: [8]u8 = undefined;
    const text = std.fmt.bufPrint(&buf, "{d}", .{number}) catch return;
    g.text(g.env.font, g.ink(strength), text, dayRect(g.env, column, row), dt_center);
}

/// GDI's own arc only takes whole pixels for its ends, so draw segments.
fn arc(g: Painter, x: i32, y: i32, radius: i32, from: f64, to: f64, color: u32) void {
    var points: [49]c.Point = undefined;
    for (&points, 0..) |*point, i| {
        const angle = from + (to - from) * @as(f64, @floatFromInt(i)) / (points.len - 1);
        point.* = .{ .x = x + along(radius, @cos(angle)), .y = y + along(radius, @sin(angle)) };
    }
    g.with(g.env.px(5), color, null, @as([]const c.Point, &points), struct {
        fn run(dc: c.Hdc, list: []const c.Point) void {
            _ = c.Polyline(dc, list.ptr, @intCast(list.len));
        }
    }.run);
}

fn scene(g: Painter, w: *extra.GraphicsView) void {
    const Map = struct {
        view: *extra.GraphicsView,
        fn at(m: @This(), x: f64, y: f64) c.Point {
            return .{ .x = round(m.view.offset_x + x * m.view.scale), .y = round(m.view.offset_y + y * m.view.scale) };
        }
    };
    const map: Map = .{ .view = w };
    for (w.scene.items) |item| {
        const a = map.at(item.x, item.y);
        const b = map.at(item.x + item.w, item.y + item.h);
        const box: c.Rect = .{ .left = a.x, .top = a.y, .right = b.x, .bottom = b.y };
        const color = g.env.textColor();
        switch (item.kind) {
            .rect => g.with(1, color, null, box, rectangle),
            .ellipse => g.with(1, color, null, box, ellipse),
            .line => g.with(1, color, null, [2]c.Point{ a, map.at(item.x2, item.y2) }, line),
            .text => g.text(g.env.font, color, item.text, .{ .left = a.x, .top = a.y, .right = a.x + 4000, .bottom = a.y + 4000 }, 0x800),
            .pixmap => picture(g, item.path, a, w.scale),
        }
    }
}

fn round(value: f64) i32 {
    return std.math.lossyCast(i32, @round(value));
}

/// GDI reads BMP files only.
fn picture(g: Painter, path: []const u8, at: c.Point, scale: f64) void {
    const copy = widgets.wide(g.env.gpa, path);
    defer widgets.freeWide(g.env.gpa, copy);
    const from_file = 0x10;
    const bitmap = c.LoadImageW(null, copy.ptr, 0, 0, 0, from_file) orelse return;
    defer _ = c.DeleteObject(bitmap);
    const Bitmap = extern struct { kind: i32, width: i32, height: i32, stride: i32, planes: u16, depth: u16, bits: ?*anyopaque };
    var info: Bitmap = undefined;
    if (c.GetObjectW(bitmap, @sizeOf(Bitmap), &info) == 0) return;
    const memory = c.CreateCompatibleDC(g.dc) orelse return;
    defer _ = c.DeleteDC(memory);
    const old = c.SelectObject(memory, bitmap);
    const copy_pixels = 0x00CC0020;
    _ = c.StretchBlt(g.dc, at.x, at.y, along(info.width, scale), along(info.height, scale), memory, 0, 0, info.width, info.height, copy_pixels);
    if (old) |o| _ = c.SelectObject(memory, o);
}

/// Custom draw of a table: the list view selects rows, zigui selects cells.
pub fn tableCell(p: *Peer, w: *extra.Table, n: *c.NmListCustomDraw) isize {
    const before_paint = 0x1;
    const before_item = 0x10001;
    const before_cell = 0x30001;
    const notify_items = 0x20;
    switch (n.base.stage) {
        before_paint, before_item => return notify_items,
        before_cell => {
            const row = widgets.visibleTableRow(w, n.base.item) orelse return 0;
            const column = n.sub - @as(i32, @intFromBool(w.row_headers.len > 0));
            const color_window = 5;
            const color_window_text = 8;
            const chosen = column >= 0 and w.isSelected(row, @intCast(column));
            n.back_color = if (chosen) blend(p.env.accentColor(), c.GetSysColor(color_window), 35) else c.GetSysColor(color_window);
            n.text_color = c.GetSysColor(color_window_text);
            const selected = 0x1;
            n.base.state &= ~@as(u32, selected);
            return 0;
        },
        else => return 0,
    }
}

// --- Interaction ----------------------------------------------------------

const hold_timer = 1;

fn interact(p: *Peer, node: widget.Widget, msg: u32, wp: usize, lp: isize) bool {
    const at = input.pointOf(lp);
    switch (msg) {
        c.wm_lbuttondown, c.wm_lbuttondblclk => {
            _ = c.SetFocus(p.hwnd);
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
                    var rect: c.Rect = .{};
                    _ = c.GetClientRect(p.hwnd, &rect);
                    turnTumbler(p, w, @divTrunc(at.y * 3, @max(1, rect.bottom)) - 1);
                    return true;
                },
                .delay_button => |w| {
                    if (!w.enabled) return true;
                    p.active = true;
                    p.since = c.GetTickCount64();
                    _ = c.SetTimer(p.hwnd, hold_timer, 16, null);
                    p.repaint();
                },
                else => return false,
            }
            _ = c.SetCapture(p.hwnd);
            return true;
        },
        c.wm_mousemove => {
            if (c.GetCapture() != p.hwnd) return false;
            switch (node) {
                .dial => |w| turnTo(p, w, at),
                .range_slider => |w| moveHandle(p, w, at.x),
                .graphics_view => |w| w.setOffset(@floatFromInt(at.x - p.grab.x), @floatFromInt(at.y - p.grab.y)),
                else => return false,
            }
            return true;
        },
        c.wm_lbuttonup => {
            if (c.GetCapture() == p.hwnd) _ = c.ReleaseCapture();
            if (node == .delay_button) endHold(p, node.delay_button);
            return true;
        },
        c.wm_timer => {
            if (node != .delay_button) return false;
            const w = node.delay_button;
            w.hold(@intCast(@min(std.math.maxInt(u32), c.GetTickCount64() - p.since)));
            if (w.progress >= 1) _ = c.KillTimer(p.hwnd, hold_timer);
            p.repaint();
            return true;
        },
        c.wm_mousewheel => {
            const turns = @as(f64, @floatFromInt(input.wheelDelta(wp))) / 120;
            switch (node) {
                .dial => |w| turnDial(p, w, w.value + turns * w.step),
                .tumbler => |w| turnTumbler(p, w, if (turns > 0) -1 else 1),
                .graphics_view => |w| w.setScale(std.math.clamp(w.scale * std.math.pow(f64, 1.1, turns), 0.05, 40)),
                else => return false,
            }
            return true;
        },
        c.wm_keydown => {
            const direction: i32 = switch (wp) {
                0x26, 0x27 => 1, // up, right
                0x25, 0x28 => -1,
                else => return false,
            };
            switch (node) {
                .dial => |w| turnDial(p, w, w.value + w.step * @as(f64, @floatFromInt(direction))),
                .tumbler => |w| turnTumbler(p, w, -direction),
                else => return false,
            }
            return true;
        },
        else => return false,
    }
}

fn endHold(p: *Peer, w: *extra.DelayButton) void {
    if (!p.active) return;
    p.active = false;
    _ = c.KillTimer(p.hwnd, hold_timer);
    w.release();
    w.progress = 0;
    p.repaint();
}

fn turnDial(p: *Peer, w: *extra.Dial, value: f64) void {
    w.slide(if (w.step > 0) w.min + @round((value - w.min) / w.step) * w.step else value);
    p.repaint();
}

fn turnTo(p: *Peer, w: *extra.Dial, at: c.Point) void {
    var rect: c.Rect = .{};
    _ = c.GetClientRect(p.hwnd, &rect);
    const x = @as(f64, @floatFromInt(at.x)) - @as(f64, @floatFromInt(rect.right)) / 2;
    const y = @as(f64, @floatFromInt(at.y)) - @as(f64, @floatFromInt(rect.bottom)) / 2;
    const angle = @mod(std.math.atan2(y, x) - dial_start, 2 * std.math.pi);
    // In the gap at the bottom the nearer end wins.
    const swept: f64 = if (angle <= dial_sweep) angle else if (angle < dial_sweep + 0.25 * std.math.pi) dial_sweep else 0;
    turnDial(p, w, w.min + (w.max - w.min) * swept / dial_sweep);
}

fn rangeValue(p: *Peer, w: *extra.RangeSlider, x: i32) f64 {
    var rect: c.Rect = .{};
    _ = c.GetClientRect(p.hwnd, &rect);
    const inset = p.env.px(10);
    const part = @as(f64, @floatFromInt(x - inset)) / @as(f64, @floatFromInt(@max(1, rect.right - 2 * inset)));
    return w.min + (w.max - w.min) * std.math.clamp(part, 0, 1);
}

/// A handle stops at the other one instead of trading places with it.
fn moveHandle(p: *Peer, w: *extra.RangeSlider, x: i32) void {
    const value = rangeValue(p, w, x);
    if (p.active) w.slide(w.first, @max(value, w.first)) else w.slide(@min(value, w.second), w.second);
    p.repaint();
}

fn turnTumbler(p: *Peer, w: *extra.Tumbler, delta: i32) void {
    const next = @as(isize, @intCast(w.current)) + delta;
    if (next < 0) return;
    w.select(@intCast(next));
    p.repaint();
}
