//! Win32 backend. Realizes the widget tree with USER32/COMCTL32 windows.

const std = @import("std");
const Window = @import("../window.zig").Window;
const widget = @import("../widget.zig");
const extra = @import("../extra.zig");
const model = @import("../model.zig");
const kind = @import("../kind.zig");
const App = @import("../app.zig").App;

pub const name = "win32";

const HWND = ?*anyopaque;
const HINSTANCE = ?*anyopaque;
const WPARAM = usize;
const LPARAM = isize;
const LRESULT = isize;
const UINT = u32;
const BOOL = i32;

const WS_OVERLAPPEDWINDOW: u32 = 0x00CF0000;
const WS_VISIBLE: u32 = 0x10000000;
const WS_CHILD: u32 = 0x40000000;
const WS_TABSTOP: u32 = 0x00010000;
const WS_BORDER: u32 = 0x00800000;
const BS_PUSHBUTTON: u32 = 0;
const BS_AUTOCHECKBOX: u32 = 0x00000003;
const BS_AUTORADIOBUTTON: u32 = 0x00000009;
const ES_AUTOHSCROLL: u32 = 0x0080;
const ES_PASSWORD: u32 = 0x0020;
const ES_MULTILINE: u32 = 0x0004;
const CBS_DROPDOWNLIST: u32 = 0x0003;
const SW_SHOW: i32 = 5;
const SW_HIDE: i32 = 0;
const WM_DESTROY: UINT = 0x0002;
const WM_CLOSE: UINT = 0x0010;
const WM_COMMAND: UINT = 0x0111;
const WM_HSCROLL: UINT = 0x0114;
const BN_CLICKED: u16 = 0;
const EN_CHANGE: u16 = 0x0300;
const CBN_SELCHANGE: u16 = 1;
const GWLP_USERDATA: i32 = -21;

extern "user32" fn RegisterClassW(wc: *const WNDCLASSW) u16;
extern "user32" fn CreateWindowExW(ex: u32, class: [*:0]const u16, title: [*:0]const u16, style: u32, x: i32, y: i32, w: i32, h: i32, parent: HWND, menu: ?*anyopaque, inst: HINSTANCE, param: ?*anyopaque) HWND;
extern "user32" fn DefWindowProcW(hwnd: HWND, msg: UINT, wp: WPARAM, lp: LPARAM) LRESULT;
extern "user32" fn ShowWindow(hwnd: HWND, cmd: i32) BOOL;
extern "user32" fn UpdateWindow(hwnd: HWND) BOOL;
extern "user32" fn GetMessageW(msg: *MSG, hwnd: HWND, min: UINT, max: UINT) BOOL;
extern "user32" fn TranslateMessage(msg: *const MSG) BOOL;
extern "user32" fn DispatchMessageW(msg: *const MSG) LRESULT;
extern "user32" fn PostQuitMessage(code: i32) void;
extern "user32" fn DestroyWindow(hwnd: HWND) BOOL;
extern "user32" fn SetWindowTextW(hwnd: HWND, text: [*:0]const u16) BOOL;
extern "user32" fn GetWindowTextW(hwnd: HWND, buf: [*]u16, max: i32) i32;
extern "user32" fn EnableWindow(hwnd: HWND, enable: BOOL) BOOL;
extern "user32" fn SetWindowLongPtrW(hwnd: HWND, index: i32, value: isize) isize;
extern "user32" fn GetWindowLongPtrW(hwnd: HWND, index: i32) isize;
extern "user32" fn SendMessageW(hwnd: HWND, msg: UINT, wp: WPARAM, lp: LPARAM) LRESULT;
extern "user32" fn GetModuleHandleW(name: ?[*:0]const u16) HINSTANCE;
extern "kernel32" fn MultiByteToWideChar(cp: UINT, flags: u32, src: [*]const u8, cb: i32, dst: ?[*]u16, cch: i32) i32;

const WNDCLASSW = extern struct {
    style: UINT = 0,
    lpfnWndProc: *const fn (HWND, UINT, WPARAM, LPARAM) callconv(.c) LRESULT,
    cbClsExtra: i32 = 0,
    cbWndExtra: i32 = 0,
    hInstance: HINSTANCE = null,
    hIcon: ?*anyopaque = null,
    hCursor: ?*anyopaque = null,
    hbrBackground: ?*anyopaque = null,
    lpszMenuName: ?[*:0]const u16 = null,
    lpszClassName: [*:0]const u16,
};

const MSG = extern struct {
    hwnd: HWND = null,
    message: UINT = 0,
    wParam: WPARAM = 0,
    lParam: LPARAM = 0,
    time: u32 = 0,
    pt_x: i32 = 0,
    pt_y: i32 = 0,
};

var class_registered = false;
var next_id: u16 = 100;
var id_map: [512]?*anyopaque = [_]?*anyopaque{null} ** 512;
var windows_open: u32 = 0;

fn utf16(text: []const u8, buf: []u16) [:0]const u16 {
    const n = MultiByteToWideChar(65001, 0, text.ptr, @intCast(text.len), buf.ptr, @intCast(buf.len - 1));
    const len: usize = if (n < 0) 0 else @intCast(n);
    buf[len] = 0;
    return buf[0..len :0];
}

fn allocId(ptr: *anyopaque) u16 {
    const id = next_id;
    next_id +%= 1;
    if (id < id_map.len) id_map[id] = ptr;
    return id;
}

fn wndProc(hwnd: HWND, msg: UINT, wp: WPARAM, lp: LPARAM) callconv(.c) LRESULT {
    switch (msg) {
        WM_CLOSE => {
            const raw = GetWindowLongPtrW(hwnd, GWLP_USERDATA);
            if (raw != 0) {
                const win: *Window = @ptrFromInt(@as(usize, @intCast(raw)));
                if (!win.requestClose()) return 0;
            }
            _ = DestroyWindow(hwnd);
            return 0;
        },
        WM_DESTROY => {
            if (windows_open > 0) windows_open -= 1;
            if (windows_open == 0) PostQuitMessage(0);
            return 0;
        },
        WM_COMMAND => {
            const id: u16 = @truncate(wp);
            const code: u16 = @truncate(wp >> 16);
            if (id < id_map.len) {
                if (id_map[id]) |ptr| dispatchCommand(ptr, code, lp);
            }
            return 0;
        },
        else => return DefWindowProcW(hwnd, msg, wp, lp),
    }
}

fn dispatchCommand(ptr: *anyopaque, code: u16, lp: LPARAM) void {
    const node: *widget.Widget = @ptrCast(@alignCast(ptr));
    switch (node.*) {
        .button => |b| if (code == BN_CLICKED) b.click(),
        .checkbox => |c| if (code == BN_CLICKED) c.toggle(),
        .text_input => |t| if (code == EN_CHANGE) {
            var wide: [256]u16 = undefined;
            const hwnd: HWND = @ptrFromInt(@as(usize, @bitCast(lp)));
            const n = GetWindowTextW(hwnd, &wide, wide.len);
            var utf8_buf: [512]u8 = undefined;
            const converted = std.unicode.utf16LeToUtf8(&utf8_buf, wide[0..@intCast(n)]) catch return;
            t.notifyChanged(utf8_buf[0..converted]);
        },
        .dropdown => |d| if (code == CBN_SELCHANGE) {
            const hwnd: HWND = @ptrFromInt(@as(usize, @bitCast(lp)));
            const index = SendMessageW(hwnd, 0x0147, 0, 0); // CB_GETCURSEL
            if (index >= 0) d.notifySelected(@intCast(index));
        },
        else => {},
    }
}

fn ensureClass() void {
    if (class_registered) return;
    const class_name = [_:0]u16{ 'z', 'i', 'g', 'u', 'i' };
    const wc = WNDCLASSW{
        .lpfnWndProc = wndProc,
        .hInstance = GetModuleHandleW(null),
        .lpszClassName = &class_name,
        .hbrBackground = @ptrFromInt(6),
    };
    _ = RegisterClassW(&wc);
    class_registered = true;
}

fn createChild(parent: HWND, class: [*:0]const u16, title: []const u8, style: u32, x: i32, y: *i32, w: i32, h: i32, id: u16) HWND {
    var wide: [256]u16 = undefined;
    const text = utf16(title, &wide);
    const hwnd = CreateWindowExW(0, class, text.ptr, WS_CHILD | WS_VISIBLE | style, x, y.*, w, h, parent, @ptrFromInt(id), GetModuleHandleW(null), null);
    y.* += h + 8;
    return hwnd;
}

fn realize(parent: HWND, node: widget.Widget, y: *i32) void {
    const static_cls = [_:0]u16{ 'S', 'T', 'A', 'T', 'I', 'C' };
    const button_cls = [_:0]u16{ 'B', 'U', 'T', 'T', 'O', 'N' };
    const edit_cls = [_:0]u16{ 'E', 'D', 'I', 'T' };
    const combo_cls = [_:0]u16{ 'C', 'O', 'M', 'B', 'O', 'B', 'O', 'X' };
    switch (node) {
        .label => |l| {
            const hwnd = createChild(parent, &static_cls, l.text, 0, 12, y, 360, 22, 0);
            l.native = hwnd;
        },
        .button => |b| {
            const boxed = std.heap.page_allocator.create(widget.Widget) catch return;
            boxed.* = node;
            const id = allocId(boxed);
            const hwnd = createChild(parent, &button_cls, b.label, BS_PUSHBUTTON | WS_TABSTOP, 12, y, 120, 28, id);
            b.native = hwnd;
        },
        .text_input => |t| {
            const boxed = std.heap.page_allocator.create(widget.Widget) catch return;
            boxed.* = node;
            const id = allocId(boxed);
            var style: u32 = ES_AUTOHSCROLL | WS_BORDER | WS_TABSTOP;
            if (t.password or t.echo == .password) style |= ES_PASSWORD;
            const hwnd = createChild(parent, &edit_cls, t.value, style, 12, y, 240, 24, id);
            t.native = hwnd;
        },
        .text_area => |t| {
            const hwnd = createChild(parent, &edit_cls, t.value, ES_MULTILINE | WS_BORDER | WS_TABSTOP, 12, y, 360, 80, 0);
            t.native = hwnd;
        },
        .checkbox => |c| {
            const boxed = std.heap.page_allocator.create(widget.Widget) catch return;
            boxed.* = node;
            const id = allocId(boxed);
            const hwnd = createChild(parent, &button_cls, c.label, BS_AUTOCHECKBOX | WS_TABSTOP, 12, y, 240, 24, id);
            c.native = hwnd;
        },
        .radio_group => |g| {
            for (g.items, 0..) |item, i| {
                const hwnd = createChild(parent, &button_cls, item, BS_AUTORADIOBUTTON | WS_TABSTOP, 12, y, 240, 24, 0);
                g.option_natives[i] = hwnd;
            }
            g.native = parent;
        },
        .dropdown => |d| {
            const boxed = std.heap.page_allocator.create(widget.Widget) catch return;
            boxed.* = node;
            const id = allocId(boxed);
            const hwnd = createChild(parent, &combo_cls, "", CBS_DROPDOWNLIST | WS_TABSTOP, 12, y, 240, 120, id);
            for (d.items) |item| {
                var wide: [256]u16 = undefined;
                const text = utf16(item, &wide);
                _ = SendMessageW(hwnd, 0x0143, 0, @bitCast(@intFromPtr(text.ptr))); // CB_ADDSTRING
            }
            _ = SendMessageW(hwnd, 0x014E, d.selected, 0); // CB_SETCURSEL
            d.native = hwnd;
        },
        .slider => |s| {
            const hwnd = createChild(parent, &static_cls, "slider", 0, 12, y, 240, 24, 0);
            s.native = hwnd;
        },
        .box => |bx| {
            bx.native = parent;
            for (bx.children) |child| realize(parent, child, y);
        },
        .form => |f| {
            f.native = parent;
            for (f.rows) |row| {
                if (!row.span) {
                    _ = createChild(parent, &static_cls, row.label, 0, 12, y, 120, 22, 0);
                    y.* -= 30;
                }
                realize(parent, row.field, y);
            }
        },
        inline else => |w| {
            if (@hasField(@TypeOf(w.*), "native")) w.native = parent;
            const Ctx = struct {
                parent: HWND,
                y: *i32,
                fn visit(ctx: *@This(), child: widget.Widget) void {
                    realize(ctx.parent, child, ctx.y);
                }
            };
            var ctx = Ctx{ .parent = parent, .y = y };
            widget.forEachChild(node, &ctx, Ctx.visit);
        },
    }
}

pub fn setLabelText(label: *widget.Label, text: [:0]const u8) void {
    if (label.native) |handle| {
        var wide: [256]u16 = undefined;
        _ = SetWindowTextW(@ptrCast(handle), utf16(text, &wide).ptr);
    }
}
pub fn setInputText(input: *widget.TextInput, text: [:0]const u8) void {
    if (input.native) |handle| {
        var wide: [256]u16 = undefined;
        _ = SetWindowTextW(@ptrCast(handle), utf16(text, &wide).ptr);
    }
}
pub fn setTextAreaText(area: *widget.TextArea, text: [:0]const u8) void {
    if (area.native) |handle| {
        var wide: [512]u16 = undefined;
        _ = SetWindowTextW(@ptrCast(handle), utf16(text, &wide).ptr);
    }
}
pub fn setCheckboxChecked(box: *widget.Checkbox, checked: bool) void {
    if (box.native) |handle| _ = SendMessageW(@ptrCast(handle), 0x00F1, if (checked) 1 else 0, 0);
}
pub fn setRadioSelected(group: *widget.RadioGroup, index: usize) void {
    if (index < group.option_natives.len) {
        if (group.option_natives[index]) |handle| _ = SendMessageW(@ptrCast(handle), 0x00F1, 1, 0);
    }
}
pub fn setDropdownSelected(menu: *widget.Dropdown, index: usize) void {
    if (menu.native) |handle| _ = SendMessageW(@ptrCast(handle), 0x014E, index, 0);
}
pub fn setSliderValue(scale: *widget.Slider, value: f64) void {
    _ = scale;
    _ = value;
}
pub fn setDate(picker: *widget.DatePicker, year: u16, month: u8, day: u8) void {
    _ = picker;
    _ = year;
    _ = month;
    _ = day;
}
pub fn setTime(picker: *widget.TimePicker, hour: u8, minute: u8, second: u8) void {
    _ = picker;
    _ = hour;
    _ = minute;
    _ = second;
}
pub fn setDateTime(picker: *widget.DateTimePicker, year: u16, month: u8, day: u8, hour: u8, minute: u8, second: u8) void {
    _ = picker;
    _ = year;
    _ = month;
    _ = day;
    _ = hour;
    _ = minute;
    _ = second;
}
pub fn setSensitive(native_handle: *anyopaque, enabled: bool) void {
    _ = EnableWindow(@ptrCast(native_handle), if (enabled) 1 else 0);
}
pub fn setValid(native_handle: *anyopaque, valid: bool) void {
    _ = native_handle;
    _ = valid;
}
pub fn setTooltip(native_handle: *anyopaque, tooltip: [:0]const u8) void {
    _ = native_handle;
    _ = tooltip;
}
pub fn grabFocus(native_handle: *anyopaque) void {
    _ = native_handle;
}
pub fn hideWindow(win: *Window) void {
    if (win.native) |handle| _ = ShowWindow(@ptrCast(handle), SW_HIDE);
}
pub fn appendBoxChild(box: *widget.Box, child: widget.Widget) void {
    if (box.native) |handle| {
        var y: i32 = 12;
        realize(@ptrCast(handle), child, &y);
    }
}
pub fn removeBoxChild(box: *widget.Box, child: widget.Widget) void {
    _ = box;
    if (widget.nativeOf(child)) |handle| _ = ShowWindow(@ptrCast(handle), SW_HIDE);
}
pub fn appendFormRow(form: *widget.Form, row: widget.Form.Row) void {
    if (form.native) |handle| {
        var y: i32 = 12;
        realize(@ptrCast(handle), row.field, &y);
    }
}
pub fn removeFormRow(form: *widget.Form, index: usize) void {
    _ = form;
    _ = index;
}
pub fn pushWidget(node: widget.Widget) void {
    _ = node;
}
pub fn showDialog(dialog: *extra.Dialog) void {
    dialog.native = dialog;
}
pub fn hideDialog(dialog: *extra.Dialog) void {
    dialog.native = null;
}
pub fn setWindowTitle(win: *Window, title: [:0]const u8) void {
    if (win.native) |handle| {
        var wide: [256]u16 = undefined;
        _ = SetWindowTextW(@ptrCast(handle), utf16(title, &wide).ptr);
    }
}
pub fn setWindowIcon(win: *Window, icon: [:0]const u8) void {
    _ = win;
    _ = icon;
}
pub fn presentWindow(win: *Window) void {
    _ = win;
}
pub fn setWindowContent(win: *Window, _: ?widget.Widget) void {
    _ = win;
}
pub fn showSplash(splash: *extra.SplashScreen) void {
    _ = splash;
}
pub fn hideSplash(splash: *extra.SplashScreen) void {
    _ = splash;
}
pub fn setClipboard(app: *App, text: []const u8) void {
    _ = app;
    _ = text;
}
pub fn getClipboard(app: *App) ?[]const u8 {
    _ = app;
    return null;
}
pub fn inputInt(app: *App, prompt: []const u8) ?i32 {
    _ = app;
    _ = prompt;
    return null;
}
pub fn inputItem(app: *App, items: []const [:0]const u8) ?usize {
    _ = app;
    _ = items;
    return null;
}
pub fn colorDialog(app: *App) ?model.Color {
    _ = app;
    return null;
}
pub fn fontDialog(app: *App) ?model.FontChoice {
    _ = app;
    return null;
}
pub fn printDialog(app: *App) ?[:0]const u8 {
    _ = app;
    return null;
}
pub fn pageSetupDialog(app: *App) ?[:0]const u8 {
    _ = app;
    return null;
}
pub fn setPalette(app: *App, palette: model.Palette) void {
    _ = app;
    _ = palette;
}
pub fn messageBox(app: *App, kind_tag: kind.MessageKind, text: []const u8) kind.DialogButton {
    _ = app;
    _ = kind_tag;
    _ = text;
    return .cancel;
}
pub fn inputText(app: *App, prompt: []const u8) ?[]const u8 {
    _ = app;
    _ = prompt;
    return null;
}
pub fn fileDialog(app: *App, mode: kind.FileDialogMode) ?[:0]const u8 {
    _ = app;
    _ = mode;
    return null;
}

pub const Context = struct {
    gpa: std.mem.Allocator,

    pub fn init(gpa: std.mem.Allocator, app_id: [:0]const u8) !Context {
        _ = app_id;
        ensureClass();
        return .{ .gpa = gpa };
    }

    pub fn deinit(self: *Context) void {
        _ = self;
    }

    pub fn run(self: *Context, windows: []const *Window) !void {
        _ = self;
        ensureClass();
        const class_name = [_:0]u16{ 'z', 'i', 'g', 'u', 'i' };
        for (windows) |win| {
            if (!win.visible) continue;
            var title_buf: [256]u16 = undefined;
            const title = utf16(win.options.title, &title_buf);
            var style = WS_OVERLAPPEDWINDOW | WS_VISIBLE;
            if (!win.options.resizable) style &= ~@as(u32, 0x00040000); // WS_THICKFRAME
            const hwnd = CreateWindowExW(0, &class_name, title.ptr, style, 200, 200, @intCast(win.options.size.width), @intCast(win.options.size.height), null, null, GetModuleHandleW(null), null);
            if (hwnd == null) return error.Win32CreateFailed;
            _ = SetWindowLongPtrW(hwnd, GWLP_USERDATA, @intCast(@intFromPtr(win)));
            var y: i32 = 12;
            if (win.content) |root| realize(hwnd, root, &y);
            _ = ShowWindow(hwnd, SW_SHOW);
            _ = UpdateWindow(hwnd);
            win.native = hwnd;
            win.scale = 1;
            windows_open += 1;
        }
        var msg: MSG = .{};
        while (GetMessageW(&msg, null, 0, 0) > 0) {
            _ = TranslateMessage(&msg);
            _ = DispatchMessageW(&msg);
        }
    }

    pub fn quit(self: *Context) void {
        _ = self;
        PostQuitMessage(0);
    }
};
