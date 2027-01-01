//! Cocoa backend. Compiled only with `-Dbackend=cocoa`, which `auto` picks
//! for macOS targets.
//!
//! This file is the backend contract and the application lifecycle:
//!   cocoa/objc.zig     the Objective-C runtime
//!   cocoa/classes.zig  the few classes of our own
//!   cocoa/widgets.zig  one native peer per widget type, and layout
//!   cocoa/draw.zig     peers AppKit has no control for
//!   cocoa/input.zig    keys, pointer, focus and menus
//!   cocoa/dialogs.zig  dialogs that wait for an answer, and the clipboard

const std = @import("std");
const o = @import("objc");
const classes = @import("cocoa/classes.zig");
const widgets = @import("cocoa/widgets.zig");
const dialogs = @import("cocoa/dialogs.zig");
const Window = @import("../window.zig").Window;
const widget = @import("../widget.zig");
const extra = @import("../extra.zig");
const model = @import("../model.zig");
const App = @import("../app.zig").App;
const Id = o.Id;
const Obj = o.Obj;
const send = o.send;

pub const name = "cocoa";

pub const pushWidget = widgets.push;
pub const setLabelText = widgets.setLabelText;
pub const setInputText = widgets.setInputText;
pub const setTextAreaText = widgets.setTextAreaText;
pub const setCheckboxChecked = widgets.setCheckboxChecked;
pub const setRadioSelected = widgets.setRadioSelected;
pub const setDropdownSelected = widgets.setDropdownSelected;
pub const setSliderValue = widgets.setSliderValue;
pub const setDate = widgets.setDate;
pub const setTime = widgets.setTime;
pub const setDateTime = widgets.setDateTime;
pub const setSensitive = widgets.setSensitive;
pub const setValid = widgets.setValid;
pub const grabFocus = widgets.grabFocus;
pub const appendBoxChild = widgets.appendBoxChild;
pub const removeBoxChild = widgets.removeBoxChild;
pub const appendFormRow = widgets.appendFormRow;
pub const removeFormRow = widgets.removeFormRow;
pub const messageBox = dialogs.messageBox;
pub const inputText = dialogs.inputText;
pub const inputInt = dialogs.inputInt;
pub const inputItem = dialogs.inputItem;
pub const fileDialog = dialogs.fileDialog;
pub const colorDialog = dialogs.colorDialog;
pub const fontDialog = dialogs.fontDialog;
pub const printDialog = dialogs.printDialog;
pub const pageSetupDialog = dialogs.pageSetupDialog;
pub const setClipboard = dialogs.setClipboard;
pub const getClipboard = dialogs.getClipboard;

fn application() Obj {
    return send(Id, o.class("NSApplication"), "sharedApplication", .{}).?;
}

pub fn setTooltip(handle: *anyopaque, tooltip: [:0]const u8) void {
    widgets.setTooltip(handle, tooltip);
}

pub fn presentWindow(win: *Window) void {
    if (win.app.backend_ctx.running) win.app.backend_ctx.present(win) catch {};
}

pub fn hideWindow(win: *Window) void {
    if (win.native) |handle| send(void, handle, "orderOut:", .{null});
}

pub fn setWindowTitle(win: *Window, title: [:0]const u8) void {
    if (win.native) |handle| send(void, handle, "setTitle:", .{o.string(title)});
}

/// `icon` is the path of a picture. macOS windows have no icon of their own,
/// so this changes the application's, in the Dock.
pub fn setWindowIcon(win: *Window, icon: [:0]const u8) void {
    if (win.native == null) return;
    const image = send(Id, send(Id, o.class("NSImage"), "alloc", .{}), "initWithContentsOfFile:", .{o.string(icon)}) orelse return;
    send(void, application(), "setApplicationIconImage:", .{image});
    o.release(image);
}

pub fn setWindowContent(win: *Window, previous: ?widget.Widget) void {
    const handle = win.native orelse return;
    const env = win.app.backend_ctx.ready(win.app) catch return;
    // First: the new tree may reuse widgets of the old one.
    if (previous) |old| if (widget.nativeOf(old)) |root| widgets.destroy(env, root);
    fill(env, handle, win.content);
}

fn fill(env: *widgets.Env, window: Obj, content: ?widget.Widget) void {
    const holder = send(Id, window, "contentView", .{}) orelse return;
    if (content) |node| _ = widgets.realize(env, holder, node);
    widgets.layoutRoot(holder);
}

const style_titled = 1;
const style_closable = 2;
const style_minimizable = 4;
const style_resizable = 8;

fn newWindow(env: *widgets.Env, owner: @FieldType(classes.Root, "owner"), title: []const u8, size: o.Size, style: u64) !Obj {
    const root = try env.gpa.create(classes.Root);
    root.* = .{ .env = env, .owner = owner };
    const frame: o.Rect = .{ .x = 200, .y = 200, .w = size.w, .h = size.h };
    const buffered = 2;
    const window = send(Id, send(Id, o.class(classes.window_class), "alloc", .{}), "initWithContentRect:styleMask:backing:defer:", .{ frame, style, @as(u64, buffered), false }) orelse {
        env.gpa.destroy(root);
        return error.CocoaCreateFailed;
    };
    o.setContext(window, classes.window_class, root);
    // The backend decides when it goes.
    send(void, window, "setReleasedWhenClosed:", .{false});
    send(void, window, "setTitle:", .{o.string(title)});
    send(void, window, "setContentView:", .{widgets.flippedView(env)});
    send(void, window, "setAutorecalculatesKeyViewLoop:", .{true});
    send(void, window, "setAcceptsMouseMovedEvents:", .{true});
    send(void, window, "setDelegate:", .{env.target});
    if (o.responds(window, "setTitlebarAppearsTransparent:")) send(void, window, "setTitlebarAppearsTransparent:", .{true});
    if (env.palette != null) send(void, window, "setBackgroundColor:", .{widgets.nsColor(env.windowColor())});
    return window;
}

fn dropWindow(env: *widgets.Env, window: Obj, content: ?widget.Widget) void {
    const root = o.getContext(classes.Root, window, classes.window_class);
    send(void, window, "setDelegate:", .{null});
    o.setContext(window, classes.window_class, null);
    send(void, window, "orderOut:", .{null});
    if (content) |node| if (widget.nativeOf(node)) |view| widgets.destroy(env, view);
    // Not at once: this may be running inside one of its events.
    _ = send(Id, window, "autorelease", .{});
    if (root) |r| env.gpa.destroy(r);
}

pub fn showDialog(dialog: *extra.Dialog) void {
    const app = dialog.app orelse return;
    if (!app.backend_ctx.running) return;
    if (dialog.native) |existing| return send(void, existing, "makeKeyAndOrderFront:", .{null});
    const env = app.backend_ctx.ready(app) catch return;
    const window = newWindow(env, .{ .dialog = dialog }, dialog.title, .{ .w = 200, .h = 80 }, style_titled | style_closable | style_resizable) catch return;
    dialog.native = window;
    fill(env, window, dialog.content);
    if (dialog.content) |content| if (widget.nativeOf(content)) |view| {
        const margin = 2 * (widgets.window_margin + @as(i32, widgets.marginOf(content)));
        const want = widgets.measure(env, view, 0);
        send(void, window, "setContentSize:", .{o.Size{ .w = @floatFromInt(@max(200, want.cx + margin)), .h = @floatFromInt(want.cy + margin) }});
        widgets.layoutRoot(send(Id, window, "contentView", .{}).?);
    };
    send(void, window, "center", .{});
    send(void, window, "makeKeyAndOrderFront:", .{null});
}

pub fn hideDialog(dialog: *extra.Dialog) void {
    const window = dialog.native orelse return;
    const app = dialog.app orelse return;
    const env = app.backend_ctx.env orelse return;
    dialog.native = null;
    dropWindow(env, window, dialog.content);
}

/// Shown before `run`, when there may be no `App` yet.
pub fn showSplash(splash: *extra.SplashScreen) void {
    if (splash.native != null) return;
    const pool = send(Id, send(Id, o.class("NSAutoreleasePool"), "alloc", .{}), "init", .{});
    defer send(void, pool, "drain", .{});
    _ = application();
    const image: Id = if (splash.image_path.len == 0) null else send(Id, send(Id, o.class("NSImage"), "alloc", .{}), "initWithContentsOfFile:", .{o.string(splash.image_path)});
    defer o.release(image);
    const size: o.Size = if (image) |picture| send(o.Size, picture, "size", .{}) else .{ .w = 360, .h = 160 };
    const area: o.Rect = .{ .w = size.w, .h = size.h };
    const borderless = 0;
    const buffered = 2;
    const window = send(Id, send(Id, o.class("NSWindow"), "alloc", .{}), "initWithContentRect:styleMask:backing:defer:", .{ area, @as(u64, borderless), @as(u64, buffered), false }) orelse return;
    send(void, window, "setReleasedWhenClosed:", .{false});
    const content = send(Id, window, "contentView", .{});
    if (image) |picture| {
        const view = o.make("NSImageView");
        send(void, view, "setFrame:", .{area});
        send(void, view, "setImage:", .{picture});
        send(void, content, "addSubview:", .{view});
    }
    if (splash.message.len > 0) {
        const text = o.make("NSTextField");
        for ([_][*:0]const u8{ "setBezeled:", "setDrawsBackground:", "setEditable:", "setSelectable:" }) |setter| send(void, text, setter, .{false});
        widgets.setText(text, splash.message);
        send(void, text, "sizeToFit", .{});
        const fit = send(o.Rect, text, "frame", .{});
        const y = if (image != null) 8 else (size.h - fit.h) / 2;
        send(void, text, "setFrameOrigin:", .{o.Point{ .x = @max(0, (size.w - fit.w) / 2), .y = y }});
        send(void, content, "addSubview:", .{text});
    }
    send(void, window, "center", .{});
    send(void, window, "setLevel:", .{level_floating});
    send(void, window, "orderFrontRegardless", .{});
    send(void, window, "display", .{});
    splash.native = window;
}

const level_floating = 3;

pub fn hideSplash(splash: *extra.SplashScreen) void {
    const window = splash.native orelse return;
    splash.native = null;
    send(void, window, "orderOut:", .{null});
    o.release(window);
}

/// An item at the right of the menu bar. Like a splash, it may come before
/// there is an `App`.
pub fn showTray(tray: *extra.SystemTrayIcon) void {
    if (tray.native != null) return;
    const pool = send(Id, send(Id, o.class("NSAutoreleasePool"), "alloc", .{}), "init", .{});
    defer send(void, pool, "drain", .{});
    _ = application();
    classes.defineTray();
    const as_wide_as_needed = -1.0;
    const bar = send(Id, o.class("NSStatusBar"), "systemStatusBar", .{});
    const item = send(Id, bar, "statusItemWithLength:", .{@as(f64, as_wide_as_needed)}) orelse return;
    o.retain(item);
    const face = trayFace(item);
    if (widgets.loadIcon(tray.icon_path)) |image| {
        send(void, face, "setImage:", .{image});
    } else {
        // Without a picture there would be nothing to click.
        send(void, face, "setTitle:", .{o.string(if (tray.tooltip.len > 0) tray.tooltip else "•")});
    }
    if (tray.tooltip.len > 0) send(void, face, "setToolTip:", .{o.string(tray.tooltip)});
    // Controls do not keep their target, so `hideTray` lets go of it.
    const target = send(Id, send(Id, o.class(classes.tray_class), "alloc", .{}), "init", .{}).?;
    o.setContext(target, classes.tray_class, tray);
    send(void, face, "setTarget:", .{target});
    send(void, face, "setAction:", .{o.sel("activate:")});
    tray.native = item;
}

/// Since macOS 10.10 an item has a button that takes what it took itself.
fn trayFace(item: Obj) Obj {
    return if (o.responds(item, "button")) send(Id, item, "button", .{}) orelse item else item;
}

pub fn hideTray(tray: *extra.SystemTrayIcon) void {
    const item = tray.native orelse return;
    tray.native = null;
    const face = trayFace(item);
    const target = send(Id, face, "target", .{});
    send(void, face, "setTarget:", .{null});
    if (target) |object| o.setContext(object, classes.tray_class, null);
    send(void, send(Id, o.class("NSStatusBar"), "systemStatusBar", .{}), "removeStatusItem:", .{item});
    // Not at once: this may be running inside the click.
    _ = send(Id, target, "autorelease", .{});
    _ = send(Id, item, "autorelease", .{});
}

pub fn setPalette(app: *App, palette: model.Palette) void {
    const env = app.backend_ctx.ready(app) catch return;
    env.palette = palette;
    widgets.recolor(env);
    for (app.windows.items) |win| if (win.native) |window| paintWindow(env, window);
    for (app.dialogs.items) |dialog| if (dialog.native) |window| paintWindow(env, window);
}

fn paintWindow(env: *widgets.Env, window: Obj) void {
    send(void, window, "setBackgroundColor:", .{widgets.nsColor(env.windowColor())});
    send(void, window, "setViewsNeedDisplay:", .{true});
}

pub const Context = struct {
    gpa: std.mem.Allocator,
    /// Holds what is made outside the event loop, which has pools of its own.
    pool: Id,
    /// Made on first use, because it points back at the `App`.
    env: ?*widgets.Env = null,
    running: bool = false,

    pub fn init(gpa: std.mem.Allocator, app_id: [:0]const u8) !Context {
        _ = app_id;
        const pool = send(Id, send(Id, o.class("NSAutoreleasePool"), "alloc", .{}), "init", .{});
        const app = application();
        // A program outside an .app bundle has no Dock entry or menu bar
        // unless it asks.
        const regular = 0;
        if (o.responds(app, "setActivationPolicy:")) _ = send(bool, app, "setActivationPolicy:", .{regular});
        classes.define();
        return .{ .gpa = gpa, .pool = pool };
    }

    pub fn deinit(self: *Context) void {
        if (self.env) |env| {
            const app = application();
            send(void, app, "setDelegate:", .{null});
            send(void, app, "setMainMenu:", .{null});
            for ([_]Obj{ env.font, env.bold, env.title, env.lcd }) |font| o.release(font);
            env.peers.deinit(self.gpa);
            o.setContext(env.target, widgets.target_class, null);
            o.release(env.target);
            self.gpa.destroy(env);
        }
        send(void, self.pool, "drain", .{});
    }

    pub fn ready(self: *Context, app: *App) !*widgets.Env {
        if (self.env) |env| return env;
        const env = try self.gpa.create(widgets.Env);
        const fonts = o.class("NSFont");
        const normal = 13.0;
        const target = send(Id, send(Id, o.class(widgets.target_class), "alloc", .{}), "init", .{}).?;
        env.* = .{
            .gpa = self.gpa,
            .app = app,
            .target = target,
            .font = send(Id, fonts, "systemFontOfSize:", .{normal}).?,
            .bold = send(Id, fonts, "boldSystemFontOfSize:", .{normal}).?,
            .title = send(Id, fonts, "boldSystemFontOfSize:", .{22.0}).?,
            .lcd = digits(fonts, 26.0),
        };
        for ([_]Obj{ env.font, env.bold, env.title, env.lcd }) |font| o.retain(font);
        o.setContext(target, widgets.target_class, env);
        send(void, application(), "setDelegate:", .{target});
        mainMenu(env);
        self.env = env;
        return env;
    }

    pub fn run(self: *Context, windows: []const *Window) !void {
        if (windows.len == 0) return;
        const app = windows[0].app;
        self.running = true;
        defer self.running = false;
        for (windows) |win| if (win.visible) try self.present(win);
        for (app.dialogs.items) |dialog| if (dialog.open_flag) showDialog(dialog);
        send(void, application(), "activateIgnoringOtherApps:", .{true});
        send(void, application(), "run", .{});
        // Destroying a peer clears the handle of its widget.
        const env = self.env orelse return;
        for (app.dialogs.items) |dialog| hideDialog(dialog);
        for (app.windows.items) |win| if (win.native) |window| {
            win.native = null;
            dropWindow(env, window, win.content);
        };
    }

    pub fn quit(self: *Context) void {
        if (!self.running) return;
        const app = application();
        send(void, app, "stop:", .{null});
        // The loop looks at that only after its next event.
        const app_defined = 15;
        const event = send(Id, o.class("NSEvent"), "otherEventWithType:location:modifierFlags:timestamp:windowNumber:context:subtype:data1:data2:", .{
            @as(u64, app_defined), o.Point{}, @as(u64, 0), 0.0, 0, null, @as(c_short, 0), 0, 0,
        });
        send(void, app, "postEvent:atStart:", .{ event, true });
    }

    fn present(self: *Context, win: *Window) !void {
        if (win.native) |existing| return send(void, existing, "makeKeyAndOrderFront:", .{null});
        const env = try self.ready(win.app);
        const options = win.options;
        var style: u64 = style_titled | style_closable;
        if (options.minimizable) style |= style_minimizable;
        if (options.resizable) style |= style_resizable;
        const size: o.Size = .{ .w = @floatFromInt(options.size.width), .h = @floatFromInt(options.size.height) };
        const window = try newWindow(env, .{ .window = win }, options.title, size, style);
        win.native = window;
        if (options.stay_on_top) send(void, window, "setLevel:", .{level_floating});
        const zoom_button = 2;
        if (!options.maximizable) if (send(Id, window, "standardWindowButton:", .{@as(u64, zoom_button)})) |button| {
            send(void, button, "setEnabled:", .{false});
        };
        if (o.responds(window, "backingScaleFactor")) win.scale = send(f64, window, "backingScaleFactor", .{});
        const icon = if (win.icon.len > 0) win.icon else options.icon;
        if (icon.len > 0) setWindowIcon(win, icon);
        fill(env, window, win.content);
        send(void, window, "center", .{});
        send(void, window, "makeKeyAndOrderFront:", .{null});
    }
};

/// The system font with digits of one width, where there is one.
fn digits(fonts: Obj, size: f64) Obj {
    // New in macOS 10.11.
    if (!o.responds(fonts, "monospacedDigitSystemFontOfSize:weight:")) return send(Id, fonts, "userFixedPitchFontOfSize:", .{size}).?;
    const medium = 0.23;
    return send(Id, fonts, "monospacedDigitSystemFontOfSize:weight:", .{ size, @as(f64, medium) }).?;
}

/// Without this menu the usual shortcuts do nothing: AppKit finds Command-C
/// and the like by their menu entries.
fn mainMenu(env: *widgets.Env) void {
    const bar = o.make("NSMenu");
    const Entry = struct { []const u8, [*:0]const u8, []const u8 };
    const app_menu = [_]Entry{ .{ "Hide", "hide:", "h" }, .{ "Quit", "quit:", "q" } };
    const edit_menu = [_]Entry{
        .{ "Undo", "undo:", "z" }, .{ "Redo", "redo:", "Z" },   .{ "Cut", "cut:", "x" },
        .{ "Copy", "copy:", "c" }, .{ "Paste", "paste:", "v" }, .{ "Select All", "selectAll:", "a" },
    };
    for ([_][]const u8{ "", "Edit" }, [_][]const Entry{ &app_menu, &edit_menu }) |title, entries| {
        const holder = send(Id, bar, "addItemWithTitle:action:keyEquivalent:", .{ o.string(title), null, o.string("") });
        const menu = send(Id, send(Id, send(Id, o.class("NSMenu"), "alloc", .{}), "initWithTitle:", .{o.string(title)}), "autorelease", .{});
        for (entries) |entry| {
            const item = send(Id, menu, "addItemWithTitle:action:keyEquivalent:", .{ o.string(entry[0]), o.sel(entry[1]), o.string(entry[2]) });
            // The rest go to whatever has the focus.
            if (std.mem.eql(u8, entry[0], "Quit")) send(void, item, "setTarget:", .{env.target});
        }
        send(void, bar, "setSubmenu:forItem:", .{ menu, holder });
    }
    send(void, application(), "setMainMenu:", .{bar});
}
