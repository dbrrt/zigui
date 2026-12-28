//! Dialogs that block until the user answers.
//!
//! GTK4 dialogs answer through a callback. The zigui calls return the answer,
//! so each one runs a nested main loop until its callback arrives. Every
//! failure, including having no display, reports as a cancel.

const std = @import("std");
const c = @import("c.zig");
const widgets = @import("widgets.zig");
const App = @import("../../app.zig").App;
const model = @import("../../model.zig");
const kind = @import("../../kind.zig");
const cast = widgets.cast;
const connect = widgets.connect;

/// Waits for one asynchronous GTK call.
const Pending = struct {
    loop: *c.MainLoop,
    result: ?*c.AsyncResult = null,

    fn init() Pending {
        return .{ .loop = c.g_main_loop_new(null, c.no) };
    }

    fn deinit(self: *Pending) void {
        if (self.result) |result| c.g_object_unref(result);
        c.g_main_loop_unref(self.loop);
    }

    fn wait(self: *Pending) *c.AsyncResult {
        if (self.result == null) c.g_main_loop_run(self.loop);
        return self.result.?;
    }

    fn done(_: ?*anyopaque, result: *c.AsyncResult, data: ?*anyopaque) callconv(.c) void {
        const self = cast(Pending, data);
        self.result = @ptrCast(c.g_object_ref(result));
        c.g_main_loop_quit(self.loop);
    }
};

fn ready() bool {
    return c.gtk_init_check() != c.no;
}

fn parentOf(app: *App) ?*c.Widget {
    if (!app.backend_ctx.running) return null;
    return c.gtk_application_get_active_window(app.backend_ctx.app);
}

pub fn messageBox(app: *App, kind_tag: kind.MessageKind, text: []const u8) kind.DialogButton {
    if (!ready()) return .cancel;
    const message = app.gpa.dupeZ(u8, text) catch return .cancel;
    defer app.gpa.free(message);
    const dialog = c.gtk_alert_dialog_new("%s", message.ptr);
    defer c.g_object_unref(dialog);

    const question = kind_tag == .question;
    const answers: []const kind.DialogButton = if (question) &.{ .cancel, .no, .yes } else &.{.ok};
    c.gtk_alert_dialog_set_buttons(dialog, if (question) &[_:null]?[*:0]const u8{ "_Cancel", "_No", "_Yes" } else &[_:null]?[*:0]const u8{"_OK"});
    c.gtk_alert_dialog_set_cancel_button(dialog, 0);
    c.gtk_alert_dialog_set_default_button(dialog, @intCast(answers.len - 1));

    var pending: Pending = .init();
    defer pending.deinit();
    c.gtk_alert_dialog_choose(dialog, parentOf(app), null, &Pending.done, &pending);
    const chosen = c.gtk_alert_dialog_choose_finish(dialog, pending.wait(), null);
    return if (chosen >= 0 and chosen < answers.len) answers[@intCast(chosen)] else .cancel;
}

/// A prompt with one field and OK and Cancel buttons.
const Prompt = struct {
    loop: *c.MainLoop,
    window: *c.Widget,
    accepted: bool = false,

    fn ask(self: *Prompt, app: *App, prompt: []const u8, field: *c.Widget) bool {
        const window = c.gtk_window_new();
        self.* = .{ .loop = c.g_main_loop_new(null, c.no), .window = window };
        defer c.g_main_loop_unref(self.loop);
        c.gtk_window_set_modal(window, c.yes);
        c.gtk_window_set_transient_for(window, parentOf(app));
        c.gtk_window_set_title(window, "");
        c.gtk_window_set_default_size(window, 320, -1);

        const box = c.gtk_box_new(c.vertical, 12);
        widgets.setMargin(box, 16);
        if (app.gpa.dupeZ(u8, prompt)) |text| {
            defer app.gpa.free(text);
            const label = c.gtk_label_new(text.ptr);
            c.gtk_label_set_xalign(label, 0);
            c.gtk_label_set_wrap(label, c.yes);
            c.gtk_widget_set_visible(label, c.boolean(text.len > 0));
            c.gtk_box_append(box, label);
        } else |_| {}
        c.gtk_box_append(box, field);
        const row = c.gtk_box_new(c.horizontal, 8);
        c.gtk_widget_set_halign(row, 2);
        const cancel = c.gtk_button_new_with_mnemonic("_Cancel");
        const ok = c.gtk_button_new_with_mnemonic("_OK");
        c.gtk_widget_add_css_class(ok, "suggested-action");
        connect(cancel, "clicked", @ptrCast(&onCancel), self);
        connect(ok, "clicked", @ptrCast(&onAccept), self);
        c.gtk_box_append(row, cancel);
        c.gtk_box_append(row, ok);
        c.gtk_box_append(box, row);
        c.gtk_window_set_child(window, box);
        c.gtk_window_set_default_widget(window, ok);
        connect(window, "close-request", @ptrCast(&onClose), self);
        const escape = c.gtk_event_controller_key_new();
        connect(escape, "key-pressed", @ptrCast(&onKey), self);
        c.gtk_widget_add_controller(window, escape);

        c.gtk_window_present(window);
        _ = c.gtk_widget_grab_focus(field);
        c.g_main_loop_run(self.loop);
        return self.accepted;
    }

    fn close(self: *Prompt) void {
        c.gtk_window_destroy(self.window);
    }

    fn onAccept(_: *c.Widget, data: ?*anyopaque) callconv(.c) void {
        const self = cast(Prompt, data);
        self.accepted = true;
        c.g_main_loop_quit(self.loop);
    }

    fn onCancel(_: *c.Widget, data: ?*anyopaque) callconv(.c) void {
        c.g_main_loop_quit(cast(Prompt, data).loop);
    }

    fn onClose(_: *c.Widget, data: ?*anyopaque) callconv(.c) c.gboolean {
        c.g_main_loop_quit(cast(Prompt, data).loop);
        return c.yes;
    }

    fn onKey(_: *c.Controller, keyval: c_uint, _: c_uint, _: c_uint, data: ?*anyopaque) callconv(.c) c.gboolean {
        if (keyval != 0xff1b) return c.no;
        c.g_main_loop_quit(cast(Prompt, data).loop);
        return c.yes;
    }
};

pub fn inputText(app: *App, prompt: []const u8) ?[]const u8 {
    if (!ready()) return null;
    const entry = c.gtk_entry_new();
    c.gtk_entry_set_activates_default(entry, c.yes);
    var box: Prompt = undefined;
    const accepted = box.ask(app, prompt, entry);
    defer box.close();
    if (!accepted) return null;
    return app.arena().dupe(u8, std.mem.span(c.gtk_editable_get_text(entry))) catch null;
}

pub fn inputInt(app: *App, prompt: []const u8) ?i32 {
    if (!ready()) return null;
    const spin = c.gtk_spin_button_new_with_range(std.math.minInt(i32), std.math.maxInt(i32), 1);
    c.gtk_spin_button_set_value(spin, 0);
    var box: Prompt = undefined;
    const accepted = box.ask(app, prompt, spin);
    defer box.close();
    return if (accepted) @intFromFloat(@round(c.gtk_spin_button_get_value(spin))) else null;
}

pub fn inputItem(app: *App, items: []const [:0]const u8) ?usize {
    if (!ready()) return null;
    const names = app.gpa.allocSentinel(?[*:0]const u8, items.len, null) catch return null;
    defer app.gpa.free(names);
    for (items, names) |item, *slot| slot.* = item.ptr;
    const menu = c.gtk_drop_down_new_from_strings(names.ptr);
    var box: Prompt = undefined;
    const accepted = box.ask(app, "", menu);
    defer box.close();
    if (!accepted) return null;
    const selected = c.gtk_drop_down_get_selected(menu);
    return if (selected < items.len) selected else null;
}

pub fn fileDialog(app: *App, mode: kind.FileDialogMode) ?[:0]const u8 {
    if (!ready()) return null;
    const dialog = c.gtk_file_dialog_new();
    defer c.g_object_unref(dialog);
    var pending: Pending = .init();
    defer pending.deinit();
    const start, const finish = switch (mode) {
        .open => .{ &c.gtk_file_dialog_open, &c.gtk_file_dialog_open_finish },
        .save => .{ &c.gtk_file_dialog_save, &c.gtk_file_dialog_save_finish },
        .directory => .{ &c.gtk_file_dialog_select_folder, &c.gtk_file_dialog_select_folder_finish },
    };
    start(dialog, parentOf(app), null, &Pending.done, &pending);
    const file = finish(dialog, pending.wait(), null) orelse return null;
    defer c.g_object_unref(file);
    // Null for a file that has no local path, such as one on a phone.
    const path = c.g_file_get_path(file) orelse return null;
    defer c.g_free(path);
    return app.arena().dupeZ(u8, std.mem.span(path)) catch null;
}

pub fn colorDialog(app: *App) ?model.Color {
    if (!ready()) return null;
    const dialog = c.gtk_color_dialog_new();
    defer c.g_object_unref(dialog);
    c.gtk_color_dialog_set_with_alpha(dialog, c.no);
    var pending: Pending = .init();
    defer pending.deinit();
    c.gtk_color_dialog_choose_rgba(dialog, parentOf(app), null, null, &Pending.done, &pending);
    const color = c.gtk_color_dialog_choose_rgba_finish(dialog, pending.wait(), null) orelse return null;
    defer c.gdk_rgba_free(color);
    return .{ .r = channel(color.r), .g = channel(color.g), .b = channel(color.b) };
}

fn channel(value: f32) u8 {
    return @intFromFloat(@round(std.math.clamp(value, 0, 1) * 255));
}

pub fn fontDialog(app: *App) ?model.FontChoice {
    if (!ready()) return null;
    const dialog = c.gtk_font_dialog_new();
    defer c.g_object_unref(dialog);
    var pending: Pending = .init();
    defer pending.deinit();
    c.gtk_font_dialog_choose_font(dialog, parentOf(app), null, null, &Pending.done, &pending);
    const font = c.gtk_font_dialog_choose_font_finish(dialog, pending.wait(), null) orelse return null;
    defer c.pango_font_description_free(font);
    const family = c.pango_font_description_get_family(font) orelse "Sans";
    const pango_scale = 1024;
    return .{
        .family = app.arena().dupeZ(u8, std.mem.span(family)) catch return null,
        .size = std.math.lossyCast(u16, @divTrunc(c.pango_font_description_get_size(font), pango_scale)),
        .bold = c.pango_font_description_get_weight(font) >= 600,
        .italic = c.pango_font_description_get_style(font) != 0,
    };
}

pub fn printDialog(app: *App) ?[:0]const u8 {
    if (!ready()) return null;
    const dialog = c.gtk_print_unix_dialog_new(null, parentOf(app));
    defer c.gtk_window_destroy(dialog);
    if (!respond(dialog)) return null;
    return paperName(app, c.gtk_print_unix_dialog_get_page_setup(dialog));
}

pub fn pageSetupDialog(app: *App) ?[:0]const u8 {
    if (!ready()) return null;
    const dialog = c.gtk_page_setup_unix_dialog_new(null, parentOf(app));
    defer c.gtk_window_destroy(dialog);
    const setup = c.gtk_page_setup_new();
    defer c.g_object_unref(setup);
    c.gtk_page_setup_unix_dialog_set_page_setup(dialog, setup);
    if (!respond(dialog)) return null;
    return paperName(app, c.gtk_page_setup_unix_dialog_get_page_setup(dialog));
}

fn paperName(app: *App, setup: ?*c.PageSetup) ?[:0]const u8 {
    const size = c.gtk_page_setup_get_paper_size(setup orelse return null);
    return app.arena().dupeZ(u8, std.mem.span(c.gtk_paper_size_get_display_name(size))) catch null;
}

const Response = struct { loop: *c.MainLoop, id: c_int = 0 };

/// Shows a GtkDialog and reports whether it was accepted.
fn respond(dialog: *c.Widget) bool {
    var response: Response = .{ .loop = c.g_main_loop_new(null, c.no) };
    defer c.g_main_loop_unref(response.loop);
    c.gtk_window_set_modal(dialog, c.yes);
    connect(dialog, "response", @ptrCast(&onResponse), &response);
    c.gtk_window_present(dialog);
    c.g_main_loop_run(response.loop);
    const response_ok = -5;
    return response.id == response_ok;
}

fn onResponse(_: *c.Widget, id: c_int, data: ?*anyopaque) callconv(.c) void {
    const response = cast(Response, data);
    response.id = id;
    c.g_main_loop_quit(response.loop);
}

/// Text another application put on the clipboard.
pub fn readClipboard(app: *App, clipboard: *c.Clipboard) ?[]const u8 {
    var pending: Pending = .init();
    defer pending.deinit();
    c.gdk_clipboard_read_text_async(clipboard, null, &Pending.done, &pending);
    const text = c.gdk_clipboard_read_text_finish(clipboard, pending.wait(), null) orelse return "";
    defer c.g_free(text);
    return app.arena().dupe(u8, std.mem.span(text)) catch null;
}
