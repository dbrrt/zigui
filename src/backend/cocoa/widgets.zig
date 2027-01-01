//! One AppKit peer per widget: building it, pushing state into it, and turning
//! what the user does to it into the widget's callbacks.
//!
//! Containers are flipped views laid out by `layout.zig`. Controls keep their
//! AppKit classes. One target object is the action target, delegate and data
//! source of everything.

const std = @import("std");
const o = @import("objc");
const draw = @import("draw.zig");
const input = @import("input.zig");
const layouts = @import("../layout.zig");
const canvases = @import("../canvas.zig");
const widget = @import("../../widget.zig");
const extra = @import("../../extra.zig");
const kind = @import("../../kind.zig");
const model = @import("../../model.zig");
const markup = @import("../../markup.zig");
const App = @import("../../app.zig").App;
const Widget = widget.Widget;
const Obj = o.Obj;
const Id = o.Id;
const send = o.send;
const widgets = @This();

pub const view_class = "ZigUIView";
pub const target_class = "ZigUITarget";
/// Takes text dropped on it, once it has a context.
pub const label_class = "ZigUILabel";
pub const label_cell_class = "ZigUILabelCell";
pub extern const NSPasteboardTypeString: Id;

/// What the peers of one `App` share.
pub const Env = struct {
    gpa: std.mem.Allocator,
    app: *App,
    /// Target, delegate and data source of every control.
    target: Obj,
    /// By view. A composite is listed under each of its parts too.
    peers: std.AutoHashMapUnmanaged(usize, *Peer) = .empty,
    font: Obj,
    bold: Obj,
    title: Obj,
    lcd: Obj,
    palette: ?model.Palette = null,
    /// The view a `FocusFrame` outlines. Only ever compared.
    framed: Id = null,
    focused: ?Obj = null,
    /// The view the left button went down in, until it comes up.
    pressed: Id = null,
    /// The pointer has a shape of our choosing.
    shaped: bool = false,
    /// Tag of the menu entry picked last, or -1.
    picked: i64 = -1,

    /// AppKit scales points itself.
    pub fn px(_: *const Env, value: i32) i32 {
        return value;
    }

    pub fn windowColor(env: *const Env) u32 {
        return if (env.palette) |p| rgb(p.window) else systemColor("windowBackgroundColor");
    }

    pub fn textColor(env: *const Env) u32 {
        return if (env.palette) |p| rgb(p.text) else systemColor("textColor");
    }

    pub fn accentColor(env: *const Env) u32 {
        if (env.palette) |p| return rgb(p.accent);
        // New in macOS 10.14.
        const newer = o.responds(o.class("NSColor"), "controlAccentColor");
        return systemColor(if (newer) "controlAccentColor" else "selectedControlColor");
    }
};

fn rgb(color: model.Color) u32 {
    return @as(u32, color.r) | @as(u32, color.g) << 8 | @as(u32, color.b) << 16;
}

fn systemColor(name: [*:0]const u8) u32 {
    const color = send(Id, o.class("NSColor"), name, .{});
    return colorBits(color) orelse 0x808080;
}

/// 0xBBGGRR of an NSColor, or null for patterns.
pub fn colorBits(color: Id) ?u32 {
    const simple = send(Id, color, "colorUsingColorSpaceName:", .{o.string("NSCalibratedRGBColorSpace")}) orelse return null;
    var bits: u32 = 0;
    for ([_][*:0]const u8{ "redComponent", "greenComponent", "blueComponent" }, [_]u5{ 0, 8, 16 }) |part_name, shift| {
        const value = std.math.clamp(send(f64, simple, part_name, .{}), 0, 1);
        bits |= @as(u32, @intFromFloat(@round(value * 255))) << shift;
    }
    return bits;
}

pub fn nsColor(bits: u32) Id {
    const part_of = struct {
        fn f(value: u32, shift: u5) f64 {
            return @as(f64, @floatFromInt(value >> shift & 0xFF)) / 255;
        }
    }.f;
    return send(Id, o.class("NSColor"), "colorWithCalibratedRed:green:blue:alpha:", .{ part_of(bits, 0), part_of(bits, 8), part_of(bits, 16), 1.0 });
}

const Kid = layouts.Kid(Obj);
const flow = layouts.Layout(Peer);
pub const measure = flow.measure;
pub const arrange = flow.arrange;
pub const splitSideways = flow.splitSideways;

pub const Peer = struct {
    pub const Env = widgets.Env;
    pub const Handle = Obj;
    // What `layout.zig` needs to know about views.
    pub const own = ownPeer;
    pub const shown = widgets.shown;
    pub const place = widgets.place;
    pub const measureControl = widgets.measureControl;
    pub const measurePart = widgets.measurePart;
    pub const arrangeScroll = widgets.arrangeScroll;
    // And `canvas.zig`.
    pub const Painter = draw.Painter;

    env: *widgets.Env,
    view: Obj,
    node: ?Widget = null,
    canvas: bool = false,
    layout: layouts.Kind = .none,
    kids: std.ArrayList(Kid) = .empty,
    spacing: i32 = 0,
    column_spacing: i32 = 0,
    padding: i32 = 0,
    /// Room for a painted caption above the children.
    top: i32 = 0,
    caption: []const u8 = "",
    border: bool = false,
    /// Size of a control that cannot measure itself.
    natural: layouts.Size = .{},
    grow_x: bool = false,
    grow_y: bool = false,
    /// Takes the spare height of its parent, without making the parent ask
    /// for more itself.
    fill: bool = false,
    /// The control inside a composite, or what an outer view wraps.
    inner: Id = null,
    /// Notifications are echoes of a push.
    busy: bool = false,
    shape: u64 = 0,
    /// Drag state and the like; meaning depends on the widget.
    grab: layouts.Point = .{},
    active: bool = false,
    since: u64 = 0,
    ticking: Id = null,
    /// Outline items by path. NSOutlineView compares them by identity.
    items: Id = null,

    pub fn control(p: *Peer) Obj {
        return p.inner orelse p.view;
    }

    pub fn repaint(p: *Peer) void {
        send(void, p.view, "setNeedsDisplay:", .{true});
    }

    pub fn extent(p: *Peer) layouts.Size {
        const bounds = send(o.Rect, p.view, "bounds", .{});
        return .{ .cx = whole(bounds.w), .cy = whole(bounds.h) };
    }

    /// AppKit sends a drag to the view it began in without being asked.
    pub fn capture(_: *Peer, _: bool) void {}

    pub fn timer(p: *Peer, on: bool) void {
        if (p.ticking) |old| send(void, old, "invalidate", .{});
        p.ticking = null;
        if (on) p.ticking = send(Id, o.class("NSTimer"), "scheduledTimerWithTimeInterval:target:selector:userInfo:repeats:", .{ 0.016, p.env.target, o.sel("tick:"), p.view, true });
    }

    pub fn now() u64 {
        var time: std.c.timespec = undefined;
        if (std.c.clock_gettime(.MONOTONIC, &time) != 0) return 0;
        return @as(u64, @intCast(time.sec)) * 1000 + @as(u64, @intCast(time.nsec)) / 1_000_000;
    }
};

fn whole(value: f64) i32 {
    return std.math.lossyCast(i32, @round(value));
}

fn up(value: f64) i32 {
    return std.math.lossyCast(i32, @ceil(value));
}

// --- Handles --------------------------------------------------------------

pub fn peerOf(env: *Env, view: Id) ?*Peer {
    return env.peers.get(@intFromPtr(view orelse return null));
}

/// The peer that owns `view` outright, as opposed to one it is a part of.
/// Layout calls this without an `Env` at hand, so containers carry it.
fn ownPeer(view: Obj) ?*Peer {
    const env = envOf(view) orelse return null;
    const p = peerOf(env, view) orelse return null;
    return if (p.view == view) p else null;
}

/// The nearest of our own views above a control knows the `Env`.
fn envOf(view: Obj) ?*Env {
    var at: Id = view;
    while (at) |v| : (at = send(Id, v, "superview", .{})) {
        if (o.isKind(v, view_class)) return o.getContext(Env, v, view_class);
    }
    return null;
}

pub fn peerFor(w: anytype) ?*Peer {
    return ownPeer(w.native orelse return null);
}

fn newPeer(env: *Env, view: Obj, node: ?Widget) *Peer {
    const p = env.gpa.create(Peer) catch @panic("out of memory");
    p.* = .{ .env = env, .view = view, .node = node };
    // Views move between parents, so the peer keeps its own alive.
    o.retain(view);
    adopt(p, view);
    return p;
}

fn adopt(p: *Peer, view: Obj) void {
    p.env.peers.put(p.env.gpa, @intFromPtr(view), p) catch @panic("out of memory");
}

/// A bare flipped view.
pub fn flippedView(env: *Env) Obj {
    const view = o.make(view_class);
    o.setContext(view, view_class, env);
    return view;
}

fn panel(env: *Env, parent: Obj, node: ?Widget) *Peer {
    const view = flippedView(env);
    send(void, parent, "addSubview:", .{view});
    return newPeer(env, view, node);
}

fn canvas(env: *Env, parent: Obj, node: Widget, width: i32, height: i32) *Peer {
    const p = panel(env, parent, node);
    p.canvas = true;
    p.natural = .{ .cx = width, .cy = height };
    return p;
}

fn control(env: *Env, parent: Obj, node: Widget, view: Obj) *Peer {
    send(void, parent, "addSubview:", .{view});
    const p = newPeer(env, view, node);
    wire(p, view);
    return p;
}

/// A control inside a composite: it shares the composite's peer.
fn part(p: *Peer, parent: Obj, view: Obj) Obj {
    send(void, parent, "addSubview:", .{view});
    adopt(p, view);
    wire(p, view);
    return view;
}

fn wire(p: *Peer, view: Obj) void {
    if (!o.isKind(view, "NSControl")) return;
    send(void, view, "setTarget:", .{p.env.target});
    send(void, view, "setAction:", .{o.sel("act:")});
    if (o.isKind(view, "NSTextField")) send(void, view, "setDelegate:", .{p.env.target});
}

fn addKid(p: *Peer, kid: Kid) void {
    p.kids.append(p.env.gpa, kid) catch @panic("out of memory");
}

fn addChild(p: *Peer, node: Widget) *Peer {
    const child = realize(p.env, p.view, node);
    addKid(p, .{ .handle = child.view, .margin = marginOf(node) });
    return child;
}

pub fn marginOf(node: Widget) u16 {
    return switch (node) {
        inline else => |w| if (@hasField(@TypeOf(w.*), "margin")) w.margin else 0,
    };
}

/// Takes `view` out of its parent and forgets every peer inside it.
pub fn destroy(env: *Env, view: Obj) void {
    var gone: std.ArrayList(usize) = .empty;
    defer gone.deinit(env.gpa);
    // A popup's content hangs off its popover, not off the view.
    var popups: std.ArrayList(Obj) = .empty;
    defer popups.deinit(env.gpa);
    var it = env.peers.iterator();
    while (it.next()) |entry| {
        const at: Obj = @ptrFromInt(entry.key_ptr.*);
        if (!o.isKind(at, "NSView")) continue;
        if (at != view and !send(bool, at, "isDescendantOf:", .{view})) continue;
        gone.append(env.gpa, entry.key_ptr.*) catch @panic("out of memory");
        const p = entry.value_ptr.*;
        if (p.view == at) if (p.node) |node| if (node == .popup) popups.append(env.gpa, p.inner.?) catch @panic("out of memory");
    }
    for (popups.items) |popover| {
        _ = env.peers.remove(@intFromPtr(popover));
        send(void, popover, "setDelegate:", .{null});
        send(void, popover, "close", .{});
        const content = send(Id, send(Id, popover, "contentViewController", .{}), "view", .{});
        if (content) |inside| destroy(env, inside);
        o.release(popover);
    }
    send(void, view, "removeFromSuperview", .{});
    // Parts first, so that a peer is freed after its last mention.
    var owners: std.ArrayList(*Peer) = .empty;
    defer owners.deinit(env.gpa);
    for (gone.items) |key| {
        const p = env.peers.fetchRemove(key).?.value;
        if (@intFromPtr(p.view) == key) owners.append(env.gpa, p) catch @panic("out of memory");
    }
    for (owners.items) |p| free(p);
}

fn free(p: *Peer) void {
    p.timer(false);
    if (p.env.focused == p.view) p.env.focused = null;
    if (p.env.pressed == p.view) p.env.pressed = null;
    // Controls hold their target weakly, and may outlive this in a pool.
    const inside = p.control();
    if (p.node != null and p.node.? != .popup) {
        for ([_][*:0]const u8{ "setTarget:", "setDelegate:" }) |setter| if (o.responds(inside, setter)) send(void, inside, setter, .{null});
        if (o.isKind(inside, "NSTableView")) send(void, inside, "setDataSource:", .{null});
    }
    if (p.node) |node| {
        switch (node) {
            .radio_group => |w| @memset(w.option_natives, null),
            .date_picker => |w| @memset(&w.part_natives, null),
            .time_picker => |w| @memset(&w.part_natives, null),
            .date_time_picker => |w| @memset(&w.part_natives, null),
            else => {},
        }
        switch (node) {
            inline else => |w| if (w.native == @as(?*anyopaque, p.view)) {
                w.native = null;
            },
        }
    }
    o.release(p.items);
    p.kids.deinit(p.env.gpa);
    o.release(p.view);
    p.env.gpa.destroy(p);
}

// --- Text -----------------------------------------------------------------

/// A label without its mnemonic marks, which macOS does not have.
pub fn plain(env: *Env, label: []const u8) Obj {
    if (std.mem.indexOfScalar(u8, label, '&') == null) return o.string(label);
    const buf = env.gpa.alloc(u8, label.len) catch return o.string(label);
    defer env.gpa.free(buf);
    var length: usize = 0;
    var i: usize = 0;
    while (i < label.len) : (i += 1) {
        if (label[i] == '&' and i + 1 < label.len) i += 1;
        buf[length] = label[i];
        length += 1;
    }
    return o.string(buf[0..length]);
}

pub fn setText(view: Obj, text: []const u8) void {
    const name = if (o.isKind(view, "NSText")) "setString:" else "setStringValue:";
    send(void, view, name, .{o.string(text)});
}

pub fn getText(view: Obj) [:0]const u8 {
    return o.slice(send(Id, view, if (o.isKind(view, "NSText")) "string" else "stringValue", .{}));
}

pub fn attributes(font: Obj, color: Id) Id {
    const made = send(Id, o.class("NSMutableDictionary"), "dictionary", .{});
    send(void, made, "setObject:forKey:", .{ font, NSFontAttributeName });
    if (color) |value| send(void, made, "setObject:forKey:", .{ value, NSForegroundColorAttributeName });
    return made;
}
extern const NSFontAttributeName: Id;
extern const NSForegroundColorAttributeName: Id;
extern const NSBackgroundColorAttributeName: Id;
extern const NSUnderlineStyleAttributeName: Id;
extern const NSStrikethroughStyleAttributeName: Id;
extern const NSLinkAttributeName: Id;

pub fn measureText(font: Obj, text: []const u8) layouts.Size {
    const size = send(o.Size, o.string(if (text.len == 0) " " else text), "sizeWithAttributes:", .{attributes(font, null)});
    return .{ .cx = up(size.w), .cy = up(size.h) };
}

// --- Construction ---------------------------------------------------------

pub fn realize(env: *Env, parent: Obj, node: Widget) *Peer {
    const p = build(env, parent, node);
    switch (node) {
        inline else => |w| {
            const T = @TypeOf(w.*);
            w.native = p.view;
            if (@hasField(T, "h_policy") and w.h_policy == .expand) p.grow_x = true;
            if (@hasField(T, "v_policy") and w.v_policy == .expand) p.grow_y = true;
            if (w.tooltip.len > 0) setTooltip(p.view, w.tooltip);
            if (@hasField(T, "accessible_name") and w.accessible_name.len > 0 and o.responds(p.control(), "setAccessibilityLabel:")) {
                send(void, p.control(), "setAccessibilityLabel:", .{o.string(w.accessible_name)});
            }
        },
    }
    // The default policies of these two are written for the upright case.
    switch (node) {
        inline .scroll_bar, .scroll_indicator => |w| if (w.orientation == .horizontal) std.mem.swap(bool, &p.grow_x, &p.grow_y),
        else => {},
    }
    if (!widget.enabledOf(node)) enable(p, false);
    // Some first pushes need `native`, which is only set just above.
    switch (node) {
        .list, .table, .tree, .column_view, .undo_view, .text_edit, .calendar => pushPeer(p, node),
        else => {},
    }
    return p;
}

pub fn setTooltip(view: Obj, text: []const u8) void {
    send(void, view, "setToolTip:", .{if (text.len > 0) o.string(text) else null});
}

/// Applies to everything inside, except what is disabled on its own account.
pub fn enable(p: *Peer, on: bool) void {
    if (o.isKind(p.control(), "NSControl")) send(void, p.control(), "setEnabled:", .{on});
    if (o.isKind(p.control(), "NSTextView")) {
        const read_only = p.node.? == .text_browser;
        send(void, p.control(), "setEditable:", .{on and !read_only});
        send(void, p.control(), "setSelectable:", .{on});
    }
    for (p.kids.items) |kid| {
        if (ownPeer(kid.handle)) |child| {
            const wanted = if (child.node) |node| widget.enabledOf(node) else true;
            enable(child, on and wanted);
        } else if (o.isKind(kid.handle, "NSControl")) send(void, kid.handle, "setEnabled:", .{on});
    }
    if (p.canvas) p.repaint();
}

const button_push = 7;
const button_check = 3;
const button_radio = 4;

fn buttonView(env: *Env, title: []const u8, button_type: u64, bezel: u64) Obj {
    const view = o.make("NSButton");
    send(void, view, "setTitle:", .{plain(env, title)});
    send(void, view, "setButtonType:", .{button_type});
    if (button_type == button_push) send(void, view, "setBezelStyle:", .{bezel});
    // Buttons this tall are new in macOS 11, which has symbols too.
    const large = 3;
    if (bezel == bezel_rounded and button_type == button_push and hasSymbols()) send(void, view, "setControlSize:", .{@as(u64, large)});
    send(void, view, "setFont:", .{env.font});
    return view;
}

fn hasSymbols() bool {
    return o.responds(o.class("NSImage"), "imageWithSystemSymbolName:accessibilityDescription:");
}

/// A system symbol right ahead of the title, both at the left edge. Older
/// systems go without the symbol.
fn addSymbol(view: Obj, name: []const u8) void {
    send(void, view, "setAlignment:", .{@as(u64, 0)});
    if (!hasSymbols()) return;
    const image = send(Id, o.class("NSImage"), "imageWithSystemSymbolName:accessibilityDescription:", .{ o.string(name), null }) orelse return;
    const image_left = 2;
    send(void, view, "setImage:", .{image});
    send(void, view, "setImagePosition:", .{@as(u64, image_left)});
    send(void, view, "setImageHugsTitle:", .{true});
}

/// The picture in a file, at the size of an icon.
pub fn loadIcon(path: []const u8) Id {
    if (path.len == 0) return null;
    const image = send(Id, send(Id, o.class("NSImage"), "alloc", .{}), "initWithContentsOfFile:", .{o.string(path)}) orelse return null;
    // Always so since macOS 10.6, which dropped the switch.
    if (o.responds(image, "setScalesWhenResized:")) send(void, image, "setScalesWhenResized:", .{true});
    send(void, image, "setSize:", .{o.Size{ .w = 16, .h = 16 }});
    return send(Id, image, "autorelease", .{});
}

fn addIcon(view: Obj, path: []const u8, title: []const u8) void {
    const image = loadIcon(path) orelse return;
    const image_only = 1;
    const image_left = 2;
    send(void, view, "setImage:", .{image});
    send(void, view, "setImagePosition:", .{@as(u64, if (title.len > 0) image_left else image_only)});
}

const bezel_rounded = 1;
const bezel_square = 2;
const bezel_circle = 7;
const bezel_tool = 11;
const bezel_recessed = 13;

fn button(env: *Env, parent: Obj, node: Widget, title: []const u8, bezel: u64) *Peer {
    return control(env, parent, node, buttonView(env, title, button_push, bezel));
}

/// A push button of a composite, told from its siblings by `tag`.
fn partButton(p: *Peer, parent: Obj, title: []const u8, tag: i64) Obj {
    const view = part(p, parent, buttonView(p.env, title, button_push, bezel_rounded));
    send(void, view, "setTag:", .{tag});
    return view;
}

fn checkbox(env: *Env, parent: Obj, node: Widget, title: []const u8, checked: bool) *Peer {
    const p = control(env, parent, node, buttonView(env, title, button_check, 0));
    setState(p.view, checked);
    return p;
}

fn setState(view: Obj, on: bool) void {
    send(void, view, "setState:", .{@as(i64, @intFromBool(on))});
}

fn stateOf(view: Obj) bool {
    return send(i64, view, "state", .{}) != 0;
}

fn labelView(env: *Env, text: []const u8) Obj {
    const view = o.make(label_class);
    const wraps = send(bool, send(Id, view, "cell", .{}), "wraps", .{});
    const cell = send(Id, send(Id, o.class(label_cell_class), "alloc", .{}), "initTextCell:", .{o.string("")}).?;
    defer o.release(cell);
    send(void, cell, "setWraps:", .{wraps});
    send(void, view, "setCell:", .{cell});
    for ([_][*:0]const u8{ "setBezeled:", "setBordered:", "setDrawsBackground:", "setEditable:", "setSelectable:" }) |setter| {
        send(void, view, setter, .{false});
    }
    send(void, view, "setFont:", .{env.font});
    if (env.palette) |palette| send(void, view, "setTextColor:", .{nsColor(rgb(palette.text))});
    setText(view, text);
    return view;
}

const field_height = 24;

fn field(env: *Env, parent: Obj, node: Widget, class_name: [*:0]const u8, text: []const u8, placeholder: []const u8) *Peer {
    const p = control(env, parent, node, o.make(class_name));
    p.natural = .{ .cx = 180, .cy = field_height };
    send(void, p.view, "setFont:", .{env.font});
    cue(p.view, placeholder);
    setText(p.view, text);
    return p;
}

fn cue(view: Obj, placeholder: []const u8) void {
    const cell = send(Id, view, "cell", .{});
    if (placeholder.len > 0 and o.responds(cell, "setPlaceholderString:")) {
        send(void, cell, "setPlaceholderString:", .{o.string(placeholder)});
    }
}

/// Gives a scroll view round corners and a hairline around it.
fn roundOff(view: Obj) void {
    const line_border = 1;
    send(void, view, "setBorderType:", .{@as(u64, line_border)});
    if (!o.responds(o.class("NSColor"), "colorWithSRGBRed:green:blue:alpha:")) return;
    send(void, view, "setWantsLayer:", .{true});
    const layer = send(Id, view, "layer", .{}) orelse return;
    send(void, view, "setBorderType:", .{@as(u64, 0)});
    send(void, layer, "setCornerRadius:", .{@as(f64, draw.card_radius)});
    send(void, layer, "setMasksToBounds:", .{true});
    send(void, layer, "setBorderWidth:", .{1.0});
    // A layer does not follow the appearance, and this gray suits both.
    const line = send(Id, nsColor(0x808080), "colorWithAlphaComponent:", .{0.3});
    send(void, layer, "setBorderColor:", .{send(?*anyopaque, line, "CGColor", .{})});
}

const table_full_width = 1;
const table_inset = 2;

/// New in macOS 11.
fn setTableStyle(table: Obj, style: i64) void {
    if (o.responds(table, "setStyle:")) send(void, table, "setStyle:", .{style});
}

/// A scroll view around `inside`, which becomes the peer's inner control.
fn scrolling(env: *Env, parent: Obj, node: Widget, inside: Obj, width: i32, height: i32) *Peer {
    const p = control(env, parent, node, o.make("NSScrollView"));
    roundOff(p.view);
    send(void, p.view, "setHasVerticalScroller:", .{true});
    if (o.responds(p.view, "setAutohidesScrollers:")) send(void, p.view, "setAutohidesScrollers:", .{true});
    send(void, p.view, "setDocumentView:", .{inside});
    adopt(p, inside);
    p.inner = inside;
    p.natural = .{ .cx = width, .cy = height };
    return p;
}

fn textView(env: *Env, parent: Obj, node: Widget, width: i32, height: i32) *Peer {
    const start: o.Rect = .{ .w = @floatFromInt(width), .h = @floatFromInt(height) };
    const made = send(Id, send(Id, o.class("NSTextView"), "alloc", .{}), "initWithFrame:", .{start}).?;
    _ = send(Id, made, "autorelease", .{});
    const huge: o.Size = .{ .w = 1e7, .h = 1e7 };
    const follow_width = 2;
    send(void, made, "setMaxSize:", .{huge});
    send(void, made, "setVerticallyResizable:", .{true});
    send(void, made, "setHorizontallyResizable:", .{false});
    send(void, made, "setAutoresizingMask:", .{@as(u64, follow_width)});
    send(void, made, "setFont:", .{env.font});
    send(void, made, "setDelegate:", .{env.target});
    send(void, made, "setTextContainerInset:", .{o.Size{ .w = 4, .h = 7 }});
    return scrolling(env, parent, node, made, width, height);
}

fn tableView(env: *Env, class_name: [*:0]const u8) Obj {
    const view = o.make(class_name);
    send(void, view, "setDataSource:", .{env.target});
    send(void, view, "setDelegate:", .{env.target});
    return view;
}

fn addColumn(table: Obj, index: usize, title: []const u8, width: f64) Obj {
    var buf: [20]u8 = undefined;
    const name = std.fmt.bufPrint(&buf, "{d}", .{index}) catch unreachable;
    const made = send(Id, send(Id, o.class("NSTableColumn"), "alloc", .{}), "initWithIdentifier:", .{o.string(name)}).?;
    _ = send(Id, made, "autorelease", .{});
    send(void, send(Id, made, "headerCell", .{}), "setStringValue:", .{o.string(title)});
    send(void, made, "setWidth:", .{width});
    send(void, table, "addTableColumn:", .{made});
    return made;
}

/// A table with one column and no header, for lists.
fn plainTable(env: *Env, width: f64) Obj {
    const table = tableView(env, "NSTableView");
    send(void, table, "setHeaderView:", .{null});
    setTableStyle(table, table_inset);
    const column = addColumn(table, 0, "", width);
    send(void, column, "setEditable:", .{false});
    return table;
}

fn single(env: *Env, parent: Obj, node: Widget, child: ?Widget, padding: u16, border: bool) *Peer {
    const p = panel(env, parent, node);
    p.layout = .vertical;
    p.padding = padding;
    p.border = border;
    if (child) |inner| addChild(p, inner).fill = true;
    return p;
}

fn stretch(env: *Env, parent: Obj) Obj {
    const p = panel(env, parent, null);
    p.grow_x = true;
    return p.view;
}

fn pages(env: *Env, parent: Obj, node: Widget, children: []const Widget, current: usize) *Peer {
    const p = panel(env, parent, node);
    p.layout = .stack;
    for (children, 0..) |child, i| show(addChild(p, child).view, i == current);
    return p;
}

/// Segments stand in for tabs: NSTabView insists on holding the pages.
fn tabsView(titles: []const []const u8, selected: usize) Obj {
    const view = o.make("NSSegmentedControl");
    send(void, view, "setSegmentCount:", .{@as(i64, @intCast(titles.len))});
    for (titles, 0..) |title, i| {
        send(void, view, "setLabel:forSegment:", .{ o.string(title), @as(i64, @intCast(i)) });
        send(void, view, "setWidth:forSegment:", .{ @as(f64, @floatFromInt(measureText(send(Id, o.class("NSFont"), "systemFontOfSize:", .{13.0}).?, title).cx + 20)), @as(i64, @intCast(i)) });
    }
    if (selected < titles.len) send(void, view, "setSelectedSegment:", .{@as(i64, @intCast(selected))});
    return view;
}

const era_date = 0xE0;
const hour_minute_second = 0xE;

fn dateField(p: *Peer, elements: u64) Obj {
    const view = o.make("NSDatePicker");
    const text_field_and_stepper = 0;
    send(void, view, "setDatePickerStyle:", .{@as(u64, text_field_and_stepper)});
    send(void, view, "setDatePickerElements:", .{elements});
    _ = part(p, p.view, view);
    addKid(p, .{ .handle = view });
    return view;
}

fn build(env: *Env, parent: Obj, node: Widget) *Peer {
    switch (node) {
        .label => |w| {
            if (w.image_path.len > 0) if (send(Id, send(Id, o.class("NSImage"), "alloc", .{}), "initWithContentsOfFile:", .{o.string(w.image_path)})) |image| {
                const p = control(env, parent, node, o.make("NSImageView"));
                send(void, p.view, "setImage:", .{image});
                o.release(image);
                const size = send(o.Size, image, "size", .{});
                p.natural = .{ .cx = up(size.w), .cy = up(size.h) };
                return p;
            };
            const p = control(env, parent, node, labelView(env, w.text));
            o.setContext(send(Id, p.view, "cell", .{}).?, label_cell_class, w);
            if (w.on_drop != null) {
                o.setContext(p.view, label_class, env);
                const types = send(Id, o.class("NSArray"), "arrayWithObject:", .{NSPasteboardTypeString});
                send(void, p.view, "registerForDraggedTypes:", .{types});
            }
            // On Intel Macs right is 1 and center 2; on ARM it is the reverse.
            const arm = @import("builtin").cpu.arch == .aarch64;
            send(void, p.view, "setAlignment:", .{@as(u64, switch (w.h_align) {
                .start => 0,
                .center => if (arm) 1 else 2,
                .end => if (arm) 2 else 1,
            })});
            return p;
        },
        .button => |w| {
            const p = button(env, parent, node, w.label, bezel_rounded);
            if (w.default) send(void, p.view, "setKeyEquivalent:", .{o.string("\r")});
            addIcon(p.view, w.icon_path, w.label);
            return p;
        },
        .tool_button => |w| {
            const p = button(env, parent, node, w.label, bezel_tool);
            addIcon(p.view, w.icon_path, w.label);
            return p;
        },
        .round_button => |w| {
            const p = button(env, parent, node, w.label, bezel_circle);
            const size = measureText(env.font, w.label);
            const across = @max(28, @max(size.cx, size.cy) + 12);
            p.natural = .{ .cx = across, .cy = across };
            return p;
        },
        .tab_button => |w| return button(env, parent, node, w.label, bezel_rounded),
        .menu => |w| return button(env, parent, node, w.title, bezel_rounded),
        .command_link => |w| {
            var buf: [512]u8 = undefined;
            const both = std.fmt.bufPrint(&buf, "{s}\n{s}", .{ w.title, w.description }) catch w.title;
            const p = button(env, parent, node, if (w.description.len > 0) both else w.title, bezel_square);
            send(void, p.view, "setAttributedTitle:", .{linkTitle(env, w.title, w.description)});
            addSymbol(p.view, "arrow.right.circle.fill");
            const a = measureText(env.bold, w.title);
            const b = if (w.description.len > 0) measureText(env.font, w.description) else layouts.Size{};
            p.natural = .{ .cx = @max(a.cx, b.cx) + 52, .cy = a.cy + b.cy + 20 };
            return p;
        },
        .checkbox => |w| return checkbox(env, parent, node, w.label, w.checked),
        .toggle_switch => |w| {
            const p = panel(env, parent, node);
            p.layout = .horizontal;
            p.spacing = 6;
            p.inner = part(p, p.view, o.make("NSSwitch"));
            setState(p.inner.?, w.checked);
            addKid(p, .{ .handle = p.inner.? });
            if (w.label.len > 0) {
                const caption = labelView(env, "");
                send(void, caption, "setStringValue:", .{plain(env, w.label)});
                addKid(p, .{ .handle = part(p, p.view, caption) });
            }
            return p;
        },
        .text_input => |w| {
            const secret = w.password or w.echo != .normal;
            const p = field(env, parent, node, if (secret) "NSSecureTextField" else "NSTextField", w.value, w.placeholder);
            if (w.echo == .no_echo) {
                const cell = send(Id, p.view, "cell", .{});
                if (o.responds(cell, "setEchosBullets:")) send(void, cell, "setEchosBullets:", .{false});
            }
            if (w.read_only) send(void, p.view, "setEditable:", .{false});
            return p;
        },
        .search_field => |w| return field(env, parent, node, "NSSearchField", w.value, w.placeholder),
        .key_sequence => |w| {
            const p = field(env, parent, node, "NSTextField", w.sequence, "Press a shortcut");
            // AppKit refuses first responder on a non-editable NSTextField;
            // `input.key` intercepts key presses before the field editor sees them.
            send(void, p.view, "setEditable:", .{true});
            send(void, p.view, "setSelectable:", .{true});
            return p;
        },
        .text_area => |w| {
            const p = textView(env, parent, node, 240, 80);
            const inside = p.inner.?;
            send(void, inside, "setRichText:", .{false});
            setText(inside, w.value);
            return p;
        },
        .text_edit => return textView(env, parent, node, 260, 110),
        .text_browser => |w| {
            const p = textView(env, parent, node, 260, 110);
            send(void, p.inner, "setEditable:", .{false});
            showMarkup(p, w.html);
            return p;
        },
        .radio_group => |w| {
            const p = panel(env, parent, node);
            p.layout = .vertical;
            p.spacing = 2;
            for (w.items, 0..) |item, i| {
                const radio = part(p, p.view, buttonView(env, item, button_radio, 0));
                w.option_natives[i] = radio;
                addKid(p, .{ .handle = radio });
                setState(radio, w.selected == i);
            }
            return p;
        },
        .dropdown => |w| {
            if (!w.editable) return choice(env, parent, node, w.items, w.selected);
            const p = field(env, parent, node, "NSComboBox", w.text, "");
            for (w.items) |item| send(void, p.view, "addItemWithObjectValue:", .{o.string(item)});
            if (w.selected < w.items.len and std.mem.eql(u8, w.text, w.items[w.selected])) {
                send(void, p.view, "selectItemAtIndex:", .{@as(i64, @intCast(w.selected))});
            }
            p.natural.cy = field_height + 2;
            return p;
        },
        .font_combo => |w| return choice(env, parent, node, w.families, w.selected),
        .slider => |w| {
            const p = control(env, parent, node, o.make("NSSlider"));
            p.natural = .{ .cx = 160, .cy = 22 };
            send(void, p.view, "setMinValue:", .{w.min});
            send(void, p.view, "setMaxValue:", .{w.max});
            send(void, p.view, "setDoubleValue:", .{w.value});
            return p;
        },
        .date_picker => |w| {
            const p = panel(env, parent, node);
            p.layout = .horizontal;
            w.part_natives[0] = dateField(p, era_date);
            setDate(w, w.year, w.month, w.day);
            return p;
        },
        .time_picker => |w| {
            const p = panel(env, parent, node);
            p.layout = .horizontal;
            w.part_natives[0] = dateField(p, hour_minute_second);
            setTime(w, w.hour, w.minute, w.second);
            return p;
        },
        .date_time_picker => |w| {
            const p = panel(env, parent, node);
            p.layout = .horizontal;
            w.part_natives[0] = dateField(p, era_date | hour_minute_second);
            setDateTime(w, w.year, w.month, w.day, w.hour, w.minute, w.second);
            return p;
        },
        .calendar => {
            const p = control(env, parent, node, o.make("NSDatePicker"));
            const clock_and_calendar = 1;
            send(void, p.view, "setDatePickerStyle:", .{@as(u64, clock_and_calendar)});
            send(void, p.view, "setDatePickerElements:", .{@as(u64, era_date)});
            send(void, p.view, "sizeToFit", .{});
            const frame = send(o.Rect, p.view, "frame", .{});
            p.natural = .{ .cx = @max(140, up(frame.w)), .cy = @max(148, up(frame.h)) };
            return p;
        },
        .spin_box, .double_spin_box => {
            const p = panel(env, parent, node);
            p.layout = .horizontal;
            p.spacing = 2;
            const edit = part(p, p.view, o.make("NSTextField"));
            send(void, edit, "setFont:", .{env.font});
            addKid(p, .{ .handle = edit });
            // The stepper only says which way; the widget knows the range.
            const stepper = part(p, p.view, o.make("NSStepper"));
            send(void, stepper, "setMinValue:", .{-1.0});
            send(void, stepper, "setMaxValue:", .{1.0});
            send(void, stepper, "setIncrement:", .{1.0});
            send(void, stepper, "setDoubleValue:", .{0.0});
            addKid(p, .{ .handle = stepper });
            p.inner = edit;
            showSpin(p);
            return p;
        },
        .progress_bar => |w| {
            const p = control(env, parent, node, o.make("NSProgressIndicator"));
            p.natural = .{ .cx = 160, .cy = 20 };
            showProgress(p, w);
            return p;
        },
        .busy_indicator => |w| {
            const p = control(env, parent, node, o.make("NSProgressIndicator"));
            const spinning = 1;
            send(void, p.view, "setStyle:", .{@as(u64, spinning)});
            send(void, p.view, "setIndeterminate:", .{true});
            p.natural = .{ .cx = 32, .cy = 32 };
            spin(p.view, w.running);
            return p;
        },
        .scroll_bar => |w| {
            const upright = w.orientation == .vertical;
            // AppKit decides the direction from the first frame.
            const shape: o.Rect = if (upright) .{ .w = 16, .h = 80 } else .{ .w = 80, .h = 16 };
            const view = send(Id, send(Id, o.class("NSScroller"), "alloc", .{}), "initWithFrame:", .{shape}).?;
            _ = send(Id, view, "autorelease", .{});
            const p = control(env, parent, node, view);
            p.natural = .{ .cx = whole(shape.w), .cy = whole(shape.h) };
            send(void, view, "setEnabled:", .{true});
            showScrollBar(p, w);
            return p;
        },
        // macOS windows resize from every edge and show no grip.
        .size_grip => return canvas(env, parent, node, 16, 16),

        .dial => return canvas(env, parent, node, 64, 64),
        .range_slider => return canvas(env, parent, node, 140, 28),
        .delay_button => |w| {
            const text = measureText(env.font, w.label);
            return canvas(env, parent, node, text.cx + 32, text.cy + 18);
        },
        .scroll_indicator => |w| return if (w.orientation == .vertical) canvas(env, parent, node, 6, 80) else canvas(env, parent, node, 80, 6),
        .page_indicator => |w| return canvas(env, parent, node, @intCast(@max(1, w.count) * 16), 16),
        .lcd_number => |w| {
            const digit = measureText(env.lcd, "0");
            return canvas(env, parent, node, digit.cx * @max(1, w.digits) + 18, digit.cy + 8);
        },
        .tumbler => |w| {
            var cell: layouts.Size = .{ .cx = 40 };
            for (w.items) |item| {
                const size = measureText(env.bold, item);
                cell = .{ .cx = @max(cell.cx, size.cx + 16), .cy = @max(cell.cy, size.cy + 8) };
            }
            return canvas(env, parent, node, cell.cx, cell.cy * 3);
        },
        .month_grid => return canvas(env, parent, node, 7 * canvases.day_width, 6 * canvases.day_height),
        .day_of_week_row => return canvas(env, parent, node, 7 * canvases.day_width, canvases.day_height),
        .week_number_column => return canvas(env, parent, node, canvases.day_width, 6 * canvases.day_height),
        .graphics_view => return canvas(env, parent, node, 200, 120),
        .gpu_view => |w| return canvas(env, parent, node, @intCast(w.width), @intCast(w.height)),
        .focus_frame => return canvas(env, parent, node, 0, 0),
        .rubber_band => |w| {
            const p = canvas(env, parent, node, 0, 0);
            showBand(p, w);
            return p;
        },

        .box => |w| {
            const p = panel(env, parent, node);
            p.layout = if (w.orientation == .vertical) .vertical else .horizontal;
            p.spacing = w.spacing;
            for (w.children) |child| _ = addChild(p, child);
            return p;
        },
        .form => |w| {
            const p = panel(env, parent, node);
            p.layout = .grid;
            p.spacing = w.row_spacing;
            p.column_spacing = w.column_spacing;
            for (w.rows, 0..) |row, i| addFormRow(p, row, i);
            return p;
        },
        .grid => |w| {
            const p = panel(env, parent, node);
            p.layout = .grid;
            p.spacing = w.row_spacing;
            p.column_spacing = w.column_spacing;
            for (w.cells) |cell| {
                _ = addChild(p, cell.child);
                const kid = &p.kids.items[p.kids.items.len - 1];
                kid.row = cell.row;
                kid.column = cell.column;
                kid.row_span = @max(1, cell.row_span);
                kid.column_span = @max(1, cell.column_span);
            }
            return p;
        },
        .spacer => |w| {
            if (w.orientation == .horizontal) w.v_policy = .fixed else w.h_policy = .fixed;
            return panel(env, parent, node);
        },
        .frame => |w| return single(env, parent, node, w.child, 12, true),
        .pane => |w| return single(env, parent, node, w.child, w.padding, false),
        .group_box => |w| {
            const p = single(env, parent, node, w.child, 12, true);
            p.top = measureText(env.bold, "X").cy + 8;
            if (w.checkable) {
                p.inner = part(p, p.view, buttonView(env, w.title, button_check, 0));
                syncGroup(p, w);
            } else p.caption = w.title;
            return p;
        },
        .dock => |w| {
            const p = single(env, parent, node, w.child, 10, true);
            p.top = measureText(env.bold, "X").cy + 8;
            p.caption = w.title;
            return p;
        },
        .drawer => |w| {
            const p = single(env, parent, node, w.child, 0, false);
            show(p.view, w.open_flag);
            return p;
        },
        .stack => |w| return pages(env, parent, node, w.children, w.current),
        .swipe_view => |w| return pages(env, parent, node, w.children, w.current),
        .stack_view => |w| return pages(env, parent, node, w.pages, w.pages.len -| 1),
        .tab_bar => |w| return control(env, parent, node, tabsView(@ptrCast(w.tabs), w.current)),
        .tab_widget => |w| {
            const p = panel(env, parent, node);
            p.layout = .vertical;
            p.spacing = 12;
            _ = addChild(p, .{ .tab_bar = w.bar });
            addChild(p, .{ .stack = w.stack }).fill = true;
            return p;
        },
        .tool_box => |w| {
            const p = panel(env, parent, node);
            p.layout = .vertical;
            p.spacing = 2;
            for (w.pages, 0..) |child, i| {
                const head = partButton(p, p.view, if (i < w.titles.len) w.titles[i] else "", @intCast(i));
                send(void, head, "setBezelStyle:", .{@as(u64, bezel_recessed)});
                send(void, head, "setFont:", .{env.bold});
                addKid(p, .{ .handle = head });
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
            const holder = flippedView(env);
            const p = scrolling(env, parent, node, holder, 120, 80);
            send(void, p.view, "setHasHorizontalScroller:", .{true});
            send(void, p.view, "setDrawsBackground:", .{false});
            p.layout = .scroll;
            p.grow_x = true;
            p.grow_y = true;
            if (w.child) |child| {
                const inside = realize(env, holder, child);
                addKid(p, .{ .handle = inside.view, .margin = marginOf(child) });
            }
            return p;
        },
        .mdi_area => |w| {
            const p = panel(env, parent, node);
            p.layout = .mdi;
            p.natural = .{ .cx = 260, .cy = 170 };
            showMdi(p, w);
            return p;
        },
        .page => |w| {
            const p = panel(env, parent, node);
            p.layout = .vertical;
            p.spacing = 8;
            if (w.title.len > 0) {
                const title = labelView(env, w.title);
                send(void, title, "setFont:", .{env.title});
                addKid(p, .{ .handle = part(p, p.view, title) });
            }
            if (w.header) |child| _ = addChild(p, child);
            if (w.content) |child| addChild(p, child).fill = true;
            if (w.footer) |child| _ = addChild(p, child);
            return p;
        },
        .wizard => |w| {
            const p = panel(env, parent, node);
            p.layout = .vertical;
            p.spacing = 12;
            for (w.pages) |child| addChild(p, child).fill = true;
            const row = panel(env, p.view, null);
            row.layout = .horizontal;
            row.spacing = 8;
            addKid(row, .{ .handle = stretch(env, row.view) });
            for ([_][]const u8{ "Back", "Next", "Finish" }, 0..) |title, i| {
                addKid(row, .{ .handle = partButton(p, row.view, title, @intCast(i)) });
            }
            addKid(p, .{ .handle = row.view });
            showWizard(p, w);
            return p;
        },
        .dialog_button_box => |w| {
            const p = panel(env, parent, node);
            p.layout = .horizontal;
            p.spacing = 8;
            addKid(p, .{ .handle = stretch(env, p.view) });
            // The usual order here: the default button comes last.
            for ([_][]const u8{ "Apply", "Cancel", "OK" }, [_]bool{ w.apply, w.cancel, w.ok }, 0..) |title, wanted, i| {
                if (wanted) addKid(p, .{ .handle = partButton(p, p.view, title, @intCast(i)) });
            }
            return p;
        },
        .menu_bar => |w| {
            const p = panel(env, parent, node);
            p.layout = .horizontal;
            for (w.menus) |menu| {
                const title = addChild(p, .{ .menu = menu }).view;
                send(void, title, "setBezelStyle:", .{@as(u64, bezel_recessed)});
                send(void, title, "setShowsBorderOnlyWhileMouseInside:", .{true});
            }
            return p;
        },
        .tool_bar => |w| {
            const p = panel(env, parent, node);
            p.layout = .horizontal;
            p.spacing = 4;
            for (w.children) |child| _ = addChild(p, child);
            p.inner = partButton(p, p.view, "»", 0);
            addKid(p, .{ .handle = p.inner.? });
            showToolBar(p, w);
            return p;
        },
        .status_bar => |w| {
            const p = control(env, parent, node, labelView(env, w.currentText()));
            send(void, p.view, "setFont:", .{send(Id, o.class("NSFont"), "systemFontOfSize:", .{11.0})});
            if (env.palette == null) send(void, p.view, "setTextColor:", .{quietColor()});
            return p;
        },
        .popup => |w| {
            const p = panel(env, parent, node);
            const popover = send(Id, send(Id, o.class("NSPopover"), "alloc", .{}), "init", .{}).?;
            const closes_outside = 1;
            send(void, popover, "setBehavior:", .{@as(i64, closes_outside)});
            send(void, popover, "setDelegate:", .{env.target});
            const holder = newPeer(env, flippedView(env), null);
            holder.layout = .vertical;
            holder.padding = 14;
            if (w.child) |child| _ = addChild(holder, child);
            const controller = o.make("NSViewController");
            send(void, controller, "setView:", .{holder.view});
            send(void, popover, "setContentViewController:", .{controller});
            p.inner = popover;
            adopt(p, popover);
            return p;
        },
        .list => |w| {
            const table = plainTable(env, 220);
            send(void, table, "setAllowsMultipleSelection:", .{w.mode == .multiple});
            if (w.check_rows or w.radio_rows or w.switch_rows) {
                const column = send(Id, send(Id, table, "tableColumns", .{}), "lastObject", .{});
                send(void, column, "setEditable:", .{true});
                send(void, column, "setDataCell:", .{checkCell(if (w.radio_rows) button_radio else button_check)});
            }
            return scrolling(env, parent, node, table, 240, 120);
        },
        .table => {
            const table = tableView(env, "NSTableView");
            // zigui selects cells and `willDisplay` shows them, but AppKit
            // only edits in a selected row. So rows are, without the look.
            setTableStyle(table, table_full_width);
            send(void, table, "setUsesAlternatingRowBackgroundColors:", .{true});
            const highlight_none = -1;
            if (o.responds(table, "setSelectionHighlightStyle:")) send(void, table, "setSelectionHighlightStyle:", .{highlight_none});
            return scrolling(env, parent, node, table, 240, 120);
        },
        .undo_view => return scrolling(env, parent, node, plainTable(env, 170), 180, 100),
        .tree => {
            const view = tableView(env, "NSOutlineView");
            send(void, view, "setHeaderView:", .{null});
            setTableStyle(view, table_inset);
            const column = addColumn(view, 0, "", 210);
            send(void, view, "setOutlineTableColumn:", .{column});
            const p = scrolling(env, parent, node, view, 220, 140);
            p.items = send(Id, send(Id, o.class("NSMutableDictionary"), "alloc", .{}), "init", .{});
            return p;
        },
        .column_view => {
            const p = panel(env, parent, node);
            p.layout = .horizontal;
            p.spacing = 4;
            p.grow_x = true;
            return p;
        },
        .main_window => |w| {
            const p = panel(env, parent, node);
            p.layout = .vertical;
            p.spacing = 6;
            if (w.menu) |bar| _ = addChild(p, .{ .menu_bar = bar });
            if (w.toolbar) |bar| _ = addChild(p, .{ .tool_bar = bar });
            const middle = panel(env, p.view, null);
            middle.layout = .horizontal;
            middle.spacing = p.spacing;
            middle.fill = true;
            addKid(p, .{ .handle = middle.view });
            p.inner = middle.view;
            if (w.status) |bar| _ = addChild(p, .{ .status_bar = bar });
            showDocks(p, w);
            return p;
        },
    }
}

fn choice(env: *Env, parent: Obj, node: Widget, items: []const [:0]const u8, selected: usize) *Peer {
    const p = control(env, parent, node, o.make("NSPopUpButton"));
    // Not addItemWithTitle:, which drops an earlier entry of the same name.
    const menu = send(Id, p.view, "menu", .{});
    var width: i32 = 80;
    for (items) |item| {
        _ = send(Id, menu, "addItemWithTitle:action:keyEquivalent:", .{ o.string(item), null, o.string("") });
        width = @max(width, measureText(env.font, item).cx + 44);
    }
    if (selected < items.len) send(void, p.view, "selectItemAtIndex:", .{@as(i64, @intCast(selected))});
    p.natural = .{ .cx = width, .cy = 26 };
    return p;
}

/// The system's color for text of less weight.
fn quietColor() Id {
    const newer = o.responds(o.class("NSColor"), "secondaryLabelColor");
    return send(Id, o.class("NSColor"), if (newer) "secondaryLabelColor" else "disabledControlTextColor", .{});
}

/// A bold title over a quieter description.
fn linkTitle(env: *Env, title: []const u8, description: []const u8) Obj {
    const made = send(Id, send(Id, o.class("NSMutableAttributedString"), "alloc", .{}), "init", .{}).?;
    _ = send(Id, made, "autorelease", .{});
    const strong = attributes(env.bold, send(Id, o.class("NSColor"), "controlTextColor", .{}));
    for ([_][]const u8{ title, "\n", description }, [_]Id{ strong, strong, attributes(env.font, quietColor()) }) |text, look| {
        if (description.len == 0 and text.ptr != title.ptr) break;
        const piece = send(Id, send(Id, o.class("NSAttributedString"), "alloc", .{}), "initWithString:attributes:", .{ o.string(text), look });
        defer o.release(piece);
        send(void, made, "appendAttributedString:", .{piece});
    }
    return made;
}

/// Puts a picture ahead of the title a button cell has, and keeps its look.
fn iconTitle(cell: Obj, image: Obj) void {
    const attachment = o.make("NSTextAttachment");
    // New in macOS 10.11.
    if (!o.responds(attachment, "setBounds:")) return;
    send(void, attachment, "setImage:", .{image});
    const below_baseline = -3;
    send(void, attachment, "setBounds:", .{o.Rect{ .y = below_baseline, .w = 16, .h = 16 }});
    const title = send(Id, send(Id, cell, "attributedTitle", .{}), "mutableCopy", .{}) orelse return;
    defer o.release(title);
    send(void, title, "replaceCharactersInRange:withString:", .{ o.Range{ .at = 0, .len = 0 }, o.string(" ") });
    send(void, title, "insertAttributedString:atIndex:", .{ send(Id, o.class("NSAttributedString"), "attributedStringWithAttachment:", .{attachment}), @as(u64, 0) });
    send(void, cell, "setAttributedTitle:", .{title});
}

fn checkCell(button_type: u64) Obj {
    const cell = o.make("NSButtonCell");
    send(void, cell, "setButtonType:", .{button_type});
    send(void, cell, "setTitle:", .{o.string("")});
    return cell;
}

// --- Layout ---------------------------------------------------------------

pub fn show(view: Obj, visible: bool) void {
    send(void, view, "setHidden:", .{!visible});
}

/// Whether the view itself is meant to show, whatever its parents do.
pub fn shown(view: Obj) bool {
    return !send(bool, view, "isHidden", .{});
}

pub fn place(view: Obj, x: i32, y: i32, width: i32, height: i32) void {
    const w = @max(0, width);
    const h = @max(0, height);
    send(void, view, "setFrame:", .{o.Rect{ .x = @floatFromInt(x), .y = @floatFromInt(y), .w = @floatFromInt(w), .h = @floatFromInt(h) }});
    if (ownPeer(view)) |p| {
        arrange(p, w, h);
        if (p.layout != .none or p.canvas) p.repaint();
    }
}

fn measureControl(p: *Peer, width: i32) layouts.Size {
    if (p.natural.cx != 0 or p.natural.cy != 0) return p.natural;
    const node = p.node orelse return .{};
    if (node == .label and node.label.wrap and width > 0) {
        const room: o.Rect = .{ .w = @floatFromInt(width), .h = 1e6 };
        const size = send(o.Size, send(Id, p.view, "cell", .{}), "cellSizeForBounds:", .{room});
        return .{ .cx = up(size.w), .cy = up(size.h) };
    }
    if (p.canvas or p.view == p.control() and !o.isKind(p.view, "NSControl")) return .{};
    return measurePart(p.env, p.view);
}

/// A button, caption or field without a peer of its own.
fn measurePart(_: *Env, view: Obj) layouts.Size {
    if (o.isKind(view, "NSScrollView")) return .{ .cx = 120, .cy = 100 };
    if (o.isKind(view, "NSTextField") and send(bool, view, "isEditable", .{})) return .{ .cx = 90, .cy = field_height };
    if (!o.isKind(view, "NSControl")) return .{};
    // A switch and a stepper have no cell to ask on current systems, but both
    // know their size without one.
    const before = send(o.Rect, view, "frame", .{});
    send(void, view, "sizeToFit", .{});
    const after = send(o.Rect, view, "frame", .{});
    send(void, view, "setFrame:", .{before});
    var size: layouts.Size = .{ .cx = up(after.w), .cy = up(after.h) };
    if (o.isKind(view, "NSSwitch")) size = .{ .cx = @max(size.cx, 38), .cy = @max(size.cy, 22) };
    if (o.isKind(view, "NSStepper")) size = .{ .cx = @max(size.cx, 16), .cy = @max(size.cy, 22) };
    if (o.isKind(view, "NSDatePicker")) size = .{ .cx = @max(size.cx, 90), .cy = @max(size.cy, field_height) };
    if (o.isKind(view, "NSSegmentedControl")) {
        var wide: f64 = 4;
        const count = send(i64, view, "segmentCount", .{});
        for (0..@intCast(count)) |i| wide += send(f64, view, "widthForSegment:", .{@as(i64, @intCast(i))}) + 1;
        size = .{ .cx = @max(size.cx, up(wide)), .cy = @max(size.cy, 24) };
    }
    return size;
}

/// Lays out everything in the window `view` belongs to.
pub fn relayout(view: Obj) void {
    var root = view;
    while (send(Id, root, "superview", .{})) |above| {
        if (!o.isKind(above, view_class) and !o.isKind(above, "NSClipView") and !o.isKind(above, "NSScrollView")) break;
        root = above;
    }
    layoutRoot(root);
}

/// `root` is the content view of a window, which has no peer, or a popup's.
pub fn layoutRoot(root: Obj) void {
    const bounds = send(o.Rect, root, "bounds", .{});
    if (ownPeer(root)) |p| return arrange(p, whole(bounds.w), whole(bounds.h));
    const views = send(Id, root, "subviews", .{});
    const count = send(u64, views, "count", .{});
    for (0..count) |i| {
        const view = send(Id, views, "objectAtIndex:", .{@as(u64, i)}).?;
        const p = ownPeer(view) orelse continue;
        const margin = window_margin + @as(i32, if (p.node) |node| marginOf(node) else 0);
        place(view, margin, margin, whole(bounds.w) - 2 * margin, whole(bounds.h) - 2 * margin);
    }
    send(void, root, "setNeedsDisplay:", .{true});
}

/// Padding between the window edge and its content.
pub const window_margin = 16;

fn arrangeScroll(p: *Peer) void {
    const w = p.node.?.scroll_area;
    if (p.kids.items.len == 0) return;
    const holder = p.inner.?;
    const kid = p.kids.items[0];
    const room = send(o.Size, p.view, "contentSize", .{});
    const want = measure(p.env, kid.handle, whole(room.w));
    const width = @max(whole(room.w), want.cx);
    const height = @max(whole(room.h), want.cy);
    send(void, holder, "setFrame:", .{o.Rect{ .w = @floatFromInt(width), .h = @floatFromInt(height) }});
    place(kid.handle, 0, 0, width, height);
    send(void, holder, "scrollPoint:", .{o.Point{ .x = @floatFromInt(w.offset_x), .y = @floatFromInt(w.offset_y) }});
}

// --- Pushes ---------------------------------------------------------------

pub fn push(node: Widget) void {
    const view = widget.nativeOf(node) orelse return;
    const p = ownPeer(view) orelse return;
    pushPeer(p, node);
}

fn pushPeer(p: *Peer, node: Widget) void {
    const was = p.busy;
    p.busy = true;
    defer p.busy = was;
    switch (node) {
        .spin_box, .double_spin_box => showSpin(p),
        .progress_bar => |w| showProgress(p, w),
        .busy_indicator => |w| spin(p.view, w.running),
        .scroll_bar => |w| showScrollBar(p, w),
        .toggle_switch => |w| setState(p.inner.?, w.checked),
        .search_field => |w| setText(p.view, w.value),
        .key_sequence => |w| setText(p.view, w.sequence),
        .font_combo => |w| send(void, p.view, "selectItemAtIndex:", .{@as(i64, @intCast(w.selected))}),
        .calendar => |w| setMoment(p.view, .{ .year = w.year, .month = w.month, .day = w.day }),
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
        .tab_bar => |w| send(void, p.view, "setSelectedSegment:", .{@as(i64, @intCast(w.current))}),
        .tool_box => |w| showToolBox(p, w),
        .splitter, .scroll_area => {
            const size = p.extent();
            arrange(p, size.cx, size.cy);
            p.repaint();
        },
        .drawer => |w| {
            show(p.view, w.open_flag);
            relayout(p.view);
        },
        .popup => |w| showPopup(p, w),
        .wizard => |w| showWizard(p, w),
        .status_bar => |w| setText(p.view, w.currentText()),
        .tool_bar => |w| {
            showToolBar(p, w);
            relayout(p.view);
        },
        .rubber_band => |w| {
            showBand(p, w);
            relayout(p.view);
        },
        .focus_frame => |w| {
            // The frame is painted by the panel around its target.
            const before = p.env.framed;
            p.env.framed = if (w.target) |target| widget.nativeOf(target) else null;
            for ([_]Id{ before, p.env.framed }) |view| {
                if (peerOf(p.env, view)) |old| if (send(Id, old.view, "superview", .{})) |around| send(void, around, "setNeedsDisplay:", .{true});
            }
        },
        .mdi_area => |w| showMdi(p, w),
        .main_window => |w| {
            showDocks(p, w);
            relayout(p.view);
        },
        .text_edit => |w| showRichText(p, w),
        .list => |w| showList(p, w),
        .table => |w| showTable(p, w),
        .undo_view => |w| showUndo(p, w),
        .tree => |w| showTree(p, w),
        // Rebuilding inside a notification would free the list that sends it.
        .column_view => if (was) {
            send(void, p.env.target, "performSelector:withObject:afterDelay:", .{ o.sel("rebuild:"), p.view, 0.0 });
        } else rebuild(p),
        else => if (p.canvas) p.repaint(),
    }
}

pub fn rebuild(p: *Peer) void {
    const was = p.busy;
    p.busy = true;
    defer p.busy = was;
    if (p.node) |node| if (node == .column_view) showColumns(p, node.column_view);
}

pub fn setLabelText(w: *widget.Label, text: [:0]const u8) void {
    const p = peerFor(w) orelse return;
    if (o.isKind(p.view, "NSTextField")) setText(p.view, text);
    relayout(p.view);
}

pub fn setInputText(w: *widget.TextInput, text: [:0]const u8) void {
    if (peerFor(w)) |p| setText(p.view, text);
}

pub fn setTextAreaText(w: *widget.TextArea, text: [:0]const u8) void {
    const p = peerFor(w) orelse return;
    const was = p.busy;
    p.busy = true;
    defer p.busy = was;
    setText(p.inner.?, text);
}

pub fn setCheckboxChecked(w: *widget.Checkbox, checked: bool) void {
    setState(w.native.?, checked);
}

pub fn setRadioSelected(w: *widget.RadioGroup, index: usize) void {
    for (w.option_natives, 0..) |option, i| if (option) |radio| setState(radio, i == index);
}

pub fn setDropdownSelected(w: *widget.Dropdown, index: usize) void {
    const p = peerFor(w) orelse return;
    const was = p.busy;
    p.busy = true;
    defer p.busy = was;
    send(void, p.view, "selectItemAtIndex:", .{@as(i64, @intCast(index))});
    if (w.editable and index < w.items.len) setText(p.view, w.items[index]);
}

pub fn setSliderValue(w: *widget.Slider, value: f64) void {
    send(void, w.native, "setDoubleValue:", .{value});
}

pub fn setSensitive(handle: *anyopaque, enabled: bool) void {
    if (ownPeer(handle)) |p| enable(p, enabled);
}

pub fn setValid(handle: *anyopaque, valid: bool) void {
    const p = ownPeer(handle) orelse return;
    const inside = p.control();
    const red = 0x2020C8;
    if (o.responds(inside, "setTextColor:")) send(void, inside, "setTextColor:", .{nsColor(if (valid) p.env.textColor() else red)});
}

pub fn grabFocus(handle: *anyopaque) void {
    const p = ownPeer(handle) orelse return;
    const window = send(Id, p.view, "window", .{}) orelse return;
    // Text fields give the focus on to an editor, and would start over.
    if (p.env.focused == p.view) return;
    _ = send(bool, window, "makeFirstResponder:", .{p.control()});
}

/// The palette is new: labels keep the color they were given.
pub fn recolor(env: *Env) void {
    var it = env.peers.iterator();
    while (it.next()) |entry| {
        const view: Obj = @ptrFromInt(entry.key_ptr.*);
        if (!o.isKind(view, "NSTextField") or send(bool, view, "isEditable", .{})) continue;
        send(void, view, "setTextColor:", .{nsColor(env.textColor())});
    }
}

const Moment = struct { year: i64 = 2000, month: i64 = 1, day: i64 = 1, hour: i64 = 0, minute: i64 = 0, second: i64 = 0 };
const moment_units = 0x4 | 0x8 | 0x10 | 0x20 | 0x40 | 0x80;

fn setMoment(picker: Id, moment: Moment) void {
    const view = picker orelse return;
    const parts = o.make("NSDateComponents");
    inline for (.{ "setYear:", "setMonth:", "setDay:", "setHour:", "setMinute:", "setSecond:" }, .{ "year", "month", "day", "hour", "minute", "second" }) |setter, name| {
        send(void, parts, setter, .{@field(moment, name)});
    }
    const calendar = send(Id, o.class("NSCalendar"), "currentCalendar", .{});
    if (send(Id, calendar, "dateFromComponents:", .{parts})) |date| send(void, view, "setDateValue:", .{date});
}

fn getMoment(picker: Id) Moment {
    const calendar = send(Id, o.class("NSCalendar"), "currentCalendar", .{});
    const parts = send(Id, calendar, "components:fromDate:", .{ @as(u64, moment_units), send(Id, picker, "dateValue", .{}) });
    var moment: Moment = .{};
    inline for (.{ "year", "month", "day", "hour", "minute", "second" }) |name| @field(moment, name) = send(i64, parts, name, .{});
    return moment;
}

pub fn setDate(w: *widget.DatePicker, year: u16, month: u8, day: u8) void {
    setMoment(w.part_natives[0], .{ .year = year, .month = month, .day = day });
}

pub fn setTime(w: *widget.TimePicker, hour: u8, minute: u8, second: u8) void {
    setMoment(w.part_natives[0], .{ .hour = hour, .minute = minute, .second = second });
}

pub fn setDateTime(w: *widget.DateTimePicker, year: u16, month: u8, day: u8, hour: u8, minute: u8, second: u8) void {
    setMoment(w.part_natives[0], .{ .year = year, .month = month, .day = day, .hour = hour, .minute = minute, .second = second });
}

pub fn appendBoxChild(w: *widget.Box, child: Widget) void {
    const p = peerFor(w) orelse return;
    _ = addChild(p, child);
    relayout(p.view);
}

pub fn removeBoxChild(w: *widget.Box, child: Widget) void {
    const p = peerFor(w) orelse return;
    dropChild(p, child);
    relayout(p.view);
}

fn dropChild(p: *Peer, child: Widget) void {
    const view: Obj = widget.nativeOf(child) orelse return;
    for (p.kids.items, 0..) |kid, i| if (kid.handle == view) {
        _ = p.kids.orderedRemove(i);
        break;
    };
    destroy(p.env, view);
}

fn addFormRow(p: *Peer, row: widget.Form.Row, index: usize) void {
    if (!row.span) {
        const caption = labelView(p.env, "");
        send(void, caption, "setStringValue:", .{plain(p.env, row.label)});
        addKid(p, .{ .handle = part(p, p.view, caption), .row = @intCast(index) });
    }
    _ = addChild(p, row.field);
    const kid = &p.kids.items[p.kids.items.len - 1];
    kid.row = @intCast(index);
    if (row.span) kid.column_span = 2 else kid.column = 1;
}

pub fn appendFormRow(w: *widget.Form, row: widget.Form.Row) void {
    const p = peerFor(w) orelse return;
    addFormRow(p, row, w.rows.len - 1);
    relayout(p.view);
}

pub fn removeFormRow(w: *widget.Form, index: usize) void {
    const p = peerFor(w) orelse return;
    var i: usize = 0;
    while (i < p.kids.items.len) {
        const kid = &p.kids.items[i];
        if (kid.row == index) {
            const view = kid.handle;
            _ = p.kids.orderedRemove(i);
            destroy(p.env, view);
            continue;
        }
        if (kid.row > index) kid.row -= 1;
        i += 1;
    }
    relayout(p.view);
}

fn showSpin(p: *Peer) void {
    var buf: [400]u8 = undefined;
    const text = switch (p.node.?) {
        .spin_box => |w| std.fmt.bufPrint(&buf, "{d}", .{w.value}),
        .double_spin_box => |w| std.fmt.float.render(&buf, w.value, .{ .mode = .decimal, .precision = w.decimals }),
        else => unreachable,
    } catch return;
    setText(p.inner.?, text);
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
    const text = getText(p.inner.?);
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
    send(void, p.view, "setMinValue:", .{w.min});
    send(void, p.view, "setMaxValue:", .{w.max});
    send(void, p.view, "setIndeterminate:", .{w.indeterminate});
    spin(p.view, w.indeterminate);
    if (!w.indeterminate) send(void, p.view, "setDoubleValue:", .{w.value});
}

fn spin(view: Obj, on: bool) void {
    send(void, view, if (on) "startAnimation:" else "stopAnimation:", .{null});
}

fn showScrollBar(p: *Peer, w: *extra.ScrollBar) void {
    const length = w.max - w.min;
    const shown_part = if (length + w.page > 0) std.math.clamp(w.page / (length + w.page), 0.05, 1) else 1;
    if (o.responds(p.view, "setKnobProportion:")) {
        send(void, p.view, "setKnobProportion:", .{shown_part});
        send(void, p.view, "setDoubleValue:", .{if (length > 0) (w.value - w.min) / length else 0});
    } else send(void, p.view, "setFloatValue:knobProportion:", .{ @as(f32, @floatCast(if (length > 0) (w.value - w.min) / length else 0)), shown_part });
}

fn syncGroup(p: *Peer, w: *extra.GroupBox) void {
    if (!w.checkable) return;
    if (p.inner) |check| setState(check, w.checked);
    for (p.kids.items) |kid| if (ownPeer(kid.handle)) |child| enable(child, w.checked);
}

fn showPage(p: *Peer, current: usize) void {
    for (p.kids.items, 0..) |kid, i| show(kid.handle, i == current);
    relayout(p.view);
}

fn showToolBox(p: *Peer, w: *extra.ToolBox) void {
    for (w.pages, 0..) |child, i| {
        if (widget.nativeOf(child)) |view| show(view, i == w.current);
        addSymbol(p.kids.items[2 * i].handle, if (i == w.current) "chevron.down" else "chevron.right");
    }
    relayout(p.view);
}

fn showWizard(p: *Peer, w: *extra.Wizard) void {
    for (w.pages, 0..) |child, i| if (widget.nativeOf(child)) |view| show(view, i == w.current);
    const row = ownPeer(p.kids.items[p.kids.items.len - 1].handle).?;
    const last = w.current + 1 >= w.pages.len;
    const buttons = row.kids.items[1..4];
    send(void, buttons[0].handle, "setEnabled:", .{w.current > 0 and !w.finished});
    show(buttons[1].handle, !last);
    show(buttons[2].handle, last);
    send(void, buttons[2].handle, "setEnabled:", .{!w.finished});
    relayout(p.view);
}

fn showToolBar(p: *Peer, w: *extra.ToolBar) void {
    for (w.children, 0..) |child, i| if (widget.nativeOf(child)) |view| show(view, i < w.visible_count);
    show(p.inner.?, w.visible_count < w.children.len);
}

fn showBand(p: *Peer, w: *extra.RubberBand) void {
    const r = w.geometry;
    p.natural = .{
        .cx = @max(0, r.origin.x) + @as(i32, @intCast(r.size.width)),
        .cy = @max(0, r.origin.y) + @as(i32, @intCast(r.size.height)),
    };
    show(p.view, w.visible);
    p.repaint();
}

fn showPopup(p: *Peer, w: *extra.Popup) void {
    const popover = p.inner.?;
    if (!w.open_flag) return send(void, popover, "close", .{});
    const holder = send(Id, send(Id, popover, "contentViewController", .{}), "view", .{}).?;
    const size = measure(p.env, holder, 0);
    const room: o.Size = .{ .w = @floatFromInt(size.cx), .h = @floatFromInt(size.cy) };
    send(void, popover, "setContentSize:", .{room});
    send(void, holder, "setFrameSize:", .{room});
    arrange(ownPeer(holder).?, size.cx, size.cy);
    var anchor = send(o.Rect, p.view, "bounds", .{});
    anchor.w = @max(1, anchor.w);
    anchor.h = @max(1, anchor.h);
    const below = 1;
    send(void, popover, "showRelativeToRect:ofView:preferredEdge:", .{ anchor, p.view, @as(u64, below) });
}

fn showMdi(p: *Peer, w: *extra.MdiArea) void {
    for (w.windows, 0..) |*sub, i| {
        if (i >= p.kids.items.len) {
            const frame = panel(p.env, p.view, null);
            frame.layout = .vertical;
            frame.padding = 10;
            frame.border = true;
            frame.caption = sub.title;
            frame.top = measureText(p.env.bold, "X").cy + 8;
            _ = addChild(frame, sub.child);
            addKid(p, .{ .handle = frame.view });
        }
        const view = p.kids.items[i].handle;
        const size = measure(p.env, view, 0);
        place(view, sub.x, sub.y, @max(size.cx, 100), size.cy);
    }
}

/// Docks sit around the central widget; tabbed ones share a tab control.
fn showDocks(p: *Peer, w: *extra.MainWindow) void {
    const env = p.env;
    const middle = ownPeer(p.inner.?).?;
    // The central widget outlives a rebuild, so park it on the main window.
    const central: Obj = widget.nativeOf(w.central) orelse realize(env, middle.view, w.central).view;
    send(void, central, "removeFromSuperview", .{});
    for (middle.kids.items) |kid| if (kid.handle != central) destroy(env, kid.handle);
    middle.kids.clearRetainingCapacity();

    const column = panel(env, middle.view, null);
    column.layout = .vertical;
    column.spacing = p.spacing;
    column.grow_x = true;
    addDocks(p, w, middle, .left);
    addKid(middle, .{ .handle = column.view });
    addDocks(p, w, middle, .right);
    addDocks(p, w, column, .top);
    send(void, column.view, "addSubview:", .{central});
    addKid(column, .{ .handle = central, .margin = marginOf(w.central) });
    if (ownPeer(central)) |k| k.fill = true;
    addDocks(p, w, column, .bottom);
}

fn addDocks(p: *Peer, w: *extra.MainWindow, area: *Peer, side: kind.DockSide) void {
    for (w.docks) |slot| {
        if (slot.tabbed_with != null or slot.dock.side != side) continue;
        var titles: std.ArrayList([]const u8) = .empty;
        defer titles.deinit(p.env.gpa);
        for (w.docks) |other| if (other.dock == slot.dock or other.tabbed_with == slot.dock) {
            titles.append(p.env.gpa, other.dock.title) catch return;
        };
        if (titles.items.len == 1) {
            _ = addChild(area, .{ .dock = slot.dock });
            continue;
        }
        const book = panel(p.env, area.view, null);
        book.layout = .vertical;
        book.spacing = 4;
        addKid(area, .{ .handle = book.view });
        // The tabs belong to the main window's peer, which hears them.
        addKid(book, .{ .handle = part(p, book.view, tabsView(titles.items, w.dock_tab)) });
        var index: usize = 0;
        for (w.docks) |other| {
            if (other.dock != slot.dock and other.tabbed_with != slot.dock) continue;
            const child = addChild(book, .{ .dock = other.dock });
            child.fill = true;
            show(child.view, index == w.dock_tab);
            index += 1;
        }
    }
}

fn showDockTab(p: *Peer, tabs: Obj) void {
    const w = p.node.?.main_window;
    w.dock_tab = @intCast(@max(0, send(i64, tabs, "selectedSegment", .{})));
    const book = ownPeer(send(Id, tabs, "superview", .{}).?) orelse return;
    for (book.kids.items[1..], 0..) |kid, i| show(kid.handle, i == w.dock_tab);
    relayout(p.view);
}

// --- Item views -----------------------------------------------------------

fn changed(p: *Peer, hash: u64) bool {
    if (p.shape == hash | 1) return false;
    p.shape = hash | 1;
    return true;
}

fn hashText(hasher: *std.hash.Wyhash, text: []const u8) void {
    hasher.update(std.mem.asBytes(&text.len));
    hasher.update(text);
}

fn selectRow(table: Obj, row: ?usize) void {
    const chosen = row orelse return send(void, table, "deselectAll:", .{null});
    const index_set = send(Id, o.class("NSIndexSet"), "indexSetWithIndex:", .{@as(u64, chosen)});
    send(void, table, "selectRowIndexes:byExtendingSelection:", .{ index_set, false });
}

fn showList(p: *Peer, w: *extra.List) void {
    const table = p.inner.?;
    if (w.model.icons.len > 0 and !hasChecks(w)) {
        const column = send(Id, send(Id, table, "tableColumns", .{}), "lastObject", .{});
        // The one stock cell with a picture beside its text.
        if (!o.isKind(send(Id, column, "dataCell", .{}), "NSBrowserCell")) send(void, column, "setDataCell:", .{o.make("NSBrowserCell")});
    }
    send(void, table, "reloadData", .{});
    if (w.mode == .none) return;
    const rows = send(Id, o.class("NSMutableIndexSet"), "indexSet", .{});
    for (0..w.model.rowCount()) |i| if (w.isSelected(i)) send(void, rows, "addIndex:", .{@as(u64, i)});
    if (send(u64, rows, "count", .{}) == 0) return selectRow(table, null);
    send(void, table, "selectRowIndexes:byExtendingSelection:", .{ rows, false });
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

fn heads(w: *const extra.Table) usize {
    return @intFromBool(w.row_headers.len > 0);
}

fn showTable(p: *Peer, w: *extra.Table) void {
    const table = p.inner.?;
    var hasher: std.hash.Wyhash = .init(0);
    hasher.update(std.mem.asBytes(&[_]usize{ w.columns, heads(w), w.sort_column orelse std.math.maxInt(usize), @intFromBool(w.sort_ascending) }));
    for (w.column_headers) |title| hashText(&hasher, title);
    if (changed(p, hasher.final())) {
        while (send(Id, send(Id, table, "tableColumns", .{}), "lastObject", .{})) |column| send(void, table, "removeTableColumn:", .{column});
        for (0..w.columns + heads(w)) |i| {
            var buf: [256]u8 = undefined;
            const title = if (i < heads(w)) "" else blk: {
                const column = i - heads(w);
                const arrow = if (w.sort_column != column) "" else if (w.sort_ascending) " ▲" else " ▼";
                break :blk std.fmt.bufPrint(&buf, "{s}{s}", .{ w.columnTitle(column), arrow }) catch "";
            };
            const made = addColumn(table, i, title, 100);
            send(void, made, "setEditable:", .{i >= heads(w)});
        }
    }
    send(void, table, "reloadData", .{});
}

fn showUndo(p: *Peer, w: *extra.UndoView) void {
    send(void, p.inner, "reloadData", .{});
    selectRow(p.inner.?, w.stack.index);
}

fn showColumns(p: *Peer, w: *extra.ColumnView) void {
    var hasher: std.hash.Wyhash = .init(0);
    hasher.update(std.mem.sliceAsBytes(w.tree.selected));
    hashNodes(&hasher, w.tree.roots);
    if (!changed(p, hasher.final())) return;
    for (p.kids.items) |kid| destroy(p.env, kid.handle);
    p.kids.clearRetainingCapacity();
    var nodes: []const extra.Tree.Node = w.tree.roots;
    var level: usize = 0;
    while (nodes.len > 0) : (level += 1) {
        const table = plainTable(p.env, 110);
        const scroll = o.make("NSScrollView");
        roundOff(scroll);
        send(void, scroll, "setHasVerticalScroller:", .{true});
        send(void, scroll, "setDocumentView:", .{table});
        // Known before the table first asks for its rows.
        send(void, table, "setTag:", .{@as(i64, @intCast(level))});
        adopt(p, table);
        addKid(p, .{ .handle = part(p, p.view, scroll) });
        send(void, table, "reloadData", .{});
        const chosen: ?usize = if (level < w.tree.selected.len) w.tree.selected[level] else null;
        if (chosen) |i| selectRow(table, i);
        nodes = if (chosen) |i| nodes[i].children else &.{};
    }
    relayout(p.view);
}

/// The nodes a column of a `ColumnView` lists.
fn columnNodes(w: *extra.ColumnView, level: usize) []const extra.Tree.Node {
    if (level == 0) return w.tree.roots;
    if (level > w.tree.selected.len) return &.{};
    const node = w.tree.nodeAt(w.tree.selected[0..level]) orelse return &.{};
    return node.children;
}

fn hashNodes(hasher: *std.hash.Wyhash, nodes: []const extra.Tree.Node) void {
    for (nodes) |node| {
        hashText(hasher, node.text);
        hasher.update(&.{@intFromBool(node.checkable)});
        hashNodes(hasher, node.children);
        hasher.update("^");
    }
}

/// The outline's name for a node: its path, as "0.2.1".
fn itemOf(p: *Peer, path: []const usize) Id {
    var buf: [extra.Tree.max_depth * 8]u8 = undefined;
    var length: usize = 0;
    for (path, 0..) |index, i| {
        const written = std.fmt.bufPrint(buf[length..], "{s}{d}", .{ if (i == 0) "" else ".", index }) catch return null;
        length += written.len;
    }
    const key = o.string(buf[0..length]);
    if (send(Id, p.items, "objectForKey:", .{key})) |known| return known;
    send(void, p.items, "setObject:forKey:", .{ key, key });
    return key;
}

fn pathOf(item: Id, buf: *[extra.Tree.max_depth]usize) []const usize {
    if (item == null) return &.{};
    var parts = std.mem.splitScalar(u8, o.slice(item), '.');
    var length: usize = 0;
    while (parts.next()) |digits| : (length += 1) {
        if (length == buf.len) break;
        buf[length] = std.fmt.parseInt(usize, digits, 10) catch break;
    }
    return buf[0..length];
}

fn childrenOf(w: *extra.Tree, path: []const usize) []const extra.Tree.Node {
    if (path.len == 0) return w.roots;
    const node = w.nodeAt(path) orelse return &.{};
    return node.children;
}

fn showTree(p: *Peer, w: *extra.Tree) void {
    const view = p.inner.?;
    var hasher: std.hash.Wyhash = .init(0);
    hashNodes(&hasher, w.roots);
    if (changed(p, hasher.final())) send(void, view, "reloadData", .{});
    var buf: [extra.Tree.max_depth]usize = undefined;
    syncNodes(p, w.roots, &buf, 0);
    const row = if (w.selected.len == 0) -1 else send(i64, view, "rowForItem:", .{itemOf(p, w.selected)});
    selectRow(view, if (row < 0) null else @intCast(row));
    send(void, view, "setNeedsDisplay:", .{true});
}

fn syncNodes(p: *Peer, nodes: []const extra.Tree.Node, path: *[extra.Tree.max_depth]usize, depth: usize) void {
    if (depth == path.len) return;
    for (nodes, 0..) |node, i| {
        if (node.children.len == 0) continue;
        path[depth] = i;
        const item = itemOf(p, path[0 .. depth + 1]);
        const open = send(bool, p.inner, "isItemExpanded:", .{item});
        if (open != node.expanded) send(void, p.inner, if (node.expanded) "expandItem:" else "collapseItem:", .{item});
        if (node.expanded) syncNodes(p, node.children, path, depth + 1);
    }
}

// --- Rich text ------------------------------------------------------------

fn units(text: []const u8) usize {
    return std.unicode.calcUtf16LeLen(text) catch text.len;
}

fn convertedFont(font: Obj, trait: u64) Id {
    const manager = send(Id, o.class("NSFontManager"), "sharedFontManager", .{});
    return send(Id, manager, "convertFont:toHaveTrait:", .{ font, trait });
}
const trait_italic = 1;
const trait_bold = 2;

fn showRichText(p: *Peer, w: *extra.TextEdit) void {
    const view = p.inner.?;
    if (!std.mem.eql(u8, getText(view), w.value)) setText(view, w.value);
    const storage = send(Id, view, "textStorage", .{});
    send(void, storage, "beginEditing", .{});
    defer send(void, storage, "endEditing", .{});
    const everything: o.Range = .{ .at = 0, .len = units(w.value) };
    send(void, storage, "addAttribute:value:range:", .{ NSFontAttributeName, p.env.font, everything });
    // Where the two overlap the text is both.
    const cuts = [_]usize{ w.bold_start, w.bold_end, w.italic_start, w.italic_end };
    var from: usize = 0;
    while (from < w.value.len) {
        var to = w.value.len;
        for (cuts) |edge| if (edge > from) {
            to = @min(to, edge);
        };
        defer from = to;
        const bold = from >= w.bold_start and from < w.bold_end;
        const italic = from >= w.italic_start and from < w.italic_end;
        if (!bold and !italic) continue;
        var font: Id = p.env.font;
        if (bold) font = convertedFont(font.?, trait_bold);
        if (italic) font = convertedFont(font orelse continue, trait_italic);
        const range: o.Range = .{ .at = units(w.value[0..from]), .len = units(w.value[from..to]) };
        send(void, storage, "addAttribute:value:range:", .{ NSFontAttributeName, font orelse continue, range });
    }
}

fn showMarkup(p: *Peer, html: []const u8) void {
    var parsed = markup.parse(p.env.gpa, html) catch return setText(p.inner.?, html);
    defer parsed.deinit();
    setText(p.inner.?, parsed.text);
    const storage = send(Id, p.inner, "textStorage", .{});
    send(void, storage, "beginEditing", .{});
    defer send(void, storage, "endEditing", .{});
    const everything: o.Range = .{ .at = 0, .len = units(parsed.text) };
    send(void, storage, "addAttribute:value:range:", .{ NSFontAttributeName, p.env.font, everything });
    for (parsed.runs) |run| {
        const range: o.Range = .{ .at = run.from, .len = run.to - run.from };
        const one = send(Id, o.class("NSNumber"), "numberWithInt:", .{@as(c_int, 1)});
        const name, const value = switch (run.style) {
            .plain => continue,
            .bold => .{ NSFontAttributeName, @as(Id, p.env.bold) },
            .italic => .{ NSFontAttributeName, convertedFont(p.env.font, trait_italic) },
            .heading => .{ NSFontAttributeName, send(Id, o.class("NSFont"), "boldSystemFontOfSize:", .{@as(f64, @floatFromInt(run.points))}) },
            .underline => .{ NSUnderlineStyleAttributeName, one },
            .strike => .{ NSStrikethroughStyleAttributeName, one },
            .link => .{ NSLinkAttributeName, @as(Id, o.string(run.href)) },
        };
        if (value) |some| send(void, storage, "addAttribute:value:range:", .{ name, some, range });
    }
}

// --- What the user did ----------------------------------------------------

/// The one action of every control.
pub fn act(env: *Env, sender: Obj) void {
    const p = peerOf(env, sender) orelse return;
    const node = p.node orelse return;
    if (p.busy) return;
    switch (node) {
        inline .button, .tool_button, .round_button, .command_link => |w| w.click(),
        .tab_button => |w| {
            w.click();
            if (w.bar) |bar| if (bar.native != null) push(.{ .tab_bar = bar });
        },
        .menu => |w| input.openMenu(env, p.view, w, null),
        inline .checkbox, .toggle_switch => |w| w.notifyToggled(stateOf(sender)),
        .group_box => |w| {
            w.notifyToggled(stateOf(sender));
            syncGroup(p, w);
        },
        .radio_group => |w| for (w.option_natives, 0..) |option, i| {
            if (option == @as(?*anyopaque, sender)) w.notifySelected(i);
            if (option) |radio| setState(radio, w.selected == i);
        },
        inline .dropdown, .font_combo => |w| {
            const index = send(i64, sender, "indexOfSelectedItem", .{});
            if (index >= 0) w.notifySelected(@intCast(index));
        },
        .slider => |w| {
            const value = send(f64, sender, "doubleValue", .{});
            const snapped = if (w.step > 0) std.math.clamp(w.min + @round((value - w.min) / w.step) * w.step, w.min, w.max) else value;
            w.notifyValue(snapped);
            send(void, sender, "setDoubleValue:", .{snapped});
        },
        .scroll_bar => |w| onScroll(p, w),
        .spin_box, .double_spin_box => if (sender != p.inner) {
            const way = send(f64, sender, "doubleValue", .{});
            send(void, sender, "setDoubleValue:", .{0.0});
            if (way != 0) stepSpin(p, if (way > 0) 1 else -1);
        } else showSpin(p),
        .date_picker, .time_picker, .date_time_picker, .calendar => onDate(node, sender),
        .tab_bar => |w| w.notifyCurrent(@intCast(@max(0, send(i64, sender, "selectedSegment", .{})))),
        .main_window => showDockTab(p, sender),
        .tool_box => |w| {
            w.open(@intCast(send(i64, sender, "tag", .{})));
            showToolBox(p, w);
        },
        .wizard => |w| switch (send(i64, sender, "tag", .{})) {
            0 => w.back(),
            1 => w.next(),
            else => w.finish(),
        },
        .dialog_button_box => |w| switch (send(i64, sender, "tag", .{})) {
            0 => w.clickApply(),
            1 => w.clickCancel(),
            else => w.clickOk(),
        },
        .tool_bar => |w| offerOverflow(p, w),
        else => {},
    }
}

fn onScroll(p: *Peer, w: *extra.ScrollBar) void {
    const length = w.max - w.min;
    const at = w.value;
    // NSScrollerPart
    const to = switch (send(u64, p.view, "hitPart", .{})) {
        1 => at - w.page,
        3 => at + w.page,
        4 => at - w.page / 10,
        5 => at + w.page / 10,
        else => w.min + length * send(f64, p.view, "doubleValue", .{}),
    };
    w.notifyValue(std.math.clamp(to, w.min, w.max));
    showScrollBar(p, w);
}

fn onDate(node: Widget, picker: Obj) void {
    const t = getMoment(picker);
    const year: u16 = @intCast(std.math.clamp(t.year, 1, 9999));
    switch (node) {
        inline .date_picker, .calendar => |w| w.notifyDate(year, @intCast(t.month), @intCast(t.day)),
        .time_picker => |w| w.notifyTime(@intCast(t.hour), @intCast(t.minute), @intCast(t.second)),
        .date_time_picker => |w| w.notifyDateTime(year, @intCast(t.month), @intCast(t.day), @intCast(t.hour), @intCast(t.minute), @intCast(t.second)),
        else => {},
    }
}

/// The buttons a narrow tool bar has no room for, as a menu.
fn offerOverflow(p: *Peer, w: *extra.ToolBar) void {
    const hidden = w.children[@min(w.visible_count, w.children.len)..];
    const menu = o.make("NSMenu");
    for (hidden, 0..) |child, i| {
        const title = switch (child) {
            inline .button, .tool_button, .round_button => |b| b.label,
            else => continue,
        };
        _ = input.addEntry(p.env, menu, plain(p.env, title), "", @intCast(i));
    }
    const chosen = input.track(p.env, p.inner.?, menu, null) orelse return;
    switch (hidden[chosen]) {
        inline .button, .tool_button, .round_button => |b| b.click(),
        else => {},
    }
}

/// Typing in a field or a text view.
pub fn typed(env: *Env, view: Obj) void {
    const p = peerOf(env, view) orelse return;
    if (p.busy) return;
    switch (p.node orelse return) {
        .text_input => |w| onInputTyped(p, w),
        inline .text_area, .search_field, .text_edit => |w| w.notifyChanged(getText(p.control())),
        .key_sequence => |w| setText(p.view, w.sequence),
        .spin_box, .double_spin_box => typedSpin(p),
        .dropdown => |w| w.typeText(getText(p.view)),
        else => {},
    }
}

/// Completes in place: the added part is selected, so typing on replaces it.
fn onInputTyped(p: *Peer, w: *widget.TextInput) void {
    var text = getText(p.view);
    if (w.max_length > 0) if (cut(text, w.max_length)) |short| {
        setText(p.view, short);
        text = getText(p.view);
    };
    const grew = text.len > w.value.len;
    w.notifyChanged(text);
    if (!grew or w.completions.len == 0) return;
    var found: [1][:0]const u8 = undefined;
    if (w.matchingCompletions(text, &found) == 0 or found[0].len <= text.len) return;
    if (!std.mem.startsWith(u8, found[0], text)) return;
    const start = units(text);
    setText(p.view, found[0]);
    const editor = send(Id, p.view, "currentEditor", .{});
    send(void, editor, "setSelectedRange:", .{o.Range{ .at = start, .len = units(found[0]) - start }});
    w.notifyChanged(found[0]);
}

/// `text` cut to `limit` characters, or null if it is short enough.
fn cut(text: []const u8, limit: usize) ?[]const u8 {
    var view = (std.unicode.Utf8View.init(text) catch return null).iterator();
    for (0..limit) |_| if (view.nextCodepointSlice() == null) return null;
    return if (view.i < text.len) text[0..view.i] else null;
}

pub fn editingEnded(env: *Env, view: Obj) void {
    const p = peerOf(env, view) orelse return;
    switch (p.node orelse return) {
        .spin_box, .double_spin_box => showSpin(p),
        // Reached without a commit when the user pressed Escape.
        .table => |w| if (w.editing != null) w.cancelEdit(),
        else => {},
    }
}

pub fn comboPicked(env: *Env, view: Obj) void {
    const p = peerOf(env, view) orelse return;
    const node = p.node orelse return;
    if (p.busy or node != .dropdown) return;
    const index = send(i64, view, "indexOfSelectedItem", .{});
    if (index >= 0) node.dropdown.notifySelected(@intCast(index));
}

pub fn linkClicked(env: *Env, view: Obj, link: Id) void {
    const p = peerOf(env, view) orelse return;
    const text = if (o.isKind(link, "NSString")) link else send(Id, link, "absoluteString", .{});
    if (p.node) |node| if (node == .text_browser) node.text_browser.activateLink(o.slice(text));
}

pub fn popoverClosed(env: *Env, popover: Obj) void {
    const p = peerOf(env, popover) orelse return;
    if (p.node) |node| if (node == .popup) {
        node.popup.open_flag = false;
    };
}

// --- Table data -----------------------------------------------------------

fn columnIndex(column: Id) usize {
    return @intCast(@max(0, send(c_int, send(Id, column, "identifier", .{}), "intValue", .{})));
}

pub fn rowCount(env: *Env, table: Obj) i64 {
    const p = peerOf(env, table) orelse return 0;
    return @intCast(switch (p.node orelse return 0) {
        .list => |w| w.model.rowCount(),
        .undo_view => |w| w.stack.commands.len + 1,
        .column_view => |w| columnNodes(w, @intCast(send(i64, table, "tag", .{}))).len,
        .table => |w| blk: {
            var count: usize = 0;
            for (0..w.rows) |row| count += @intFromBool(w.rowVisible(row));
            break :blk count;
        },
        else => 0,
    });
}

fn boolean(on: bool) Id {
    return send(Id, o.class("NSNumber"), "numberWithInt:", .{@as(c_int, @intFromBool(on))});
}

fn hasChecks(w: *const extra.List) bool {
    return w.check_rows or w.radio_rows or w.switch_rows;
}

pub fn cellValue(env: *Env, table: Obj, column: Id, row: usize) Id {
    const p = peerOf(env, table) orelse return null;
    switch (p.node orelse return null) {
        .list => |w| {
            if (row >= w.model.rowCount()) return null;
            return if (hasChecks(w)) boolean(row < w.row_checked.len and w.row_checked[row]) else o.string(w.model.rowText(row));
        },
        .undo_view => |w| return o.string(if (row == 0) "<empty>" else if (row <= w.stack.commands.len) w.stack.commands[row - 1] else ""),
        .column_view => |w| {
            const nodes = columnNodes(w, @intCast(send(i64, table, "tag", .{})));
            return if (row < nodes.len) o.string(nodes[row].text) else null;
        },
        .table => |w| {
            const at = tableRow(w, row) orelse return null;
            const index = columnIndex(column);
            return o.string(if (index < heads(w)) w.rowTitle(at) else w.cell(at, index - heads(w)));
        },
        else => return null,
    }
}

pub fn setCellValue(env: *Env, table: Obj, value: Id, column: Id, row: usize) void {
    const p = peerOf(env, table) orelse return;
    switch (p.node orelse return) {
        .list => |w| {
            if (!hasChecks(w)) return;
            w.notifyRowToggled(row, send(bool, value, "boolValue", .{}));
            send(void, table, "reloadData", .{});
        },
        .table => |w| {
            // AppKit posts `controlTextDidEndEditing:` before calling the
            // data source, which may have cleared `w.editing` already.
            const index = columnIndex(column);
            if (index < heads(w)) return;
            const at = if (w.editing) |e| e.row else tableRow(w, row) orelse return;
            const col = if (w.editing) |e| e.column else index - heads(w);
            const text = o.slice(value);
            if (std.mem.eql(u8, text, w.cell(at, col))) return w.cancelEdit();
            if (w.editing == null) w.beginEdit(at, col);
            const arena = w.arena orelse return;
            w.commitEdit(arena.dupeZ(u8, text) catch return);
        },
        else => {},
    }
}

pub fn shouldEdit(env: *Env, table: Obj, column: Id, row: usize) bool {
    const p = peerOf(env, table) orelse return false;
    switch (p.node orelse return false) {
        .list => |w| return hasChecks(w),
        .table => |w| {
            const index = columnIndex(column);
            if (index < heads(w)) return false;
            w.beginEdit(tableRow(w, row) orelse return false, index - heads(w));
            return true;
        },
        else => return false,
    }
}

pub fn willDisplay(env: *Env, table: Obj, cell: Obj, column: Id, row: usize) void {
    const p = peerOf(env, table) orelse return;
    switch (p.node orelse return) {
        .list => |w| if (hasChecks(w)) {
            send(void, cell, "setTitle:", .{o.string(w.model.rowText(row))});
            // The image of a check box is its box, so the icon goes in the title.
            if (loadIcon(w.model.iconPath(row))) |image| iconTitle(cell, image);
        } else if (o.isKind(cell, "NSBrowserCell")) {
            // Not a branch: no arrow at the end.
            send(void, cell, "setLeaf:", .{true});
            send(void, cell, "setImage:", .{loadIcon(w.model.iconPath(row))});
        },
        .table => |w| {
            if (!o.isKind(cell, "NSTextFieldCell")) return;
            const at = tableRow(w, row) orelse return;
            const index = columnIndex(column);
            const chosen = index >= heads(w) and w.isSelected(at, index - heads(w));
            send(void, cell, "setDrawsBackground:", .{chosen});
            if (chosen) send(void, cell, "setBackgroundColor:", .{nsColor(canvases.blend(env.accentColor(), systemColor("controlBackgroundColor"), 35))});
        },
        else => {},
    }
}

pub fn shouldSelect(env: *Env, table: Obj) bool {
    const p = peerOf(env, table) orelse return true;
    return switch (p.node orelse return true) {
        .list => |w| w.mode != .none,
        else => true,
    };
}

pub fn selectionChanged(env: *Env, table: Obj) void {
    const p = peerOf(env, table) orelse return;
    if (p.busy) return;
    const row = send(i64, table, "selectedRow", .{});
    switch (p.node orelse return) {
        .list => |w| if (w.mode == .multiple) {
            for (0..w.model.rowCount()) |i| {
                if (send(bool, table, "isRowSelected:", .{@as(i64, @intCast(i))}) != w.isSelected(i)) w.notifySelected(i);
            }
        } else if (row >= 0) w.notifySelected(@intCast(row)),
        .undo_view => |w| if (row >= 0) w.stack.moveTo(@intCast(row)),
        .column_view => |w| if (row >= 0) {
            // Selecting rebuilds the columns, and `table` is one of them.
            p.busy = true;
            defer p.busy = false;
            w.select(@intCast(send(i64, table, "tag", .{})), @intCast(row)) catch {};
        },
        .tree => |w| {
            if (row < 0) return;
            var buf: [extra.Tree.max_depth]usize = undefined;
            p.busy = true;
            defer p.busy = false;
            w.select(pathOf(send(Id, table, "itemAtRow:", .{row}), &buf));
        },
        else => {},
    }
}

/// A click in a table selects a cell; Shift extends from the first one.
pub fn clickCell(p: *Peer, w: *extra.Table, at: o.Point, extend: bool) void {
    const row = send(i64, p.inner, "rowAtPoint:", .{at});
    const index = send(i64, p.inner, "columnAtPoint:", .{at});
    if (row < 0 or index < heads(w)) return;
    const visible = tableRow(w, @intCast(row)) orelse return;
    const column = @as(usize, @intCast(index)) - heads(w);
    const from: extra.Table.Cell = if (extend and w.selected_cells.len > 0) w.selected_cells[0] else .{ .row = visible, .column = column };
    w.selectRect(from.row, from.column, visible, column) catch {};
}

pub fn headerClicked(env: *Env, table: Obj, column: Id) void {
    const p = peerOf(env, table) orelse return;
    const node = p.node orelse return;
    if (node != .table) return;
    const w = node.table;
    const index = columnIndex(column);
    if (index < heads(w)) return;
    const at = index - heads(w);
    w.sortBy(at, w.sort_column != at or !w.sort_ascending);
}

// --- Outline data ---------------------------------------------------------

fn treeOf(env: *Env, view: Obj) ?struct { p: *Peer, w: *extra.Tree } {
    const p = peerOf(env, view) orelse return null;
    const node = p.node orelse return null;
    return if (node == .tree) .{ .p = p, .w = node.tree } else null;
}

pub fn childCount(env: *Env, view: Obj, item: Id) i64 {
    const at = treeOf(env, view) orelse return 0;
    var buf: [extra.Tree.max_depth]usize = undefined;
    return @intCast(childrenOf(at.w, pathOf(item, &buf)).len);
}

pub fn childItem(env: *Env, view: Obj, index: usize, item: Id) Id {
    const at = treeOf(env, view) orelse return null;
    var buf: [extra.Tree.max_depth]usize = undefined;
    const path = pathOf(item, &buf);
    if (path.len == buf.len) return null;
    buf[path.len] = index;
    return itemOf(at.p, buf[0 .. path.len + 1]);
}

pub fn itemValue(env: *Env, view: Obj, item: Id) Id {
    const at = treeOf(env, view) orelse return null;
    var buf: [extra.Tree.max_depth]usize = undefined;
    const node = at.w.nodeAt(pathOf(item, &buf)) orelse return null;
    return if (node.checkable) boolean(node.checked) else o.string(node.text);
}

pub fn setItemValue(env: *Env, view: Obj, value: Id, item: Id) void {
    const at = treeOf(env, view) orelse return;
    var buf: [extra.Tree.max_depth]usize = undefined;
    at.w.notifyChecked(pathOf(item, &buf), send(bool, value, "boolValue", .{}));
}

/// A checkable node gets a check box in place of the text cell.
pub fn itemCell(env: *Env, view: Obj, column: Id, item: Id) Id {
    const usual = send(Id, column, "dataCell", .{});
    const at = treeOf(env, view) orelse return usual;
    var buf: [extra.Tree.max_depth]usize = undefined;
    const node = at.w.nodeAt(pathOf(item, &buf)) orelse return usual;
    if (!node.checkable) return usual;
    const cell = checkCell(button_check);
    send(void, cell, "setTitle:", .{o.string(node.text)});
    return cell;
}

pub fn itemOpened(env: *Env, view: Obj, item: Id, open: bool) void {
    const at = treeOf(env, view) orelse return;
    if (at.p.busy) return;
    at.p.busy = true;
    defer at.p.busy = false;
    var buf: [extra.Tree.max_depth]usize = undefined;
    const path = pathOf(item, &buf);
    if (open) at.w.expand(path) else at.w.collapse(path);
}

/// The desktop form of a row swipe: its action in a menu.
pub fn offerSwipe(p: *Peer, w: *extra.List, at: o.Point) void {
    const row = send(i64, p.inner, "rowAtPoint:", .{at});
    if (row < 0) return;
    w.swipe(@intCast(row));
    const menu = o.make("NSMenu");
    _ = input.addEntry(p.env, menu, o.string(w.swipe_label), "", 0);
    if (input.track(p.env, p.inner.?, menu, at) != null) w.activateSwipe();
}
