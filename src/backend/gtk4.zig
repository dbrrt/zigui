//! GTK4 backend (Linux). Compiled only with `-Dbackend=gtk4`; requires the
//! GTK4 shared libraries (4.10 or newer) at link time.
//!
//! This file is the backend contract and the application lifecycle:
//!   gtk4/c.zig        declarations for the C libraries
//!   gtk4/widgets.zig  one native peer per widget type
//!   gtk4/draw.zig     peers GTK has no widget for, drawn with cairo
//!   gtk4/input.zig    keys, pointer, focus, wheel, drag, gestures, menus
//!   gtk4/dialogs.zig  dialogs that wait for an answer

const std = @import("std");
const c = @import("gtk4/c.zig");
const widgets = @import("gtk4/widgets.zig");
const input = @import("gtk4/input.zig");
const dialogs = @import("gtk4/dialogs.zig");
const style = @import("gtk4/style.zig");
const Window = @import("../window.zig").Window;
const widget = @import("../widget.zig");
const extra = @import("../extra.zig");
const model = @import("../model.zig");
const App = @import("../app.zig").App;

pub const name = "gtk4";

/// G_APPLICATION_NON_UNIQUE. Without it GApplication registers the app id on
/// the session bus and a second launch does not start its own UI: it asks the
/// already-running instance to activate and then exits. For a UI toolkit,
/// one process owning one set of windows is the predictable behaviour.
const g_application_non_unique: c_uint = 1 << 5;

/// Padding between the window edge and its content, in pixels.
const window_margin: c_int = 12;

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

pub fn setSensitive(handle: *anyopaque, enabled: bool) void {
    c.gtk_widget_set_sensitive(@ptrCast(handle), c.boolean(enabled));
}

pub fn setValid(handle: *anyopaque, valid: bool) void {
    const w: *c.Widget = @ptrCast(handle);
    if (valid) c.gtk_widget_remove_css_class(w, "error") else c.gtk_widget_add_css_class(w, "error");
}

pub fn setTooltip(handle: *anyopaque, tooltip: [:0]const u8) void {
    c.gtk_widget_set_tooltip_text(@ptrCast(handle), if (tooltip.len == 0) null else tooltip.ptr);
}

pub fn grabFocus(handle: *anyopaque) void {
    _ = c.gtk_widget_grab_focus(widgets.innerOf(@ptrCast(handle)));
}

pub fn presentWindow(win: *Window) void {
    const ctx = &win.app.backend_ctx;
    if (ctx.running) ctx.present(win);
}

pub fn hideWindow(win: *Window) void {
    if (win.native) |handle| c.gtk_widget_set_visible(@ptrCast(handle), c.no);
}

pub fn setWindowTitle(win: *Window, title: [:0]const u8) void {
    if (win.native) |handle| c.gtk_window_set_title(@ptrCast(handle), title.ptr);
}

/// GTK4 looks window icons up by theme name; it cannot load one from a file.
pub fn setWindowIcon(win: *Window, icon: [:0]const u8) void {
    const handle = win.native orelse return;
    c.gtk_window_set_icon_name(@ptrCast(handle), if (icon.len == 0) null else icon.ptr);
}

pub fn setWindowContent(win: *Window, previous: ?widget.Widget) void {
    const handle: *c.Widget = @ptrCast(win.native orelse return);
    if (previous) |old| {
        // Taken out first: the new tree may reuse widgets of the old one.
        c.gtk_window_set_child(handle, null);
        widgets.forget(old);
    }
    const root = win.content orelse return c.gtk_window_set_child(handle, null);
    const child = widgets.realize(root);
    widgets.setMargin(child, window_margin + @as(c_int, widgets.marginOf(root)));
    c.gtk_window_set_child(handle, child);
    const default = win.defaultButton();
    c.gtk_window_set_default_widget(handle, if (default) |b| @ptrCast(b.native) else null);
}

pub fn showDialog(dialog: *extra.Dialog) void {
    const app = dialog.app orelse return;
    const ctx = &app.backend_ctx;
    // A dialog opened before `run` is presented once the application is up.
    if (!ctx.running) return;
    if (dialog.native) |existing| return c.gtk_window_present(@ptrCast(existing));

    const window = c.gtk_window_new();
    dialog.native = window;
    c.gtk_window_set_title(window, dialog.title.ptr);
    c.gtk_window_set_modal(window, c.boolean(dialog.modal));
    c.gtk_window_set_transient_for(window, c.gtk_application_get_active_window(ctx.app));
    if (dialog.content) |content| {
        const child = widgets.realize(content);
        widgets.setMargin(child, window_margin + @as(c_int, widgets.marginOf(content)));
        c.gtk_window_set_child(window, child);
    }
    widgets.connect(window, "close-request", &onDialogCloseRequest, dialog);
    c.gtk_window_present(window);
}

pub fn hideDialog(dialog: *extra.Dialog) void {
    const handle = dialog.native orelse return;
    dialog.native = null;
    if (dialog.content) |content| widgets.forget(content);
    c.gtk_window_destroy(@ptrCast(handle));
}

fn onDialogCloseRequest(_: *c.Widget, data: ?*anyopaque) callconv(.c) c.gboolean {
    widgets.cast(extra.Dialog, data).notifyClosed();
    return c.yes;
}

pub fn showSplash(splash: *extra.SplashScreen) void {
    if (splash.native != null or c.gtk_init_check() == c.no) return;
    const window = c.gtk_window_new();
    c.gtk_window_set_decorated(window, c.no);
    c.gtk_window_set_resizable(window, c.no);
    const box = c.gtk_box_new(c.vertical, 8);
    widgets.setMargin(box, 24);
    if (splash.image_path.len > 0) c.gtk_box_append(box, c.gtk_picture_new_for_filename(splash.image_path.ptr));
    if (splash.message.len > 0) c.gtk_box_append(box, c.gtk_label_new(splash.message.ptr));
    c.gtk_window_set_child(window, box);
    c.gtk_window_present(window);
    splash.native = window;
    // The caller is usually about to load something without returning to an
    // event loop, so draw the splash now.
    const deadline = c.g_get_monotonic_time() + 100_000;
    while (c.g_get_monotonic_time() < deadline) {
        if (c.g_main_context_iteration(null, c.no) == c.no) std.Thread.yield() catch {};
    }
}

pub fn hideSplash(splash: *extra.SplashScreen) void {
    const handle = splash.native orelse return;
    splash.native = null;
    c.gtk_window_destroy(@ptrCast(handle));
}

/// Not shown: see "Native limits" in docs/qt-parity.md.
pub fn showTray(_: *extra.SystemTrayIcon) void {}

pub fn hideTray(_: *extra.SystemTrayIcon) void {}

pub fn setClipboard(app: *App, text: []const u8) void {
    const display = c.gdk_display_get_default() orelse return;
    const copy = app.gpa.dupeZ(u8, text) catch return;
    defer app.gpa.free(copy);
    c.gdk_clipboard_set_text(c.gdk_display_get_clipboard(display), copy.ptr);
}

/// Null when this application owns the clipboard, so the caller answers from
/// its own copy instead of asking the display for it.
pub fn getClipboard(app: *App) ?[]const u8 {
    const display = c.gdk_display_get_default() orelse return null;
    const clipboard = c.gdk_display_get_clipboard(display);
    if (c.gdk_clipboard_is_local(clipboard) != c.no) return null;
    return dialogs.readClipboard(app, clipboard);
}

pub fn setPalette(app: *App, palette: model.Palette) void {
    app.backend_ctx.applyPalette(palette);
}

pub const Context = struct {
    gpa: std.mem.Allocator,
    app: *c.Application,
    windows: []const *Window = &.{},
    running: bool = false,
    palette_css: ?*c.CssProvider = null,

    pub fn init(gpa: std.mem.Allocator, app_id: [:0]const u8) !Context {
        const app = c.gtk_application_new(app_id.ptr, g_application_non_unique) orelse
            return error.GtkInitFailed;
        return .{ .gpa = gpa, .app = app };
    }

    pub fn deinit(self: *Context) void {
        if (self.palette_css) |provider| c.g_object_unref(provider);
        c.g_object_unref(self.app);
    }

    pub fn run(self: *Context, windows: []const *Window) !void {
        self.windows = windows;
        widgets.connect(self.app, "activate", &onActivate, self);
        const status = c.g_application_run(self.app, 0, null);
        self.running = false;
        if (windows.len > 0) {
            const app = windows[0].app;
            // GTK destroyed the windows on shutdown. Drop the handles so a
            // later `setText` does not reach a freed widget.
            for (app.windows.items) |win| {
                if (win.content) |root| widgets.forget(root);
                win.native = null;
            }
            for (app.dialogs.items) |dialog| {
                if (dialog.content) |content| widgets.forget(content);
                dialog.native = null;
            }
        }
        if (status != 0) return error.GtkRunFailed;
    }

    pub fn quit(self: *Context) void {
        c.g_application_quit(self.app);
    }

    fn applyPalette(self: *Context, palette: model.Palette) void {
        const display = c.gdk_display_get_default() orelse return;
        const provider = self.palette_css orelse blk: {
            const created = c.gtk_css_provider_new();
            c.gtk_style_context_add_provider_for_display(display, created, style.priority + 1);
            self.palette_css = created;
            break :blk created;
        };
        style.loadPalette(provider, palette);
    }

    fn present(self: *Context, win: *Window) void {
        if (win.native) |existing| return c.gtk_window_present(@ptrCast(existing));
        const options = win.options;
        const window = c.gtk_application_window_new(self.app);
        win.native = window;
        c.gtk_window_set_title(window, options.title.ptr);
        c.gtk_window_set_default_size(window, @intCast(options.size.width), @intCast(options.size.height));
        c.gtk_window_set_resizable(window, c.boolean(options.resizable));
        if (!options.minimizable or !options.maximizable) {
            // The window manager draws the usual title bar and takes no hints
            // from GTK4, so a window without these buttons draws its own.
            const bar = c.gtk_header_bar_new();
            c.gtk_header_bar_set_decoration_layout(bar, if (options.minimizable)
                ":minimize,close"
            else if (options.maximizable) ":maximize,close" else ":close");
            c.gtk_window_set_titlebar(window, bar);
        }
        const icon = if (win.icon.len > 0) win.icon else options.icon;
        if (icon.len > 0) setWindowIcon(win, icon);
        setWindowContent(win, null);
        input.attachWindow(win, window);
        widgets.connect(window, "close-request", &onCloseRequest, win);
        widgets.connect(window, "notify::scale-factor", &onScaleFactor, win);
        c.gtk_window_present(window);
        win.scale = @floatFromInt(c.gtk_widget_get_scale_factor(window));
    }
};

fn onActivate(_: *c.Application, data: ?*anyopaque) callconv(.c) void {
    const self = widgets.cast(Context, data);
    const display = c.gdk_display_get_default() orelse return;
    style.install(display);
    self.running = true;
    if (self.windows.len == 0) return;
    const app = self.windows[0].app;
    if (!std.meta.eql(app.palette, model.Palette{})) self.applyPalette(app.palette);
    if (app.clipboard_text.len > 0) setClipboard(app, app.clipboard_text);
    for (self.windows) |win| if (win.visible) self.present(win);
    for (app.dialogs.items) |dialog| if (dialog.open_flag) showDialog(dialog);
}

fn onCloseRequest(_: *c.Widget, data: ?*anyopaque) callconv(.c) c.gboolean {
    // `requestClose` hides the window. Returning true keeps GTK from
    // destroying it, so `show` can bring it back.
    _ = widgets.cast(Window, data).requestClose();
    return c.yes;
}

fn onScaleFactor(window: *c.Widget, _: ?*anyopaque, data: ?*anyopaque) callconv(.c) void {
    widgets.cast(Window, data).scale = @floatFromInt(c.gtk_widget_get_scale_factor(window));
}
