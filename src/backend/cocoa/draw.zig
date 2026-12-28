//! What `canvas.zig` paints with, on AppKit, and container chrome.

const std = @import("std");
const o = @import("objc");
const widgets = @import("widgets.zig");
const canvas = @import("../canvas.zig");
const layouts = @import("../layout.zig");
const send = o.send;
const Rect = layouts.Rect;
const Peer = widgets.Peer;
const Env = widgets.Env;

extern fn NSRectFill(o.Rect) void;
extern fn NSFrameRect(o.Rect) void;

fn float(value: i32) f64 {
    return @floatFromInt(value);
}

fn ns(r: Rect) o.Rect {
    return .{ .x = float(r.left), .y = float(r.top), .w = float(r.width()), .h = float(r.height()) };
}

/// Draws into the view that is being drawn. All of them are flipped.
pub const Painter = struct {
    env: *Env,

    fn use(color: u32) void {
        send(void, widgets.nsColor(color), "set", .{});
    }

    pub fn fill(_: Painter, rect: Rect, color: u32) void {
        use(color);
        NSRectFill(ns(rect));
    }

    pub fn frame(_: Painter, rect: Rect, color: u32) void {
        use(color);
        NSFrameRect(ns(rect));
    }

    pub fn dot(_: Painter, x: i32, y: i32, radius: i32, color: u32) void {
        use(color);
        const area: Rect = .{ .left = x - radius, .top = y - radius, .right = x + radius, .bottom = y + radius };
        send(void, oval(area), "fill", .{});
    }

    pub fn ellipse(_: Painter, rect: Rect, color: u32) void {
        use(color);
        send(void, oval(rect), "stroke", .{});
    }

    fn oval(rect: Rect) o.Id {
        return send(o.Id, o.class("NSBezierPath"), "bezierPathWithOvalInRect:", .{ns(rect)});
    }

    pub fn polyline(_: Painter, points: []const layouts.Point, width: i32, color: u32) void {
        if (points.len == 0) return;
        use(color);
        const path = send(o.Id, o.class("NSBezierPath"), "bezierPath", .{});
        send(void, path, "setLineWidth:", .{float(width)});
        for (points, 0..) |point, i| {
            send(void, path, if (i == 0) "moveToPoint:" else "lineToPoint:", .{o.Point{ .x = float(point.x), .y = float(point.y) }});
        }
        send(void, path, "stroke", .{});
    }

    pub fn text(g: Painter, font: canvas.Font, color: u32, value: []const u8, rect: Rect, alignment: canvas.Align) void {
        const chosen = switch (font) {
            .normal => g.env.font,
            .bold => g.env.bold,
            .lcd => g.env.lcd,
        };
        const look = widgets.attributes(chosen, widgets.nsColor(color));
        const size = widgets.measureText(chosen, value);
        const middle = rect.top + @divTrunc(rect.height() - size.cy, 2);
        const at: o.Point = switch (alignment) {
            .top_left => .{ .x = float(rect.left), .y = float(rect.top) },
            .left => .{ .x = float(rect.left), .y = float(middle) },
            .center => .{ .x = float(rect.left + @divTrunc(rect.width() - size.cx, 2)), .y = float(middle) },
            .right => .{ .x = float(rect.right - size.cx), .y = float(middle) },
        };
        send(void, o.string(value), "drawAtPoint:withAttributes:", .{ at, look });
    }

    /// Paints a push button and returns the color for its label.
    pub fn buttonFace(g: Painter, rect: Rect, pressed: bool, enabled: bool) u32 {
        const inner: Rect = .{ .left = rect.left + 1, .top = rect.top + 1, .right = rect.right - 1, .bottom = rect.bottom - 1 };
        const path = send(o.Id, o.class("NSBezierPath"), "bezierPathWithRoundedRect:xRadius:yRadius:", .{ ns(inner), 5.0, 5.0 });
        use(g.ink(if (pressed) 22 else 8));
        send(void, path, "fill", .{});
        use(g.ink(30));
        send(void, path, "stroke", .{});
        return g.ink(if (enabled) 100 else 45);
    }

    pub fn picture(_: Painter, path: []const u8, at: layouts.Point, scale: f64) void {
        const image = send(o.Id, send(o.Id, o.class("NSImage"), "alloc", .{}), "initWithContentsOfFile:", .{o.string(path)}) orelse return;
        defer o.release(image);
        const size = send(o.Size, image, "size", .{});
        const to: o.Rect = .{ .x = float(at.x), .y = float(at.y), .w = size.w * scale, .h = size.h * scale };
        const source_over = 2;
        send(void, image, "drawInRect:fromRect:operation:fraction:respectFlipped:hints:", .{ to, o.Rect{}, @as(u64, source_over), 1.0, true, null });
    }

    /// The text color at `percent` strength over the background.
    pub fn ink(g: Painter, percent: u32) u32 {
        return canvas.blend(g.env.textColor(), g.env.windowColor(), percent);
    }
};

/// Border and caption of a container, plus the focus frame.
pub fn panel(p: *Peer) void {
    const env = p.env;
    const g: Painter = .{ .env = env };
    const size = p.extent();
    if (p.border) g.frame(.{ .top = @divTrunc(p.top, 2), .right = size.cx, .bottom = size.cy }, g.ink(25));
    if (p.caption.len > 0) {
        const wide = widgets.measureText(env.font, p.caption).cx;
        g.fill(.{ .left = 8, .right = 12 + wide, .bottom = p.top }, env.windowColor());
        g.text(.normal, env.textColor(), p.caption, .{ .left = 10, .right = 12 + wide, .bottom = p.top }, .left);
    }
    if (p.layout == .split and p.kids.items.len > 0) {
        const first = send(o.Rect, p.kids.items[0].handle, "frame", .{});
        const middle: i32 = 2;
        const right = std.math.lossyCast(i32, first.x + first.w) + middle;
        const bottom = std.math.lossyCast(i32, first.y + first.h) + middle;
        g.fill(if (widgets.splitSideways(p))
            .{ .left = right, .right = right + 1, .bottom = size.cy }
        else
            .{ .top = bottom, .bottom = bottom + 1, .right = size.cx }, g.ink(30));
    }
    // A `FocusFrame` outlines another widget, which clips what is drawn
    // around it. So the container it sits in paints the outline.
    for (p.kids.items) |kid| {
        if (env.framed != kid.handle) continue;
        const at = send(o.Rect, kid.handle, "frame", .{});
        Painter.use(env.accentColor());
        for ([_]f64{ 1, 2 }) |by| NSFrameRect(.{ .x = at.x - by, .y = at.y - by, .w = at.w + 2 * by, .h = at.h + 2 * by });
    }
}
