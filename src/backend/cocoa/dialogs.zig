//! Dialogs that block until the user answers. Null or `.cancel` means the
//! user backed out or the dialog could not open.

const std = @import("std");
const o = @import("objc");
const widgets = @import("widgets.zig");
const App = @import("../../app.zig").App;
const model = @import("../../model.zig");
const kind = @import("../../kind.zig");
const Id = o.Id;
const Obj = o.Obj;
const send = o.send;

/// Result of the leftmost button of an alert; the next ones count up.
const first_button = 1000;

pub fn messageBox(_: *App, kind_tag: kind.MessageKind, text: []const u8) kind.DialogButton {
    const alert = o.make("NSAlert");
    send(void, alert, "setMessageText:", .{o.string(text)});
    const warning = 0;
    const informational = 1;
    send(void, alert, "setAlertStyle:", .{@as(u64, if (kind_tag == .warning) warning else informational)});
    if (kind_tag != .question) {
        _ = send(Id, alert, "addButtonWithTitle:", .{o.string("OK")});
        return if (send(i64, alert, "runModal", .{}) == first_button) .ok else .cancel;
    }
    for ([_][]const u8{ "Yes", "No", "Cancel" }) |title| _ = send(Id, alert, "addButtonWithTitle:", .{o.string(title)});
    return switch (send(i64, alert, "runModal", .{})) {
        first_button => .yes,
        first_button + 1 => .no,
        else => .cancel,
    };
}

/// An alert with `field` in it. True for OK.
fn ask(prompt: []const u8, field: Obj) bool {
    const alert = o.make("NSAlert");
    send(void, alert, "setMessageText:", .{o.string(prompt)});
    send(void, alert, "setAccessoryView:", .{field});
    for ([_][]const u8{ "OK", "Cancel" }) |title| _ = send(Id, alert, "addButtonWithTitle:", .{o.string(title)});
    const window = send(Id, alert, "window", .{});
    send(void, window, "setInitialFirstResponder:", .{field});
    return send(i64, alert, "runModal", .{}) == first_button;
}

fn textField(initial: []const u8) Obj {
    const field = o.make("NSTextField");
    send(void, field, "setFrame:", .{o.Rect{ .w = 260, .h = 24 }});
    widgets.setText(field, initial);
    return field;
}

pub fn inputText(app: *App, prompt: []const u8) ?[]const u8 {
    const field = textField("");
    if (!ask(prompt, field)) return null;
    return app.arena().dupe(u8, widgets.getText(field)) catch null;
}

/// Anything that is not a whole number counts as a cancel.
pub fn inputInt(_: *App, prompt: []const u8) ?i32 {
    const field = textField("0");
    if (!ask(prompt, field)) return null;
    return std.fmt.parseInt(i32, std.mem.trim(u8, widgets.getText(field), " "), 10) catch null;
}

pub fn inputItem(_: *App, items: []const [:0]const u8) ?usize {
    if (items.len == 0) return null;
    const field = o.make("NSPopUpButton");
    send(void, field, "setFrame:", .{o.Rect{ .w = 260, .h = 26 }});
    const menu = send(Id, field, "menu", .{});
    for (items) |item| _ = send(Id, menu, "addItemWithTitle:action:keyEquivalent:", .{ o.string(item), null, o.string("") });
    send(void, field, "selectItemAtIndex:", .{0});
    if (!ask("Choose an item", field)) return null;
    const index = send(i64, field, "indexOfSelectedItem", .{});
    return if (index < 0) null else @intCast(index);
}

const accepted = 1;

pub fn fileDialog(app: *App, mode: kind.FileDialogMode) ?[:0]const u8 {
    const saving = mode == .save;
    const panel = if (saving)
        send(Id, o.class("NSSavePanel"), "savePanel", .{})
    else
        send(Id, o.class("NSOpenPanel"), "openPanel", .{});
    if (!saving) {
        send(void, panel, "setCanChooseFiles:", .{mode == .open});
        send(void, panel, "setCanChooseDirectories:", .{mode == .directory});
        send(void, panel, "setAllowsMultipleSelection:", .{false});
    }
    if (send(i64, panel, "runModal", .{}) != accepted) return null;
    const path = if (o.responds(panel, "URL"))
        send(Id, send(Id, panel, "URL", .{}), "path", .{})
    else
        send(Id, panel, "filename", .{});
    return app.arena().dupeZ(u8, o.slice(path)) catch null;
}

/// Runs a panel that is made to float beside its document. OK and Cancel are
/// ours; closing it cancels.
fn runPanel(app: *App, panel: Obj) bool {
    const env = app.backend_ctx.ready(app) catch return false;
    const row = o.make("NSView");
    send(void, row, "setFrame:", .{o.Rect{ .w = 200, .h = 36 }});
    for ([_][]const u8{ "Cancel", "OK" }, 0..) |title, i| {
        const button = o.make("NSButton");
        send(void, button, "setTitle:", .{o.string(title)});
        send(void, button, "setBezelStyle:", .{@as(u64, 1)});
        send(void, button, "setFrame:", .{o.Rect{ .x = 8 + 94 * @as(f64, @floatFromInt(i)), .y = 4, .w = 90, .h = 28 }});
        send(void, button, "setTarget:", .{env.target});
        send(void, button, "setAction:", .{o.sel("endModal:")});
        send(void, button, "setTag:", .{@as(i64, @intCast(i))});
        send(void, row, "addSubview:", .{button});
    }
    send(void, panel, "setAccessoryView:", .{row});
    defer send(void, panel, "setAccessoryView:", .{null});
    const before = send(Id, panel, "delegate", .{});
    send(void, panel, "setDelegate:", .{env.target});
    defer send(void, panel, "setDelegate:", .{before});
    const application = send(Id, o.class("NSApplication"), "sharedApplication", .{});
    const code = send(i64, application, "runModalForWindow:", .{panel});
    send(void, panel, "orderOut:", .{null});
    return code == accepted;
}

pub fn colorDialog(app: *App) ?model.Color {
    const panel = send(Id, o.class("NSColorPanel"), "sharedColorPanel", .{}) orelse return null;
    if (!runPanel(app, panel)) return null;
    const bits = widgets.colorBits(send(Id, panel, "color", .{})) orelse return null;
    return .{ .r = @truncate(bits), .g = @truncate(bits >> 8), .b = @truncate(bits >> 16) };
}

pub fn fontDialog(app: *App) ?model.FontChoice {
    const env = app.backend_ctx.ready(app) catch return null;
    const manager = send(Id, o.class("NSFontManager"), "sharedFontManager", .{});
    const panel = send(Id, manager, "fontPanel:", .{true}) orelse return null;
    send(void, panel, "setPanelFont:isMultiple:", .{ env.font, false });
    if (!runPanel(app, panel)) return null;
    const font = send(Id, panel, "panelConvertFont:", .{env.font}) orelse return null;
    const traits = send(u64, manager, "traitsOfFont:", .{font});
    return .{
        .family = app.arena().dupeZ(u8, o.slice(send(Id, font, "familyName", .{}))) catch return null,
        .size = std.math.lossyCast(u16, @round(send(f64, font, "pointSize", .{}))),
        .bold = traits & 2 != 0,
        .italic = traits & 1 != 0,
    };
}

/// `App` reports the paper a dialog was accepted with.
pub fn pageSetupDialog(app: *App) ?[:0]const u8 {
    return paperFrom(app, send(Id, o.class("NSPageLayout"), "pageLayout", .{}));
}

pub fn printDialog(app: *App) ?[:0]const u8 {
    return paperFrom(app, send(Id, o.class("NSPrintPanel"), "printPanel", .{}));
}

fn paperFrom(app: *App, panel: Id) ?[:0]const u8 {
    const info = send(Id, o.class("NSPrintInfo"), "sharedPrintInfo", .{});
    if (send(i64, panel, "runModalWithPrintInfo:", .{info}) != accepted) return null;
    const paper = o.slice(send(Id, info, "paperName", .{}));
    // PostScript names, such as "iso-a4" or "na-letter".
    const known = [_][2][:0]const u8{ .{ "letter", "Letter" }, .{ "legal", "Legal" }, .{ "a3", "A3" }, .{ "a4", "A4" }, .{ "a5", "A5" } };
    for (known) |pair| if (std.ascii.endsWithIgnoreCase(paper, pair[0])) return pair[1];
    return if (paper.len > 0) app.arena().dupeZ(u8, paper) catch null else "Default";
}

const NSPasteboardTypeString = &widgets.NSPasteboardTypeString;

pub fn setClipboard(_: *App, text: []const u8) void {
    const board = send(Id, o.class("NSPasteboard"), "generalPasteboard", .{});
    const types = send(Id, o.class("NSArray"), "arrayWithObject:", .{NSPasteboardTypeString.*});
    _ = send(i64, board, "declareTypes:owner:", .{ types, null });
    _ = send(bool, board, "setString:forType:", .{ o.string(text), NSPasteboardTypeString.* });
}

pub fn getClipboard(app: *App) ?[]const u8 {
    const board = send(Id, o.class("NSPasteboard"), "generalPasteboard", .{});
    const text = send(Id, board, "stringForType:", .{NSPasteboardTypeString.*}) orelse return "";
    return app.arena().dupe(u8, o.slice(text)) catch null;
}
