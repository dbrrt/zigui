const std = @import("std");
const backend = @import("backend/backend.zig");
const Window = @import("window.zig").Window;
const extra = @import("extra.zig");
const model = @import("model.zig");
const kind = @import("kind.zig");
const widget = @import("widget.zig");

/// Application root: owns the backend context, the widget arena, and all
/// windows. Create one per process.
pub const App = struct {
    gpa: std.mem.Allocator,
    arena_state: std.heap.ArenaAllocator,
    backend_ctx: backend.Impl.Context,
    windows: std.ArrayList(*Window),
    clipboard_text: []const u8 = "",
    palette: model.Palette = .{},
    pending_button: ?kind.DialogButton = null,
    pending_path: ?[:0]const u8 = null,
    pending_text: ?[]const u8 = null,
    pending_int: ?i32 = null,
    pending_color: ?model.Color = null,
    pending_font: ?model.FontChoice = null,
    pending_page: ?[:0]const u8 = null,
    error_suppressed: []const u8 = "",
    error_shown: u32 = 0,
    dialogs: std.ArrayList(*extra.Dialog) = .empty,

    pub const Options = struct {
        /// Reverse-DNS application id (used by GTK/Cocoa).
        id: [:0]const u8 = "org.zigui.app",
    };

    pub fn create(gpa: std.mem.Allocator, options: Options) !*App {
        const self = try gpa.create(App);
        errdefer gpa.destroy(self);
        self.* = .{
            .gpa = gpa,
            .arena_state = std.heap.ArenaAllocator.init(gpa),
            .backend_ctx = try backend.Impl.Context.init(gpa, options.id),
            .windows = .empty,
        };
        return self;
    }

    pub fn destroy(self: *App) void {
        self.backend_ctx.deinit();
        self.windows.deinit(self.gpa);
        self.dialogs.deinit(self.gpa);
        self.arena_state.deinit();
        self.gpa.destroy(self);
    }

    /// Allocator backing windows and widgets; everything allocated from it is
    /// freed when the App is destroyed.
    pub fn arena(self: *App) std.mem.Allocator {
        return self.arena_state.allocator();
    }

    pub fn createWindow(self: *App, options: Window.Options) !*Window {
        const win = try self.arena().create(Window);
        win.* = .{ .app = self, .options = options };
        try self.windows.append(self.gpa, win);
        return win;
    }

    /// Hands control to the backend event loop. Native backends block until
    /// the last window closes or `quit` is called; the headless backend
    /// realizes all visible windows and returns immediately.
    pub fn run(self: *App) !void {
        try self.backend_ctx.run(self.windows.items);
    }

    pub fn quit(self: *App) void {
        self.backend_ctx.quit();
    }

    pub fn setClipboard(self: *App, text: []const u8) !void {
        self.clipboard_text = try self.arena().dupe(u8, text);
        backend.Impl.setClipboard(self, text);
    }

    pub fn clipboard(self: *App) []const u8 {
        if (backend.Impl.getClipboard(self)) |text| return text;
        return self.clipboard_text;
    }

    pub fn setPalette(self: *App, palette: model.Palette) void {
        self.palette = palette;
        backend.Impl.setPalette(self, palette);
    }

    pub fn createDialog(self: *App, title: [:0]const u8, content: ?widget.Widget) !*extra.Dialog {
        const dialog = try self.arena().create(extra.Dialog);
        dialog.* = .{ .title = title, .content = content, .app = self };
        try self.dialogs.append(self.gpa, dialog);
        return dialog;
    }

    pub fn modalBlocked(self: *const App) bool {
        for (self.dialogs.items) |dialog| {
            if (dialog.modal and dialog.open_flag) return true;
        }
        return false;
    }

    /// Asks the user and waits. Under the headless backend the answer comes
    /// from `pending_button`. A native backend that cannot show the box
    /// answers `.cancel`, never a made-up yes.
    pub fn messageBox(self: *App, kind_tag: kind.MessageKind, text: []const u8) kind.DialogButton {
        if (backend.kind != .headless) return backend.Impl.messageBox(self, kind_tag, text);
        std.mem.doNotOptimizeAway(text);
        const chosen = self.pending_button orelse switch (kind_tag) {
            .question => kind.DialogButton.yes,
            else => kind.DialogButton.ok,
        };
        self.pending_button = null;
        return chosen;
    }

    pub fn inputText(self: *App, prompt: []const u8) ?[]const u8 {
        if (backend.kind != .headless) return backend.Impl.inputText(self, prompt);
        std.mem.doNotOptimizeAway(prompt);
        const text = self.pending_text;
        self.pending_text = null;
        return text;
    }

    pub fn inputInt(self: *App, prompt: []const u8) ?i32 {
        if (backend.kind != .headless) return backend.Impl.inputInt(self, prompt);
        const value = self.pending_int;
        self.pending_int = null;
        return value;
    }

    pub fn inputItem(self: *App, items: []const [:0]const u8) ?usize {
        if (items.len == 0) return null;
        if (backend.kind != .headless) return backend.Impl.inputItem(self, items);
        const button = self.pending_button;
        self.pending_button = null;
        if (button == .cancel) return null;
        return 0;
    }

    pub fn fileDialog(self: *App, mode: kind.FileDialogMode) ?[:0]const u8 {
        if (backend.kind != .headless) return backend.Impl.fileDialog(self, mode);
        std.mem.doNotOptimizeAway(mode);
        const path = self.pending_path;
        self.pending_path = null;
        return path;
    }

    pub fn colorDialog(self: *App) ?model.Color {
        if (backend.kind != .headless) return backend.Impl.colorDialog(self);
        const color = self.pending_color;
        self.pending_color = null;
        return color;
    }

    pub fn fontDialog(self: *App) ?model.FontChoice {
        if (backend.kind != .headless) return backend.Impl.fontDialog(self);
        const font = self.pending_font;
        self.pending_font = null;
        return font;
    }

    pub fn showError(self: *App, text: []const u8, hide_again: bool) bool {
        if (self.error_suppressed.len > 0 and std.mem.eql(u8, self.error_suppressed, text)) return false;
        self.error_shown += 1;
        if (backend.kind != .headless) _ = self.messageBox(.warning, text);
        if (hide_again) self.error_suppressed = self.arena().dupe(u8, text) catch text;
        return true;
    }

    pub fn printDialog(self: *App) ?[:0]const u8 {
        if (backend.kind != .headless) return backend.Impl.printDialog(self);
        const page = self.pending_page;
        self.pending_page = null;
        return page;
    }

    pub fn pageSetupDialog(self: *App) ?[:0]const u8 {
        if (backend.kind != .headless) return backend.Impl.pageSetupDialog(self);
        return self.printDialog();
    }

    pub fn undoStack(self: *App) !*model.UndoStack {
        const stack = try self.arena().create(model.UndoStack);
        stack.* = .{ .arena = self.arena() };
        return stack;
    }

    pub fn action(self: *App, opts: model.Action) !*model.Action {
        const created = try self.arena().create(model.Action);
        created.* = opts;
        return created;
    }

    pub fn actionGroup(self: *App, exclusive: bool) !*model.ActionGroup {
        const group = try self.arena().create(model.ActionGroup);
        group.* = .{ .exclusive = exclusive, .arena = self.arena() };
        return group;
    }

    pub fn graphicsScene(self: *App) !*extra.GraphicsScene {
        const scene = try self.arena().create(extra.GraphicsScene);
        scene.* = .{ .arena = self.arena() };
        return scene;
    }

    pub fn fileSystemModel(self: *App) !*model.FileSystemModel {
        const created = try self.arena().create(model.FileSystemModel);
        created.* = .{ .arena = self.arena() };
        return created;
    }
};
