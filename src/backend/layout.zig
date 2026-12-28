//! Layout of native child windows and views, for the backends whose platform
//! only places children at coordinates (Win32, Cocoa).
//!
//! Containers are a `Kind` plus a list of `Kid`s. `measure` asks how large
//! something wants to be, `arrange` hands out the room there is.

const std = @import("std");

pub const Size = extern struct { cx: i32 = 0, cy: i32 = 0 };
pub const Point = extern struct { x: i32 = 0, y: i32 = 0 };
pub const Rect = extern struct {
    left: i32 = 0,
    top: i32 = 0,
    right: i32 = 0,
    bottom: i32 = 0,

    pub fn width(r: Rect) i32 {
        return r.right - r.left;
    }
    pub fn height(r: Rect) i32 {
        return r.bottom - r.top;
    }
};
pub const Kind = enum { none, vertical, horizontal, grid, stack, split, scroll, mdi };

pub fn Kid(comptime Handle: type) type {
    return struct {
        handle: Handle,
        margin: i32 = 0,
        row: u16 = 0,
        column: u16 = 0,
        row_span: u16 = 1,
        column_span: u16 = 1,
    };
}

const max_tracks = 64;

/// Rows or columns of a grid.
const Track = struct {
    sizes: [max_tracks]i32 = @splat(0),
    grow: [max_tracks]bool = @splat(false),
    count: usize = 0,

    fn total(t: *const Track, gap: i32) i32 {
        var sum: i32 = 0;
        for (t.sizes[0..t.count]) |size| sum += size;
        return sum + gap * @as(i32, @intCast(t.count -| 1));
    }

    /// Hands `extra_space` to the tracks that grow.
    fn stretchTo(t: *Track, length: i32, gap: i32) void {
        var growing: i32 = 0;
        for (t.grow[0..t.count]) |g| growing += @intFromBool(g);
        const spare = length - t.total(gap);
        if (growing == 0 or spare <= 0) return;
        for (t.sizes[0..t.count], t.grow[0..t.count]) |*size, g| {
            if (g) size.* += @divTrunc(spare, growing);
        }
    }

    fn offset(t: *const Track, index: usize, gap: i32) i32 {
        var at: i32 = 0;
        for (t.sizes[0..@min(index, t.count)]) |size| at += size + gap;
        return at;
    }

    fn span(t: *const Track, index: usize, count: usize, gap: i32) i32 {
        var sum: i32 = 0;
        const end = @min(index + count, t.count);
        for (t.sizes[@min(index, end)..end]) |size| sum += size;
        return sum + gap * @as(i32, @intCast((end - @min(index, end)) -| 1));
    }
};

/// `P` is the backend's peer of a widget. It has the fields used below, and
/// says how to look at and move native handles: `own`, `shown`, `measureControl`,
/// `measurePart`, `place` (which calls `arrange` for peers) and `arrangeScroll`.
pub fn Layout(comptime P: type) type {
    return struct {
        const Self = @This();
        const Handle = P.Handle;

        fn growsX(handle: Handle) bool {
            const p = P.own(handle) orelse return false;
            if (p.grow_x) return true;
            if (p.layout == .scroll or p.layout == .mdi) return false;
            for (p.kids.items) |kid| if (P.shown(kid.handle) and growsX(kid.handle)) return true;
            return false;
        }

        fn growsY(handle: Handle) bool {
            const p = P.own(handle) orelse return false;
            if (p.grow_y) return true;
            // These scroll instead of passing on what their content asks for.
            if (p.layout == .scroll or p.layout == .mdi) return false;
            for (p.kids.items) |kid| if (P.shown(kid.handle) and growsY(kid.handle)) return true;
            return false;
        }

        /// Size `handle` wants when it is `width` wide (0: as wide as it likes).
        pub fn measure(env: *P.Env, handle: Handle, width: i32) Size {
            const p = P.own(handle) orelse return P.measurePart(env, handle);
            if (p.layout == .none) return P.measureControl(p, width);
            const pad = 2 * p.padding;
            const inner = if (width > 0) @max(1, width - pad) else 0;
            var size: Size = .{};
            switch (p.layout) {
                .none => unreachable,
                .vertical, .horizontal => {
                    const vertical = p.layout == .vertical;
                    var count: i32 = 0;
                    for (p.kids.items) |kid| {
                        if (!P.shown(kid.handle)) continue;
                        const m = 2 * kid.margin;
                        const want = measure(env, kid.handle, if (vertical and inner > 0) inner - m else 0);
                        if (vertical) {
                            size.cx = @max(size.cx, want.cx + m);
                            size.cy += want.cy + m;
                        } else {
                            size.cx += want.cx + m;
                            size.cy = @max(size.cy, want.cy + m);
                        }
                        count += 1;
                    }
                    const gaps = @max(0, count - 1) * p.spacing;
                    if (vertical) size.cy += gaps else size.cx += gaps;
                },
                .stack => for (p.kids.items) |kid| {
                    const want = measure(env, kid.handle, inner);
                    size = .{ .cx = @max(size.cx, want.cx + 2 * kid.margin), .cy = @max(size.cy, want.cy + 2 * kid.margin) };
                },
                .grid => {
                    var tracks: Tracks = .{};
                    tracks.read(p);
                    size = .{ .cx = tracks.columns.total(p.column_spacing), .cy = tracks.rows.total(p.spacing) };
                },
                .split => {
                    const a = measure(env, p.kids.items[0].handle, 0);
                    const b = measure(env, p.kids.items[1].handle, 0);
                    const gap = env.px(split_gap);
                    size = if (splitSideways(p)) .{ .cx = a.cx + b.cx + gap, .cy = @max(a.cy, b.cy) } else .{ .cx = @max(a.cx, b.cx), .cy = a.cy + b.cy + gap };
                },
                .scroll => size = .{ .cx = env.px(120), .cy = env.px(80) },
                .mdi => size = p.natural,
            }
            size.cx += pad;
            size.cy += pad + p.top;
            if (p.top > 0) size.cx = @max(size.cx, env.px(80));
            return size;
        }

        const Tracks = struct {
            rows: Track = .{},
            columns: Track = .{},

            fn read(t: *Tracks, p: *P) void {
                for (p.kids.items) |kid| {
                    if (kid.row >= max_tracks or kid.column >= max_tracks) continue;
                    t.rows.count = @max(t.rows.count, @min(max_tracks, kid.row + kid.row_span));
                    t.columns.count = @max(t.columns.count, @min(max_tracks, kid.column + kid.column_span));
                    const want = Self.measure(p.env, kid.handle, 0);
                    const m = 2 * kid.margin;
                    if (kid.column_span == 1) {
                        t.columns.sizes[kid.column] = @max(t.columns.sizes[kid.column], want.cx + m);
                        if (growsX(kid.handle)) t.columns.grow[kid.column] = true;
                    }
                    if (kid.row_span == 1) {
                        t.rows.sizes[kid.row] = @max(t.rows.sizes[kid.row], want.cy + m);
                        if (growsY(kid.handle)) t.rows.grow[kid.row] = true;
                    }
                }
                // The field column of a form takes the width.
                if (p.node) |node| if (node == .form and t.columns.count > 1) {
                    t.columns.grow[1] = true;
                };
            }
        };

        pub const split_gap = 5;

        pub fn splitSideways(p: *P) bool {
            return p.node.?.splitter.orientation == .horizontal;
        }

        pub fn arrange(p: *P, width: i32, height: i32) void {
            const env = p.env;
            const left = p.padding;
            const top = p.padding + p.top;
            const w = @max(0, width - 2 * p.padding);
            const h = @max(0, height - 2 * p.padding - p.top);
            switch (p.layout) {
                .none, .mdi => {},
                .vertical => {
                    var used: i32 = 0;
                    var growing: i32 = 0;
                    var count: i32 = 0;
                    for (p.kids.items) |kid| {
                        if (!P.shown(kid.handle)) continue;
                        used += measure(env, kid.handle, w - 2 * kid.margin).cy + 2 * kid.margin;
                        growing += @intFromBool(wantsHeight(kid.handle));
                        count += 1;
                    }
                    const spare = @max(0, h - used - @max(0, count - 1) * p.spacing);
                    var y = top;
                    for (p.kids.items) |kid| {
                        if (!P.shown(kid.handle)) continue;
                        var tall = measure(env, kid.handle, w - 2 * kid.margin).cy;
                        if (growing > 0 and wantsHeight(kid.handle)) tall += @divTrunc(spare, growing);
                        P.place(kid.handle, left + kid.margin, y + kid.margin, w - 2 * kid.margin, tall);
                        y += tall + 2 * kid.margin + p.spacing;
                    }
                },
                .horizontal => {
                    var used: i32 = 0;
                    var growing: i32 = 0;
                    var count: i32 = 0;
                    for (p.kids.items) |kid| {
                        if (!P.shown(kid.handle)) continue;
                        used += measure(env, kid.handle, 0).cx + 2 * kid.margin;
                        growing += @intFromBool(growsX(kid.handle));
                        count += 1;
                    }
                    const spare = @max(0, w - used - @max(0, count - 1) * p.spacing);
                    var x = left;
                    for (p.kids.items) |kid| {
                        if (!P.shown(kid.handle)) continue;
                        const want = measure(env, kid.handle, 0);
                        var across = want.cx;
                        if (growing > 0 and growsX(kid.handle)) across += @divTrunc(spare, growing);
                        // Containers fill the row; controls keep their height.
                        const fills = if (P.own(kid.handle)) |k| k.layout != .none or growsY(kid.handle) else false;
                        const tall = if (fills) h - 2 * kid.margin else @min(want.cy, @max(want.cy, h));
                        P.place(kid.handle, x + kid.margin, top + @max(kid.margin, @divTrunc(h - tall, 2)), across, tall);
                        x += across + 2 * kid.margin + p.spacing;
                    }
                },
                .stack => for (p.kids.items) |kid| P.place(kid.handle, left + kid.margin, top + kid.margin, w - 2 * kid.margin, h - 2 * kid.margin),
                .grid => {
                    var tracks: Tracks = .{};
                    tracks.read(p);
                    tracks.columns.stretchTo(w, p.column_spacing);
                    tracks.rows.stretchTo(h, p.spacing);
                    for (p.kids.items) |kid| {
                        const m = kid.margin;
                        const cell_height = tracks.rows.span(kid.row, kid.row_span, p.spacing) - 2 * m;
                        const caption = P.own(kid.handle) == null;
                        const tall = if (caption) @min(cell_height, P.measurePart(env, kid.handle).cy) else cell_height;
                        P.place(
                            kid.handle,
                            left + tracks.columns.offset(kid.column, p.column_spacing) + m,
                            top + tracks.rows.offset(kid.row, p.spacing) + m + @divTrunc(cell_height - tall, 2),
                            tracks.columns.span(kid.column, kid.column_span, p.column_spacing) - 2 * m,
                            tall,
                        );
                    }
                },
                .split => {
                    const gap = env.px(split_gap);
                    const position = std.math.clamp(p.node.?.splitter.position, 0, 1);
                    const length = @as(f64, @floatFromInt(if (splitSideways(p)) w else h));
                    const at: i32 = @intFromFloat(@round(position * length));
                    const a = p.kids.items[0].handle;
                    const b = p.kids.items[1].handle;
                    if (splitSideways(p)) {
                        P.place(a, left, top, at - @divTrunc(gap, 2), h);
                        P.place(b, left + at + gap - @divTrunc(gap, 2), top, w - at - gap + @divTrunc(gap, 2), h);
                    } else {
                        P.place(a, left, top, w, at - @divTrunc(gap, 2));
                        P.place(b, left, top + at + gap - @divTrunc(gap, 2), w, h - at - gap + @divTrunc(gap, 2));
                    }
                },
                .scroll => P.arrangeScroll(p),
            }
            if (p.node) |node| switch (node) {
                .group_box => if (p.inner) |check| {
                    const size = P.measurePart(env, check);
                    P.place(check, env.px(8), 0, size.cx, p.top);
                },
                else => {},
            };
        }

        fn wantsHeight(handle: Handle) bool {
            const p = P.own(handle) orelse return false;
            return p.fill or growsY(handle);
        }
    };
}
