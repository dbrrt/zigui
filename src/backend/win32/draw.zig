//! Controls Windows does not have, painted with GDI, and container chrome.

const std = @import("std");
const c = @import("c.zig");
const input = @import("input.zig");
const widgets = @import("widgets.zig");
const widget = @import("../../widget.zig");
const extra = @import("../../extra.zig");
const canvas = @import("../canvas.zig");
const shared = canvas.Canvas(Peer);
const Peer = widgets.Peer;
const Env = widgets.Env;

/// A device context with a pen, a brush and a font of its own.
pub const Painter = struct {
    dc: c.Hdc,
    env: *Env,

    pub fn clear(g: Painter, rect: c.Rect) void {
        g.fill(rect, g.env.windowColor());
    }

    pub fn fill(g: Painter, rect: c.Rect, color: u32) void {
        const brush = c.CreateSolidBrush(color) orelse return;
        defer _ = c.DeleteObject(brush);
        _ = c.FillRect(g.dc, &rect, brush);
    }

    pub fn frame(g: Painter, rect: c.Rect, color: u32) void {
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

    const Round = struct { rect: c.Rect, radius: i32 };

    fn drawRound(dc: c.Hdc, s: Round) void {
        _ = c.RoundRect(dc, s.rect.left, s.rect.top, s.rect.right, s.rect.bottom, 2 * s.radius, 2 * s.radius);
    }

    pub fn fillRound(g: Painter, rect: c.Rect, radius: i32, color: u32) void {
        if (rect.right <= rect.left or rect.bottom <= rect.top) return;
        g.with(1, color, color, Round{ .rect = rect, .radius = radius }, drawRound);
    }

    pub fn frameRound(g: Painter, rect: c.Rect, radius: i32, color: u32) void {
        g.with(1, color, null, Round{ .rect = rect, .radius = radius }, drawRound);
    }

    /// The white handle of a slider. GDI has no shadows, so it gets a rim.
    pub fn knob(g: Painter, x: i32, y: i32, radius: i32) void {
        g.with(1, g.ink(30), 0xFFFFFF, c.Rect{ .left = x - radius, .top = y - radius, .right = x + radius + 1, .bottom = y + radius + 1 }, drawEllipse);
    }

    pub fn dot(g: Painter, x: i32, y: i32, radius: i32, color: u32) void {
        g.with(1, color, color, c.Rect{ .left = x - radius, .top = y - radius, .right = x + radius + 1, .bottom = y + radius + 1 }, drawEllipse);
    }

    pub fn text(g: Painter, font: canvas.Font, color: u32, value: []const u8, rect: c.Rect, alignment: canvas.Align) void {
        const copy = widgets.wide(g.env.gpa, value);
        defer widgets.freeWide(g.env.gpa, copy);
        const chosen = switch (font) {
            .normal => g.env.font,
            .bold => g.env.bold,
            .lcd => g.env.lcd,
        };
        const old = if (chosen) |f| c.SelectObject(g.dc, f) else null;
        _ = c.SetBkMode(g.dc, 1);
        _ = c.SetTextColor(g.dc, color);
        var area = rect;
        const one_line = 0x4 | 0x20;
        // Shows "&" as it is.
        const no_prefix = 0x800;
        _ = c.DrawTextW(g.dc, copy.ptr, @intCast(copy.len), &area, no_prefix | @as(u32, switch (alignment) {
            .left => one_line,
            .center => 0x1 | one_line,
            .right => 0x2 | one_line,
            .top_left => 0,
        }));
        if (old) |o| _ = c.SelectObject(g.dc, o);
    }

    pub fn ellipse(g: Painter, rect: c.Rect, color: u32) void {
        g.with(1, color, null, rect, drawEllipse);
    }

    pub fn polyline(g: Painter, points: []const c.Point, pen_width: i32, color: u32) void {
        g.with(pen_width, color, null, points, struct {
            fn run(dc: c.Hdc, list: []const c.Point) void {
                _ = c.Polyline(dc, list.ptr, @intCast(list.len));
            }
        }.run);
    }

    /// Paints a push button and returns the color for its label.
    pub fn buttonFace(g: Painter, rect: c.Rect, pressed: bool, enabled: bool) u32 {
        var face = rect;
        const push = 0x10 | @as(u32, if (pressed) 0x200 else 0) | @as(u32, if (enabled) 0 else 0x100);
        _ = c.DrawFrameControl(g.dc, &face, 4, push);
        const color_button_text = 18;
        return c.GetSysColor(color_button_text);
    }

    /// GDI reads BMP files only.
    pub fn picture(g: Painter, path: []const u8, at: c.Point, scale: f64) void {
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
        _ = c.StretchBlt(g.dc, at.x, at.y, canvas.along(info.width, scale), canvas.along(info.height, scale), memory, 0, 0, info.width, info.height, copy_pixels);
        if (old) |o| _ = c.SelectObject(memory, o);
    }

    /// The text color at `percent` strength over the background.
    pub fn ink(g: Painter, percent: u32) u32 {
        return canvas.blend(g.env.textColor(), g.env.windowColor(), percent);
    }
};

fn drawEllipse(dc: c.Hdc, r: c.Rect) void {
    _ = c.Ellipse(dc, r.left, r.top, r.right, r.bottom);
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
        edge.top += p.top;
        g.frameRound(edge, env.px(8), g.ink(15));
    }
    const caption: []const u8 = if (p.node) |node| switch (node) {
        .group_box => |w| if (w.checkable) "" else w.title,
        .dock => |w| w.title,
        else => "",
    } else "";
    if (caption.len > 0) {
        g.text(.bold, g.ink(85), caption, .{ .left = env.px(8), .right = rect.right, .bottom = p.top }, .left);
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
        g.fill(bar, g.ink(14));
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
            g.frameRound(.{ .left = rect.left - grow, .top = rect.top - grow, .right = rect.right + grow, .bottom = rect.bottom + grow }, g.env.px(4), g.env.accentColor());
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
            shared.paint(p, node, .{ .dc = @ptrFromInt(wp), .env = p.env }, rect);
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
    if (action(p, msg, wp, lp)) |done| if (shared.act(p, node, done)) return 0;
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
    shared.paint(p, node, .{ .dc = memory, .env = p.env }, rect);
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
            n.back_color = if (chosen) canvas.blend(p.env.accentColor(), c.GetSysColor(color_window), 35) else c.GetSysColor(color_window);
            n.text_color = c.GetSysColor(color_window_text);
            const selected = 0x1;
            n.base.state &= ~@as(u32, selected);
            return 0;
        },
        else => return 0,
    }
}

/// The canvas action behind a message.
fn action(p: *Peer, msg: u32, wp: usize, lp: isize) ?canvas.Action {
    switch (msg) {
        c.wm_lbuttondown, c.wm_lbuttondblclk => {
            _ = c.SetFocus(p.hwnd);
            return .{ .press = input.pointOf(lp) };
        },
        c.wm_mousemove => return if (c.GetCapture() == p.hwnd) .{ .drag = input.pointOf(lp) } else null,
        c.wm_lbuttonup => return .release,
        c.wm_timer => return .tick,
        c.wm_mousewheel => return .{ .wheel = @as(f64, @floatFromInt(input.wheelDelta(wp))) / 120 },
        c.wm_keydown => return switch (wp) {
            0x26, 0x27 => .{ .arrow = 1 }, // up, right
            0x25, 0x28 => .{ .arrow = -1 },
            else => null,
        },
        else => return null,
    }
}
