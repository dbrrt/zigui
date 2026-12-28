//! Dialogs that block until the user answers. Null or `.cancel` means the
//! user backed out or the dialog could not open.

const std = @import("std");
const c = @import("c.zig");
const widgets = @import("widgets.zig");
const input = @import("input.zig");
const App = @import("../../app.zig").App;
const model = @import("../../model.zig");
const kind = @import("../../kind.zig");
const L = widgets.L;

pub fn messageBox(app: *App, kind_tag: kind.MessageKind, text: []const u8) kind.DialogButton {
    const copy = widgets.wide(app.gpa, text);
    defer widgets.freeWide(app.gpa, copy);
    const yes_no_cancel = 0x3;
    const flags: u32 = switch (kind_tag) {
        .information => 0x40,
        .question => 0x20 | yes_no_cancel,
        .warning => 0x30,
    };
    return switch (c.MessageBoxW(c.GetActiveWindow(), copy.ptr, L(""), flags)) {
        1 => .ok,
        6 => .yes,
        7 => .no,
        else => .cancel,
    };
}

/// A small window with one field and OK and Cancel buttons.
const Prompt = struct {
    done: bool = false,
    accepted: bool = false,
    field: c.Hwnd = undefined,

    fn proc(hwnd: c.Hwnd, msg: u32, wp: usize, lp: isize) callconv(.winapi) isize {
        if (msg == c.wm_nccreate) {
            const create: *const c.CreateStruct = @ptrFromInt(@as(usize, @bitCast(lp)));
            _ = c.SetWindowLongPtrW(hwnd, -21, @bitCast(@intFromPtr(create.param)));
        }
        const raw = c.GetWindowLongPtrW(hwnd, -21);
        if (raw != 0) {
            const self: *Prompt = @ptrFromInt(@as(usize, @bitCast(raw)));
            const id_ok = 1;
            const id_cancel = 2;
            switch (msg) {
                c.wm_close => {
                    self.done = true;
                    return 0;
                },
                // IsDialogMessage sends these for Enter and Escape as well.
                c.wm_command => switch (wp & 0xFFFF) {
                    id_ok => {
                        self.accepted = true;
                        self.done = true;
                        return 0;
                    },
                    id_cancel => {
                        self.done = true;
                        return 0;
                    },
                    else => {},
                },
                else => {},
            }
        }
        return c.DefWindowProcW(hwnd, msg, wp, lp);
    }

    /// The answer is read by `read` before the window goes away.
    fn ask(app: *App, prompt: []const u8, class: c.Wide, style: u32, initial: []const u8, items: []const [:0]const u8, comptime T: type, read: fn (*App, c.Hwnd) ?T) ?T {
        const env = app.backend_ctx.env orelse return null;
        const name = L("zigui.prompt");
        const color_face_brush: c.Gdi = @ptrFromInt(16);
        _ = c.RegisterClassW(&.{ .proc = &proc, .instance = c.GetModuleHandleW(null), .name = name, .background = color_face_brush, .cursor = c.LoadCursorW(null, @ptrFromInt(32512)) });
        const owner = c.GetActiveWindow();
        var self: Prompt = .{};
        const label = widgets.measureText(env, env.font, prompt, env.px(300));
        const pad = env.px(12);
        const line = widgets.measureText(env, env.font, "X", 0).cy + env.px(10);
        const width = env.px(324);
        const height = (if (prompt.len > 0) label.cy + pad else 0) + 2 * line + 3 * pad;
        const frame = c.ws_popup | c.ws_caption | c.ws_sysmenu;
        var rect: c.Rect = .{ .right = width, .bottom = height };
        _ = c.AdjustWindowRectEx(&rect, frame, 0, 0);
        const window = c.CreateWindowExW(c.ex_control_parent, name, L(""), frame, env.px(200), env.px(200), rect.width(), rect.height(), owner, null, c.GetModuleHandleW(null), &self) orelse return null;
        defer _ = c.DestroyWindow(window);

        var y = pad;
        if (prompt.len > 0) {
            _ = add(env, window, L("STATIC"), prompt, 0, pad, y, width - 2 * pad, label.cy, 0);
            y += label.cy + pad;
        }
        const list_room: i32 = if (items.len > 0) 200 else 0;
        self.field = add(env, window, class, initial, style | c.ws_tabstop, pad, y, width - 2 * pad, line + list_room, 0) orelse return null;
        for (items) |item| {
            const copy = widgets.wide(app.gpa, item);
            defer widgets.freeWide(app.gpa, copy);
            _ = c.SendMessageW(self.field, 0x143, 0, @bitCast(@intFromPtr(copy.ptr)));
        }
        if (items.len > 0) _ = c.SendMessageW(self.field, 0x14E, 0, 0);
        y += line + pad;
        const wide_button = env.px(80);
        const default_button = 1;
        _ = add(env, window, L("BUTTON"), "OK", c.ws_tabstop | default_button, width - 2 * (wide_button + pad), y, wide_button, line, 1);
        _ = add(env, window, L("BUTTON"), "Cancel", c.ws_tabstop, width - wide_button - pad, y, wide_button, line, 2);

        if (owner) |o| _ = c.EnableWindow(o, 0);
        _ = c.ShowWindow(window, 5);
        _ = c.SetFocus(self.field);
        input.loop(&self.done);
        // Before the window goes, or Windows activates another application.
        if (owner) |o| _ = c.EnableWindow(o, 1);
        return if (self.accepted) read(app, self.field) else null;
    }

    fn add(env: *widgets.Env, parent: c.Hwnd, class: c.Wide, text: []const u8, style: u32, x: i32, y: i32, w: i32, h: i32, id: usize) ?c.Hwnd {
        const copy = widgets.wide(env.gpa, text);
        defer widgets.freeWide(env.gpa, copy);
        const edge: u32 = if (id == 0 and style != 0) c.ex_client_edge else 0;
        const hwnd = c.CreateWindowExW(edge, class, copy.ptr, c.ws_child | c.ws_visible | style, x, y, w, h, parent, @ptrFromInt(id), c.GetModuleHandleW(null), null) orelse return null;
        if (env.font) |font| _ = c.SendMessageW(hwnd, c.wm_setfont, @intFromPtr(font), 0);
        return hwnd;
    }
};

const auto_hscroll = 0x80;

pub fn inputText(app: *App, prompt: []const u8) ?[]const u8 {
    return Prompt.ask(app, prompt, L("EDIT"), auto_hscroll, "", &.{}, []const u8, struct {
        fn read(a: *App, field: c.Hwnd) ?[]const u8 {
            return widgets.getText(a.arena(), field) catch null;
        }
    }.read);
}

/// Anything that is not a whole number counts as a cancel.
pub fn inputInt(app: *App, prompt: []const u8) ?i32 {
    return Prompt.ask(app, prompt, L("EDIT"), auto_hscroll, "0", &.{}, i32, struct {
        fn read(a: *App, field: c.Hwnd) ?i32 {
            const text = widgets.getText(a.gpa, field) catch return null;
            defer a.gpa.free(text);
            return std.fmt.parseInt(i32, std.mem.trim(u8, text, " "), 10) catch null;
        }
    }.read);
}

pub fn inputItem(app: *App, items: []const [:0]const u8) ?usize {
    if (items.len == 0) return null;
    const drop_down_list = 0x3 | c.ws_vscroll;
    return Prompt.ask(app, "", L("COMBOBOX"), drop_down_list, "", items, usize, struct {
        fn read(_: *App, field: c.Hwnd) ?usize {
            const index = c.SendMessageW(field, 0x147, 0, 0);
            return if (index < 0) null else @intCast(index);
        }
    }.read);
}

fn utf8(app: *App, buf: []const u16) ?[:0]const u8 {
    const length = std.mem.indexOfScalar(u16, buf, 0) orelse return null;
    return std.unicode.utf16LeToUtf8AllocZ(app.arena(), buf[0..length]) catch null;
}

pub fn fileDialog(app: *App, mode: kind.FileDialogMode) ?[:0]const u8 {
    var path: [4096]u16 = undefined;
    path[0] = 0;
    if (mode == .directory) {
        const only_folders_new_style = 0x1 | 0x40;
        var info: c.BrowseInfo = .{ .owner = c.GetActiveWindow(), .display = &path, .flags = only_folders_new_style };
        const item = c.SHBrowseForFolderW(&info) orelse return null;
        defer c.CoTaskMemFree(item);
        return if (c.SHGetPathFromIDListW(item, &path) != 0) utf8(app, &path) else null;
    }
    const keep_directory = 0x8;
    const explorer = 0x80000;
    const must_exist = 0x1000 | 0x800;
    const ask_overwrite = 0x2;
    var info: c.OpenFileName = .{
        .owner = c.GetActiveWindow(),
        .file = &path,
        .file_max = path.len,
        .flags = keep_directory | explorer | if (mode == .open) @as(u32, must_exist) else ask_overwrite,
    };
    const accepted = if (mode == .open) c.GetOpenFileNameW(&info) else c.GetSaveFileNameW(&info);
    return if (accepted != 0) utf8(app, &path) else null;
}

pub fn colorDialog(app: *App) ?model.Color {
    _ = app;
    var custom: [16]u32 = @splat(0xFFFFFF);
    const full_open = 0x2;
    var info: c.ChooseColor = .{ .owner = c.GetActiveWindow(), .custom = &custom, .flags = full_open };
    if (c.ChooseColorW(&info) == 0) return null;
    return .{ .r = @truncate(info.result), .g = @truncate(info.result >> 8), .b = @truncate(info.result >> 16) };
}

pub fn fontDialog(app: *App) ?model.FontChoice {
    var font: c.LogFont = .{};
    const screen_fonts = 0x1;
    var info: c.ChooseFont = .{ .owner = c.GetActiveWindow(), .font = &font, .flags = screen_fonts };
    if (c.ChooseFontW(&info) == 0) return null;
    return .{
        .family = utf8(app, &font.face) orelse return null,
        .size = std.math.lossyCast(u16, @divTrunc(info.point_size, 10)),
        .bold = font.weight >= 600,
        .italic = font.italic != 0,
    };
}

/// `App` reports the paper a dialog was accepted with.
pub fn pageSetupDialog(app: *App) ?[:0]const u8 {
    const hundredths_of_mm = 0x8;
    var info: c.PageSetup = .{ .owner = c.GetActiveWindow(), .flags = hundredths_of_mm };
    if (c.PageSetupDlgW(&info) == 0) return null;
    defer freeDevice(info.devmode, info.devnames);
    if (paperOf(info.devmode)) |paper| return paper;
    return std.fmt.allocPrintSentinel(app.arena(), "{d} × {d} mm", .{ @divTrunc(info.paper.x, 100), @divTrunc(info.paper.y, 100) }, 0) catch null;
}

pub fn printDialog(app: *App) ?[:0]const u8 {
    _ = app;
    var info: c.PrintDlg = .{ .owner = c.GetActiveWindow() };
    if (c.PrintDlgW(&info) == 0) return null;
    defer freeDevice(info.devmode, info.devnames);
    return paperOf(info.devmode) orelse "Default";
}

fn freeDevice(mode: ?*anyopaque, names: ?*anyopaque) void {
    if (mode) |m| _ = c.GlobalFree(m);
    if (names) |n| _ = c.GlobalFree(n);
}

fn paperOf(handle: ?*anyopaque) ?[:0]const u8 {
    const memory = handle orelse return null;
    const mode: *const c.DevMode = @ptrCast(@alignCast(c.GlobalLock(memory) orelse return null));
    defer _ = c.GlobalUnlock(memory);
    const has_paper_size = 0x2;
    if (mode.fields & has_paper_size == 0) return null;
    return switch (mode.paper_size) {
        1 => "Letter",
        5 => "Legal",
        8 => "A3",
        9 => "A4",
        11 => "A5",
        else => null,
    };
}

const unicode_text = 13;

pub fn setClipboard(app: *App, text: []const u8) void {
    const copy = widgets.wide(app.gpa, text);
    defer widgets.freeWide(app.gpa, copy);
    if (c.OpenClipboard(null) == 0) return;
    defer _ = c.CloseClipboard();
    _ = c.EmptyClipboard();
    const movable = 0x2;
    const memory = c.GlobalAlloc(movable, (copy.len + 1) * 2) orelse return;
    const target: [*]u16 = @ptrCast(@alignCast(c.GlobalLock(memory) orelse return));
    @memcpy(target[0..copy.len], copy);
    target[copy.len] = 0;
    _ = c.GlobalUnlock(memory);
    // Windows owns the memory once it has accepted it.
    if (c.SetClipboardData(unicode_text, memory) == null) _ = c.GlobalFree(memory);
}

pub fn getClipboard(app: *App) ?[]const u8 {
    if (c.OpenClipboard(null) == 0) return null;
    defer _ = c.CloseClipboard();
    const memory = c.GetClipboardData(unicode_text) orelse return "";
    const source: [*:0]const u16 = @ptrCast(@alignCast(c.GlobalLock(memory) orelse return null));
    defer _ = c.GlobalUnlock(memory);
    return std.unicode.utf16LeToUtf8Alloc(app.arena(), std.mem.span(source)) catch null;
}
