//! Cocoa backend (macOS). Talks to AppKit through the Objective-C runtime so
//! the rest of the toolkit stays backend-agnostic.

const std = @import("std");
const Window = @import("../window.zig").Window;
const widget = @import("../widget.zig");
const extra = @import("../extra.zig");
const model = @import("../model.zig");
const kind = @import("../kind.zig");
const App = @import("../app.zig").App;

pub const name = "cocoa";

const Id = ?*anyopaque;
const Sel = ?*anyopaque;
const Class = ?*anyopaque;

extern fn objc_getClass(name: [*:0]const u8) Class;
extern fn sel_registerName(name: [*:0]const u8) Sel;
extern fn objc_msgSend() void;
extern fn objc_allocateClassPair(superclass: Class, name: [*:0]const u8, extra_bytes: usize) Class;
extern fn objc_registerClassPair(cls: Class) void;
extern fn class_addMethod(cls: Class, name: Sel, imp: *const anyopaque, types: [*:0]const u8) bool;
extern fn objc_setAssociatedObject(object: Id, key: *const anyopaque, value: Id, policy: usize) void;
extern fn objc_getAssociatedObject(object: Id, key: *const anyopaque) Id;

var assoc_key: u8 = 0;
var target_class: Class = null;
var delegate_class: Class = null;

fn cls(class_name: [*:0]const u8) Class {
    return objc_getClass(class_name);
}
fn sel(sel_name: [*:0]const u8) Sel {
    return sel_registerName(sel_name);
}

fn msg(obj: Id, selector: Sel) Id {
    const f: *const fn (Id, Sel) callconv(.c) Id = @ptrCast(&objc_msgSend);
    return f(obj, selector);
}
fn msg1(obj: Id, selector: Sel, a: Id) Id {
    const f: *const fn (Id, Sel, Id) callconv(.c) Id = @ptrCast(&objc_msgSend);
    return f(obj, selector, a);
}
fn msgBool(obj: Id, selector: Sel, value: bool) void {
    const f: *const fn (Id, Sel, i8) callconv(.c) void = @ptrCast(&objc_msgSend);
    f(obj, selector, if (value) 1 else 0);
}
fn msgI64(obj: Id, selector: Sel, value: i64) void {
    const f: *const fn (Id, Sel, i64) callconv(.c) void = @ptrCast(&objc_msgSend);
    f(obj, selector, value);
}
fn msgF64(obj: Id, selector: Sel, value: f64) void {
    const f: *const fn (Id, Sel, f64) callconv(.c) void = @ptrCast(&objc_msgSend);
    f(obj, selector, value);
}
fn msgU64(obj: Id, selector: Sel, value: u64) Id {
    const f: *const fn (Id, Sel, u64) callconv(.c) Id = @ptrCast(&objc_msgSend);
    return f(obj, selector, value);
}
fn getF64(obj: Id, selector: Sel) f64 {
    const f: *const fn (Id, Sel) callconv(.c) f64 = @ptrCast(&objc_msgSend);
    return f(obj, selector);
}
fn getI64(obj: Id, selector: Sel) i64 {
    const f: *const fn (Id, Sel) callconv(.c) i64 = @ptrCast(&objc_msgSend);
    return f(obj, selector);
}

const NSRect = extern struct {
    x: f64,
    y: f64,
    w: f64,
    h: f64,
};

fn msgRect(obj: Id, selector: Sel, rect: NSRect, style: u64, backing: u64, defer_flag: bool) Id {
    const f: *const fn (Id, Sel, NSRect, u64, u64, i8) callconv(.c) Id = @ptrCast(&objc_msgSend);
    return f(obj, selector, rect, style, backing, if (defer_flag) 1 else 0);
}

fn nsstring(text: [*:0]const u8) Id {
    const f: *const fn (Class, Sel, [*:0]const u8) callconv(.c) Id = @ptrCast(&objc_msgSend);
    return f(cls("NSString"), sel("stringWithUTF8String:"), text);
}

fn nsstringSlice(text: []const u8) Id {
    var buf: [512]u8 = undefined;
    const len = @min(text.len, buf.len - 1);
    @memcpy(buf[0..len], text[0..len]);
    buf[len] = 0;
    return nsstring(@ptrCast(&buf));
}

fn utf8(str: Id) []const u8 {
    if (str == null) return "";
    const f: *const fn (Id, Sel) callconv(.c) ?[*:0]const u8 = @ptrCast(&objc_msgSend);
    const ptr = f(str, sel("UTF8String")) orelse return "";
    return std.mem.span(ptr);
}

fn ensureClasses() void {
    if (target_class != null) return;
    const target = objc_allocateClassPair(cls("NSObject"), "ZigUITarget", 0);
    _ = class_addMethod(target, sel("onClick:"), @ptrCast(&onClick), "v@:@");
    _ = class_addMethod(target, sel("onToggle:"), @ptrCast(&onToggle), "v@:@");
    _ = class_addMethod(target, sel("onText:"), @ptrCast(&onText), "v@:@");
    _ = class_addMethod(target, sel("onSlide:"), @ptrCast(&onSlide), "v@:@");
    _ = class_addMethod(target, sel("onSelect:"), @ptrCast(&onSelect), "v@:@");
    objc_registerClassPair(target);
    target_class = target;

    const delegate = objc_allocateClassPair(cls("NSObject"), "ZigUIWindowDelegate", 0);
    _ = class_addMethod(delegate, sel("windowShouldClose:"), @ptrCast(&onShouldClose), "c@:@");
    objc_registerClassPair(delegate);
    delegate_class = delegate;
}

var ptr_map_keys: [256]usize = [_]usize{0} ** 256;
var ptr_map_vals: [256]?*anyopaque = [_]?*anyopaque{null} ** 256;

fn remember(obj: Id, value: *anyopaque) void {
    const key = @intFromPtr(obj);
    for (&ptr_map_keys, 0..) |*slot, i| {
        if (slot.* == 0 or slot.* == key) {
            slot.* = key;
            ptr_map_vals[i] = value;
            return;
        }
    }
}

fn lookup(obj: Id) ?*anyopaque {
    const key = @intFromPtr(obj);
    for (ptr_map_keys, 0..) |slot, i| {
        if (slot == key) return ptr_map_vals[i];
    }
    return null;
}

fn makeTarget(widget_ptr: *anyopaque) Id {
    ensureClasses();
    const obj = msg(msg(target_class, sel("alloc")), sel("init"));
    if (obj) |target| remember(target, widget_ptr);
    return obj;
}

fn widgetFrom(sender: Id) ?*anyopaque {
    return lookup(sender);
}

fn onClick(_: Id, _: Sel, sender: Id) callconv(.c) void {
    const ptr = widgetFrom(sender) orelse return;
    const tag: *const widget.Widget = @ptrCast(@alignCast(ptr));
    switch (tag.*) {
        .button => |b| b.click(),
        .tool_button => |b| b.click(),
        .round_button => |b| b.click(),
        .command_link => |b| b.click(),
        .tab_button => |b| b.click(),
        else => {},
    }
}

fn onToggle(_: Id, _: Sel, sender: Id) callconv(.c) void {
    const ptr = widgetFrom(sender) orelse return;
    const tag: *const widget.Widget = @ptrCast(@alignCast(ptr));
    const state = getI64(sender, sel("state")) != 0;
    switch (tag.*) {
        .checkbox => |c| c.notifyToggled(state),
        .toggle_switch => |s| s.notifyToggled(state),
        else => {},
    }
}

fn onText(_: Id, _: Sel, sender: Id) callconv(.c) void {
    const ptr = widgetFrom(sender) orelse return;
    const tag: *const widget.Widget = @ptrCast(@alignCast(ptr));
    const text = utf8(msg(sender, sel("stringValue")));
    switch (tag.*) {
        .text_input => |t| t.notifyChanged(text),
        .text_area => |t| t.notifyChanged(text),
        .search_field => |t| t.notifyChanged(text),
        .text_edit => |t| t.notifyChanged(text),
        else => {},
    }
}

fn onSlide(_: Id, _: Sel, sender: Id) callconv(.c) void {
    const ptr = widgetFrom(sender) orelse return;
    const tag: *const widget.Widget = @ptrCast(@alignCast(ptr));
    const value = getF64(sender, sel("doubleValue"));
    switch (tag.*) {
        .slider => |s| s.notifyValue(value),
        .dial => |s| s.notifyValue(value),
        .scroll_bar => |s| s.notifyValue(value),
        .spin_box => |s| s.notifyValue(@intFromFloat(value)),
        .double_spin_box => |s| s.notifyValue(value),
        else => {},
    }
}

fn onSelect(_: Id, _: Sel, sender: Id) callconv(.c) void {
    const ptr = widgetFrom(sender) orelse return;
    const tag: *const widget.Widget = @ptrCast(@alignCast(ptr));
    const index: usize = @intCast(getI64(sender, sel("indexOfSelectedItem")));
    switch (tag.*) {
        .dropdown => |d| d.notifySelected(index),
        .font_combo => |d| d.notifySelected(index),
        else => {},
    }
}

fn onShouldClose(_: Id, _: Sel, sender: Id) callconv(.c) i8 {
    const ptr = lookup(sender) orelse return 1;
    const win: *Window = @ptrCast(@alignCast(ptr));
    return if (win.requestClose()) 1 else 0;
}

fn bind(view: Id, node: widget.Widget) void {
    const boxed = std.heap.page_allocator.create(widget.Widget) catch return;
    boxed.* = node;
    const target = makeTarget(boxed);
    _ = msg1(view, sel("setTarget:"), target);
}

pub fn setLabelText(label: *widget.Label, text: [:0]const u8) void {
    if (label.native) |handle| _ = msg1(@ptrCast(handle), sel("setStringValue:"), nsstring(text.ptr));
}
pub fn setInputText(input: *widget.TextInput, text: [:0]const u8) void {
    if (input.native) |handle| _ = msg1(@ptrCast(handle), sel("setStringValue:"), nsstring(text.ptr));
}
pub fn setTextAreaText(area: *widget.TextArea, text: [:0]const u8) void {
    if (area.native) |handle| _ = msg1(@ptrCast(handle), sel("setString:"), nsstring(text.ptr));
}
pub fn setCheckboxChecked(box: *widget.Checkbox, checked: bool) void {
    if (box.native) |handle| msgI64(@ptrCast(handle), sel("setState:"), if (checked) 1 else 0);
}
pub fn setRadioSelected(group: *widget.RadioGroup, index: usize) void {
    if (index >= group.option_natives.len) return;
    if (group.option_natives[index]) |handle| msgI64(@ptrCast(handle), sel("setState:"), 1);
}
pub fn setDropdownSelected(menu: *widget.Dropdown, index: usize) void {
    if (menu.native) |handle| msgI64(@ptrCast(handle), sel("selectItemAtIndex:"), @intCast(index));
}
pub fn setSliderValue(scale: *widget.Slider, value: f64) void {
    if (scale.native) |handle| msgF64(@ptrCast(handle), sel("setDoubleValue:"), value);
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
    msgBool(@ptrCast(native_handle), sel("setEnabled:"), enabled);
}
pub fn setValid(native_handle: *anyopaque, valid: bool) void {
    _ = native_handle;
    _ = valid;
}
pub fn setTooltip(native_handle: *anyopaque, tooltip: [:0]const u8) void {
    _ = msg1(@ptrCast(native_handle), sel("setToolTip:"), nsstring(tooltip.ptr));
}
pub fn grabFocus(native_handle: *anyopaque) void {
    _ = native_handle;
}
pub fn hideWindow(win: *Window) void {
    if (win.native) |handle| _ = msg1(@ptrCast(handle), sel("orderOut:"), null);
}
pub fn appendBoxChild(box: *widget.Box, child: widget.Widget) void {
    if (box.native) |handle| _ = msg1(@ptrCast(handle), sel("addArrangedSubview:"), realize(child));
}
pub fn removeBoxChild(box: *widget.Box, child: widget.Widget) void {
    if (box.native) |handle| {
        if (widget.nativeOf(child)) |native_child| {
            _ = msg1(@ptrCast(native_child), sel("removeFromSuperview"), null);
            _ = handle;
        }
    }
}
pub fn appendFormRow(form: *widget.Form, row: widget.Form.Row) void {
    if (form.native) |handle| {
        if (!row.span) _ = msg1(@ptrCast(handle), sel("addArrangedSubview:"), msg1(msg(cls("NSTextField"), sel("alloc")), sel("init")));
        _ = msg1(@ptrCast(handle), sel("addArrangedSubview:"), realize(row.field));
    }
}
pub fn removeFormRow(form: *widget.Form, index: usize) void {
    _ = form;
    _ = index;
}
pub fn pushWidget(node: widget.Widget) void {
    switch (node) {
        .toggle_switch => |s| if (s.native) |h| msgI64(@ptrCast(h), sel("setState:"), if (s.checked) 1 else 0),
        .spin_box => |s| if (s.native) |h| msgF64(@ptrCast(h), sel("setDoubleValue:"), @floatFromInt(s.value)),
        .double_spin_box => |s| if (s.native) |h| msgF64(@ptrCast(h), sel("setDoubleValue:"), s.value),
        .search_field => |s| {
            if (s.native) |h| _ = msg1(@ptrCast(h), sel("setStringValue:"), nsstring(s.value.ptr));
        },
        .progress_bar => |p| if (p.native) |h| msgF64(@ptrCast(h), sel("setDoubleValue:"), p.value),
        else => {},
    }
}
pub fn showDialog(dialog: *extra.Dialog) void {
    dialog.native = dialog;
}
pub fn hideDialog(dialog: *extra.Dialog) void {
    dialog.native = null;
}
pub fn setWindowTitle(win: *Window, title: [:0]const u8) void {
    if (win.native) |handle| _ = msg1(@ptrCast(handle), sel("setTitle:"), nsstring(title.ptr));
}
pub fn setWindowIcon(win: *Window, icon: [:0]const u8) void {
    _ = win;
    _ = icon;
}
var clipboard_buf: [1024]u8 = undefined;
var clipboard_len: usize = 0;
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
    const pb = msg(cls("NSPasteboard"), sel("generalPasteboard"));
    _ = msg(pb, sel("clearContents"));
    _ = msg1(pb, sel("setString:forType:"), nsstringSlice(text));
    const n = @min(text.len, clipboard_buf.len);
    @memcpy(clipboard_buf[0..n], text[0..n]);
    clipboard_len = n;
}
pub fn getClipboard(app: *App) ?[]const u8 {
    _ = app;
    const pb = msg(cls("NSPasteboard"), sel("generalPasteboard"));
    const str = msg1(pb, sel("stringForType:"), nsstring("public.utf8-plain-text"));
    const text = utf8(str);
    if (text.len == 0) return if (clipboard_len == 0) null else clipboard_buf[0..clipboard_len];
    return text;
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

fn labelView(text: [:0]const u8) Id {
    const field = msg(msg(cls("NSTextField"), sel("alloc")), sel("init"));
    _ = msg1(field, sel("setStringValue:"), nsstring(text.ptr));
    msgBool(field, sel("setBezeled:"), false);
    msgBool(field, sel("setDrawsBackground:"), false);
    msgBool(field, sel("setEditable:"), false);
    msgBool(field, sel("setSelectable:"), false);
    return field;
}

fn realize(node: widget.Widget) Id {
    const view: Id = switch (node) {
        .label => |l| blk: {
            const v = labelView(l.text);
            if (l.wrap) msgI64(v, sel("setMaximumNumberOfLines:"), 0);
            l.native = v;
            break :blk v;
        },
        .button => |b| blk: {
            const v = msg(msg(cls("NSButton"), sel("alloc")), sel("init"));
            _ = msg1(v, sel("setTitle:"), nsstring(b.label.ptr));
            msgI64(v, sel("setBezelStyle:"), 1);
            bind(v, node);
            _ = msg1(v, sel("setAction:"), sel("onClick:"));
            b.native = v;
            break :blk v;
        },
        .text_input => |t| blk: {
            const class_name: [*:0]const u8 = if (t.password or t.echo == .password) "NSSecureTextField" else "NSTextField";
            const v = msg(msg(cls(class_name), sel("alloc")), sel("init"));
            if (t.placeholder.len > 0) _ = msg1(v, sel("setPlaceholderString:"), nsstring(t.placeholder.ptr));
            if (t.value.len > 0) _ = msg1(v, sel("setStringValue:"), nsstring(t.value.ptr));
            if (t.read_only) msgBool(v, sel("setEditable:"), false);
            bind(v, node);
            _ = msg1(v, sel("setAction:"), sel("onText:"));
            t.native = v;
            break :blk v;
        },
        .text_area => |t| blk: {
            const v = msg(msg(cls("NSTextView"), sel("alloc")), sel("init"));
            if (t.value.len > 0) _ = msg1(v, sel("setString:"), nsstring(t.value.ptr));
            t.native = v;
            break :blk v;
        },
        .checkbox => |c| blk: {
            const v = msg(msg(cls("NSButton"), sel("alloc")), sel("init"));
            _ = msg1(v, sel("setTitle:"), nsstring(c.label.ptr));
            msgI64(v, sel("setButtonType:"), 3);
            msgI64(v, sel("setState:"), if (c.checked) 1 else 0);
            bind(v, node);
            _ = msg1(v, sel("setAction:"), sel("onToggle:"));
            c.native = v;
            break :blk v;
        },
        .radio_group => |g| blk: {
            const stack = msg(msg(cls("NSStackView"), sel("alloc")), sel("init"));
            msgI64(stack, sel("setOrientation:"), 1);
            for (g.items, 0..) |item, i| {
                const radio = msg(msg(cls("NSButton"), sel("alloc")), sel("init"));
                _ = msg1(radio, sel("setTitle:"), nsstring(item.ptr));
                msgI64(radio, sel("setButtonType:"), 4);
                if (g.selected) |selected| {
                    if (selected == i) msgI64(radio, sel("setState:"), 1);
                }
                g.option_natives[i] = radio;
                _ = msg1(stack, sel("addArrangedSubview:"), radio);
            }
            g.native = stack;
            break :blk stack;
        },
        .dropdown => |d| blk: {
            const v = msg(msg(cls("NSPopUpButton"), sel("alloc")), sel("init"));
            for (d.items) |item| _ = msg1(v, sel("addItemWithTitle:"), nsstring(item.ptr));
            msgI64(v, sel("selectItemAtIndex:"), @intCast(d.selected));
            bind(v, node);
            _ = msg1(v, sel("setAction:"), sel("onSelect:"));
            d.native = v;
            break :blk v;
        },
        .slider => |s| blk: {
            const v = msg(msg(cls("NSSlider"), sel("alloc")), sel("init"));
            msgF64(v, sel("setMinValue:"), s.min);
            msgF64(v, sel("setMaxValue:"), s.max);
            msgF64(v, sel("setDoubleValue:"), s.value);
            bind(v, node);
            _ = msg1(v, sel("setAction:"), sel("onSlide:"));
            s.native = v;
            break :blk v;
        },
        .date_picker => |p| blk: {
            const v = labelView("date");
            p.native = v;
            break :blk v;
        },
        .time_picker => |p| blk: {
            const v = labelView("time");
            p.native = v;
            break :blk v;
        },
        .date_time_picker => |p| blk: {
            const v = labelView("datetime");
            p.native = v;
            break :blk v;
        },
        .box => |bx| blk: {
            const stack = msg(msg(cls("NSStackView"), sel("alloc")), sel("init"));
            msgI64(stack, sel("setOrientation:"), if (bx.orientation == .vertical) 1 else 0);
            msgF64(stack, sel("setSpacing:"), @floatFromInt(bx.spacing));
            for (bx.children) |child| _ = msg1(stack, sel("addArrangedSubview:"), realize(child));
            bx.native = stack;
            break :blk stack;
        },
        .form => |f| blk: {
            const stack = msg(msg(cls("NSStackView"), sel("alloc")), sel("init"));
            msgI64(stack, sel("setOrientation:"), 1);
            for (f.rows) |row| {
                const line = msg(msg(cls("NSStackView"), sel("alloc")), sel("init"));
                msgI64(line, sel("setOrientation:"), 0);
                if (!row.span) _ = msg1(line, sel("addArrangedSubview:"), labelView(row.label));
                _ = msg1(line, sel("addArrangedSubview:"), realize(row.field));
                _ = msg1(stack, sel("addArrangedSubview:"), line);
            }
            f.native = stack;
            break :blk stack;
        },
        .toggle_switch => |s| blk: {
            const v = msg(msg(cls("NSSwitch"), sel("alloc")), sel("init"));
            msgI64(v, sel("setState:"), if (s.checked) 1 else 0);
            bind(v, node);
            _ = msg1(v, sel("setAction:"), sel("onToggle:"));
            s.native = v;
            break :blk v;
        },
        .spin_box => |s| blk: {
            const v = msg(msg(cls("NSTextField"), sel("alloc")), sel("init"));
            msgF64(v, sel("setDoubleValue:"), @floatFromInt(s.value));
            bind(v, node);
            _ = msg1(v, sel("setAction:"), sel("onSlide:"));
            s.native = v;
            break :blk v;
        },
        .progress_bar => |p| blk: {
            const v = msg(msg(cls("NSProgressIndicator"), sel("alloc")), sel("init"));
            msgF64(v, sel("setMinValue:"), p.min);
            msgF64(v, sel("setMaxValue:"), p.max);
            msgF64(v, sel("setDoubleValue:"), p.value);
            p.native = v;
            break :blk v;
        },
        .search_field => |s| blk: {
            const v = msg(msg(cls("NSSearchField"), sel("alloc")), sel("init"));
            if (s.value.len > 0) _ = msg1(v, sel("setStringValue:"), nsstring(s.value.ptr));
            bind(v, node);
            _ = msg1(v, sel("setAction:"), sel("onText:"));
            s.native = v;
            break :blk v;
        },
        .busy_indicator => |b| blk: {
            const v = msg(msg(cls("NSProgressIndicator"), sel("alloc")), sel("init"));
            msgI64(v, sel("setStyle:"), 1);
            if (b.running) _ = msg1(v, sel("startAnimation:"), null);
            b.native = v;
            break :blk v;
        },
        inline else => |w| blk: {
            const stack = msg(msg(cls("NSStackView"), sel("alloc")), sel("init"));
            msgI64(stack, sel("setOrientation:"), 1);
            if (@hasField(@TypeOf(w.*), "native")) w.native = stack;
            const Ctx = struct {
                stack: Id,
                fn visit(s: Id, child: widget.Widget) void {
                    _ = msg1(s, sel("addArrangedSubview:"), realize(child));
                }
            };
            widget.forEachChild(node, stack, Ctx.visit);
            break :blk stack;
        },
    };
    const tip = widget.tooltipOf(node);
    if (tip.len > 0) {
        if (view) |v| setTooltip(v, tip);
    }
    if (!widget.enabledOf(node)) {
        if (view) |v| setSensitive(v, false);
    }
    return view;
}

pub const Context = struct {
    gpa: std.mem.Allocator,
    app: Id = null,
    windows: []const *Window = &.{},

    pub fn init(gpa: std.mem.Allocator, app_id: [:0]const u8) !Context {
        _ = app_id;
        const nsapp = msg(cls("NSApplication"), sel("sharedApplication"));
        msgI64(nsapp, sel("setActivationPolicy:"), 0);
        return .{ .gpa = gpa, .app = nsapp };
    }

    pub fn deinit(self: *Context) void {
        _ = self;
    }

    pub fn run(self: *Context, windows: []const *Window) !void {
        self.windows = windows;
        ensureClasses();
        const delegate = msg(msg(delegate_class, sel("alloc")), sel("init"));
        for (windows) |win| {
            if (!win.visible) continue;
            var style: u64 = 1 | 2 | 4; // titled, closable, miniaturizable
            if (win.options.resizable) style |= 8;
            const rect = NSRect{
                .x = 200,
                .y = 200,
                .w = @floatFromInt(win.options.size.width),
                .h = @floatFromInt(win.options.size.height),
            };
            const allocated = msg(cls("NSWindow"), sel("alloc"));
            if (allocated == null) return error.CocoaWindowFailed;
            const nswin = msgRect(allocated, sel("initWithContentRect:styleMask:backing:defer:"), rect, style, 2, false);
            if (nswin == null) return error.CocoaWindowFailed;
            _ = msg1(nswin, sel("setTitle:"), nsstring(win.options.title.ptr));
            if (nswin) |window_obj| remember(window_obj, win);
            _ = msg1(nswin, sel("setDelegate:"), delegate);
            if (win.content) |root| _ = msg1(nswin, sel("setContentView:"), realize(root));
            _ = msg1(nswin, sel("makeKeyAndOrderFront:"), null);
            win.native = nswin;
            win.scale = 1;
        }
        _ = msgBool(self.app, sel("activateIgnoringOtherApps:"), true);
        _ = msg(self.app, sel("run"));
    }

    pub fn quit(self: *Context) void {
        _ = msg1(self.app, sel("stop:"), null);
        const event = msgU64(msgU64(cls("NSEvent"), sel("otherEventWithType:location:modifierFlags:timestamp:windowNumber:context:subtype:data1:data2:"), 0), sel("otherEventWithType:location:modifierFlags:timestamp:windowNumber:context:subtype:data1:data2:"), 0);
        _ = event;
        _ = msg1(self.app, sel("abortModal"), null);
    }
};
