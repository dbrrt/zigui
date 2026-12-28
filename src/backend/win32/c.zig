//! Declarations for USER32, GDI32, COMCTL32, COMDLG32, SHELL32 and OLE32.

pub const Hwnd = *anyopaque;
pub const Hdc = *anyopaque;
pub const Gdi = *anyopaque;
pub const Bool = i32;
pub const Wide = [*:0]const u16;
pub const Proc = *const fn (Hwnd, u32, usize, isize) callconv(.winapi) isize;
pub const SubclassProc = *const fn (Hwnd, u32, usize, isize, usize, usize) callconv(.winapi) isize;

pub const Point = extern struct { x: i32 = 0, y: i32 = 0 };
pub const Size = extern struct { cx: i32 = 0, cy: i32 = 0 };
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
pub const Msg = extern struct { hwnd: ?Hwnd = null, message: u32 = 0, wp: usize = 0, lp: isize = 0, time: u32 = 0, pt: Point = .{} };
pub const WndClass = extern struct {
    style: u32 = 0,
    proc: Proc,
    class_extra: i32 = 0,
    window_extra: i32 = 0,
    instance: ?*anyopaque = null,
    icon: ?*anyopaque = null,
    cursor: ?*anyopaque = null,
    background: ?Gdi = null,
    menu: ?Wide = null,
    name: Wide,
};
pub const PaintStruct = extern struct { dc: Hdc, erase: Bool, paint: Rect, restore: Bool, update: Bool, reserved: [32]u8 };
pub const LogFont = extern struct {
    height: i32 = 0,
    width: i32 = 0,
    escapement: i32 = 0,
    orientation: i32 = 0,
    weight: i32 = 400,
    italic: u8 = 0,
    underline: u8 = 0,
    strike: u8 = 0,
    charset: u8 = 1,
    out_precision: u8 = 0,
    clip_precision: u8 = 0,
    quality: u8 = 0,
    pitch: u8 = 0,
    face: [32]u16 = @splat(0),
};
pub const NonClientMetrics = extern struct {
    size: u32,
    border: i32,
    scroll: [2]i32,
    caption: [2]i32,
    caption_font: LogFont,
    small_caption: [2]i32,
    small_caption_font: LogFont,
    menu: [2]i32,
    menu_font: LogFont,
    status_font: LogFont,
    message_font: LogFont,
    padded_border: i32,
};
pub const ScrollInfo = extern struct { size: u32 = @sizeOf(ScrollInfo), mask: u32, min: i32 = 0, max: i32 = 0, page: u32 = 0, pos: i32 = 0, track: i32 = 0 };
pub const SystemTime = extern struct { year: u16 = 0, month: u16 = 0, weekday: u16 = 0, day: u16 = 0, hour: u16 = 0, minute: u16 = 0, second: u16 = 0, ms: u16 = 0 };
pub const CreateStruct = extern struct { param: ?*anyopaque };
pub const TrackMouse = extern struct { size: u32 = @sizeOf(TrackMouse), flags: u32, hwnd: Hwnd, hover: u32 = 0 };

pub const NmHdr = extern struct { from: ?Hwnd, id: usize, code: i32 };
pub const NmListView = extern struct { hdr: NmHdr, item: i32, sub: i32, new_state: u32, old_state: u32, changed: u32, at: Point, lparam: isize };
pub const NmUpDown = extern struct { hdr: NmHdr, pos: i32, delta: i32 };
pub const NmKey = extern struct { hdr: NmHdr align(1), vk: u16 align(1), flags: u32 align(1) };
pub const NmCustomDraw = extern struct { hdr: NmHdr, stage: u32, dc: Hdc, rect: Rect, item: usize, state: u32, item_param: isize };
pub const NmListCustomDraw = extern struct { base: NmCustomDraw, text_color: u32, back_color: u32, sub: i32 };
pub const CharRange = extern struct { min: i32, max: i32 };
/// richedit.h packs its structs to four bytes.
pub const EnLink = extern struct { hdr: NmHdr align(4), msg: u32, wp: usize align(4), lp: isize align(4), range: CharRange };
pub const TextRange = extern struct { range: CharRange, text: [*]u16 };
pub const CharFormat = extern struct { size: u32 = @sizeOf(CharFormat), mask: u32, effects: u32 = 0, height: i32 = 0, offset: i32 = 0, color: u32 = 0, charset: u8 = 0, pitch: u8 = 0, face: [32]u16 = @splat(0) };
pub const LvColumn = extern struct { mask: u32, fmt: i32 = 0, cx: i32 = 0, text: ?Wide = null, text_max: i32 = 0, sub: i32 = 0, image: i32 = 0, order: i32 = 0, min: i32 = 0, default: i32 = 0, ideal: i32 = 0 };
pub const LvItem = extern struct { mask: u32 = 0, item: i32 = 0, sub: i32 = 0, state: u32 = 0, state_mask: u32 = 0, text: ?Wide = null, text_max: i32 = 0, image: i32 = 0, lparam: isize = 0, indent: i32 = 0, group: i32 = 0, columns: u32 = 0, column_list: ?*anyopaque = null, column_fmt: ?*anyopaque = null, group_index: i32 = 0 };
pub const LvHit = extern struct { pt: Point, flags: u32 = 0, item: i32 = -1, sub: i32 = 0, group: i32 = 0 };
pub const TvItem = extern struct { mask: u32, item: ?*anyopaque = null, state: u32 = 0, state_mask: u32 = 0, text: ?Wide = null, text_max: i32 = 0, image: i32 = 0, selected_image: i32 = 0, children: i32 = 0, lparam: isize = 0 };
pub const TvInsert = extern struct { parent: ?*anyopaque, after: ?*anyopaque, item: TvItem, integral: i32 = 0, ex_state: u32 = 0, hwnd: ?Hwnd = null, expanded_image: i32 = 0, reserved: i32 = 0 };
pub const NmTreeView = extern struct { hdr: NmHdr, action: u32, old: TvItem, new: TvItem, at: Point };
pub const TvHit = extern struct { pt: Point, flags: u32 = 0, item: ?*anyopaque = null };
pub const TcItem = extern struct { mask: u32, state: u32 = 0, state_mask: u32 = 0, text: ?Wide = null, text_max: i32 = 0, image: i32 = 0, lparam: isize = 0 };
/// The size Windows knew before version 6, which every version accepts.
pub const ToolInfo = extern struct { size: u32 = @offsetOf(ToolInfo, "reserved"), flags: u32, hwnd: ?Hwnd, id: usize, rect: Rect = .{}, instance: ?*anyopaque = null, text: ?Wide = null, lparam: isize = 0, reserved: ?*anyopaque = null };

pub const OpenFileName = extern struct { size: u32 = @sizeOf(OpenFileName), owner: ?Hwnd = null, instance: ?*anyopaque = null, filter: ?Wide = null, custom_filter: ?*anyopaque = null, custom_max: u32 = 0, filter_index: u32 = 0, file: ?[*]u16 = null, file_max: u32 = 0, title: ?*anyopaque = null, title_max: u32 = 0, directory: ?Wide = null, caption: ?Wide = null, flags: u32 = 0, file_offset: u16 = 0, extension_offset: u16 = 0, default_extension: ?Wide = null, data: isize = 0, hook: ?*anyopaque = null, template: ?Wide = null, reserved: ?*anyopaque = null, reserved2: u32 = 0, flags_ex: u32 = 0 };
pub const BrowseInfo = extern struct { owner: ?Hwnd = null, root: ?*anyopaque = null, display: [*]u16, title: ?Wide = null, flags: u32 = 0, callback: ?*anyopaque = null, lparam: isize = 0, image: i32 = 0 };
pub const ChooseColor = extern struct { size: u32 = @sizeOf(ChooseColor), owner: ?Hwnd = null, instance: ?*anyopaque = null, result: u32 = 0, custom: *[16]u32, flags: u32 = 0, data: isize = 0, hook: ?*anyopaque = null, template: ?Wide = null };
pub const ChooseFont = extern struct { size: u32 = @sizeOf(ChooseFont), owner: ?Hwnd = null, dc: ?Hdc = null, font: *LogFont, point_size: i32 = 0, flags: u32 = 0, color: u32 = 0, data: isize = 0, hook: ?*anyopaque = null, template: ?Wide = null, instance: ?*anyopaque = null, style: ?[*]u16 = null, font_type: u16 = 0, padding: u16 = 0, size_min: i32 = 0, size_max: i32 = 0 };
pub const PageSetup = extern struct { size: u32 = @sizeOf(PageSetup), owner: ?Hwnd = null, devmode: ?*anyopaque = null, devnames: ?*anyopaque = null, flags: u32 = 0, paper: Point = .{}, min_margin: Rect = .{}, margin: Rect = .{}, instance: ?*anyopaque = null, data: isize = 0, setup_hook: ?*anyopaque = null, paint_hook: ?*anyopaque = null, template: ?Wide = null, template_handle: ?*anyopaque = null };
pub const PrintDlg = extern struct { size: u32 = @sizeOf(PrintDlg), owner: ?Hwnd = null, devmode: ?*anyopaque = null, devnames: ?*anyopaque = null, dc: ?Hdc = null, flags: u32 = 0, from: u16 = 0, to: u16 = 0, min: u16 = 0, max: u16 = 0, copies: u16 = 1, instance: ?*anyopaque = null, data: isize = 0, print_hook: ?*anyopaque = null, setup_hook: ?*anyopaque = null, template: ?Wide = null, setup_template: ?Wide = null, template_handle: ?*anyopaque = null, setup_handle: ?*anyopaque = null };
/// The start of DEVMODEW, up to the paper size.
pub const DevMode = extern struct { device: [32]u16, version: u16, driver_version: u16, size: u16, extra: u16, fields: u32, orientation: i16, paper_size: i16 };
pub const InitControls = extern struct { size: u32 = @sizeOf(InitControls), classes: u32 };

// Window styles.
pub const ws_child: u32 = 0x40000000;
pub const ws_popup: u32 = 0x80000000;
pub const ws_visible: u32 = 0x10000000;
pub const ws_clip_siblings: u32 = 0x04000000;
pub const ws_clip_children: u32 = 0x02000000;
pub const ws_caption: u32 = 0x00C00000;
pub const ws_border: u32 = 0x00800000;
pub const ws_vscroll: u32 = 0x00200000;
pub const ws_hscroll: u32 = 0x00100000;
pub const ws_sysmenu: u32 = 0x00080000;
pub const ws_thickframe: u32 = 0x00040000;
pub const ws_tabstop: u32 = 0x00010000;
pub const ws_group: u32 = 0x00020000;
pub const ws_minimize_box: u32 = 0x00020000;
pub const ws_maximize_box: u32 = 0x00010000;
pub const ex_control_parent: u32 = 0x00010000;
pub const ex_client_edge: u32 = 0x00000200;
pub const ex_tool_window: u32 = 0x00000080;
pub const ex_topmost: u32 = 0x00000008;

// Messages.
pub const wm_destroy = 0x0002;
pub const wm_size = 0x0005;
pub const wm_setfocus = 0x0007;
pub const wm_killfocus = 0x0008;
pub const wm_setredraw = 0x000B;
pub const wm_settext = 0x000C;
pub const wm_paint = 0x000F;
pub const wm_close = 0x0010;
pub const wm_erase = 0x0014;
pub const wm_activate = 0x0006;
pub const wm_setcursor = 0x0020;
pub const wm_setfont = 0x0030;
pub const wm_notify = 0x004E;
pub const wm_seticon = 0x0080;
pub const wm_nccreate = 0x0081;
pub const wm_ncdestroy = 0x0082;
pub const wm_getdlgcode = 0x0087;
pub const wm_keydown = 0x0100;
pub const wm_keyup = 0x0101;
pub const wm_char = 0x0102;
pub const wm_syskeydown = 0x0104;
pub const wm_syskeyup = 0x0105;
pub const wm_command = 0x0111;
pub const wm_timer = 0x0113;
pub const wm_hscroll = 0x0114;
pub const wm_vscroll = 0x0115;
pub const wm_ctlcolor_edit = 0x0133;
pub const wm_ctlcolor_button = 0x0135;
pub const wm_ctlcolor_static = 0x0138;
pub const wm_mousemove = 0x0200;
pub const wm_lbuttondown = 0x0201;
pub const wm_lbuttonup = 0x0202;
pub const wm_lbuttondblclk = 0x0203;
pub const wm_rbuttondown = 0x0204;
pub const wm_rbuttonup = 0x0205;
pub const wm_mbuttondown = 0x0207;
pub const wm_mbuttonup = 0x0208;
pub const wm_mousewheel = 0x020A;
pub const wm_mousehwheel = 0x020E;
pub const wm_dpichanged = 0x02E0;
pub const wm_printclient = 0x0318;
pub const wm_app = 0x8000;

// Virtual keys.
pub const vk_back = 0x08;
pub const vk_tab = 0x09;
pub const vk_return = 0x0D;
pub const vk_shift = 0x10;
pub const vk_control = 0x11;
pub const vk_menu = 0x12;
pub const vk_escape = 0x1B;
pub const vk_space = 0x20;

pub extern "user32" fn RegisterClassW(*const WndClass) callconv(.winapi) u16;
pub extern "user32" fn CreateWindowExW(u32, Wide, Wide, u32, i32, i32, i32, i32, ?Hwnd, ?*anyopaque, ?*anyopaque, ?*anyopaque) callconv(.winapi) ?Hwnd;
pub extern "user32" fn DefWindowProcW(Hwnd, u32, usize, isize) callconv(.winapi) isize;
pub extern "user32" fn DestroyWindow(Hwnd) callconv(.winapi) Bool;
pub extern "user32" fn ShowWindow(Hwnd, i32) callconv(.winapi) Bool;
pub extern "user32" fn UpdateWindow(Hwnd) callconv(.winapi) Bool;
pub extern "user32" fn EnableWindow(Hwnd, Bool) callconv(.winapi) Bool;
pub extern "user32" fn SetFocus(?Hwnd) callconv(.winapi) ?Hwnd;
pub extern "user32" fn GetFocus() callconv(.winapi) ?Hwnd;
pub extern "user32" fn SetForegroundWindow(Hwnd) callconv(.winapi) Bool;
pub extern "user32" fn GetActiveWindow() callconv(.winapi) ?Hwnd;
pub extern "user32" fn SetWindowPos(Hwnd, ?Hwnd, i32, i32, i32, i32, u32) callconv(.winapi) Bool;
pub extern "user32" fn GetClientRect(Hwnd, *Rect) callconv(.winapi) Bool;
pub extern "user32" fn GetWindowRect(Hwnd, *Rect) callconv(.winapi) Bool;
pub extern "user32" fn AdjustWindowRectEx(*Rect, u32, Bool, u32) callconv(.winapi) Bool;
pub extern "user32" fn MapWindowPoints(?Hwnd, ?Hwnd, [*]Point, u32) callconv(.winapi) i32;
pub extern "user32" fn GetCursorPos(*Point) callconv(.winapi) Bool;
pub extern "user32" fn GetParent(Hwnd) callconv(.winapi) ?Hwnd;
pub extern "user32" fn SetParent(Hwnd, ?Hwnd) callconv(.winapi) ?Hwnd;
pub extern "user32" fn GetAncestor(Hwnd, u32) callconv(.winapi) ?Hwnd;
pub extern "user32" fn IsWindow(?Hwnd) callconv(.winapi) Bool;
pub extern "user32" fn GetWindowLongPtrW(Hwnd, i32) callconv(.winapi) isize;
pub extern "user32" fn SetWindowLongPtrW(Hwnd, i32, isize) callconv(.winapi) isize;
pub extern "user32" fn GetWindowTextLengthW(Hwnd) callconv(.winapi) i32;
pub extern "user32" fn GetWindowTextW(Hwnd, [*]u16, i32) callconv(.winapi) i32;
pub extern "user32" fn SetWindowTextW(Hwnd, Wide) callconv(.winapi) Bool;
pub extern "user32" fn SendMessageW(Hwnd, u32, usize, isize) callconv(.winapi) isize;
pub extern "user32" fn PostMessageW(?Hwnd, u32, usize, isize) callconv(.winapi) Bool;
pub extern "user32" fn PostQuitMessage(i32) callconv(.winapi) void;
pub extern "user32" fn GetMessageW(*Msg, ?Hwnd, u32, u32) callconv(.winapi) Bool;
pub extern "user32" fn PeekMessageW(*Msg, ?Hwnd, u32, u32, u32) callconv(.winapi) Bool;
pub extern "user32" fn TranslateMessage(*const Msg) callconv(.winapi) Bool;
pub extern "user32" fn DispatchMessageW(*const Msg) callconv(.winapi) isize;
pub extern "user32" fn IsDialogMessageW(Hwnd, *Msg) callconv(.winapi) Bool;
pub extern "user32" fn InvalidateRect(Hwnd, ?*const Rect, Bool) callconv(.winapi) Bool;
pub extern "user32" fn BeginPaint(Hwnd, *PaintStruct) callconv(.winapi) ?Hdc;
pub extern "user32" fn EndPaint(Hwnd, *const PaintStruct) callconv(.winapi) Bool;
pub extern "user32" fn GetDC(?Hwnd) callconv(.winapi) ?Hdc;
pub extern "user32" fn ReleaseDC(?Hwnd, Hdc) callconv(.winapi) i32;
pub extern "user32" fn FillRect(Hdc, *const Rect, Gdi) callconv(.winapi) i32;
pub extern "user32" fn FrameRect(Hdc, *const Rect, Gdi) callconv(.winapi) i32;
pub extern "user32" fn DrawTextW(Hdc, [*]const u16, i32, *Rect, u32) callconv(.winapi) i32;
pub extern "user32" fn DrawFrameControl(Hdc, *Rect, u32, u32) callconv(.winapi) Bool;
pub extern "user32" fn GetSysColor(i32) callconv(.winapi) u32;
pub extern "user32" fn GetSystemMetrics(i32) callconv(.winapi) i32;
pub extern "user32" fn SetCapture(Hwnd) callconv(.winapi) ?Hwnd;
pub extern "user32" fn ReleaseCapture() callconv(.winapi) Bool;
pub extern "user32" fn GetCapture() callconv(.winapi) ?Hwnd;
pub extern "user32" fn SetTimer(?Hwnd, usize, u32, ?*anyopaque) callconv(.winapi) usize;
pub extern "user32" fn KillTimer(?Hwnd, usize) callconv(.winapi) Bool;
pub extern "user32" fn LoadCursorW(?*anyopaque, ?*const anyopaque) callconv(.winapi) ?*anyopaque;
pub extern "user32" fn SetCursor(?*anyopaque) callconv(.winapi) ?*anyopaque;
pub extern "user32" fn LoadImageW(?*anyopaque, Wide, u32, i32, i32, u32) callconv(.winapi) ?*anyopaque;
pub extern "user32" fn GetKeyState(i32) callconv(.winapi) i16;
pub extern "user32" fn GetKeyboardState(*[256]u8) callconv(.winapi) Bool;
pub extern "user32" fn ToUnicode(u32, u32, ?*const [256]u8, [*]u16, i32, u32) callconv(.winapi) i32;
pub extern "user32" fn CreatePopupMenu() callconv(.winapi) ?*anyopaque;
pub extern "user32" fn AppendMenuW(*anyopaque, u32, usize, ?Wide) callconv(.winapi) Bool;
pub extern "user32" fn DestroyMenu(*anyopaque) callconv(.winapi) Bool;
pub extern "user32" fn TrackPopupMenu(*anyopaque, u32, i32, i32, i32, Hwnd, ?*const Rect) callconv(.winapi) i32;
pub extern "user32" fn MessageBoxW(?Hwnd, Wide, Wide, u32) callconv(.winapi) i32;
pub extern "user32" fn OpenClipboard(?Hwnd) callconv(.winapi) Bool;
pub extern "user32" fn CloseClipboard() callconv(.winapi) Bool;
pub extern "user32" fn EmptyClipboard() callconv(.winapi) Bool;
pub extern "user32" fn SetClipboardData(u32, ?*anyopaque) callconv(.winapi) ?*anyopaque;
pub extern "user32" fn GetClipboardData(u32) callconv(.winapi) ?*anyopaque;
pub extern "user32" fn SetScrollInfo(Hwnd, i32, *const ScrollInfo, Bool) callconv(.winapi) i32;
pub extern "user32" fn GetScrollInfo(Hwnd, i32, *ScrollInfo) callconv(.winapi) Bool;
pub extern "user32" fn GetDpiForWindow(Hwnd) callconv(.winapi) u32;
pub extern "user32" fn GetDpiForSystem() callconv(.winapi) u32;
pub extern "user32" fn SetProcessDpiAwarenessContext(isize) callconv(.winapi) Bool;
pub extern "user32" fn SystemParametersInfoForDpi(u32, u32, ?*anyopaque, u32, u32) callconv(.winapi) Bool;

pub extern "gdi32" fn CreateFontIndirectW(*const LogFont) callconv(.winapi) ?Gdi;
pub extern "gdi32" fn CreateSolidBrush(u32) callconv(.winapi) ?Gdi;
pub extern "gdi32" fn CreatePen(i32, i32, u32) callconv(.winapi) ?Gdi;
pub extern "gdi32" fn GetStockObject(i32) callconv(.winapi) ?Gdi;
pub extern "gdi32" fn SelectObject(Hdc, Gdi) callconv(.winapi) ?Gdi;
pub extern "gdi32" fn DeleteObject(Gdi) callconv(.winapi) Bool;
pub extern "gdi32" fn SetTextColor(Hdc, u32) callconv(.winapi) u32;
pub extern "gdi32" fn SetBkColor(Hdc, u32) callconv(.winapi) u32;
pub extern "gdi32" fn SetBkMode(Hdc, i32) callconv(.winapi) i32;
pub extern "gdi32" fn Rectangle(Hdc, i32, i32, i32, i32) callconv(.winapi) Bool;
pub extern "gdi32" fn Ellipse(Hdc, i32, i32, i32, i32) callconv(.winapi) Bool;
pub extern "gdi32" fn MoveToEx(Hdc, i32, i32, ?*Point) callconv(.winapi) Bool;
pub extern "gdi32" fn LineTo(Hdc, i32, i32) callconv(.winapi) Bool;
pub extern "gdi32" fn Polyline(Hdc, [*]const Point, i32) callconv(.winapi) Bool;
pub extern "gdi32" fn CreateCompatibleDC(?Hdc) callconv(.winapi) ?Hdc;
pub extern "gdi32" fn CreateCompatibleBitmap(Hdc, i32, i32) callconv(.winapi) ?Gdi;
pub extern "gdi32" fn DeleteDC(Hdc) callconv(.winapi) Bool;
pub extern "gdi32" fn BitBlt(Hdc, i32, i32, i32, i32, Hdc, i32, i32, u32) callconv(.winapi) Bool;
pub extern "gdi32" fn StretchBlt(Hdc, i32, i32, i32, i32, Hdc, i32, i32, i32, i32, u32) callconv(.winapi) Bool;
pub extern "gdi32" fn GetObjectW(Gdi, i32, ?*anyopaque) callconv(.winapi) i32;

pub extern "comctl32" fn InitCommonControlsEx(*const InitControls) callconv(.winapi) Bool;
pub extern "comctl32" fn SetWindowSubclass(Hwnd, SubclassProc, usize, usize) callconv(.winapi) Bool;
pub extern "comctl32" fn RemoveWindowSubclass(Hwnd, SubclassProc, usize) callconv(.winapi) Bool;
pub extern "comctl32" fn DefSubclassProc(Hwnd, u32, usize, isize) callconv(.winapi) isize;

pub extern "comdlg32" fn GetOpenFileNameW(*OpenFileName) callconv(.winapi) Bool;
pub extern "comdlg32" fn GetSaveFileNameW(*OpenFileName) callconv(.winapi) Bool;
pub extern "comdlg32" fn ChooseColorW(*ChooseColor) callconv(.winapi) Bool;
pub extern "comdlg32" fn ChooseFontW(*ChooseFont) callconv(.winapi) Bool;
pub extern "comdlg32" fn PageSetupDlgW(*PageSetup) callconv(.winapi) Bool;
pub extern "comdlg32" fn PrintDlgW(*PrintDlg) callconv(.winapi) Bool;
pub extern "shell32" fn SHBrowseForFolderW(*BrowseInfo) callconv(.winapi) ?*anyopaque;
pub extern "shell32" fn SHGetPathFromIDListW(*anyopaque, [*]u16) callconv(.winapi) Bool;
pub extern "ole32" fn CoTaskMemFree(?*anyopaque) callconv(.winapi) void;

pub extern "kernel32" fn GetModuleHandleW(?Wide) callconv(.winapi) ?*anyopaque;
pub extern "kernel32" fn LoadLibraryW(Wide) callconv(.winapi) ?*anyopaque;
pub extern "kernel32" fn GetTickCount64() callconv(.winapi) u64;
pub extern "kernel32" fn GlobalAlloc(u32, usize) callconv(.winapi) ?*anyopaque;
pub extern "kernel32" fn GlobalFree(?*anyopaque) callconv(.winapi) ?*anyopaque;
pub extern "kernel32" fn GlobalLock(*anyopaque) callconv(.winapi) ?*anyopaque;
pub extern "kernel32" fn GlobalUnlock(*anyopaque) callconv(.winapi) Bool;
