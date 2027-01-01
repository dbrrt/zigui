//! The Objective-C classes behind the backend: a flipped view that paints
//! itself, a window that shows its events to zigui first, and the one target,
//! delegate and data source of every control.

const std = @import("std");
const o = @import("objc");
const draw = @import("draw.zig");
const input = @import("input.zig");
const widgets = @import("widgets.zig");
const canvas = @import("../canvas.zig");
const Window = @import("../../window.zig").Window;
const widget = @import("../../widget.zig");
const extra = @import("../../extra.zig");
const Obj = o.Obj;
const Id = o.Id;
const Sel = o.Sel;
const send = o.send;
const Peer = widgets.Peer;
const Env = widgets.Env;
const shared = canvas.Canvas(Peer);

pub const window_class = "ZigUIWindow";
pub const tray_class = "ZigUITray";

/// What a native window shows: a `Window` or a `Dialog`.
pub const Root = struct {
    env: *Env,
    owner: union(enum) { window: *Window, dialog: *extra.Dialog },
    /// AppKit offers a key to a window more than once.
    last_key: Id = null,
    last_used: bool = false,

    /// A modal dialog blocks every other window.
    fn blocker(root: *const Root) ?Obj {
        for (root.env.app.dialogs.items) |dialog| {
            const native = dialog.native orelse continue;
            if (!dialog.modal) continue;
            if (root.owner == .dialog) return null;
            return native;
        }
        return null;
    }

    fn key(root: *Root, ev: Obj) bool {
        if (root.last_key == @as(Id, ev)) return root.last_used;
        const win = if (root.owner == .window) root.owner.window else null;
        // First: the key may close the window, and `root` with it.
        root.last_key = ev;
        root.last_used = true;
        const window = switch (root.owner) {
            .window => |w| w.native,
            .dialog => |d| d.native,
        };
        const used = input.key(root.env, win, ev);
        if (!used and window != null) root.last_used = false;
        return used;
    }
};

pub fn define() void {
    o.subclass("NSView", widgets.view_class, &.{
        .{ "isFlipped", &View.isFlipped, "c@:" },
        .{ "acceptsFirstResponder", &View.acceptsFirstResponder, "c@:" },
        .{ "drawRect:", &View.drawRect, "v@:{CGRect={CGPoint=dd}{CGSize=dd}}" },
        .{ "mouseDown:", &View.mouseDown, "v@:@" },
        .{ "mouseDragged:", &View.mouseDragged, "v@:@" },
        .{ "mouseUp:", &View.mouseUp, "v@:@" },
        .{ "scrollWheel:", &View.scrollWheel, "v@:@" },
        .{ "keyDown:", &View.keyDown, "v@:@" },
    });
    o.subclass("NSTextField", widgets.label_class, &.{
        .{ "draggingEntered:", &Label.draggingEntered, "Q@:@" },
        .{ "performDragOperation:", &Label.performDragOperation, "c@:@" },
    });
    o.subclass("NSTextFieldCell", widgets.label_cell_class, &.{
        .{ "drawInteriorWithFrame:inView:", &LabelCell.drawInterior, "v@:{CGRect={CGPoint=dd}{CGSize=dd}}@" },
    });
    o.subclass("NSWindow", window_class, &.{
        .{ "sendEvent:", &Win.sendEvent, "v@:@" },
        .{ "performKeyEquivalent:", &Win.performKeyEquivalent, "c@:@" },
        .{ "makeFirstResponder:", &Win.makeFirstResponder, "c@:@" },
    });
    o.subclass("NSObject", widgets.target_class, &.{
        .{ "act:", &Target.act, "v@:@" },
        .{ "pick:", &Target.pick, "v@:@" },
        .{ "tick:", &Target.tick, "v@:@" },
        .{ "rebuild:", &Target.rebuild, "v@:@" },
        .{ "quit:", &Target.quit, "v@:@" },
        .{ "draggingSourceOperationMaskForLocal:", &Target.dragOperations, "Q@:c" },
        .{ "endModal:", &Target.endModal, "v@:@" },
        .{ "windowShouldClose:", &Target.windowShouldClose, "c@:@" },
        .{ "windowWillClose:", &Target.windowWillClose, "v@:@" },
        .{ "windowDidResize:", &Target.windowDidResize, "v@:@" },
        .{ "windowDidBecomeKey:", &Target.windowDidBecomeKey, "v@:@" },
        .{ "windowDidChangeBackingProperties:", &Target.windowDidChangeScale, "v@:@" },
        .{ "applicationShouldTerminate:", &Target.applicationShouldTerminate, "Q@:@" },
        .{ "controlTextDidChange:", &Target.textChanged, "v@:@" },
        .{ "controlTextDidEndEditing:", &Target.textEnded, "v@:@" },
        .{ "textDidChange:", &Target.textChanged, "v@:@" },
        .{ "comboBoxSelectionDidChange:", &Target.comboPicked, "v@:@" },
        .{ "textView:clickedOnLink:atIndex:", &Target.linkClicked, "c@:@@Q" },
        .{ "popoverDidClose:", &Target.popoverClosed, "v@:@" },
        .{ "numberOfRowsInTableView:", &Target.rowCount, "q@:@" },
        .{ "tableView:objectValueForTableColumn:row:", &Target.cellValue, "@@:@@q" },
        .{ "tableView:setObjectValue:forTableColumn:row:", &Target.setCellValue, "v@:@@@q" },
        .{ "tableView:shouldEditTableColumn:row:", &Target.shouldEdit, "c@:@@q" },
        .{ "tableView:shouldSelectRow:", &Target.shouldSelect, "c@:@q" },
        .{ "tableView:willDisplayCell:forTableColumn:row:", &Target.willDisplay, "v@:@@@q" },
        .{ "tableView:didClickTableColumn:", &Target.headerClicked, "v@:@@" },
        .{ "tableViewSelectionDidChange:", &Target.selectionChanged, "v@:@" },
        .{ "outlineView:numberOfChildrenOfItem:", &Target.childCount, "q@:@@" },
        .{ "outlineView:child:ofItem:", &Target.childItem, "@@:@q@" },
        .{ "outlineView:isItemExpandable:", &Target.isExpandable, "c@:@@" },
        .{ "outlineView:objectValueForTableColumn:byItem:", &Target.itemValue, "@@:@@@" },
        .{ "outlineView:setObjectValue:forTableColumn:byItem:", &Target.setItemValue, "v@:@@@@" },
        .{ "outlineView:dataCellForTableColumn:item:", &Target.itemCell, "@@:@@@" },
        .{ "outlineView:shouldEditTableColumn:item:", &Target.shouldEditItem, "c@:@@@" },
        .{ "outlineViewSelectionDidChange:", &Target.selectionChanged, "v@:@" },
        .{ "outlineViewItemDidExpand:", &Target.itemExpanded, "v@:@" },
        .{ "outlineViewItemDidCollapse:", &Target.itemCollapsed, "v@:@" },
    });
}

/// Apart from `define`, because a tray icon may come before the `App`.
pub fn defineTray() void {
    o.subclass("NSObject", tray_class, &.{.{ "activate:", &Tray.activate, "v@:@" }});
}

const Tray = struct {
    fn activate(self: Obj, _: Sel, _: Id) callconv(.c) void {
        if (o.getContext(extra.SystemTrayIcon, self, tray_class)) |tray| tray.activate();
    }
};

const View = struct {
    fn peer(self: Obj) ?*Peer {
        const env = o.getContext(Env, self, widgets.view_class) orelse return null;
        return widgets.peerOf(env, self);
    }

    fn isFlipped(_: Obj, _: Sel) callconv(.c) i8 {
        return 1;
    }

    fn acceptsFirstResponder(self: Obj, _: Sel) callconv(.c) i8 {
        const p = peer(self) orelse return 0;
        if (!p.canvas) return 0;
        return @intFromBool(switch (p.node.?) {
            .dial, .range_slider, .tumbler, .delay_button => true,
            else => false,
        });
    }

    fn drawRect(self: Obj, _: Sel, _: o.Rect) callconv(.c) void {
        const p = peer(self) orelse return;
        if (!p.canvas) return draw.panel(p);
        // Whoever uses a GPU view draws in it.
        if (p.node.? == .gpu_view) return;
        const size = p.extent();
        shared.paint(p, p.node.?, .{ .env = p.env }, .{ .right = size.cx, .bottom = size.cy });
    }

    /// True if the canvas made use of it.
    fn act(p: *Peer, action: canvas.Action) bool {
        const node = p.node orelse return false;
        return p.canvas and @import("../../widget.zig").enabledOf(node) and shared.act(p, node, action);
    }

    fn mouseDown(self: Obj, _: Sel, ev: Obj) callconv(.c) void {
        const p = peer(self) orelse return;
        if (acceptsFirstResponder(self, null) != 0) {
            _ = send(bool, send(Id, self, "window", .{}), "makeFirstResponder:", .{self});
        }
        if (act(p, .{ .press = input.pointIn(self, ev) })) return;
        if (p.layout != .split) o.super(void, self, "NSView", "mouseDown:", .{ev});
    }

    fn mouseDragged(self: Obj, _: Sel, ev: Obj) callconv(.c) void {
        const p = peer(self) orelse return;
        const at = input.pointIn(self, ev);
        if (p.layout == .split) {
            const size = p.extent();
            const sideways = widgets.splitSideways(p);
            const part: f64 = @floatFromInt(if (sideways) at.x else at.y);
            const length: f64 = @floatFromInt(@max(1, if (sideways) size.cx else size.cy));
            p.node.?.splitter.notifyPosition(std.math.clamp(part / length, 0, 1));
            // The callback may have rebuilt the content.
            const still = peer(self) orelse return;
            widgets.arrange(still, size.cx, size.cy);
            return still.repaint();
        }
        if (!act(p, .{ .drag = at })) o.super(void, self, "NSView", "mouseDragged:", .{ev});
    }

    fn mouseUp(self: Obj, _: Sel, ev: Obj) callconv(.c) void {
        const p = peer(self) orelse return;
        if (!act(p, .release) and p.layout != .split) o.super(void, self, "NSView", "mouseUp:", .{ev});
    }

    fn scrollWheel(self: Obj, _: Sel, ev: Obj) callconv(.c) void {
        const p = peer(self) orelse return;
        const by = send(f64, ev, "deltaY", .{});
        // Unused, it goes on to the scroll view around us.
        if (by == 0 or !act(p, .{ .wheel = by })) o.super(void, self, "NSView", "scrollWheel:", .{ev});
    }

    fn keyDown(self: Obj, _: Sel, ev: Obj) callconv(.c) void {
        const p = peer(self) orelse return;
        const text = o.slice(send(Id, ev, "charactersIgnoringModifiers", .{}));
        const char = std.unicode.utf8Decode(text[0..@min(3, text.len)]) catch 0;
        const way: i32 = switch (char) {
            0xF700, 0xF703 => 1, // up, right
            0xF701, 0xF702 => -1,
            else => 0,
        };
        if (way == 0 or !act(p, .{ .arrow = way })) o.super(void, self, "NSView", "keyDown:", .{ev});
    }
};

const Label = struct {
    const operation_copy = 1;

    fn draggingEntered(_: Obj, _: Sel, _: Obj) callconv(.c) u64 {
        return operation_copy;
    }

    fn performDragOperation(self: Obj, _: Sel, info: Obj) callconv(.c) i8 {
        const env = o.getContext(Env, self, widgets.label_class) orelse return 0;
        const p = widgets.peerOf(env, self) orelse return 0;
        const text = send(Id, send(Id, info, "draggingPasteboard", .{}), "stringForType:", .{widgets.NSPasteboardTypeString}) orelse return 0;
        p.node.?.label.drop(o.slice(text));
        return 1;
    }
};

/// AppKit draws text at the top of its cell, whatever the height.
const LabelCell = struct {
    fn drawInterior(self: Obj, _: Sel, frame: o.Rect, view: Obj) callconv(.c) void {
        var area = frame;
        if (o.getContext(widget.Label, self, widgets.label_cell_class)) |label| {
            const spare = @max(0, frame.h - send(o.Size, self, "cellSizeForBounds:", .{frame}).h);
            const above = switch (label.v_align) {
                .start => 0,
                .center => @floor(spare / 2),
                .end => spare,
            };
            area.y += above;
            area.h -= above;
        }
        o.super(void, self, "NSTextFieldCell", "drawInteriorWithFrame:inView:", .{ area, view });
    }
};

const Win = struct {
    fn root(self: Obj) ?*Root {
        return o.getContext(Root, self, window_class);
    }

    fn sendEvent(self: Obj, _: Sel, ev: Obj) callconv(.c) void {
        const kind = input.kindOf(ev);
        const r = root(self) orelse return o.super(void, self, "NSWindow", "sendEvent:", .{ev});
        if (kind.isMouse() or kind.isKey()) if (r.blocker()) |dialog| {
            if (kind == .left_down) send(void, dialog, "makeKeyAndOrderFront:", .{null});
            return;
        };
        if (kind.isKey() and r.key(ev)) return;
        // Not through `r` from here on: a callback may close the window.
        const env = r.env;
        if (!kind.isMouse()) return o.super(void, self, "NSWindow", "sendEvent:", .{ev});
        if (input.mouse(env, self, ev)) return;
        const view = env.pressed;
        if (view) |v| o.retain(v);
        defer o.release(view);
        o.super(void, self, "NSWindow", "sendEvent:", .{ev});
        if (kind == .left_down) if (view) |v| input.pressed(env, v, ev);
    }

    fn performKeyEquivalent(self: Obj, _: Sel, ev: Obj) callconv(.c) i8 {
        if (root(self)) |r| {
            if (r.blocker() != null) return 1;
            if (input.kindOf(ev) == .key_down and r.key(ev)) return 1;
        }
        return @intFromBool(o.super(bool, self, "NSWindow", "performKeyEquivalent:", .{ev}));
    }

    fn makeFirstResponder(self: Obj, _: Sel, responder: Id) callconv(.c) i8 {
        const done = o.super(bool, self, "NSWindow", "makeFirstResponder:", .{responder});
        if (root(self)) |r| input.focusChanged(r.env, self);
        return @intFromBool(done);
    }
};

const Target = struct {
    fn envOf(self: Obj) ?*Env {
        return o.getContext(Env, self, widgets.target_class);
    }

    fn sender(note: Obj) Obj {
        return send(Id, note, "object", .{}).?;
    }

    fn act(self: Obj, _: Sel, from: Obj) callconv(.c) void {
        if (envOf(self)) |env| widgets.act(env, from);
    }

    fn pick(self: Obj, _: Sel, entry: Obj) callconv(.c) void {
        if (envOf(self)) |env| env.picked = send(i64, entry, "tag", .{});
    }

    fn tick(self: Obj, _: Sel, timer: Obj) callconv(.c) void {
        const env = envOf(self) orelse return;
        const p = widgets.peerOf(env, send(Id, timer, "userInfo", .{})) orelse return;
        if (p.node) |node| _ = shared.act(p, node, .tick);
    }

    fn rebuild(self: Obj, _: Sel, view: Obj) callconv(.c) void {
        const env = envOf(self) orelse return;
        if (widgets.peerOf(env, view)) |p| widgets.rebuild(p);
    }

    /// Quit from the menu asks every window, as closing them would.
    fn quit(self: Obj, _: Sel, _: Id) callconv(.c) void {
        const env = envOf(self) orelse return;
        for (env.app.windows.items) |win| if (win.visible and !win.requestClose()) return;
    }

    /// Quit from the Dock. AppKit would exit the process under `App.run`.
    fn applicationShouldTerminate(self: Obj, _: Sel, _: Obj) callconv(.c) u64 {
        quit(self, null, null);
        const cancel = 0;
        return cancel;
    }

    fn dragOperations(_: Obj, _: Sel, _: i8) callconv(.c) u64 {
        return Label.operation_copy;
    }

    fn endModal(_: Obj, _: Sel, from: Obj) callconv(.c) void {
        const app = send(Id, o.class("NSApplication"), "sharedApplication", .{});
        send(void, app, "stopModalWithCode:", .{send(i64, from, "tag", .{})});
    }

    fn rootOf(window: Obj) ?*Root {
        return if (o.isKind(window, window_class)) Win.root(window) else null;
    }

    fn windowShouldClose(_: Obj, _: Sel, window: Obj) callconv(.c) i8 {
        const root = rootOf(window) orelse return 1;
        // Both hide the window. It is destroyed when the app ends, so `show`
        // can bring it back.
        switch (root.owner) {
            .window => |w| _ = w.requestClose(),
            .dialog => |d| d.notifyClosed(),
        }
        return 0;
    }

    /// Only a color or font panel run by `dialogs.zig` gets here.
    fn windowWillClose(_: Obj, _: Sel, note: Obj) callconv(.c) void {
        if (rootOf(sender(note)) != null) return;
        const app = send(Id, o.class("NSApplication"), "sharedApplication", .{});
        if (send(Id, app, "modalWindow", .{}) == @as(Id, sender(note))) send(void, app, "stopModalWithCode:", .{0});
    }

    fn windowDidResize(_: Obj, _: Sel, note: Obj) callconv(.c) void {
        if (rootOf(sender(note)) == null) return;
        widgets.layoutRoot(send(Id, sender(note), "contentView", .{}) orelse return);
    }

    fn windowDidBecomeKey(_: Obj, _: Sel, note: Obj) callconv(.c) void {
        if (rootOf(sender(note))) |root| input.focusChanged(root.env, sender(note));
    }

    fn windowDidChangeScale(_: Obj, _: Sel, note: Obj) callconv(.c) void {
        const root = rootOf(sender(note)) orelse return;
        if (root.owner == .window) root.owner.window.scale = send(f64, sender(note), "backingScaleFactor", .{});
    }

    fn textChanged(self: Obj, _: Sel, note: Obj) callconv(.c) void {
        if (envOf(self)) |env| widgets.typed(env, sender(note));
    }

    fn textEnded(self: Obj, _: Sel, note: Obj) callconv(.c) void {
        if (envOf(self)) |env| widgets.editingEnded(env, sender(note));
    }

    fn comboPicked(self: Obj, _: Sel, note: Obj) callconv(.c) void {
        if (envOf(self)) |env| widgets.comboPicked(env, sender(note));
    }

    fn linkClicked(self: Obj, _: Sel, view: Obj, link: Id, _: u64) callconv(.c) i8 {
        if (envOf(self)) |env| widgets.linkClicked(env, view, link);
        return 1;
    }

    fn popoverClosed(self: Obj, _: Sel, note: Obj) callconv(.c) void {
        if (envOf(self)) |env| widgets.popoverClosed(env, sender(note));
    }

    fn rowCount(self: Obj, _: Sel, table: Obj) callconv(.c) i64 {
        return widgets.rowCount(envOf(self) orelse return 0, table);
    }

    fn cellValue(self: Obj, _: Sel, table: Obj, column: Id, row: i64) callconv(.c) Id {
        return widgets.cellValue(envOf(self) orelse return null, table, column, @intCast(row));
    }

    fn setCellValue(self: Obj, _: Sel, table: Obj, value: Id, column: Id, row: i64) callconv(.c) void {
        if (envOf(self)) |env| widgets.setCellValue(env, table, value, column, @intCast(row));
    }

    fn shouldEdit(self: Obj, _: Sel, table: Obj, column: Id, row: i64) callconv(.c) i8 {
        return @intFromBool(widgets.shouldEdit(envOf(self) orelse return 0, table, column, @intCast(row)));
    }

    fn shouldSelect(self: Obj, _: Sel, table: Obj, _: i64) callconv(.c) i8 {
        return @intFromBool(widgets.shouldSelect(envOf(self) orelse return 0, table));
    }

    fn willDisplay(self: Obj, _: Sel, table: Obj, cell: Obj, column: Id, row: i64) callconv(.c) void {
        if (envOf(self)) |env| widgets.willDisplay(env, table, cell, column, @intCast(row));
    }

    fn headerClicked(self: Obj, _: Sel, table: Obj, column: Id) callconv(.c) void {
        if (envOf(self)) |env| widgets.headerClicked(env, table, column);
    }

    fn selectionChanged(self: Obj, _: Sel, note: Obj) callconv(.c) void {
        if (envOf(self)) |env| widgets.selectionChanged(env, sender(note));
    }

    fn childCount(self: Obj, _: Sel, view: Obj, item: Id) callconv(.c) i64 {
        return widgets.childCount(envOf(self) orelse return 0, view, item);
    }

    fn childItem(self: Obj, _: Sel, view: Obj, index: i64, item: Id) callconv(.c) Id {
        return widgets.childItem(envOf(self) orelse return null, view, @intCast(index), item);
    }

    fn isExpandable(self: Obj, _: Sel, view: Obj, item: Id) callconv(.c) i8 {
        return @intFromBool(widgets.childCount(envOf(self) orelse return 0, view, item) > 0);
    }

    fn itemValue(self: Obj, _: Sel, view: Obj, _: Id, item: Id) callconv(.c) Id {
        return widgets.itemValue(envOf(self) orelse return null, view, item);
    }

    fn setItemValue(self: Obj, _: Sel, view: Obj, value: Id, _: Id, item: Id) callconv(.c) void {
        if (envOf(self)) |env| widgets.setItemValue(env, view, value, item);
    }

    fn itemCell(self: Obj, _: Sel, view: Obj, column: Id, item: Id) callconv(.c) Id {
        // Asked once without a column, for a cell that spans the row.
        if (column == null) return null;
        return widgets.itemCell(envOf(self) orelse return null, view, column, item);
    }

    fn shouldEditItem(_: Obj, _: Sel, _: Obj, _: Id, _: Id) callconv(.c) i8 {
        return 0;
    }

    fn itemExpanded(self: Obj, _: Sel, note: Obj) callconv(.c) void {
        itemOpened(self, note, true);
    }

    fn itemCollapsed(self: Obj, _: Sel, note: Obj) callconv(.c) void {
        itemOpened(self, note, false);
    }

    fn itemOpened(self: Obj, note: Obj, open: bool) void {
        const env = envOf(self) orelse return;
        const item = send(Id, send(Id, note, "userInfo", .{}), "objectForKey:", .{o.string("NSObject")});
        widgets.itemOpened(env, sender(note), item, open);
    }
};
