//! Win32 backend (Windows 10 1703 or newer). Compiled only with
//! `-Dbackend=win32`, which `auto` picks for Windows targets.
//!
//! This file is the backend contract and the application lifecycle:
//!   win32/c.zig        declarations for the system libraries
//!   win32/widgets.zig  one native peer per widget type, and layout
//!   win32/draw.zig     peers Windows has no control for
//!   win32/input.zig    keys, pointer, focus, menus and the message loop
//!   win32/dialogs.zig  dialogs that wait for an answer, and the clipboard
//!
//! A few looks (placeholder text, moving progress bars) need version 6 of the
//! common controls. An application asks for it with a manifest; see
//! `examples/windows.manifest`.

const std = @import("std");
const c = @import("win32/c.zig");
const widgets = @import("win32/widgets.zig");
const input = @import("win32/input.zig");
const dialogs = @import("win32/dialogs.zig");
const Window = @import("../window.zig").Window;
const widget = @import("../widget.zig");
const extra = @import("../extra.zig");
const model = @import("../model.zig");
const App = @import("../app.zig").App;
const L = widgets.L;

pub const name = "win32";

/// Padding between the window edge and its content, at 96 dpi.
const window_margin = 12;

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

pub fn setSensitive(handle: *anyopaque, enabled: bool) void {
    _ = c.EnableWindow(handle, @intFromBool(enabled));
}

pub fn setValid(handle: *anyopaque, valid: bool) void {
    // The color is chosen from the widget when the field repaints.
    _ = valid;
    _ = c.InvalidateRect(handle, null, 1);
}

pub fn setTooltip(handle: *anyopaque, tooltip: [:0]const u8) void {
    if (widgets.peerOf(handle)) |p| widgets.setTooltip(p, tooltip);
}

pub fn grabFocus(handle: *anyopaque) void {
    const target = if (widgets.peerOf(handle)) |p| p.control() else handle;
    _ = c.SetFocus(target);
}

pub fn presentWindow(win: *Window) void {
    if (win.app.backend_ctx.running) win.app.backend_ctx.present(win) catch {};
}

pub fn hideWindow(win: *Window) void {
    if (win.native) |handle| _ = c.ShowWindow(handle, 0);
}

pub fn setWindowTitle(win: *Window, title: [:0]const u8) void {
    const copy = widgets.wide(win.app.gpa, title);
    defer widgets.freeWide(win.app.gpa, copy);
    if (win.native) |handle| _ = c.SetWindowTextW(handle, copy.ptr);
}

/// `icon` is the path of an .ico file.
pub fn setWindowIcon(win: *Window, icon: [:0]const u8) void {
    const handle = win.native orelse return;
    const copy = widgets.wide(win.app.gpa, icon);
    defer widgets.freeWide(win.app.gpa, copy);
    const image_icon = 1;
    const from_file = 0x10;
    for ([_]usize{ 0, 1 }, [_]i32{ 16, 32 }) |which, size| {
        const image = c.LoadImageW(null, copy.ptr, image_icon, size, size, from_file) orelse continue;
        _ = c.SendMessageW(handle, c.wm_seticon, which, @bitCast(@intFromPtr(image)));
    }
}

pub fn setWindowContent(win: *Window, previous: ?widget.Widget) void {
    const handle = win.native orelse return;
    // First: the new tree may reuse widgets of the old one.
    if (previous) |old| if (widget.nativeOf(old)) |root| {
        _ = c.DestroyWindow(root);
    };
    const env = win.app.backend_ctx.ready(win.app) catch return;
    if (win.content) |content| _ = widgets.realize(env, handle, content);
    layoutRoot(handle, win.content, env);
}

fn layoutRoot(handle: c.Hwnd, content: ?widget.Widget, env: *widgets.Env) void {
    const node = content orelse return;
    const root = widget.nativeOf(node) orelse return;
    var rect: c.Rect = .{};
    _ = c.GetClientRect(handle, &rect);
    const margin = env.px(window_margin + @as(i32, widgets.marginOf(node)));
    widgets.place(root, margin, margin, @max(0, rect.right - 2 * margin), @max(0, rect.bottom - 2 * margin));
}

/// What a top-level window shows: a `Window` or a `Dialog`.
const Root = struct {
    env: *widgets.Env,
    owner: union(enum) { window: *Window, dialog: *extra.Dialog },

    fn content(self: *const Root) ?widget.Widget {
        return switch (self.owner) {
            .window => |w| w.content,
            .dialog => |d| d.content,
        };
    }
};

const root_class = L("zigui.window");

fn rootProc(hwnd: c.Hwnd, msg: u32, wp: usize, lp: isize) callconv(.winapi) isize {
    const user_data = -21;
    if (msg == c.wm_nccreate) {
        const create: *const c.CreateStruct = @ptrFromInt(@as(usize, @bitCast(lp)));
        const made: *Root = @ptrCast(@alignCast(create.param.?));
        // Not GWLP_USERDATA: there the widgets expect a Peer.
        _ = c.SetWindowLongPtrW(hwnd, 0, @bitCast(@intFromPtr(made)));
        _ = c.SetWindowLongPtrW(hwnd, user_data, 0);
        return c.DefWindowProcW(hwnd, msg, wp, lp);
    }
    const raw = c.GetWindowLongPtrW(hwnd, 0);
    if (raw == 0) return c.DefWindowProcW(hwnd, msg, wp, lp);
    const root: *Root = @ptrFromInt(@as(usize, @bitCast(raw)));
    switch (msg) {
        input.msg_window => return switch (root.owner) {
            .window => |w| @bitCast(@intFromPtr(w)),
            .dialog => 0,
        },
        c.wm_close => {
            // Both hide the window. It is destroyed when the app ends, so
            // `show` can bring it back.
            switch (root.owner) {
                .window => |w| _ = w.requestClose(),
                .dialog => |d| d.notifyClosed(),
            }
            return 0;
        },
        c.wm_ncdestroy => {
            _ = c.SetWindowLongPtrW(hwnd, 0, 0);
            switch (root.owner) {
                .window => |w| w.native = null,
                .dialog => |d| d.native = null,
            }
            root.env.gpa.destroy(root);
        },
        c.wm_size => {
            const minimized = 1;
            if (wp != minimized) layoutRoot(hwnd, root.content(), root.env);
            return 0;
        },
        c.wm_erase => {
            var rect: c.Rect = .{};
            _ = c.GetClientRect(hwnd, &rect);
            if (root.env.background) |brush| _ = c.FillRect(@ptrFromInt(wp), &rect, brush);
            return 1;
        },
        c.wm_dpichanged => {
            const rect: *const c.Rect = @ptrFromInt(@as(usize, @bitCast(lp)));
            const keep_order = 0x4 | 0x10;
            _ = c.SetWindowPos(hwnd, null, rect.left, rect.top, rect.width(), rect.height(), keep_order);
            // Text is measured per process, so only the reported scale moves.
            switch (root.owner) {
                .window => |w| w.scale = @as(f32, @floatFromInt(wp & 0xFFFF)) / 96,
                .dialog => {},
            }
            return 0;
        },
        widgets.msg_popup_closed => {
            if (root.content()) |node| widgets.popupClosed(node, wp);
            return 0;
        },
        else => return widgets.forward(hwnd, msg, wp, lp),
    }
    return c.DefWindowProcW(hwnd, msg, wp, lp);
}

pub fn showDialog(dialog: *extra.Dialog) void {
    const app = dialog.app orelse return;
    if (!app.backend_ctx.running) return;
    if (dialog.native) |existing| {
        _ = c.SetForegroundWindow(existing);
        return;
    }
    const env = app.backend_ctx.ready(app) catch return;
    const owner = c.GetActiveWindow();
    const frame = c.ws_popup | c.ws_caption | c.ws_sysmenu | c.ws_thickframe | c.ws_clip_children;
    const root = app.gpa.create(Root) catch return;
    root.* = .{ .env = env, .owner = .{ .dialog = dialog } };
    const title = widgets.wide(app.gpa, dialog.title);
    defer widgets.freeWide(app.gpa, title);
    const hwnd = c.CreateWindowExW(c.ex_control_parent, root_class, title.ptr, frame, env.px(240), env.px(240), env.px(240), env.px(120), owner, null, c.GetModuleHandleW(null), root) orelse {
        app.gpa.destroy(root);
        return;
    };
    dialog.native = hwnd;
    if (dialog.content) |content| {
        const p = widgets.realize(env, hwnd, content);
        const margin = 2 * env.px(window_margin + @as(i32, widgets.marginOf(content)));
        const want = widgets.measure(env, p.hwnd, 0);
        var rect: c.Rect = .{ .right = @max(env.px(200), want.cx + margin), .bottom = want.cy + margin };
        _ = c.AdjustWindowRectEx(&rect, frame, 0, c.ex_control_parent);
        const no_move = 0x2 | 0x4;
        _ = c.SetWindowPos(hwnd, null, 0, 0, rect.width(), rect.height(), no_move);
        layoutRoot(hwnd, content, env);
    }
    if (dialog.modal) enableWindows(app, false);
    _ = c.ShowWindow(hwnd, 5);
}

pub fn hideDialog(dialog: *extra.Dialog) void {
    const handle = dialog.native orelse return;
    const app = dialog.app orelse return;
    // Before the dialog goes, or Windows activates another application.
    if (dialog.modal) {
        const still_blocked = for (app.dialogs.items) |other| {
            if (other != dialog and other.modal and other.native != null) break true;
        } else false;
        if (!still_blocked) enableWindows(app, true);
    }
    _ = c.DestroyWindow(handle);
}

fn enableWindows(app: *App, enabled: bool) void {
    for (app.windows.items) |win| if (win.native) |handle| {
        _ = c.EnableWindow(handle, @intFromBool(enabled));
    };
}

/// Shown before `run`, when there may be no `App` to ask for fonts.
pub fn showSplash(splash: *extra.SplashScreen) void {
    if (splash.native != null) return;
    const gpa = std.heap.page_allocator;
    const picture = blk: {
        if (splash.image_path.len == 0) break :blk null;
        const path = widgets.wide(gpa, splash.image_path);
        defer widgets.freeWide(gpa, path);
        const from_file = 0x10;
        break :blk c.LoadImageW(null, path.ptr, 0, 0, 0, from_file);
    };
    const text = widgets.wide(gpa, splash.message);
    defer widgets.freeWide(gpa, text);
    const bitmap_or_centered: u32 = if (picture != null) 0xE else 0x1 | 0x200;
    const x = @divTrunc(c.GetSystemMetrics(0) - 360, 2);
    const y = @divTrunc(c.GetSystemMetrics(1) - 160, 2);
    const hwnd = c.CreateWindowExW(c.ex_tool_window | c.ex_topmost, L("STATIC"), text.ptr, c.ws_popup | c.ws_border | bitmap_or_centered, x, y, 360, 160, null, null, null, null) orelse return;
    const set_image = 0x172;
    if (picture) |image| _ = c.SendMessageW(hwnd, set_image, 0, @bitCast(@intFromPtr(image)));
    _ = c.ShowWindow(hwnd, 5);
    _ = c.UpdateWindow(hwnd);
    splash.native = hwnd;
}

pub fn hideSplash(splash: *extra.SplashScreen) void {
    if (splash.native) |handle| _ = c.DestroyWindow(handle);
    splash.native = null;
}

/// Not shown: see "Native limits" in docs/qt-parity.md.
pub fn showTray(_: *extra.SystemTrayIcon) void {}

pub fn hideTray(_: *extra.SystemTrayIcon) void {}

pub fn setPalette(app: *App, palette: model.Palette) void {
    const env = app.backend_ctx.ready(app) catch return;
    env.palette = palette;
    if (env.background) |old| _ = c.DeleteObject(old);
    env.background = c.CreateSolidBrush(env.windowColor());
    const with_children = 0x1 | 0x4 | 0x80;
    for (app.windows.items) |win| if (win.native) |handle| {
        _ = RedrawWindow(handle, null, null, with_children);
    };
}
extern "user32" fn RedrawWindow(c.Hwnd, ?*const c.Rect, ?*anyopaque, u32) callconv(.winapi) c.Bool;

pub const Context = struct {
    gpa: std.mem.Allocator,
    /// Made on first use, because it points back at the `App`.
    env: ?*widgets.Env = null,
    running: bool = false,

    pub fn init(gpa: std.mem.Allocator, app_id: [:0]const u8) !Context {
        _ = app_id;
        // Has no effect if the application's manifest already chose.
        const per_monitor_v2 = -4;
        _ = c.SetProcessDpiAwarenessContext(per_monitor_v2);
        widgets.registerClasses();
        _ = c.RegisterClassW(&.{
            .proc = &rootProc,
            .window_extra = @sizeOf(usize),
            .instance = c.GetModuleHandleW(null),
            .cursor = c.LoadCursorW(null, @ptrFromInt(32512)),
            .name = root_class,
        });
        return .{ .gpa = gpa };
    }

    pub fn deinit(self: *Context) void {
        const env = self.env orelse return;
        for ([_]?c.Gdi{ env.font, env.bold, env.title, env.lcd, env.background }) |object| {
            if (object) |handle| _ = c.DeleteObject(handle);
        }
        self.gpa.destroy(env);
    }

    fn ready(self: *Context, app: *App) !*widgets.Env {
        if (self.env) |env| return env;
        const env = try self.gpa.create(widgets.Env);
        env.* = .{ .gpa = self.gpa, .app = app, .dpi = @max(96, c.GetDpiForSystem()) };
        var metrics: c.NonClientMetrics = undefined;
        metrics.size = @sizeOf(c.NonClientMetrics);
        const get_metrics = 0x29;
        var font: c.LogFont = .{ .height = -env.px(12) };
        if (c.SystemParametersInfoForDpi(get_metrics, metrics.size, &metrics, 0, env.dpi) != 0) font = metrics.message_font;
        env.font = c.CreateFontIndirectW(&font);
        font.weight = 700;
        env.bold = c.CreateFontIndirectW(&font);
        font.height = @divTrunc(font.height * 13, 10);
        env.title = c.CreateFontIndirectW(&font);
        font.height = -env.px(24);
        const fixed_modern = 0x1 | 0x30;
        font.pitch = fixed_modern;
        font.face = @splat(0);
        @memcpy(font.face[0..8], L("Consolas"));
        env.lcd = c.CreateFontIndirectW(&font);
        env.background = c.CreateSolidBrush(env.windowColor());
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
        input.loop(null);
        // Destroying a window clears the handles of every widget in it.
        for (app.dialogs.items) |dialog| if (dialog.native) |handle| {
            _ = c.DestroyWindow(handle);
        };
        for (app.windows.items) |win| if (win.native) |handle| {
            _ = c.DestroyWindow(handle);
        };
    }

    pub fn quit(self: *Context) void {
        _ = self;
        c.PostQuitMessage(0);
    }

    fn present(self: *Context, win: *Window) !void {
        if (win.native) |existing| {
            _ = c.ShowWindow(existing, 5);
            _ = c.SetForegroundWindow(existing);
            return;
        }
        const env = try self.ready(win.app);
        const options = win.options;
        var style = c.ws_caption | c.ws_sysmenu | c.ws_clip_children;
        if (options.resizable) style |= c.ws_thickframe;
        if (options.minimizable) style |= c.ws_minimize_box;
        if (options.maximizable and options.resizable) style |= c.ws_maximize_box;
        var rect: c.Rect = .{ .right = env.px(@intCast(options.size.width)), .bottom = env.px(@intCast(options.size.height)) };
        _ = c.AdjustWindowRectEx(&rect, style, 0, c.ex_control_parent);
        const title = widgets.wide(self.gpa, options.title);
        defer widgets.freeWide(self.gpa, title);
        const root = try self.gpa.create(Root);
        root.* = .{ .env = env, .owner = .{ .window = win } };
        const use_default: i32 = std.math.minInt(i32);
        const ex_style = c.ex_control_parent | if (options.stay_on_top) c.ex_topmost else 0;
        const hwnd = c.CreateWindowExW(ex_style, root_class, title.ptr, style, use_default, use_default, rect.width(), rect.height(), null, null, c.GetModuleHandleW(null), root) orelse {
            self.gpa.destroy(root);
            return error.Win32CreateFailed;
        };
        win.native = hwnd;
        win.scale = @as(f32, @floatFromInt(@max(96, c.GetDpiForWindow(hwnd)))) / 96;
        const icon = if (win.icon.len > 0) win.icon else options.icon;
        if (icon.len > 0) setWindowIcon(win, icon);
        setWindowContent(win, null);
        _ = c.ShowWindow(hwnd, 5);
        _ = c.UpdateWindow(hwnd);
    }
};
