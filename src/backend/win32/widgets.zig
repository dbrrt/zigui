//! Native peers for Windows: one HWND per widget, plus the layout Win32 lacks.
//!
//! `Peer` is the per-widget record, reachable from any of its windows through
//! GWLP_USERDATA. Containers are windows of our own class, "zigui.panel".
//! Their `layout` and `kids` say how to place children, so layout never looks
//! at widget types. Controls Windows does not have are drawn in `draw.zig`.

const std = @import("std");
const c = @import("c.zig");
const draw = @import("draw.zig");
const input = @import("input.zig");
const widget = @import("../../widget.zig");
const extra = @import("../../extra.zig");
const model = @import("../../model.zig");
const kind = @import("../../kind.zig");
const markup = @import("../../markup.zig");
const App = @import("../../app.zig").App;
const Widget = widget.Widget;
const Hwnd = c.Hwnd;

/// What peers share. Owned by the backend context.
pub const Env = struct {
    gpa: std.mem.Allocator,
    app: *App,
    dpi: u32 = 96,
    font: ?c.Gdi = null,
    bold: ?c.Gdi = null,
    title: ?c.Gdi = null,
    lcd: ?c.Gdi = null,
    background: ?c.Gdi = null,
    palette: ?model.Palette = null,
    /// The window a `FocusFrame` outlines. Only ever compared.
    framed: ?Hwnd = null,

    pub fn px(env: *const Env, value: i32) i32 {
        return @divTrunc(value * @as(i32, @intCast(env.dpi)) + 48, 96);
    }

    pub fn windowColor(env: *const Env) u32 {
        const color_button_face = 15;
        return if (env.palette) |p| rgb(p.window) else c.GetSysColor(color_button_face);
    }

    pub fn textColor(env: *const Env) u32 {
        const color_button_text = 18;
        return if (env.palette) |p| rgb(p.text) else c.GetSysColor(color_button_text);
    }

    pub fn accentColor(env: *const Env) u32 {
        const color_highlight = 13;
        return if (env.palette) |p| rgb(p.accent) else c.GetSysColor(color_highlight);
    }
};

pub fn rgb(color: model.Color) u32 {
    return @as(u32, color.r) | @as(u32, color.g) << 8 | @as(u32, color.b) << 16;
}

pub const Kid = struct {
    hwnd: Hwnd,
    margin: i32 = 0,
    row: u16 = 0,
    column: u16 = 0,
    row_span: u16 = 1,
    column_span: u16 = 1,
};

pub const Peer = struct {
    env: *Env,
    hwnd: Hwnd,
    node: ?Widget = null,
    layout: enum { none, vertical, horizontal, grid, stack, split, scroll, mdi } = .none,
    kids: std.ArrayList(Kid) = .empty,
    spacing: i32 = 0,
    column_spacing: i32 = 0,
    padding: i32 = 0,
    /// Room for a painted caption above the children.
    top: i32 = 0,
    border: bool = false,
    /// Size of a control that cannot measure itself.
    natural: c.Size = .{},
    grow_x: bool = false,
    grow_y: bool = false,
    /// Takes the spare height of its parent, without making the parent ask
    /// for more itself.
    fill: bool = false,
    /// The control inside a composite peer.
    inner: ?Hwnd = null,
    tip: ?Hwnd = null,
    /// Notifications are echoes of a push.
    busy: bool = false,
    shape: u64 = 0,
    /// Drag state and the like; meaning depends on the widget.
    grab: c.Point = .{},
    active: bool = false,
    since: u64 = 0,

    pub fn control(p: *Peer) Hwnd {
        return p.inner orelse p.hwnd;
    }

    pub fn repaint(p: *Peer) void {
        _ = c.InvalidateRect(p.hwnd, null, 1);
    }
};

pub const L = std.unicode.utf8ToUtf16LeStringLiteral;
const panel_class = L("zigui.panel");
const canvas_class = L("zigui.canvas");

pub fn registerClasses() void {
    const arrow: ?*const anyopaque = @ptrFromInt(32512);
    for ([_]c.Wide{ panel_class, canvas_class }, [_]c.Proc{ &panelProc, &draw.canvasProc }) |name, proc| {
        _ = c.RegisterClassW(&.{
            .proc = proc,
            .instance = c.GetModuleHandleW(null),
            .cursor = c.LoadCursorW(null, arrow),
            .name = name,
            .style = 8, // CS_DBLCLKS
        });
    }
    _ = c.InitCommonControlsEx(&.{ .classes = 0x1 | 0x2 | 0x4 | 0x8 | 0x10 | 0x20 | 0x100 });
    _ = c.LoadLibraryW(L("msftedit.dll"));
}

// --- Text -----------------------------------------------------------------

/// UTF-16 copy of `text`. Empty if it is not valid UTF-8 or memory is short.
pub fn wide(gpa: std.mem.Allocator, text: []const u8) [:0]u16 {
    // `freeWide` tells the shared empty string by its length.
    if (text.len == 0) return &empty_wide;
    return std.unicode.utf8ToUtf16LeAllocZ(gpa, text) catch &empty_wide;
}
var empty_wide: [0:0]u16 = .{};

pub fn freeWide(gpa: std.mem.Allocator, text: [:0]u16) void {
    if (text.len > 0) gpa.free(text);
}

fn wideLines(gpa: std.mem.Allocator, text: []const u8) [:0]u16 {
    const lines = std.mem.replaceOwned(u8, gpa, text, "\n", "\r\n") catch return &empty_wide;
    defer gpa.free(lines);
    return wide(gpa, lines);
}

fn setText(p: *Peer, hwnd: Hwnd, text: []const u8) void {
    const copy = wideLines(p.env.gpa, text);
    defer freeWide(p.env.gpa, copy);
    _ = c.SetWindowTextW(hwnd, copy.ptr);
}

/// The window's text with plain newlines. The caller frees it.
pub fn getText(gpa: std.mem.Allocator, hwnd: Hwnd) ![]u8 {
    const length: usize = @intCast(@max(0, c.GetWindowTextLengthW(hwnd)));
    const raw = try gpa.alloc(u16, length + 1);
    defer gpa.free(raw);
    const got: usize = @intCast(@max(0, c.GetWindowTextW(hwnd, raw.ptr, @intCast(raw.len))));
    const text = try std.unicode.utf16LeToUtf8Alloc(gpa, raw[0..got]);
    var n: usize = 0;
    for (text) |byte| {
        if (byte == '\r') continue;
        text[n] = byte;
        n += 1;
    }
    return gpa.realloc(text, n);
}

fn send(hwnd: Hwnd, msg: u32, wp: usize, lp: isize) isize {
    return c.SendMessageW(hwnd, msg, wp, lp);
}

fn sendPtr(hwnd: Hwnd, msg: u32, wp: usize, ptr: *const anyopaque) isize {
    return c.SendMessageW(hwnd, msg, wp, @bitCast(@intFromPtr(ptr)));
}

pub fn measureText(env: *Env, font: ?c.Gdi, text: []const u8, max_width: i32) c.Size {
    const copy = wide(env.gpa, if (text.len == 0) " " else text);
    defer freeWide(env.gpa, copy);
    const dc = c.GetDC(null) orelse return .{};
    defer _ = c.ReleaseDC(null, dc);
    const old = if (font) |f| c.SelectObject(dc, f) else null;
    defer if (old) |o| {
        _ = c.SelectObject(dc, o);
    };
    var rect: c.Rect = .{ .right = if (max_width > 0) max_width else 100_000 };
    const calc: u32 = 0x400;
    const word_break: u32 = 0x10;
    // A mnemonic measures one "&" too wide, but a plain "&" never too narrow.
    const no_prefix: u32 = 0x800;
    _ = c.DrawTextW(dc, copy.ptr, @intCast(copy.len), &rect, calc | no_prefix | if (max_width > 0) word_break else 0);
    return .{ .cx = rect.width(), .cy = rect.height() };
}

// --- Creation -------------------------------------------------------------

pub fn peerOf(hwnd: Hwnd) ?*Peer {
    const raw = c.GetWindowLongPtrW(hwnd, gwl_userdata);
    return if (raw == 0) null else @ptrFromInt(@as(usize, @bitCast(raw)));
}
const gwl_userdata = -21;
const gwl_style = -16;

pub fn peerFor(w: anytype) ?*Peer {
    return peerOf(w.native orelse return null);
}

fn adopt(p: *Peer, hwnd: Hwnd) void {
    _ = c.SetWindowLongPtrW(hwnd, gwl_userdata, @bitCast(@intFromPtr(p)));
    if (p.env.font) |font| _ = send(hwnd, c.wm_setfont, @intFromPtr(font), 0);
}

fn window(parent: Hwnd, class: c.Wide, style: u32, ex: u32, param: ?*anyopaque) Hwnd {
    const base = c.ws_child | c.ws_visible | c.ws_clip_siblings;
    // Creation only fails when the process is out of window handles.
    return c.CreateWindowExW(ex, class, L(""), base | style, 0, 0, 0, 0, parent, null, c.GetModuleHandleW(null), param) orelse
        @panic("CreateWindowExW failed");
}

fn newPeer(env: *Env, node: ?Widget) *Peer {
    const p = env.gpa.create(Peer) catch @panic("out of memory");
    p.* = .{ .env = env, .hwnd = undefined, .node = node };
    return p;
}

fn control(env: *Env, parent: Hwnd, node: Widget, class: c.Wide, style: u32, ex: u32) *Peer {
    const p = newPeer(env, node);
    p.hwnd = window(parent, class, style, ex, null);
    adopt(p, p.hwnd);
    _ = c.SetWindowSubclass(p.hwnd, &controlProc, 1, @intFromPtr(p));
    return p;
}

fn panel(env: *Env, parent: Hwnd, node: ?Widget) *Peer {
    const p = newPeer(env, node);
    p.hwnd = window(parent, panel_class, c.ws_clip_children, c.ex_control_parent, p);
    return p;
}

fn canvas(env: *Env, parent: Hwnd, node: Widget, style: u32, width: i32, height: i32) *Peer {
    const p = newPeer(env, node);
    p.hwnd = window(parent, canvas_class, style, 0, p);
    p.natural = .{ .cx = env.px(width), .cy = env.px(height) };
    return p;
}

/// A control inside a composite: it shares the composite's peer.
fn part(p: *Peer, class: c.Wide, style: u32, ex: u32) Hwnd {
    const hwnd = window(p.hwnd, class, style, ex, null);
    adopt(p, hwnd);
    _ = c.SetWindowSubclass(hwnd, &partProc, 1, @intFromPtr(p));
    return hwnd;
}

/// A button of ours next to the children of a composite. `id` comes back in
/// WM_COMMAND.
fn partButton(p: *Peer, parent: Hwnd, caption: []const u8, id: u16) Hwnd {
    const hwnd = window(parent, L("BUTTON"), c.ws_tabstop, 0, null);
    adopt(p, hwnd);
    const gwl_id = -12;
    _ = c.SetWindowLongPtrW(hwnd, gwl_id, id);
    setText(p, hwnd, caption);
    _ = c.SetWindowSubclass(hwnd, &partProc, 1, @intFromPtr(p));
    return hwnd;
}

fn addKid(p: *Peer, kid: Kid) void {
    p.kids.append(p.env.gpa, kid) catch @panic("out of memory");
}

fn addChild(p: *Peer, node: Widget) *Peer {
    const child = realize(p.env, p.hwnd, node);
    addKid(p, .{ .hwnd = child.hwnd, .margin = p.env.px(marginOf(node)) });
    return child;
}

pub fn marginOf(node: Widget) u16 {
    return switch (node) {
        inline else => |w| if (@hasField(@TypeOf(w.*), "margin")) w.margin else 0,
    };
}

/// Drops the peer with its window, and the widget's handle with the peer.
pub fn release(p: *Peer) void {
    if (p.tip) |tip| _ = c.DestroyWindow(tip);
    if (p.node) |node| {
        switch (node) {
            .radio_group => |w| @memset(w.option_natives, null),
            .date_picker => |w| @memset(&w.part_natives, null),
            .time_picker => |w| @memset(&w.part_natives, null),
            .date_time_picker => |w| @memset(&w.part_natives, null),
            else => {},
        }
        switch (node) {
            inline else => |w| if (w.native == @as(?*anyopaque, p.hwnd)) {
                w.native = null;
            },
        }
    }
    p.kids.deinit(p.env.gpa);
    p.env.gpa.destroy(p);
}

const bs_auto_checkbox = 3;
const bs_auto_radio = 9;
const bs_multiline = 0x2000;
/// Shows "&" instead of underlining what follows it.
const ss_noprefix = 0x80;
const es_multiline = 0x4 | 0x40 | 0x1000; // multiline, autovscroll, wantreturn
const es_auto_hscroll = 0x80;
const lbs_notify = 0x1 | 0x100; // notify, no integral height

pub fn realize(env: *Env, parent: Hwnd, node: Widget) *Peer {
    const p = build(env, parent, node);
    switch (node) {
        inline else => |w| {
            const T = @TypeOf(w.*);
            w.native = p.hwnd;
            if (@hasField(T, "h_policy") and w.h_policy == .expand) p.grow_x = true;
            if (@hasField(T, "v_policy") and w.v_policy == .expand) p.grow_y = true;
            if (@hasField(T, "enabled") and !w.enabled) _ = c.EnableWindow(p.hwnd, 0);
            if (w.tooltip.len > 0) setTooltip(p, w.tooltip);
        },
    }
    // The default policies of these two are written for the upright case.
    switch (node) {
        inline .scroll_bar, .scroll_indicator => |w| if (w.orientation == .horizontal) std.mem.swap(bool, &p.grow_x, &p.grow_y),
        else => {},
    }
    // Some first pushes need `native`, which is only set just above.
    switch (node) {
        .list, .table, .tree, .column_view, .undo_view, .text_edit, .calendar, .lcd_number => pushPeer(p, node),
        else => {},
    }
    return p;
}

fn build(env: *Env, parent: Hwnd, node: Widget) *Peer {
    switch (node) {
        .label => |w| {
            const notify: u32 = 0x100;
            const p = control(env, parent, node, L("STATIC"), notify | ss_noprefix | @as(u32, switch (w.h_align) {
                .start => 0,
                .center => 1,
                .end => 2,
            }), 0);
            setText(p, p.hwnd, w.text);
            return p;
        },
        .button => |w| return button(env, parent, node, w.label, if (w.default) 1 else 0),
        .tool_button => |w| return button(env, parent, node, w.label, 0x8000),
        .round_button => |w| return button(env, parent, node, w.label, 0),
        .tab_button => |w| return button(env, parent, node, w.label, 0),
        .menu => |w| return button(env, parent, node, w.title, 0x8000),
        .command_link => |w| {
            var buf: [512]u8 = undefined;
            const both = std.fmt.bufPrint(&buf, "{s}\n{s}", .{ w.title, w.description }) catch w.title;
            const left = 0x100;
            return button(env, parent, node, if (w.description.len > 0) both else w.title, bs_multiline | left);
        },
        .checkbox => |w| return checkbox(env, parent, node, w.label, w.checked),
        .toggle_switch => |w| return checkbox(env, parent, node, w.label, w.checked),
        .text_input => |w| {
            const password: u32 = if (w.echo == .normal) 0 else 0x20;
            const p = edit(env, parent, node, w.value, es_auto_hscroll | password, 180, 0);
            // A space hides the length only from the eye, which is the intent.
            if (w.echo == .no_echo) _ = send(p.hwnd, 0xCC, ' ', 0);
            if (w.max_length > 0) _ = send(p.hwnd, 0xC5, w.max_length, 0);
            if (w.read_only) _ = send(p.hwnd, 0xCF, 1, 0);
            cue(p, w.placeholder);
            return p;
        },
        .search_field => |w| {
            const p = edit(env, parent, node, w.value, es_auto_hscroll, 180, 0);
            cue(p, w.placeholder);
            return p;
        },
        .key_sequence => |w| {
            const p = edit(env, parent, node, w.sequence, es_auto_hscroll | 0x800, 180, 0);
            cue(p, "Press a shortcut");
            return p;
        },
        .text_area => |w| return edit(env, parent, node, w.value, es_multiline | c.ws_vscroll, 240, 80),
        .text_edit => return richEdit(env, parent, node, 0),
        .text_browser => |w| {
            const p = richEdit(env, parent, node, 0x800);
            showMarkup(p, w.html);
            return p;
        },
        .radio_group => |w| {
            const p = panel(env, parent, node);
            p.layout = .vertical;
            p.spacing = env.px(2);
            for (w.items, 0..) |item, i| {
                const first: u32 = if (i == 0) c.ws_group | c.ws_tabstop else 0;
                const radio = part(p, L("BUTTON"), bs_auto_radio | first, 0);
                setText(p, radio, item);
                w.option_natives[i] = radio;
                addKid(p, .{ .hwnd = radio });
                if (w.selected == i) _ = send(radio, 0xF1, 1, 0);
            }
            return p;
        },
        .dropdown => |w| {
            const p = combo(env, parent, node, w.items, w.selected, if (w.editable) 0x2 else 0x3);
            if (w.editable) setText(p, p.hwnd, w.text);
            return p;
        },
        .font_combo => |w| return combo(env, parent, node, w.families, w.selected, 0x3),
        .slider => |w| {
            const p = control(env, parent, node, L("msctls_trackbar32"), c.ws_tabstop, 0);
            p.natural = .{ .cx = env.px(160), .cy = env.px(30) };
            p.busy = true;
            defer p.busy = false;
            _ = send(p.hwnd, 0x407, 0, 0);
            _ = send(p.hwnd, 0x408, 1, sliderSteps(w));
            _ = send(p.hwnd, 0x405, 1, sliderStep(w, w.value));
            return p;
        },
        .date_picker => |w| {
            const p = panel(env, parent, node);
            p.layout = .horizontal;
            w.part_natives[0] = dateField(p, 0xC, 120);
            setDate(w, w.year, w.month, w.day);
            return p;
        },
        .time_picker => |w| {
            const p = panel(env, parent, node);
            p.layout = .horizontal;
            w.part_natives[0] = dateField(p, 0x9, 100);
            setTime(w, w.hour, w.minute, w.second);
            return p;
        },
        .date_time_picker => |w| {
            const p = panel(env, parent, node);
            p.layout = .horizontal;
            p.spacing = env.px(4);
            w.part_natives[0] = dateField(p, 0xC, 120);
            w.part_natives[1] = dateField(p, 0x9, 100);
            setDateTime(w, w.year, w.month, w.day, w.hour, w.minute, w.second);
            return p;
        },
        .spin_box, .double_spin_box => {
            const p = panel(env, parent, node);
            p.layout = .horizontal;
            const field = part(p, L("EDIT"), c.ws_tabstop | es_auto_hscroll, c.ex_client_edge);
            addKid(p, .{ .hwnd = field });
            const arrows = part(p, L("msctls_updown32"), 0, 0);
            _ = send(arrows, 0x46F, 0, 100);
            _ = send(arrows, 0x471, 0, 50);
            addKid(p, .{ .hwnd = arrows });
            p.inner = field;
            showSpin(p);
            return p;
        },
        .progress_bar => |w| {
            const p = control(env, parent, node, L("msctls_progress32"), if (w.indeterminate) 8 else 0, 0);
            p.natural = .{ .cx = env.px(160), .cy = env.px(16) };
            showProgress(p, w);
            return p;
        },
        .busy_indicator => |w| {
            const p = control(env, parent, node, L("msctls_progress32"), 8, 0);
            p.natural = .{ .cx = env.px(60), .cy = env.px(12) };
            _ = send(p.hwnd, 0x40A, @intFromBool(w.running), 40);
            return p;
        },
        .scroll_bar => |w| {
            const vertical = w.orientation == .vertical;
            const p = control(env, parent, node, L("SCROLLBAR"), @intFromBool(vertical), 0);
            p.natural = if (vertical) .{ .cx = env.px(17), .cy = env.px(80) } else .{ .cx = env.px(80), .cy = env.px(17) };
            showScrollBar(p, w);
            return p;
        },
        .size_grip => {
            const p = control(env, parent, node, L("SCROLLBAR"), 0x8 | 0x10, 0);
            p.natural = .{ .cx = env.px(16), .cy = env.px(16) };
            return p;
        },
        .calendar => {
            const p = control(env, parent, node, L("SysMonthCal32"), c.ws_tabstop, 0);
            var rect: c.Rect = .{};
            _ = sendPtr(p.hwnd, 0x1009, 0, &rect);
            p.natural = .{ .cx = rect.width(), .cy = rect.height() };
            return p;
        },

        .dial => return canvas(env, parent, node, c.ws_tabstop, 64, 64),
        .range_slider => return canvas(env, parent, node, c.ws_tabstop, 140, 28),
        .delay_button => |w| {
            const p = canvas(env, parent, node, c.ws_tabstop, 0, 0);
            const text = measureText(env, env.font, w.label, 0);
            p.natural = .{ .cx = text.cx + env.px(32), .cy = text.cy + env.px(18) };
            return p;
        },
        .scroll_indicator => |w| return if (w.orientation == .vertical)
            canvas(env, parent, node, 0, 6, 80)
        else
            canvas(env, parent, node, 0, 80, 6),
        .page_indicator => |w| return canvas(env, parent, node, 0, @intCast(@max(1, w.count) * 16), 16),
        .lcd_number => |w| {
            const p = canvas(env, parent, node, 0, 0, 0);
            const digit = measureText(env, env.lcd, "0", 0);
            p.natural = .{ .cx = digit.cx * @max(1, w.digits) + env.px(18), .cy = digit.cy + env.px(8) };
            return p;
        },
        .tumbler => |w| {
            const p = canvas(env, parent, node, c.ws_tabstop, 0, 0);
            var cell: c.Size = .{ .cx = env.px(40) };
            for (w.items) |item| {
                const size = measureText(env, env.bold, item, 0);
                cell = .{ .cx = @max(cell.cx, size.cx + env.px(16)), .cy = @max(cell.cy, size.cy + env.px(8)) };
            }
            p.natural = .{ .cx = cell.cx, .cy = cell.cy * 3 };
            return p;
        },
        .month_grid => return canvas(env, parent, node, 0, 7 * draw.day_width, 6 * draw.day_height),
        .day_of_week_row => return canvas(env, parent, node, 0, 7 * draw.day_width, draw.day_height),
        .week_number_column => return canvas(env, parent, node, 0, draw.day_width, 6 * draw.day_height),
        .graphics_view => return canvas(env, parent, node, 0, 200, 120),
        .gpu_view => |w| return canvas(env, parent, node, 0, @intCast(w.width), @intCast(w.height)),
        .focus_frame => return canvas(env, parent, node, 0, 0, 0),
        .rubber_band => |w| {
            const p = canvas(env, parent, node, 0, 0, 0);
            showBand(p, w);
            return p;
        },

        .box => |w| {
            const p = panel(env, parent, node);
            p.layout = if (w.orientation == .vertical) .vertical else .horizontal;
            p.spacing = env.px(w.spacing);
            for (w.children) |child| _ = addChild(p, child);
            return p;
        },
        .form => |w| {
            const p = panel(env, parent, node);
            p.layout = .grid;
            p.spacing = env.px(w.row_spacing);
            p.column_spacing = env.px(w.column_spacing);
            for (w.rows, 0..) |row, i| addFormRow(p, row, i);
            return p;
        },
        .grid => |w| {
            const p = panel(env, parent, node);
            p.layout = .grid;
            p.spacing = env.px(w.row_spacing);
            p.column_spacing = env.px(w.column_spacing);
            for (w.cells) |cell| {
                _ = addChild(p, cell.child);
                const kid = &p.kids.items[p.kids.items.len - 1];
                kid.row = @intCast(cell.row);
                kid.column = @intCast(cell.column);
                kid.row_span = @intCast(@max(1, cell.row_span));
                kid.column_span = @intCast(@max(1, cell.column_span));
            }
            return p;
        },
        .spacer => |w| {
            const p = panel(env, parent, node);
            if (w.orientation == .horizontal) w.v_policy = .fixed else w.h_policy = .fixed;
            return p;
        },
        .frame => |w| return single(env, parent, node, w.child, 8, true),
        .pane => |w| return single(env, parent, node, w.child, w.padding, false),
        .group_box => |w| {
            const p = single(env, parent, node, w.child, 8, true);
            p.top = measureText(env, env.font, w.title, 0).cy + env.px(4);
            if (w.checkable) {
                p.inner = part(p, L("BUTTON"), bs_auto_checkbox | c.ws_tabstop, 0);
                setText(p, p.inner.?, w.title);
                syncGroup(p, w);
            }
            return p;
        },
        .dock => |w| {
            const p = single(env, parent, node, w.child, 6, true);
            p.top = measureText(env, env.font, w.title, 0).cy + env.px(4);
            return p;
        },
        .drawer => |w| {
            const p = single(env, parent, node, w.child, 0, false);
            show(p.hwnd, w.open_flag);
            return p;
        },
        .stack => |w| return pages(env, parent, node, w.children, w.current),
        .swipe_view => |w| return pages(env, parent, node, w.children, w.current),
        .stack_view => |w| return pages(env, parent, node, w.pages, w.pages.len -| 1),
        .tab_bar => |w| {
            const p = control(env, parent, node, L("SysTabControl32"), c.ws_tabstop, 0);
            var width: i32 = env.px(8);
            for (w.tabs, 0..) |title, i| {
                insertTab(p, p.hwnd, title, i);
                width += measureText(env, env.font, title, 0).cx + env.px(20);
            }
            _ = send(p.hwnd, 0x130C, w.current, 0);
            p.natural = .{ .cx = width, .cy = measureText(env, env.font, "X", 0).cy + env.px(12) };
            return p;
        },
        .tab_widget => |w| {
            const p = panel(env, parent, node);
            p.layout = .vertical;
            p.spacing = env.px(6);
            _ = addChild(p, .{ .tab_bar = w.bar });
            addChild(p, .{ .stack = w.stack }).fill = true;
            return p;
        },
        .tool_box => |w| {
            const p = panel(env, parent, node);
            p.layout = .vertical;
            p.spacing = env.px(2);
            for (w.pages, 0..) |child, i| {
                addKid(p, .{ .hwnd = partButton(p, p.hwnd, if (i < w.titles.len) w.titles[i] else "", @intCast(i)) });
                _ = addChild(p, child);
            }
            showToolBox(p, w);
            return p;
        },
        .splitter => |w| {
            const p = panel(env, parent, node);
            p.layout = .split;
            _ = addChild(p, w.first);
            _ = addChild(p, w.second);
            return p;
        },
        .scroll_area => |w| {
            const p = panel(env, parent, node);
            p.layout = .scroll;
            p.grow_x = true;
            p.grow_y = true;
            if (w.child) |child| _ = addChild(p, child);
            return p;
        },
        .mdi_area => |w| {
            const p = panel(env, parent, node);
            p.layout = .mdi;
            p.natural = .{ .cx = env.px(260), .cy = env.px(170) };
            showMdi(p, w);
            return p;
        },
        .page => |w| {
            const p = panel(env, parent, node);
            p.layout = .vertical;
            p.spacing = env.px(8);
            if (w.title.len > 0) {
                const title = part(p, L("STATIC"), ss_noprefix, 0);
                if (env.title) |font| _ = send(title, c.wm_setfont, @intFromPtr(font), 0);
                setText(p, title, w.title);
                addKid(p, .{ .hwnd = title });
            }
            if (w.header) |child| _ = addChild(p, child);
            if (w.content) |child| addChild(p, child).fill = true;
            if (w.footer) |child| _ = addChild(p, child);
            return p;
        },
        .wizard => |w| {
            const p = panel(env, parent, node);
            p.layout = .vertical;
            p.spacing = env.px(12);
            for (w.pages) |child| addChild(p, child).fill = true;
            const row = panel(env, p.hwnd, null);
            row.layout = .horizontal;
            row.spacing = env.px(8);
            addKid(row, .{ .hwnd = stretch(env, row.hwnd) });
            for ([_][]const u8{ "&Back", "&Next", "&Finish" }, 0..) |caption, i| {
                addKid(row, .{ .hwnd = partButton(p, row.hwnd, caption, @intCast(i)) });
            }
            addKid(p, .{ .hwnd = row.hwnd });
            showWizard(p, w);
            return p;
        },
        .dialog_button_box => |w| {
            const p = panel(env, parent, node);
            p.layout = .horizontal;
            p.spacing = env.px(8);
            addKid(p, .{ .hwnd = stretch(env, p.hwnd) });
            for ([_][]const u8{ "&OK", "&Cancel", "&Apply" }, [_]bool{ w.ok, w.cancel, w.apply }, 0..) |caption, wanted, i| {
                if (wanted) addKid(p, .{ .hwnd = partButton(p, p.hwnd, caption, @intCast(i)) });
            }
            return p;
        },
        .menu_bar => |w| {
            const p = panel(env, parent, node);
            p.layout = .horizontal;
            for (w.menus) |menu| _ = addChild(p, .{ .menu = menu });
            return p;
        },
        .tool_bar => |w| {
            const p = panel(env, parent, node);
            p.layout = .horizontal;
            p.spacing = env.px(4);
            for (w.children) |child| _ = addChild(p, child);
            p.inner = partButton(p, p.hwnd, ">>", 0);
            addKid(p, .{ .hwnd = p.inner.? });
            showToolBar(p, w);
            return p;
        },
        .status_bar => |w| {
            const sunken = 0x1000;
            const p = control(env, parent, node, L("STATIC"), sunken | ss_noprefix, 0);
            setText(p, p.hwnd, w.currentText());
            return p;
        },
        .popup => |w| {
            const p = panel(env, parent, node);
            const holder = newPeer(env, null);
            const frame: u32 = c.ws_popup | c.ws_border | c.ws_clip_children;
            holder.hwnd = c.CreateWindowExW(c.ex_tool_window | c.ex_control_parent, panel_class, L(""), frame, 0, 0, 0, 0, parent, null, c.GetModuleHandleW(null), holder) orelse @panic("CreateWindowExW failed");
            holder.layout = .vertical;
            holder.padding = env.px(8);
            if (w.child) |child| _ = addChild(holder, child);
            p.inner = holder.hwnd;
            return p;
        },
        .list => |w| {
            const single_select: u32 = if (w.mode == .multiple) 0 else 4;
            const p = listView(env, parent, node, 0x4000 | single_select);
            if (w.check_rows or w.radio_rows or w.switch_rows) _ = send(p.hwnd, 0x1036, 4, 4);
            _ = sendPtr(p.hwnd, 0x1061, 0, &c.LvColumn{ .mask = 2, .cx = env.px(220) });
            return p;
        },
        .table => return listView(env, parent, node, 0),
        .tree => |w| {
            const has_checks = anyCheckable(w.roots);
            const p = control(env, parent, node, L("SysTreeView32"), c.ws_tabstop | 0x1 | 0x2 | 0x4 | 0x20 | @as(u32, if (has_checks) 0x100 else 0), c.ex_client_edge);
            p.natural = .{ .cx = env.px(220), .cy = env.px(140) };
            return p;
        },
        .column_view => {
            const p = panel(env, parent, node);
            p.layout = .horizontal;
            p.spacing = env.px(4);
            p.grow_x = true;
            return p;
        },
        .undo_view => {
            const p = control(env, parent, node, L("LISTBOX"), c.ws_tabstop | lbs_notify | c.ws_vscroll, c.ex_client_edge);
            p.natural = .{ .cx = env.px(180), .cy = env.px(100) };
            return p;
        },
        .main_window => |w| {
            const p = panel(env, parent, node);
            p.layout = .vertical;
            p.spacing = env.px(6);
            if (w.menu) |bar| _ = addChild(p, .{ .menu_bar = bar });
            if (w.toolbar) |bar| _ = addChild(p, .{ .tool_bar = bar });
            const middle = panel(env, p.hwnd, null);
            middle.layout = .horizontal;
            middle.spacing = p.spacing;
            middle.fill = true;
            addKid(p, .{ .hwnd = middle.hwnd });
            p.inner = middle.hwnd;
            if (w.status) |bar| _ = addChild(p, .{ .status_bar = bar });
            showDocks(p, w);
            return p;
        },
    }
}

fn button(env: *Env, parent: Hwnd, node: Widget, caption: []const u8, style: u32) *Peer {
    const p = control(env, parent, node, L("BUTTON"), c.ws_tabstop | style, 0);
    setText(p, p.hwnd, caption);
    return p;
}

fn checkbox(env: *Env, parent: Hwnd, node: Widget, caption: []const u8, checked: bool) *Peer {
    const p = button(env, parent, node, caption, bs_auto_checkbox);
    _ = send(p.hwnd, 0xF1, @intFromBool(checked), 0);
    return p;
}

fn edit(env: *Env, parent: Hwnd, node: Widget, text: []const u8, style: u32, width: i32, height: i32) *Peer {
    const p = control(env, parent, node, L("EDIT"), c.ws_tabstop | style, c.ex_client_edge);
    p.natural = .{ .cx = env.px(width), .cy = if (height > 0) env.px(height) else fieldHeight(env) };
    p.busy = true;
    defer p.busy = false;
    setText(p, p.hwnd, text);
    return p;
}

fn fieldHeight(env: *Env) i32 {
    return measureText(env, env.font, "Xg", 0).cy + env.px(8);
}

/// Placeholder text. Needs version 6 of the common controls, which an
/// application asks for in its manifest; without it nothing shows.
fn cue(p: *Peer, text: []const u8) void {
    if (text.len == 0) return;
    const copy = wide(p.env.gpa, text);
    defer freeWide(p.env.gpa, copy);
    _ = sendPtr(p.hwnd, 0x1501, 1, copy.ptr);
}

fn combo(env: *Env, parent: Hwnd, node: Widget, items: []const [:0]const u8, selected: usize, style: u32) *Peer {
    const p = control(env, parent, node, L("COMBOBOX"), c.ws_tabstop | c.ws_vscroll | style, 0);
    var width: i32 = env.px(80);
    for (items) |item| {
        const copy = wide(env.gpa, item);
        defer freeWide(env.gpa, copy);
        _ = sendPtr(p.hwnd, 0x143, 0, copy.ptr);
        width = @max(width, measureText(env, env.font, item, 0).cx + env.px(36));
    }
    _ = send(p.hwnd, 0x14E, selected, 0);
    p.natural = .{ .cx = width, .cy = fieldHeight(env) };
    return p;
}

fn dateField(p: *Peer, style: u32, width: i32) Hwnd {
    const field = part(p, L("SysDateTimePick32"), c.ws_tabstop | style, 0);
    addKid(p, .{ .hwnd = field });
    // Every kid without a peer of its own is measured from its text, except
    // these, which are asked for by width.
    _ = c.SetWindowPos(field, null, 0, 0, p.env.px(width), fieldHeight(p.env), 0x16);
    return field;
}

fn richEdit(env: *Env, parent: Hwnd, node: Widget, style: u32) *Peer {
    const p = control(env, parent, node, L("RICHEDIT50W"), c.ws_tabstop | es_multiline | c.ws_vscroll | style, c.ex_client_edge);
    p.natural = .{ .cx = env.px(260), .cy = env.px(110) };
    const change_and_link = 0x1 | 0x04000000;
    _ = send(p.hwnd, 0x445, 0, change_and_link);
    return p;
}

fn single(env: *Env, parent: Hwnd, node: Widget, child: ?Widget, padding: u16, border: bool) *Peer {
    const p = panel(env, parent, node);
    p.layout = .vertical;
    p.padding = env.px(padding);
    p.border = border;
    if (child) |inner| addChild(p, inner).fill = true;
    return p;
}

fn stretch(env: *Env, parent: Hwnd) Hwnd {
    const p = panel(env, parent, null);
    p.grow_x = true;
    return p.hwnd;
}

fn pages(env: *Env, parent: Hwnd, node: Widget, children: []const Widget, current: usize) *Peer {
    const p = panel(env, parent, node);
    p.layout = .stack;
    for (children, 0..) |child, i| show(addChild(p, child).hwnd, i == current);
    return p;
}

fn insertTab(p: *Peer, tabs: Hwnd, title: []const u8, index: usize) void {
    const copy = wide(p.env.gpa, title);
    defer freeWide(p.env.gpa, copy);
    _ = sendPtr(tabs, 0x133E, index, &c.TcItem{ .mask = 1, .text = copy.ptr });
}

fn listView(env: *Env, parent: Hwnd, node: Widget, style: u32) *Peer {
    const report_show_selection = 0x1 | 0x8;
    const p = control(env, parent, node, L("SysListView32"), c.ws_tabstop | report_show_selection | style, c.ex_client_edge);
    const full_row_select = 0x20;
    if (node == .list) _ = send(p.hwnd, 0x1036, full_row_select, full_row_select);
    p.natural = .{ .cx = env.px(240), .cy = env.px(120) };
    return p;
}

pub fn setTooltip(p: *Peer, text: []const u8) void {
    const idishwnd_subclass = 0x1 | 0x10;
    var info: c.ToolInfo = .{ .flags = idishwnd_subclass, .hwnd = p.hwnd, .id = @intFromPtr(p.hwnd) };
    const tip = p.tip orelse blk: {
        const always = 0x1 | 0x2;
        const made = c.CreateWindowExW(c.ex_topmost, L("tooltips_class32"), L(""), c.ws_popup | always, 0, 0, 0, 0, p.hwnd, null, null, null) orelse return;
        info.text = L("");
        _ = sendPtr(made, 0x432, 0, &info);
        p.tip = made;
        break :blk made;
    };
    const copy = wide(p.env.gpa, text);
    defer freeWide(p.env.gpa, copy);
    info.text = copy.ptr;
    _ = sendPtr(tip, 0x439, 0, &info);
}

// --- Layout ---------------------------------------------------------------

pub fn show(hwnd: Hwnd, visible: bool) void {
    _ = c.ShowWindow(hwnd, if (visible) 8 else 0); // SW_SHOWNA
}

/// Whether the window itself is meant to show, whatever its parents do.
pub fn shown(hwnd: Hwnd) bool {
    return @as(u32, @truncate(@as(usize, @bitCast(c.GetWindowLongPtrW(hwnd, gwl_style))))) & c.ws_visible != 0;
}

/// The peer that owns `hwnd` outright, as opposed to one it is a part of.
fn ownPeer(hwnd: Hwnd) ?*Peer {
    const p = peerOf(hwnd) orelse return null;
    return if (p.hwnd == hwnd) p else null;
}

fn growsX(hwnd: Hwnd) bool {
    const p = ownPeer(hwnd) orelse return false;
    if (p.grow_x) return true;
    if (p.layout == .scroll or p.layout == .mdi) return false;
    for (p.kids.items) |kid| if (shown(kid.hwnd) and growsX(kid.hwnd)) return true;
    return false;
}

fn growsY(hwnd: Hwnd) bool {
    const p = ownPeer(hwnd) orelse return false;
    if (p.grow_y) return true;
    // These scroll instead of passing on what their content asks for.
    if (p.layout == .scroll or p.layout == .mdi) return false;
    for (p.kids.items) |kid| if (shown(kid.hwnd) and growsY(kid.hwnd)) return true;
    return false;
}

/// Size `hwnd` wants when it is `width` wide (0: as wide as it likes).
pub fn measure(env: *Env, hwnd: Hwnd, width: i32) c.Size {
    const p = ownPeer(hwnd) orelse return measurePart(env, hwnd);
    if (p.layout == .none) return measureControl(p, width);
    const pad = 2 * p.padding;
    const inner = if (width > 0) @max(1, width - pad) else 0;
    var size: c.Size = .{};
    switch (p.layout) {
        .none => unreachable,
        .vertical, .horizontal => {
            const vertical = p.layout == .vertical;
            var count: i32 = 0;
            for (p.kids.items) |kid| {
                if (!shown(kid.hwnd)) continue;
                const m = 2 * kid.margin;
                const want = measure(env, kid.hwnd, if (vertical and inner > 0) inner - m else 0);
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
            const want = measure(env, kid.hwnd, inner);
            size = .{ .cx = @max(size.cx, want.cx + 2 * kid.margin), .cy = @max(size.cy, want.cy + 2 * kid.margin) };
        },
        .grid => {
            var tracks: Tracks = .{};
            tracks.measure(p);
            size = .{ .cx = tracks.columns.total(p.column_spacing), .cy = tracks.rows.total(p.spacing) };
        },
        .split => {
            const a = measure(env, p.kids.items[0].hwnd, 0);
            const b = measure(env, p.kids.items[1].hwnd, 0);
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

fn measureControl(p: *Peer, width: i32) c.Size {
    if (p.natural.cx != 0 or p.natural.cy != 0) return p.natural;
    const env = p.env;
    const node = p.node orelse return .{};
    if (node == .label) {
        const w = node.label;
        return measureText(env, env.font, w.text, if (w.wrap) width else 0);
    }
    if (node == .status_bar) {
        const text = measureText(env, env.font, node.status_bar.currentText(), 0);
        return .{ .cx = text.cx + env.px(8), .cy = text.cy + env.px(4) };
    }
    if (node == .command_link) {
        const w = node.command_link;
        const a = measureText(env, env.font, w.title, 0);
        const b = if (w.description.len > 0) measureText(env, env.font, w.description, 0) else c.Size{};
        return .{ .cx = @max(a.cx, b.cx) + env.px(24), .cy = a.cy + b.cy + env.px(12) };
    }
    if (c.GetWindowTextLengthW(p.hwnd) == 0) return .{};
    return measurePart(env, p.hwnd);
}

/// A button, caption or field without a peer of its own.
fn measurePart(env: *Env, hwnd: Hwnd) c.Size {
    var class: [32]u16 = undefined;
    const name = class[0..@intCast(@max(0, GetClassNameW(hwnd, &class, class.len)))];
    const text = getText(env.gpa, hwnd) catch return .{};
    defer env.gpa.free(text);
    if (sameName(name, "STATIC")) {
        const font = send(hwnd, 0x31, 0, 0);
        return measureText(env, if (font == 0) env.font else @ptrFromInt(@as(usize, @bitCast(font))), text, 0);
    }
    if (sameName(name, "BUTTON")) {
        const size = measureText(env, env.font, text, 0);
        const kind_bits = c.GetWindowLongPtrW(hwnd, gwl_style) & 0xF;
        if (kind_bits == bs_auto_checkbox or kind_bits == bs_auto_radio) {
            return .{ .cx = size.cx + env.px(24), .cy = @max(size.cy, env.px(16)) + env.px(2) };
        }
        return .{ .cx = @max(size.cx + env.px(24), env.px(32)), .cy = size.cy + env.px(10) };
    }
    if (sameName(name, "EDIT")) return .{ .cx = env.px(90), .cy = fieldHeight(env) };
    if (sameName(name, "LISTBOX")) return .{ .cx = env.px(120), .cy = env.px(100) };
    if (sameName(name, "msctls_updown32")) return .{ .cx = env.px(18), .cy = fieldHeight(env) };
    if (sameName(name, "SysTabControl32")) return .{ .cx = env.px(160), .cy = fieldHeight(env) };
    if (sameName(name, "SysDateTimePick32")) {
        const time_format = c.GetWindowLongPtrW(hwnd, gwl_style) & 0x1 != 0;
        return .{ .cx = env.px(if (time_format) 110 else 130), .cy = fieldHeight(env) };
    }
    return .{};
}
extern "user32" fn GetClassNameW(Hwnd, [*]u16, i32) callconv(.winapi) i32;

fn sameName(name: []const u16, ascii: []const u8) bool {
    if (name.len != ascii.len) return false;
    for (name, ascii) |a, b| if (a > 127 or std.ascii.toLower(@intCast(a)) != std.ascii.toLower(b)) return false;
    return true;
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

const Tracks = struct {
    rows: Track = .{},
    columns: Track = .{},

    fn measure(t: *Tracks, p: *Peer) void {
        for (p.kids.items) |kid| {
            if (kid.row >= max_tracks or kid.column >= max_tracks) continue;
            t.rows.count = @max(t.rows.count, @min(max_tracks, kid.row + kid.row_span));
            t.columns.count = @max(t.columns.count, @min(max_tracks, kid.column + kid.column_span));
            const want = widgetsMeasure(p.env, kid.hwnd, 0);
            const m = 2 * kid.margin;
            if (kid.column_span == 1) {
                t.columns.sizes[kid.column] = @max(t.columns.sizes[kid.column], want.cx + m);
                if (growsX(kid.hwnd)) t.columns.grow[kid.column] = true;
            }
            if (kid.row_span == 1) {
                t.rows.sizes[kid.row] = @max(t.rows.sizes[kid.row], want.cy + m);
                if (growsY(kid.hwnd)) t.rows.grow[kid.row] = true;
            }
        }
        // The field column of a form takes the width.
        if (p.node) |node| if (node == .form and t.columns.count > 1) {
            t.columns.grow[1] = true;
        };
    }
};
const widgetsMeasure = measure;

const split_gap = 5;

fn splitSideways(p: *Peer) bool {
    return p.node.?.splitter.orientation == .horizontal;
}

/// Moves `hwnd` and lays out what is inside it.
pub fn place(hwnd: Hwnd, x: i32, y: i32, width: i32, height: i32) void {
    const no_zorder_no_activate = 0x4 | 0x10;
    // For a combo box this is the closed height plus the open list.
    const tall = if (ownPeer(hwnd)) |p| if (p.node) |n| n == .dropdown or n == .font_combo else false else false;
    _ = c.SetWindowPos(hwnd, null, x, y, @max(0, width), @max(0, if (tall) height + 200 else height), no_zorder_no_activate);
    if (ownPeer(hwnd)) |p| arrange(p, width, height);
}

pub fn arrange(p: *Peer, width: i32, height: i32) void {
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
                if (!shown(kid.hwnd)) continue;
                used += measure(env, kid.hwnd, w - 2 * kid.margin).cy + 2 * kid.margin;
                growing += @intFromBool(wantsHeight(kid.hwnd));
                count += 1;
            }
            const spare = @max(0, h - used - @max(0, count - 1) * p.spacing);
            var y = top;
            for (p.kids.items) |kid| {
                if (!shown(kid.hwnd)) continue;
                var tall = measure(env, kid.hwnd, w - 2 * kid.margin).cy;
                if (growing > 0 and wantsHeight(kid.hwnd)) tall += @divTrunc(spare, growing);
                place(kid.hwnd, left + kid.margin, y + kid.margin, w - 2 * kid.margin, tall);
                y += tall + 2 * kid.margin + p.spacing;
            }
        },
        .horizontal => {
            var used: i32 = 0;
            var growing: i32 = 0;
            var count: i32 = 0;
            for (p.kids.items) |kid| {
                if (!shown(kid.hwnd)) continue;
                used += measure(env, kid.hwnd, 0).cx + 2 * kid.margin;
                growing += @intFromBool(growsX(kid.hwnd));
                count += 1;
            }
            const spare = @max(0, w - used - @max(0, count - 1) * p.spacing);
            var x = left;
            for (p.kids.items) |kid| {
                if (!shown(kid.hwnd)) continue;
                const want = measure(env, kid.hwnd, 0);
                var across = want.cx;
                if (growing > 0 and growsX(kid.hwnd)) across += @divTrunc(spare, growing);
                // Containers fill the row; controls keep their height.
                const fills = if (ownPeer(kid.hwnd)) |k| k.layout != .none or growsY(kid.hwnd) else false;
                const tall = if (fills) h - 2 * kid.margin else @min(want.cy, @max(want.cy, h));
                place(kid.hwnd, x + kid.margin, top + @max(kid.margin, @divTrunc(h - tall, 2)), across, tall);
                x += across + 2 * kid.margin + p.spacing;
            }
        },
        .stack => for (p.kids.items) |kid| place(kid.hwnd, left + kid.margin, top + kid.margin, w - 2 * kid.margin, h - 2 * kid.margin),
        .grid => {
            var tracks: Tracks = .{};
            tracks.measure(p);
            tracks.columns.stretchTo(w, p.column_spacing);
            tracks.rows.stretchTo(h, p.spacing);
            for (p.kids.items) |kid| {
                const m = kid.margin;
                const cell_height = tracks.rows.span(kid.row, kid.row_span, p.spacing) - 2 * m;
                const caption = ownPeer(kid.hwnd) == null;
                const tall = if (caption) @min(cell_height, measurePart(env, kid.hwnd).cy) else cell_height;
                place(
                    kid.hwnd,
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
            const a = p.kids.items[0].hwnd;
            const b = p.kids.items[1].hwnd;
            if (splitSideways(p)) {
                place(a, left, top, at - @divTrunc(gap, 2), h);
                place(b, left + at + gap - @divTrunc(gap, 2), top, w - at - gap + @divTrunc(gap, 2), h);
            } else {
                place(a, left, top, w, at - @divTrunc(gap, 2));
                place(b, left, top + at + gap - @divTrunc(gap, 2), w, h - at - gap + @divTrunc(gap, 2));
            }
        },
        .scroll => arrangeScroll(p),
    }
    if (p.node) |node| switch (node) {
        .group_box => if (p.inner) |check| {
            const size = measurePart(env, check);
            place(check, env.px(8), 0, size.cx, p.top);
        },
        else => {},
    };
}

fn wantsHeight(hwnd: Hwnd) bool {
    const p = ownPeer(hwnd) orelse return false;
    return p.fill or growsY(hwnd);
}

/// Lays out everything in the window `hwnd` belongs to.
pub fn relayout(hwnd: Hwnd) void {
    const root = c.GetAncestor(hwnd, 2) orelse return;
    if (ownPeer(root)) |holder| {
        // An open popup: it sizes itself to its content.
        const size = measure(holder.env, root, 0);
        const no_move = 0x2 | 0x4 | 0x10;
        const frame = 2 * c.GetSystemMetrics(5);
        _ = c.SetWindowPos(root, null, 0, 0, size.cx + frame, size.cy + frame, no_move);
        arrange(holder, size.cx, size.cy);
        return;
    }
    var rect: c.Rect = .{};
    _ = c.GetClientRect(root, &rect);
    _ = c.SendMessageW(root, c.wm_size, 0, @as(isize, rect.right) | @as(isize, rect.bottom) << 16);
    _ = c.InvalidateRect(root, null, 1);
}

// --- Scroll area ----------------------------------------------------------

fn arrangeScroll(p: *Peer) void {
    const w = p.node.?.scroll_area;
    if (p.kids.items.len == 0) return;
    var rect: c.Rect = .{};
    _ = c.GetClientRect(p.hwnd, &rect);
    const kid = p.kids.items[0];
    const want = measure(p.env, kid.hwnd, rect.right);
    // Showing a scroll bar shrinks the client area and sends WM_SIZE, which
    // the panel ignores for scroll areas.
    setBar(p.hwnd, 1, want.cy, rect.bottom, w.offset_y);
    _ = c.GetClientRect(p.hwnd, &rect);
    setBar(p.hwnd, 0, want.cx, rect.right, w.offset_x);
    _ = c.GetClientRect(p.hwnd, &rect);
    const x: i32 = @min(@max(0, @as(i32, @intCast(w.offset_x))), @max(0, want.cx - rect.right));
    const y: i32 = @min(@max(0, @as(i32, @intCast(w.offset_y))), @max(0, want.cy - rect.bottom));
    place(kid.hwnd, -x, -y, @max(rect.right, want.cx), @max(rect.bottom, want.cy));
}

fn setBar(hwnd: Hwnd, bar: i32, content: i32, view: i32, pos: anytype) void {
    const range_page_pos = 0x1 | 0x2 | 0x4;
    _ = c.SetScrollInfo(hwnd, bar, &.{ .mask = range_page_pos, .max = @max(0, content - 1), .page = @intCast(@max(0, view)), .pos = @intCast(pos) }, 1);
}

/// New position for a scroll message.
fn scrolled(hwnd: Hwnd, bar: i32, code: u16, line: i32) i32 {
    var info: c.ScrollInfo = .{ .mask = 0x17 };
    _ = c.GetScrollInfo(hwnd, bar, &info);
    const page: i32 = @intCast(info.page);
    const pos = switch (code) {
        0 => info.pos - line,
        1 => info.pos + line,
        2 => info.pos - page,
        3 => info.pos + page,
        4, 5 => info.track,
        6 => info.min,
        7 => info.max,
        else => info.pos,
    };
    return std.math.clamp(pos, info.min, @max(info.min, info.max - @max(0, page - 1)));
}

fn scrollTo(p: *Peer, x: i32, y: i32) void {
    const w = p.node.?.scroll_area;
    w.offset_x = @intCast(@max(0, x));
    w.offset_y = @intCast(@max(0, y));
    arrangeScroll(p);
}

// --- Pushes ---------------------------------------------------------------

pub fn push(node: Widget) void {
    const handle = widget.nativeOf(node) orelse return;
    const p = peerOf(handle) orelse return;
    pushPeer(p, node);
}

fn pushPeer(p: *Peer, node: Widget) void {
    const was = p.busy;
    p.busy = true;
    defer p.busy = was;
    switch (node) {
        .spin_box, .double_spin_box => showSpin(p),
        .progress_bar => |w| showProgress(p, w),
        .busy_indicator => |w| _ = send(p.hwnd, 0x40A, @intFromBool(w.running), 40),
        .scroll_bar => |w| showScrollBar(p, w),
        .toggle_switch => |w| _ = send(p.hwnd, 0xF1, @intFromBool(w.checked), 0),
        .search_field => |w| setText(p, p.hwnd, w.value),
        .key_sequence => |w| setText(p, p.hwnd, w.sequence),
        .font_combo => |w| _ = send(p.hwnd, 0x14E, w.selected, 0),
        .dial, .range_slider, .scroll_indicator, .page_indicator, .lcd_number, .graphics_view, .tumbler, .delay_button => p.repaint(),
        .calendar => |w| {
            var date: c.SystemTime = .{ .year = w.year, .month = w.month, .day = w.day };
            _ = sendPtr(p.hwnd, 0x1002, 0, &date);
        },
        .group_box => |w| syncGroup(p, w),
        .stack => |w| showPage(p, w.current),
        .swipe_view => |w| showPage(p, w.current),
        .stack_view => |w| {
            if (w.current()) |top| if (widget.nativeOf(top) == null) {
                _ = addChild(p, top);
            };
            if (w.popped) |old| dropChild(p, old);
            showPage(p, w.pages.len -| 1);
        },
        .tab_bar => |w| _ = send(p.hwnd, 0x130C, w.current, 0),
        .tool_box => |w| showToolBox(p, w),
        .splitter, .scroll_area => {
            var rect: c.Rect = .{};
            _ = c.GetWindowRect(p.hwnd, &rect);
            arrange(p, rect.width(), rect.height());
        },
        .drawer => |w| {
            show(p.hwnd, w.open_flag);
            relayout(p.hwnd);
        },
        .popup => |w| showPopup(p, w),
        .wizard => |w| showWizard(p, w),
        .status_bar => |w| setText(p, p.hwnd, w.currentText()),
        .tool_bar => |w| {
            showToolBar(p, w);
            relayout(p.hwnd);
        },
        .rubber_band => |w| {
            showBand(p, w);
            relayout(p.hwnd);
        },
        .focus_frame => |w| {
            // The frame is painted by the panel around its target.
            p.env.framed = if (w.target) |target| widget.nativeOf(target) else null;
            const invalidate_erase_children = 0x1 | 0x4 | 0x80;
            if (c.GetAncestor(p.hwnd, 2)) |root| _ = RedrawWindow(root, null, null, invalidate_erase_children);
        },
        .mdi_area => |w| showMdi(p, w),
        .main_window => |w| {
            showDocks(p, w);
            relayout(p.hwnd);
        },
        .text_edit => |w| showRichText(p, w),
        .list => |w| showList(p, w),
        .table => |w| showTable(p, w),
        // Rebuilding inside a notification would free items the control is
        // still looking at.
        .tree, .column_view, .undo_view => if (was) {
            _ = c.PostMessageW(p.hwnd, msg_rebuild, 0, 0);
        } else rebuild(p),
        else => {},
    }
}
extern "user32" fn RedrawWindow(Hwnd, ?*const c.Rect, ?*anyopaque, u32) callconv(.winapi) c.Bool;

const msg_rebuild = c.wm_app + 1;
const msg_tree_checks = c.wm_app + 2;

fn rebuild(p: *Peer) void {
    const was = p.busy;
    p.busy = true;
    defer p.busy = was;
    switch (p.node orelse return) {
        .tree => |w| showTree(p, w),
        .column_view => |w| showColumns(p, w),
        .undo_view => |w| showUndo(p, w),
        else => {},
    }
}

pub fn setLabelText(w: *widget.Label, text: [:0]const u8) void {
    const p = peerFor(w) orelse return;
    setText(p, p.hwnd, text);
    relayout(p.hwnd);
}

pub fn setInputText(w: *widget.TextInput, text: [:0]const u8) void {
    setEdit(peerFor(w) orelse return, text);
}

pub fn setTextAreaText(w: *widget.TextArea, text: [:0]const u8) void {
    setEdit(peerFor(w) orelse return, text);
}

fn setEdit(p: *Peer, text: []const u8) void {
    const was = p.busy;
    p.busy = true;
    defer p.busy = was;
    setText(p, p.hwnd, text);
}

pub fn setCheckboxChecked(w: *widget.Checkbox, checked: bool) void {
    _ = send(w.native.?, 0xF1, @intFromBool(checked), 0);
}

pub fn setRadioSelected(w: *widget.RadioGroup, index: usize) void {
    for (w.option_natives, 0..) |option, i| {
        if (option) |radio| _ = send(radio, 0xF1, @intFromBool(i == index), 0);
    }
}

pub fn setDropdownSelected(w: *widget.Dropdown, index: usize) void {
    _ = send(w.native.?, 0x14E, index, 0);
}

fn sliderSteps(w: *const widget.Slider) i32 {
    if (w.step <= 0 or w.max <= w.min) return 0;
    return std.math.lossyCast(i32, @round((w.max - w.min) / w.step));
}

fn sliderStep(w: *const widget.Slider, value: f64) i32 {
    if (w.step <= 0) return 0;
    return std.math.lossyCast(i32, @round((value - w.min) / w.step));
}

pub fn setSliderValue(w: *widget.Slider, value: f64) void {
    _ = send(w.native.?, 0x405, 1, sliderStep(w, value));
}

fn setTimeOf(field: ?*anyopaque, time: c.SystemTime) void {
    _ = sendPtr(field orelse return, 0x1002, 0, &time);
}

/// Any valid date: the control rejects a time without one.
const some_day: c.SystemTime = .{ .year = 2000, .month = 1, .day = 1 };

pub fn setDate(w: *widget.DatePicker, year: u16, month: u8, day: u8) void {
    setTimeOf(w.part_natives[0], .{ .year = year, .month = month, .day = day });
}

pub fn setTime(w: *widget.TimePicker, hour: u8, minute: u8, second: u8) void {
    var time = some_day;
    time.hour = hour;
    time.minute = minute;
    time.second = second;
    setTimeOf(w.part_natives[0], time);
}

pub fn setDateTime(w: *widget.DateTimePicker, year: u16, month: u8, day: u8, hour: u8, minute: u8, second: u8) void {
    const both: c.SystemTime = .{ .year = year, .month = month, .day = day, .hour = hour, .minute = minute, .second = second };
    setTimeOf(w.part_natives[0], both);
    setTimeOf(w.part_natives[1], both);
}

pub fn appendBoxChild(w: *widget.Box, child: Widget) void {
    const p = peerFor(w) orelse return;
    _ = addChild(p, child);
    relayout(p.hwnd);
}

pub fn removeBoxChild(w: *widget.Box, child: Widget) void {
    const p = peerFor(w) orelse return;
    dropChild(p, child);
    relayout(p.hwnd);
}

fn dropChild(p: *Peer, child: Widget) void {
    const handle: Hwnd = widget.nativeOf(child) orelse return;
    for (p.kids.items, 0..) |kid, i| if (kid.hwnd == handle) {
        _ = p.kids.orderedRemove(i);
        break;
    };
    _ = c.DestroyWindow(handle);
}

fn addFormRow(p: *Peer, row: widget.Form.Row, index: usize) void {
    if (!row.span) {
        const caption = part(p, L("STATIC"), 0, 0);
        setText(p, caption, row.label);
        addKid(p, .{ .hwnd = caption, .row = @intCast(index) });
    }
    _ = addChild(p, row.field);
    const kid = &p.kids.items[p.kids.items.len - 1];
    kid.row = @intCast(index);
    if (row.span) kid.column_span = 2 else kid.column = 1;
}

pub fn appendFormRow(w: *widget.Form, row: widget.Form.Row) void {
    const p = peerFor(w) orelse return;
    addFormRow(p, row, w.rows.len - 1);
    relayout(p.hwnd);
}

pub fn removeFormRow(w: *widget.Form, index: usize) void {
    const p = peerFor(w) orelse return;
    var i: usize = 0;
    while (i < p.kids.items.len) {
        const kid = &p.kids.items[i];
        if (kid.row == index) {
            _ = c.DestroyWindow(kid.hwnd);
            _ = p.kids.orderedRemove(i);
            continue;
        }
        if (kid.row > index) kid.row -= 1;
        i += 1;
    }
    relayout(p.hwnd);
}

fn showSpin(p: *Peer) void {
    var buf: [400]u8 = undefined;
    const text = switch (p.node.?) {
        .spin_box => |w| std.fmt.bufPrint(&buf, "{d}", .{w.value}),
        .double_spin_box => |w| std.fmt.float.render(&buf, w.value, .{ .mode = .decimal, .precision = w.decimals }),
        else => unreachable,
    } catch return;
    const was = p.busy;
    p.busy = true;
    defer p.busy = was;
    setText(p, p.inner.?, text);
}

fn stepSpin(p: *Peer, direction: i32) void {
    switch (p.node.?) {
        .spin_box => |w| w.notifyValue(std.math.clamp(w.value +| w.step *| direction, w.min, w.max)),
        .double_spin_box => |w| w.notifyValue(std.math.clamp(w.value + w.step * @as(f64, @floatFromInt(direction)), w.min, w.max)),
        else => return,
    }
    showSpin(p);
}

fn typedSpin(p: *Peer) void {
    const text = getText(p.env.gpa, p.inner.?) catch return;
    defer p.env.gpa.free(text);
    // Half-typed numbers are left alone until the field loses focus.
    switch (p.node.?) {
        .spin_box => |w| {
            const value = std.fmt.parseInt(i32, text, 10) catch return;
            if (value >= w.min and value <= w.max) w.notifyValue(value);
        },
        .double_spin_box => |w| {
            const value = std.fmt.parseFloat(f64, text) catch return;
            if (value >= w.min and value <= w.max) w.notifyValue(value);
        },
        else => {},
    }
}

fn showProgress(p: *Peer, w: *extra.ProgressBar) void {
    const marquee: isize = 8;
    const style = c.GetWindowLongPtrW(p.hwnd, gwl_style);
    _ = c.SetWindowLongPtrW(p.hwnd, gwl_style, if (w.indeterminate) style | marquee else style & ~marquee);
    _ = send(p.hwnd, 0x40A, @intFromBool(w.indeterminate), 40);
    if (w.indeterminate) return;
    const span = w.max - w.min;
    _ = send(p.hwnd, 0x406, 0, 1000);
    _ = send(p.hwnd, 0x402, if (span == 0) 0 else std.math.lossyCast(usize, @round((w.value - w.min) / span * 1000)), 0);
}

/// Scroll bars count in whole numbers, so the range is mapped to this many.
const bar_steps = 10_000;

fn showScrollBar(p: *Peer, w: *extra.ScrollBar) void {
    const span = @max(w.max - w.min, 1e-9);
    const page: u32 = @max(1, std.math.lossyCast(u32, w.page / span * bar_steps));
    const range_page_pos = 0x7;
    _ = c.SetScrollInfo(p.hwnd, 2, &.{
        .mask = range_page_pos,
        .max = bar_steps + @as(i32, @intCast(page)) - 1,
        .page = page,
        .pos = std.math.lossyCast(i32, @round((w.value - w.min) / span * bar_steps)),
    }, 1);
}

fn syncGroup(p: *Peer, w: *extra.GroupBox) void {
    if (!w.checkable) return;
    if (p.inner) |check| _ = send(check, 0xF1, @intFromBool(w.checked), 0);
    for (p.kids.items) |kid| _ = c.EnableWindow(kid.hwnd, @intFromBool(w.checked));
}

fn showPage(p: *Peer, current: usize) void {
    for (p.kids.items, 0..) |kid, i| show(kid.hwnd, i == current);
    relayout(p.hwnd);
}

fn showToolBox(p: *Peer, w: *extra.ToolBox) void {
    for (w.pages, 0..) |child, i| {
        if (widget.nativeOf(child)) |handle| show(handle, i == w.current);
    }
    relayout(p.hwnd);
}

fn showWizard(p: *Peer, w: *extra.Wizard) void {
    for (w.pages, 0..) |child, i| {
        if (widget.nativeOf(child)) |handle| show(handle, i == w.current);
    }
    const row = peerOf(p.kids.items[p.kids.items.len - 1].hwnd).?;
    const last = w.current + 1 >= w.pages.len;
    const buttons = row.kids.items[1..4];
    _ = c.EnableWindow(buttons[0].hwnd, @intFromBool(w.current > 0 and !w.finished));
    show(buttons[1].hwnd, !last);
    show(buttons[2].hwnd, last);
    _ = c.EnableWindow(buttons[2].hwnd, @intFromBool(!w.finished));
    relayout(p.hwnd);
}

fn showToolBar(p: *Peer, w: *extra.ToolBar) void {
    for (w.children, 0..) |child, i| {
        if (widget.nativeOf(child)) |handle| show(handle, i < w.visible_count);
    }
    show(p.inner.?, w.visible_count < w.children.len);
}

fn showBand(p: *Peer, w: *extra.RubberBand) void {
    const r = w.geometry;
    p.natural = .{
        .cx = p.env.px(@max(0, r.origin.x) + @as(i32, @intCast(r.size.width))),
        .cy = p.env.px(@max(0, r.origin.y) + @as(i32, @intCast(r.size.height))),
    };
    show(p.hwnd, w.visible);
    p.repaint();
}

fn showPopup(p: *Peer, w: *extra.Popup) void {
    const holder = p.inner orelse return;
    if (!w.open_flag) return show(holder, false);
    relayout(holder);
    var at = [1]c.Point{.{}};
    _ = c.MapWindowPoints(p.hwnd, null, &at, 1);
    const no_size_show = 0x1 | 0x40 | 0x10;
    _ = c.SetWindowPos(holder, null, at[0].x, at[0].y, 0, 0, no_size_show);
}

fn showMdi(p: *Peer, w: *extra.MdiArea) void {
    const env = p.env;
    for (w.windows, 0..) |*sub, i| {
        const at: c.Point = .{ .x = env.px(sub.x), .y = env.px(sub.y) };
        if (i < p.kids.items.len) {
            _ = c.SetWindowPos(p.kids.items[i].hwnd, null, at.x, at.y, 0, 0, 0x1 | 0x4 | 0x10);
            continue;
        }
        const frame = newPeer(env, null);
        frame.layout = .vertical;
        frame.padding = env.px(6);
        const style = c.ws_child | c.ws_visible | c.ws_caption | c.ws_clip_siblings | c.ws_clip_children;
        const title = wide(env.gpa, sub.title);
        defer freeWide(env.gpa, title);
        frame.hwnd = c.CreateWindowExW(c.ex_control_parent, panel_class, title.ptr, style, at.x, at.y, 0, 0, p.hwnd, null, c.GetModuleHandleW(null), frame) orelse return;
        _ = addChild(frame, sub.child);
        const size = measure(env, frame.hwnd, 0);
        var rect: c.Rect = .{ .right = @max(size.cx, env.px(100)), .bottom = size.cy };
        _ = c.AdjustWindowRectEx(&rect, style, 0, c.ex_control_parent);
        place(frame.hwnd, at.x, at.y, rect.width(), rect.height());
        var inside: c.Rect = .{};
        _ = c.GetClientRect(frame.hwnd, &inside);
        arrange(frame, inside.right, inside.bottom);
        addKid(p, .{ .hwnd = frame.hwnd });
    }
}

/// Docks sit around the central widget; tabbed ones share a tab control.
fn showDocks(p: *Peer, w: *extra.MainWindow) void {
    const env = p.env;
    const middle = peerOf(p.inner.?).?;
    // The central widget outlives a rebuild, so park it on the main window.
    const central: Hwnd = widget.nativeOf(w.central) orelse realize(env, middle.hwnd, w.central).hwnd;
    _ = c.SetParent(central, p.hwnd);
    for (middle.kids.items) |kid| if (kid.hwnd != central) {
        _ = c.DestroyWindow(kid.hwnd);
    };
    middle.kids.clearRetainingCapacity();

    const column = panel(env, middle.hwnd, null);
    column.layout = .vertical;
    column.spacing = p.spacing;
    column.grow_x = true;
    addDocks(p, w, middle, .left);
    addKid(middle, .{ .hwnd = column.hwnd });
    addDocks(p, w, middle, .right);
    addDocks(p, w, column, .top);
    _ = c.SetParent(central, column.hwnd);
    addKid(column, .{ .hwnd = central, .margin = env.px(marginOf(w.central)) });
    if (ownPeer(central)) |k| k.fill = true;
    addDocks(p, w, column, .bottom);
}

fn addDocks(p: *Peer, w: *extra.MainWindow, area: *Peer, side: kind.DockSide) void {
    for (w.docks) |slot| {
        if (slot.tabbed_with != null or slot.dock.side != side) continue;
        var tabbed = false;
        for (w.docks) |other| if (other.tabbed_with == slot.dock) {
            tabbed = true;
        };
        if (!tabbed) {
            _ = addChild(area, .{ .dock = slot.dock });
            continue;
        }
        const book = panel(p.env, area.hwnd, null);
        book.layout = .vertical;
        addKid(area, .{ .hwnd = book.hwnd });
        // The tab control belongs to the main window's peer, which hears it.
        const tabs = window(book.hwnd, L("SysTabControl32"), 0, 0, null);
        adopt(p, tabs);
        _ = c.SetWindowSubclass(tabs, &partProc, 1, @intFromPtr(p));
        addKid(book, .{ .hwnd = tabs });
        var index: usize = 0;
        for (w.docks) |other| {
            if (other.dock != slot.dock and other.tabbed_with != slot.dock) continue;
            insertTab(p, tabs, other.dock.title, index);
            const child = addChild(book, .{ .dock = other.dock });
            child.fill = true;
            show(child.hwnd, index == w.dock_tab);
            index += 1;
        }
        _ = send(tabs, 0x130C, w.dock_tab, 0);
    }
}

fn showDockTab(p: *Peer, tabs: Hwnd) void {
    const w = p.node.?.main_window;
    w.dock_tab = @intCast(@max(0, send(tabs, 0x130B, 0, 0)));
    const book = peerOf(c.GetParent(tabs) orelse return) orelse return;
    for (book.kids.items[1..], 0..) |kid, i| show(kid.hwnd, i == w.dock_tab);
    relayout(p.hwnd);
}

// --- Item views -----------------------------------------------------------

const lvis_selected = 0x2;
const lvis_check_mask = 0xF000;

fn changed(p: *Peer, hash: u64) bool {
    if (p.shape == hash | 1) return false;
    p.shape = hash | 1;
    return true;
}

fn hashText(hasher: *std.hash.Wyhash, text: []const u8) void {
    hasher.update(std.mem.asBytes(&text.len));
    hasher.update(text);
}

fn setItemText(p: *Peer, item: usize, column: usize, text: []const u8, insert: bool) void {
    const copy = wide(p.env.gpa, text);
    defer freeWide(p.env.gpa, copy);
    var data: c.LvItem = .{ .mask = 1, .item = @intCast(item), .sub = @intCast(column), .text = copy.ptr };
    _ = if (insert) sendPtr(p.hwnd, 0x104D, 0, &data) else sendPtr(p.hwnd, 0x1074, item, &data);
}

fn setItemState(p: *Peer, item: usize, state: u32, mask: u32) void {
    var data: c.LvItem = .{ .state = state, .state_mask = mask };
    _ = sendPtr(p.hwnd, 0x102B, item, &data);
}

fn showList(p: *Peer, w: *extra.List) void {
    const rows = w.model.rowCount();
    var hasher: std.hash.Wyhash = .init(0);
    hasher.update(std.mem.asBytes(&rows));
    for (0..rows) |i| hashText(&hasher, w.model.rowText(i));
    if (changed(p, hasher.final())) {
        _ = send(p.hwnd, 0x1009, 0, 0);
        for (0..rows) |i| setItemText(p, i, 0, w.model.rowText(i), true);
    }
    const checks = w.check_rows or w.radio_rows or w.switch_rows;
    for (0..rows) |i| {
        setItemState(p, i, if (w.isSelected(i)) lvis_selected else 0, lvis_selected);
        if (checks) setItemState(p, i, if (i < w.row_checked.len and w.row_checked[i]) 0x2000 else 0x1000, lvis_check_mask);
    }
}

fn onListItem(p: *Peer, w: *extra.List, n: *const c.NmListView) void {
    const lvif_state = 8;
    if (n.changed & lvif_state == 0 or n.item < 0) return;
    const row: usize = @intCast(n.item);
    if (row >= w.model.rowCount()) return;
    const check = n.new_state & lvis_check_mask;
    if (check != 0 and check != n.old_state & lvis_check_mask and n.old_state & lvis_check_mask != 0) {
        w.notifyRowToggled(row, check == 0x2000);
        if (w.radio_rows) showListBusy(p, w);
    }
    const chosen = n.new_state & lvis_selected != 0;
    if (chosen == (n.old_state & lvis_selected != 0) or chosen == w.isSelected(row)) return;
    if (chosen or w.mode == .multiple) w.notifySelected(row);
}

fn showListBusy(p: *Peer, w: *extra.List) void {
    p.busy = true;
    defer p.busy = false;
    showList(p, w);
}

/// The desktop form of a row swipe: its action in a menu.
fn offerSwipe(p: *Peer, w: *extra.List, row: usize) void {
    w.swipe(row);
    const menu = c.CreatePopupMenu() orelse return;
    defer _ = c.DestroyMenu(menu);
    const caption = wide(p.env.gpa, w.swipe_label);
    defer freeWide(p.env.gpa, caption);
    _ = c.AppendMenuW(menu, 0, 1, caption.ptr);
    if (input.track(p.hwnd, menu, null) == 1) w.activateSwipe();
}

fn tableRow(w: *extra.Table, item: usize) ?usize {
    var left = item;
    for (0..w.rows) |row| {
        if (!w.rowVisible(row)) continue;
        if (left == 0) return row;
        left -= 1;
    }
    return null;
}

fn showTable(p: *Peer, w: *extra.Table) void {
    var hasher: std.hash.Wyhash = .init(0);
    hasher.update(std.mem.asBytes(&[_]usize{ w.rows, w.columns, w.sort_column orelse std.math.maxInt(usize), @intFromBool(w.sort_ascending) }));
    for (0..w.rows) |row| hasher.update(&.{@intFromBool(w.rowVisible(row))});
    for (w.column_headers) |title| hashText(&hasher, title);
    for (w.row_headers) |title| hashText(&hasher, title);
    const heads: usize = @intFromBool(w.row_headers.len > 0);
    const fresh = changed(p, hasher.final());
    if (fresh) {
        _ = send(p.hwnd, 0x1009, 0, 0);
        while (send(p.hwnd, 0x101C, 0, 0) != 0) {}
        for (0..w.columns + heads) |i| {
            var buf: [256]u8 = undefined;
            const title = if (i < heads) "" else blk: {
                const column = i - heads;
                const arrow = if (w.sort_column != column) "" else if (w.sort_ascending) " ▲" else " ▼";
                break :blk std.fmt.bufPrint(&buf, "{s}{s}", .{ w.columnTitle(column), arrow }) catch "";
            };
            const copy = wide(p.env.gpa, title);
            defer freeWide(p.env.gpa, copy);
            _ = sendPtr(p.hwnd, 0x1061, i, &c.LvColumn{ .mask = 2 | 4, .cx = p.env.px(100), .text = copy.ptr });
        }
    }
    var item: usize = 0;
    while (tableRow(w, item)) |row| : (item += 1) {
        for (0..w.columns + heads) |i| {
            const text = if (i < heads) w.rowTitle(row) else w.cell(row, i - heads);
            setItemText(p, item, i, text, fresh and i == 0);
        }
    }
    p.repaint();
}

/// The cell under a client point.
fn cellAt(p: *Peer, w: *extra.Table, at: c.Point) ?struct { item: i32, sub: i32, row: usize, column: usize } {
    var hit: c.LvHit = .{ .pt = at };
    _ = sendPtr(p.hwnd, 0x1039, 0, &hit);
    const heads: i32 = @intFromBool(w.row_headers.len > 0);
    if (hit.item < 0 or hit.sub < heads) return null;
    return .{ .item = hit.item, .sub = hit.sub, .row = tableRow(w, @intCast(hit.item)) orelse return null, .column = @intCast(hit.sub - heads) };
}

fn onTableClick(p: *Peer, w: *extra.Table, n: *const c.NmListView) void {
    const at = cellAt(p, w, n.at) orelse return;
    const extend = c.GetKeyState(c.vk_shift) < 0 and w.selected_cells.len > 0;
    const from: extra.Table.Cell = if (extend) w.selected_cells[0] else .{ .row = at.row, .column = at.column };
    w.selectRect(from.row, from.column, at.row, at.column) catch {};
}

/// Edits a cell in a field laid over it. Enter commits, Escape cancels.
fn editCell(p: *Peer, w: *extra.Table, n: *const c.NmListView) void {
    const at = cellAt(p, w, n.at) orelse return;
    endCellEdit(p, true);
    w.beginEdit(at.row, at.column);
    // LVM_GETSUBITEMRECT takes the column and the part in the rectangle.
    var rect: c.Rect = .{ .left = 2, .top = at.sub };
    _ = sendPtr(p.hwnd, 0x1038, @intCast(at.item), &rect);
    const field = window(p.hwnd, L("EDIT"), c.ws_border | es_auto_hscroll, 0, null);
    adopt(p, field);
    p.inner = field;
    setText(p, field, w.cell(at.row, at.column));
    _ = c.SetWindowSubclass(field, &cellProc, 1, @intFromPtr(p));
    _ = c.SetWindowPos(field, null, rect.left, rect.top, rect.width(), rect.height(), 0);
    _ = send(field, 0xB1, 0, -1);
    _ = c.SetFocus(field);
}

fn endCellEdit(p: *Peer, commit: bool) void {
    const field = p.inner orelse return;
    p.inner = null; // First: destroying the field takes its focus away.
    const w = p.node.?.table;
    if (commit) blk: {
        const text = getText(p.env.gpa, field) catch break :blk;
        defer p.env.gpa.free(text);
        const editing = w.editing orelse break :blk;
        if (std.mem.eql(u8, text, w.cell(editing.row, editing.column))) break :blk;
        const arena = w.arena orelse break :blk;
        w.commitEdit(arena.dupeZ(u8, text) catch break :blk);
    }
    if (w.editing != null) w.cancelEdit();
    _ = c.DestroyWindow(field);
}

fn cellProc(hwnd: Hwnd, msg: u32, wp: usize, lp: isize, id: usize, ref: usize) callconv(.winapi) isize {
    const p: *Peer = @ptrFromInt(ref);
    switch (msg) {
        c.wm_getdlgcode => return 0x4, // DLGC_WANTALLKEYS
        c.wm_keydown => if (wp == c.vk_return or wp == c.vk_escape) {
            endCellEdit(p, wp == c.vk_return);
            return 0;
        },
        c.wm_killfocus => {
            _ = c.PostMessageW(p.hwnd, msg_end_edit, 0, 0);
        },
        c.wm_ncdestroy => _ = c.RemoveWindowSubclass(hwnd, &cellProc, id),
        else => {},
    }
    return c.DefSubclassProc(hwnd, msg, wp, lp);
}
const msg_end_edit = c.wm_app + 3;

fn anyCheckable(nodes: []const extra.Tree.Node) bool {
    for (nodes) |node| if (node.checkable or anyCheckable(node.children)) return true;
    return false;
}

fn hashNodes(hasher: *std.hash.Wyhash, nodes: []const extra.Tree.Node) void {
    for (nodes) |node| {
        hashText(hasher, node.text);
        hashNodes(hasher, node.children);
        hasher.update("^");
    }
}

const tree_root: ?*anyopaque = @ptrFromInt(@as(usize, @bitCast(@as(isize, -0x10000))));
const tree_last: ?*anyopaque = @ptrFromInt(@as(usize, @bitCast(@as(isize, -0x0FFFE))));

fn addNodes(p: *Peer, parent: ?*anyopaque, nodes: []const extra.Tree.Node) void {
    for (nodes) |node| {
        const copy = wide(p.env.gpa, node.text);
        defer freeWide(p.env.gpa, copy);
        const insert: c.TvInsert = .{ .parent = parent, .after = tree_last, .item = .{ .mask = 1, .text = copy.ptr } };
        const raw = sendPtr(p.hwnd, 0x1132, 0, &insert);
        if (raw != 0) addNodes(p, @ptrFromInt(@as(usize, @bitCast(raw))), node.children);
    }
}

fn treeNext(p: *Peer, what: usize, item: ?*anyopaque) ?*anyopaque {
    const raw = send(p.hwnd, 0x110A, what, @bitCast(@intFromPtr(item)));
    return if (raw == 0) null else @ptrFromInt(@as(usize, @bitCast(raw)));
}

fn syncNodes(p: *Peer, first: ?*anyopaque, nodes: []const extra.Tree.Node) void {
    const has_checks = c.GetWindowLongPtrW(p.hwnd, gwl_style) & 0x100 != 0;
    var item = first;
    for (nodes) |node| {
        const at = item orelse return;
        if (node.children.len > 0) {
            _ = send(p.hwnd, 0x1102, if (node.expanded) 2 else 1, @bitCast(@intFromPtr(at)));
        }
        if (has_checks) {
            // Image 0 hides the box of a node that cannot be checked.
            const image: u32 = if (!node.checkable) 0 else if (node.checked) 2 else 1;
            const state: c.TvItem = .{ .mask = 0x8 | 0x10, .item = at, .state = image << 12, .state_mask = 0xF000 };
            _ = sendPtr(p.hwnd, 0x113F, 0, &state);
        }
        syncNodes(p, treeNext(p, 4, at), node.children);
        item = treeNext(p, 1, at);
    }
}

fn showTree(p: *Peer, w: *extra.Tree) void {
    var hasher: std.hash.Wyhash = .init(0);
    hashNodes(&hasher, w.roots);
    if (changed(p, hasher.final())) {
        _ = send(p.hwnd, 0x1101, 0, @bitCast(@intFromPtr(tree_root)));
        addNodes(p, tree_root, w.roots);
    }
    syncNodes(p, treeNext(p, 0, null), w.roots);
    var item: ?*anyopaque = null;
    for (w.selected, 0..) |index, level| {
        item = treeNext(p, if (level == 0) 0 else 4, item);
        for (0..index) |_| item = treeNext(p, 1, item orelse break);
        if (item == null) break;
    }
    _ = send(p.hwnd, 0x110B, 9, @bitCast(@intFromPtr(item)));
}

fn pathOfItem(p: *Peer, start: *anyopaque, buf: *[extra.Tree.max_depth]usize) ?[]const usize {
    var depth: usize = 0;
    var item: ?*anyopaque = start;
    while (item) |at| {
        if (depth == buf.len) return null;
        var index: usize = 0;
        var before = treeNext(p, 2, at);
        while (before) |sibling| : (before = treeNext(p, 2, sibling)) index += 1;
        buf[depth] = index;
        depth += 1;
        item = treeNext(p, 3, at);
    }
    std.mem.reverse(usize, buf[0..depth]);
    return buf[0..depth];
}

/// Reports the boxes that no longer match the model.
fn readChecks(p: *Peer, w: *extra.Tree, first: ?*anyopaque) void {
    var item = first;
    while (item) |at| : (item = treeNext(p, 1, at)) {
        var state: c.TvItem = .{ .mask = 0x8 | 0x10, .item = at, .state_mask = 0xF000 };
        _ = sendPtr(p.hwnd, 0x113E, 0, &state);
        const image = state.state >> 12 & 0xF;
        var buf: [extra.Tree.max_depth]usize = undefined;
        if (pathOfItem(p, at, &buf)) |path| if (w.nodeAt(path)) |node| {
            if (node.checkable and image != 0 and node.checked != (image == 2)) w.notifyChecked(path, image == 2);
        };
        readChecks(p, w, treeNext(p, 4, at));
    }
}

fn showUndo(p: *Peer, w: *extra.UndoView) void {
    var hasher: std.hash.Wyhash = .init(0);
    for (w.stack.commands) |text| hashText(&hasher, text);
    if (changed(p, hasher.final())) {
        _ = send(p.hwnd, 0x184, 0, 0);
        addRow(p, p.hwnd, "<empty>");
        for (w.stack.commands) |text| addRow(p, p.hwnd, text);
    }
    _ = send(p.hwnd, 0x186, w.stack.index, 0);
}

fn addRow(p: *Peer, list: Hwnd, text: []const u8) void {
    const copy = wide(p.env.gpa, text);
    defer freeWide(p.env.gpa, copy);
    _ = sendPtr(list, 0x180, 0, copy.ptr);
}

fn showColumns(p: *Peer, w: *extra.ColumnView) void {
    var hasher: std.hash.Wyhash = .init(0);
    hasher.update(std.mem.sliceAsBytes(w.tree.selected));
    hashNodes(&hasher, w.tree.roots);
    if (!changed(p, hasher.final())) return;
    for (p.kids.items) |kid| _ = c.DestroyWindow(kid.hwnd);
    p.kids.clearRetainingCapacity();
    var nodes: []const extra.Tree.Node = w.tree.roots;
    var level: usize = 0;
    while (nodes.len > 0) : (level += 1) {
        const list = part(p, L("LISTBOX"), c.ws_tabstop | lbs_notify | c.ws_vscroll, c.ex_client_edge);
        for (nodes) |node| addRow(p, list, node.text);
        addKid(p, .{ .hwnd = list });
        const chosen: ?usize = if (level < w.tree.selected.len) w.tree.selected[level] else null;
        if (chosen) |i| _ = send(list, 0x186, i, 0);
        nodes = if (chosen) |i| nodes[i].children else &.{};
    }
    relayout(p.hwnd);
}

// --- Rich text ------------------------------------------------------------

const cfm_bold = 0x1;
const cfm_italic = 0x2;
const cfm_underline = 0x4;
const cfm_strike = 0x8;
const cfm_link = 0x20;
const cfm_size: u32 = 0x80000000;

fn format(p: *Peer, from: usize, to: usize, value: c.CharFormat) void {
    const range: c.CharRange = .{ .min = @intCast(from), .max = @intCast(to) };
    _ = sendPtr(p.hwnd, 0x437, 0, &range);
    const selection = 1;
    _ = sendPtr(p.hwnd, 0x444, selection, &value);
}

fn units(text: []const u8) usize {
    return std.unicode.calcUtf16LeLen(text) catch text.len;
}

fn showRichText(p: *Peer, w: *extra.TextEdit) void {
    const text = getText(p.env.gpa, p.hwnd) catch return;
    defer p.env.gpa.free(text);
    if (!std.mem.eql(u8, text, w.value)) setText(p, p.hwnd, w.value);
    var was: c.CharRange = .{ .min = 0, .max = 0 };
    _ = sendPtr(p.hwnd, 0x434, 0, &was);
    format(p, 0, units(w.value), .{ .mask = cfm_bold | cfm_italic });
    const spans = [_][3]usize{ .{ w.bold_start, w.bold_end, cfm_bold }, .{ w.italic_start, w.italic_end, cfm_italic } };
    for (spans) |span| {
        const end = @min(span[1], w.value.len);
        if (span[0] >= end) continue;
        const start = units(w.value[0..span[0]]);
        format(p, start, start + units(w.value[span[0]..end]), .{ .mask = @intCast(span[2]), .effects = @intCast(span[2]) });
    }
    _ = sendPtr(p.hwnd, 0x437, 0, &was);
}

/// Walks the output of `markup.fromHtml`, which is always balanced.
const Markup = struct {
    gpa: std.mem.Allocator,
    text: std.ArrayList(u8) = .empty,
    runs: std.ArrayList(Run) = .empty,

    const Run = struct { from: usize, to: usize = 0, effects: u32 = 0, height: i32 = 0, href: []const u8 = "", open: bool = true };

    fn deinit(m: *Markup) void {
        m.text.deinit(m.gpa);
        m.runs.deinit(m.gpa);
    }

    fn parse(m: *Markup, source: []const u8) !void {
        var i: usize = 0;
        while (i < source.len) {
            switch (source[i]) {
                '<' => {
                    const end = std.mem.indexOfScalarPos(u8, source, i, '>') orelse return;
                    try m.tag(source[i + 1 .. end]);
                    i = end + 1;
                },
                '&' => {
                    const end = std.mem.indexOfScalarPos(u8, source, i, ';') orelse return;
                    try m.entity(source[i + 1 .. end]);
                    i = end + 1;
                },
                else => |byte| {
                    try m.text.append(m.gpa, byte);
                    i += 1;
                },
            }
        }
    }

    fn entity(m: *Markup, entity_name: []const u8) !void {
        const names = [_]struct { []const u8, []const u8 }{ .{ "amp", "&" }, .{ "lt", "<" }, .{ "gt", ">" }, .{ "quot", "\"" }, .{ "apos", "'" }, .{ "nbsp", "\u{a0}" } };
        for (names) |pair| if (std.mem.eql(u8, pair[0], entity_name)) return m.text.appendSlice(m.gpa, pair[1]);
        if (entity_name.len < 2 or entity_name[0] != '#') return;
        const hex = entity_name[1] == 'x' or entity_name[1] == 'X';
        const point = std.fmt.parseInt(u21, entity_name[if (hex) 2 else 1..], if (hex) 16 else 10) catch return;
        var buf: [4]u8 = undefined;
        const length = std.unicode.utf8Encode(point, &buf) catch return;
        try m.text.appendSlice(m.gpa, buf[0..length]);
    }

    fn tag(m: *Markup, body: []const u8) !void {
        const at = units(m.text.items);
        if (body.len > 0 and body[0] == '/') {
            var i = m.runs.items.len;
            while (i > 0) {
                i -= 1;
                if (!m.runs.items[i].open) continue;
                m.runs.items[i].to = at;
                m.runs.items[i].open = false;
                return;
            }
            return;
        }
        var run: Run = .{ .from = at };
        if (std.mem.eql(u8, body, "b")) run.effects = cfm_bold;
        if (std.mem.eql(u8, body, "i")) run.effects = cfm_italic;
        if (std.mem.eql(u8, body, "u")) run.effects = cfm_underline;
        if (std.mem.eql(u8, body, "s")) run.effects = cfm_strike;
        if (std.mem.startsWith(u8, body, "span")) {
            run.effects = cfm_bold;
            run.height = if (std.mem.indexOf(u8, body, "xx-large") != null) 400 else if (std.mem.indexOf(u8, body, "x-large") != null) 320 else 260;
        }
        if (std.mem.startsWith(u8, body, "a ")) {
            run.effects = cfm_link;
            if (std.mem.indexOfScalar(u8, body, '"')) |start| {
                const end = std.mem.lastIndexOfScalar(u8, body, '"').?;
                if (end > start) run.href = body[start + 1 .. end];
            }
        }
        try m.runs.append(m.gpa, run);
    }
};

fn parseMarkup(gpa: std.mem.Allocator, html: []const u8, arena: std.mem.Allocator) !Markup {
    const converted = try markup.fromHtml(arena, html);
    var parsed: Markup = .{ .gpa = gpa };
    errdefer parsed.deinit();
    try parsed.parse(converted);
    return parsed;
}

fn showMarkup(p: *Peer, html: []const u8) void {
    var arena: std.heap.ArenaAllocator = .init(p.env.gpa);
    defer arena.deinit();
    var parsed = parseMarkup(p.env.gpa, html, arena.allocator()) catch return setText(p, p.hwnd, html);
    defer parsed.deinit();
    p.busy = true;
    defer p.busy = false;
    setText(p, p.hwnd, parsed.text.items);
    for (parsed.runs.items) |run| {
        if (run.effects == 0 or run.to <= run.from) continue;
        format(p, run.from, run.to, .{ .mask = run.effects | if (run.height > 0) cfm_size else 0, .effects = run.effects, .height = run.height });
    }
    const none: c.CharRange = .{ .min = 0, .max = 0 };
    _ = sendPtr(p.hwnd, 0x437, 0, &none);
}

/// The control only says which characters were clicked.
fn onLink(p: *Peer, n: *const c.EnLink) void {
    if (n.msg != c.wm_lbuttonup) return;
    const w = p.node.?.text_browser;
    var arena: std.heap.ArenaAllocator = .init(p.env.gpa);
    defer arena.deinit();
    var parsed = parseMarkup(p.env.gpa, w.html, arena.allocator()) catch return;
    defer parsed.deinit();
    for (parsed.runs.items) |run| {
        if (run.effects != cfm_link or n.range.min < run.from or n.range.min >= run.to) continue;
        var plain: Markup = .{ .gpa = arena.allocator() };
        plain.parse(run.href) catch return;
        return w.activateLink(plain.text.items);
    }
}

// --- Messages -------------------------------------------------------------

/// Our containers. They hear the notifications of the controls inside.
fn panelProc(hwnd: Hwnd, msg: u32, wp: usize, lp: isize) callconv(.winapi) isize {
    if (msg == c.wm_nccreate) {
        const create: *const c.CreateStruct = @ptrFromInt(@as(usize, @bitCast(lp)));
        const p: *Peer = @ptrCast(@alignCast(create.param.?));
        p.hwnd = hwnd;
        _ = c.SetWindowLongPtrW(hwnd, gwl_userdata, @bitCast(@intFromPtr(p)));
        return c.DefWindowProcW(hwnd, msg, wp, lp);
    }
    const p = peerOf(hwnd) orelse return c.DefWindowProcW(hwnd, msg, wp, lp);
    if (p.node) |node| {
        if (input.handle(p, node, hwnd, msg, wp, lp)) |result| return result;
    }
    switch (msg) {
        c.wm_ncdestroy => {
            _ = c.SetWindowLongPtrW(hwnd, gwl_userdata, 0);
            if (p.node) |node| if (node == .popup) if (p.inner) |holder| {
                _ = c.DestroyWindow(holder);
            };
            release(p);
        },
        msg_rebuild => {
            rebuild(p);
            return 0;
        },
        c.wm_erase => {
            draw.panel(p, @ptrFromInt(wp));
            return 1;
        },
        c.wm_activate => if (wp & 0xFFFF == 0 and p.node == null) closePopup(hwnd),
        c.wm_vscroll, c.wm_hscroll => if (lp == 0) {
            const vertical = msg == c.wm_vscroll;
            const w = p.node.?.scroll_area;
            const to = scrolled(hwnd, @intFromBool(vertical), @truncate(wp), p.env.px(24));
            if (vertical) scrollTo(p, @intCast(w.offset_x), to) else scrollTo(p, to, @intCast(w.offset_y));
            return 0;
        } else return forward(hwnd, msg, wp, lp),
        c.wm_mousewheel => if (p.layout == .scroll) {
            const w = p.node.?.scroll_area;
            var info: c.ScrollInfo = .{ .mask = 0x17 };
            _ = c.GetScrollInfo(hwnd, 1, &info);
            const limit = @max(0, info.max - @as(i32, @intCast(info.page)) + 1);
            const by = @divTrunc(input.wheelDelta(wp) * p.env.px(72), 120);
            scrollTo(p, @intCast(w.offset_x), std.math.clamp(@as(i32, @intCast(w.offset_y)) - by, 0, limit));
            return 0;
        },
        c.wm_setcursor => if (p.layout == .split and wp == @intFromPtr(hwnd)) {
            const across: ?*const anyopaque = @ptrFromInt(if (splitSideways(p)) @as(usize, 32644) else 32645);
            _ = c.SetCursor(c.LoadCursorW(null, across));
            return 1;
        },
        c.wm_lbuttondown => if (p.layout == .split) {
            _ = c.SetCapture(hwnd);
            return 0;
        },
        c.wm_lbuttonup => if (p.layout == .split) {
            _ = c.ReleaseCapture();
            return 0;
        },
        c.wm_mousemove => if (p.layout == .split and c.GetCapture() == hwnd) {
            var rect: c.Rect = .{};
            _ = c.GetClientRect(hwnd, &rect);
            const at = input.pointOf(lp);
            const place_at: f64 = @floatFromInt(if (splitSideways(p)) at.x else at.y);
            const length: f64 = @floatFromInt(@max(1, if (splitSideways(p)) rect.right else rect.bottom));
            p.node.?.splitter.notifyPosition(std.math.clamp(place_at / length, 0, 1));
            arrange(p, rect.right, rect.bottom);
            return 0;
        },
        else => return forward(hwnd, msg, wp, lp),
    }
    return c.DefWindowProcW(hwnd, msg, wp, lp);
}

fn closePopup(holder: Hwnd) void {
    // Only the window that owns the holder knows the widget tree.
    const owner = c.GetParent(holder) orelse return;
    _ = c.PostMessageW(owner, msg_popup_closed, @intFromPtr(holder), 0);
}
pub const msg_popup_closed = c.wm_app + 4;

/// Hides a popup that lost the focus and tells its widget.
pub fn popupClosed(root: Widget, holder: usize) void {
    if (root == .popup) {
        const w = root.popup;
        if (peerFor(w)) |p| if (p.inner) |own| if (@intFromPtr(own) == holder) {
            w.open_flag = false;
            show(own, false);
        };
    }
    widget.forEachChild(root, holder, struct {
        fn visit(ctx: usize, child: Widget) void {
            popupClosed(child, ctx);
        }
    }.visit);
}

/// Notifications and colors, shared by panels and the top-level window.
pub fn forward(hwnd: Hwnd, msg: u32, wp: usize, lp: isize) isize {
    switch (msg) {
        c.wm_command => if (lp != 0) {
            const from: Hwnd = @ptrFromInt(@as(usize, @bitCast(lp)));
            if (peerOf(from)) |p| onCommand(p, from, @truncate(wp >> 16), @truncate(wp));
            return 0;
        },
        c.wm_notify => {
            const header: *const c.NmHdr = @ptrFromInt(@as(usize, @bitCast(lp)));
            if (header.from) |from| if (peerOf(from)) |p| return onNotify(p, from, header);
        },
        c.wm_hscroll, c.wm_vscroll => if (lp != 0) {
            const from: Hwnd = @ptrFromInt(@as(usize, @bitCast(lp)));
            const p = peerOf(from) orelse return 0;
            switch (p.node orelse return 0) {
                .slider => |w| if (!p.busy) w.notifyValue(@min(w.max, w.min + w.step * @as(f64, @floatFromInt(send(from, 0x400, 0, 0))))),
                .scroll_bar => |w| {
                    const pos = scrolled(from, 2, @truncate(wp), bar_steps / 100);
                    w.notifyValue(w.min + (w.max - w.min) * @as(f64, @floatFromInt(pos)) / bar_steps);
                    showScrollBar(p, w);
                },
                else => {},
            }
            return 0;
        },
        c.wm_ctlcolor_static, c.wm_ctlcolor_button, c.wm_ctlcolor_edit => {
            const from: Hwnd = @ptrFromInt(@as(usize, @bitCast(lp)));
            const dc: c.Hdc = @ptrFromInt(wp);
            if (peerOf(from)) |p| {
                if (msg == c.wm_ctlcolor_edit) {
                    if (p.node) |node| if (!valid(node)) {
                        const pink = 0xD0D0FF;
                        _ = c.SetBkColor(dc, pink);
                        const dc_brush = 18;
                        _ = SetDCBrushColor(dc, pink);
                        return @bitCast(@intFromPtr(c.GetStockObject(dc_brush)));
                    };
                } else if (p.env.background) |brush| {
                    _ = c.SetTextColor(dc, p.env.textColor());
                    _ = c.SetBkMode(dc, 1);
                    return @bitCast(@intFromPtr(brush));
                }
            }
        },
        else => {},
    }
    return c.DefWindowProcW(hwnd, msg, wp, lp);
}
extern "gdi32" fn SetDCBrushColor(c.Hdc, u32) callconv(.winapi) u32;

fn valid(node: Widget) bool {
    return switch (node) {
        inline else => |w| if (@hasField(@TypeOf(w.*), "valid")) w.valid else true,
    };
}

fn onCommand(p: *Peer, from: Hwnd, code: u16, id: u16) void {
    const node = p.node orelse return;
    const clicked = code == 0;
    const typed = code == 0x300;
    if (p.busy) return;
    switch (node) {
        .button => |w| if (clicked) w.click(),
        .tool_button => |w| if (clicked) w.click(),
        .round_button => |w| if (clicked) w.click(),
        .command_link => |w| if (clicked) w.click(),
        .tab_button => |w| if (clicked) {
            w.click();
            if (w.bar) |bar| if (bar.native != null) push(.{ .tab_bar = bar });
        },
        .menu => |w| if (clicked) input.openMenu(p.env, p.hwnd, w, null),
        .checkbox => |w| if (clicked) w.notifyToggled(send(from, 0xF0, 0, 0) == 1),
        .toggle_switch => |w| if (clicked) w.notifyToggled(send(from, 0xF0, 0, 0) == 1),
        .group_box => |w| if (clicked) {
            w.notifyToggled(send(from, 0xF0, 0, 0) == 1);
            syncGroup(p, w);
        },
        .radio_group => |w| if (clicked) {
            for (w.option_natives, 0..) |option, i| if (option == @as(?*anyopaque, from)) w.notifySelected(i);
        },
        .text_input => |w| if (typed) onInputTyped(p, w),
        inline .text_area, .search_field, .text_edit => |w| if (typed) {
            const text = getText(p.env.gpa, from) catch return;
            defer p.env.gpa.free(text);
            w.notifyChanged(text);
        },
        .spin_box, .double_spin_box => {
            const lost_focus = 0x200;
            if (typed) typedSpin(p) else if (code == lost_focus) showSpin(p);
        },
        .dropdown => |w| switch (code) {
            1 => {
                const index = send(from, 0x147, 0, 0);
                if (index >= 0) w.notifySelected(@intCast(index));
            },
            5 => {
                const text = getText(p.env.gpa, from) catch return;
                defer p.env.gpa.free(text);
                w.typeText(text);
            },
            else => {},
        },
        .font_combo => |w| if (code == 1) {
            const index = send(from, 0x147, 0, 0);
            if (index >= 0) w.notifySelected(@intCast(index));
        },
        .tool_box => |w| if (clicked) {
            w.open(id);
            showToolBox(p, w);
        },
        .wizard => |w| if (clicked) switch (id) {
            0 => w.back(),
            1 => w.next(),
            else => w.finish(),
        },
        .dialog_button_box => |w| if (clicked) switch (id) {
            0 => w.clickOk(),
            1 => w.clickCancel(),
            else => w.clickApply(),
        },
        .tool_bar => |w| if (clicked) offerOverflow(p, w),
        .undo_view => |w| if (code == 1) {
            const row = send(from, 0x188, 0, 0);
            if (row >= 0) w.stack.moveTo(@intCast(row));
        },
        .column_view => |w| if (code == 1) {
            const row = send(from, 0x188, 0, 0);
            const level = for (p.kids.items, 0..) |kid, i| {
                if (kid.hwnd == from) break i;
            } else return;
            // Selecting rebuilds the columns, and `from` is one of them.
            p.busy = true;
            defer p.busy = false;
            if (row >= 0) w.select(level, @intCast(row)) catch {};
        },
        else => {},
    }
}

/// Completes in place: the added part is selected, so typing on replaces it.
fn onInputTyped(p: *Peer, w: *widget.TextInput) void {
    const text = getText(p.env.gpa, p.hwnd) catch return;
    defer p.env.gpa.free(text);
    const grew = text.len > w.value.len;
    w.notifyChanged(text);
    if (!grew or w.completions.len == 0) return;
    var found: [1][:0]const u8 = undefined;
    if (w.matchingCompletions(text, &found) == 0 or found[0].len == text.len) return;
    if (!std.mem.startsWith(u8, found[0], text)) return;
    setEdit(p, found[0]);
    _ = send(p.hwnd, 0xB1, units(text), -1);
    w.notifyChanged(found[0]);
}

/// The children that did not fit, as a menu of their captions.
fn offerOverflow(p: *Peer, w: *extra.ToolBar) void {
    const menu = c.CreatePopupMenu() orelse return;
    defer _ = c.DestroyMenu(menu);
    for (w.children[@min(w.visible_count, w.children.len)..], w.visible_count..) |child, i| {
        const handle = widget.nativeOf(child) orelse continue;
        const text = getText(p.env.gpa, handle) catch continue;
        defer p.env.gpa.free(text);
        const copy = wide(p.env.gpa, text);
        defer freeWide(p.env.gpa, copy);
        _ = c.AppendMenuW(menu, 0, i + 1, copy.ptr);
    }
    const chosen = input.track(p.inner.?, menu, null);
    if (chosen <= 0) return;
    const handle = widget.nativeOf(w.children[@intCast(chosen - 1)]) orelse return;
    const click = 0xF5;
    _ = send(handle, click, 0, 0);
}

fn onNotify(p: *Peer, from: Hwnd, header: *const c.NmHdr) isize {
    const node = p.node orelse return 0;
    const list: *const c.NmListView = @ptrCast(@alignCast(header));
    switch (node) {
        .spin_box, .double_spin_box => if (header.code == -722) {
            const n: *const c.NmUpDown = @ptrCast(@alignCast(header));
            stepSpin(p, if (n.delta > 0) 1 else -1);
            return 1;
        },
        .date_picker, .time_picker, .date_time_picker => if (header.code == -759 and !p.busy) onDate(p, node),
        .calendar => |w| if (header.code == -749 and !p.busy) {
            var date: c.SystemTime = .{};
            _ = sendPtr(p.hwnd, 0x1001, 0, &date);
            w.notifyDate(date.year, @intCast(date.month), @intCast(date.day));
        },
        .tab_bar => |w| if (header.code == -551) w.notifyCurrent(@intCast(@max(0, send(from, 0x130B, 0, 0)))),
        .main_window => if (header.code == -551) showDockTab(p, from),
        .list => |w| switch (header.code) {
            -101 => if (!p.busy) onListItem(p, w, list),
            -5 => if (w.swipe_rows and list.item >= 0) offerSwipe(p, w, @intCast(list.item)),
            else => {},
        },
        .table => |w| switch (header.code) {
            -108 => {
                const column = list.sub - @as(i32, @intFromBool(w.row_headers.len > 0));
                if (column >= 0) w.sortBy(@intCast(column), w.sort_column != @as(usize, @intCast(column)) or !w.sort_ascending);
            },
            -2 => onTableClick(p, w, list),
            -3 => editCell(p, w, list),
            -12 => return draw.tableCell(p, w, @ptrCast(@alignCast(@constCast(header)))),
            else => {},
        },
        .tree => |w| onTreeNotify(p, w, header),
        .text_browser => if (header.code == 0x70B) onLink(p, @ptrCast(@alignCast(header))),
        else => {},
    }
    return 0;
}

pub fn visibleTableRow(w: *extra.Table, item: usize) ?usize {
    return tableRow(w, item);
}

fn onDate(p: *Peer, node: Widget) void {
    var a: c.SystemTime = .{};
    var b: c.SystemTime = .{};
    switch (node) {
        .date_picker => |w| {
            _ = sendPtr(w.part_natives[0].?, 0x1001, 0, &a);
            w.notifyDate(a.year, @intCast(a.month), @intCast(a.day));
        },
        .time_picker => |w| {
            _ = sendPtr(w.part_natives[0].?, 0x1001, 0, &a);
            w.notifyTime(@intCast(a.hour), @intCast(a.minute), @intCast(a.second));
        },
        .date_time_picker => |w| {
            _ = sendPtr(w.part_natives[0].?, 0x1001, 0, &a);
            _ = sendPtr(w.part_natives[1].?, 0x1001, 0, &b);
            w.notifyDateTime(a.year, @intCast(a.month), @intCast(a.day), @intCast(b.hour), @intCast(b.minute), @intCast(b.second));
        },
        else => {},
    }
    _ = p;
}

fn onTreeNotify(p: *Peer, w: *extra.Tree, header: *const c.NmHdr) void {
    switch (header.code) {
        -451, -455 => {
            if (p.busy) return;
            const n: *const c.NmTreeView = @ptrCast(@alignCast(header));
            var buf: [extra.Tree.max_depth]usize = undefined;
            const path = pathOfItem(p, n.new.item orelse return, &buf) orelse return;
            p.busy = true;
            defer p.busy = false;
            if (header.code == -451) return w.select(path);
            const collapse = 1;
            if (n.action == collapse) w.collapse(path) else w.expand(path);
        },
        // The box changes after this notification, so look at it later.
        -2, -412 => _ = c.PostMessageW(p.hwnd, msg_tree_checks, 0, 0),
        else => {},
    }
}

/// Subclass of every native control that is a widget.
fn controlProc(hwnd: Hwnd, msg: u32, wp: usize, lp: isize, id: usize, ref: usize) callconv(.winapi) isize {
    const p: *Peer = @ptrFromInt(ref);
    const node = p.node.?;
    switch (msg) {
        c.wm_ncdestroy => {
            _ = c.RemoveWindowSubclass(hwnd, &controlProc, id);
            _ = c.SetWindowLongPtrW(hwnd, gwl_userdata, 0);
            release(p);
            return c.DefSubclassProc(hwnd, msg, wp, lp);
        },
        msg_rebuild => {
            rebuild(p);
            return 0;
        },
        msg_tree_checks => {
            if (node == .tree) readChecks(p, node.tree, treeNext(p, 0, null));
            return 0;
        },
        msg_end_edit => {
            if (p.inner != null) endCellEdit(p, true);
            return 0;
        },
        // The cell editor and the header are children of the list view.
        c.wm_command => if (p.inner != null) return 0,
        else => {},
    }
    if (input.handle(p, node, hwnd, msg, wp, lp)) |result| return result;
    return c.DefSubclassProc(hwnd, msg, wp, lp);
}

/// Subclass of the controls inside a composite.
fn partProc(hwnd: Hwnd, msg: u32, wp: usize, lp: isize, id: usize, ref: usize) callconv(.winapi) isize {
    if (msg == c.wm_ncdestroy) {
        _ = c.RemoveWindowSubclass(hwnd, &partProc, id);
        _ = c.SetWindowLongPtrW(hwnd, gwl_userdata, 0);
        return c.DefSubclassProc(hwnd, msg, wp, lp);
    }
    const p: *Peer = @ptrFromInt(ref);
    if (p.node) |node| if (input.handle(p, node, hwnd, msg, wp, lp)) |result| return result;
    return c.DefSubclassProc(hwnd, msg, wp, lp);
}
