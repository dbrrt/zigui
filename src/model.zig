const std = @import("std");
const event = @import("event.zig");

/// A widget that redraws when the model it reads changes. The `Window`
/// factories register one per view, so model edits reach the screen without
/// the caller wiring anything up.
pub const View = struct {
    ctx: *anyopaque,
    refresh: *const fn (ctx: *anyopaque) void,
};

fn addViewTo(views: *[]const View, arena: ?std.mem.Allocator, view: View) !void {
    const next = try (arena orelse return error.NoAllocator).alloc(View, views.len + 1);
    @memcpy(next[0..views.len], views.*);
    next[views.len] = view;
    views.* = next;
}

fn refreshViews(views: []const View) void {
    for (views) |view| view.refresh(view.ctx);
}

/// A list of strings a view can read. Qt: `QStringListModel`.
pub const StringListModel = struct {
    rows: []const [:0]const u8 = &.{},
    icons: []const [:0]const u8 = &.{},
    on_change: ?*const fn (ctx: ?*anyopaque) void = null,
    ctx: ?*anyopaque = null,
    arena: ?std.mem.Allocator = null,
    views: []const View = &.{},

    pub fn addView(self: *StringListModel, view: View) !void {
        try addViewTo(&self.views, self.arena, view);
    }

    fn changed(self: *StringListModel) void {
        refreshViews(self.views);
        if (self.on_change) |handler| handler(self.ctx);
    }

    pub fn rowCount(self: *const StringListModel) usize {
        return self.rows.len;
    }

    pub fn rowText(self: *const StringListModel, index: usize) [:0]const u8 {
        if (index >= self.rows.len) return "";
        return self.rows[index];
    }

    pub fn iconPath(self: *const StringListModel, index: usize) [:0]const u8 {
        if (index >= self.icons.len) return "";
        return self.icons[index];
    }

    pub fn setRows(self: *StringListModel, rows: []const [:0]const u8) !void {
        const arena = self.arena orelse return error.NoAllocator;
        self.rows = try arena.dupe([:0]const u8, rows);
        self.changed();
    }

    pub fn setIcons(self: *StringListModel, icons: []const [:0]const u8) !void {
        const arena = self.arena orelse return error.NoAllocator;
        self.icons = try arena.dupe([:0]const u8, icons);
        self.changed();
    }
};

/// Names of files in a directory. Qt: `QFileSystemModel`.
pub const FileSystemModel = struct {
    root: [:0]const u8 = "",
    names: []const [:0]const u8 = &.{},
    arena: ?std.mem.Allocator = null,

    pub fn rowCount(self: *const FileSystemModel) usize {
        return self.names.len;
    }

    pub fn rowText(self: *const FileSystemModel, index: usize) [:0]const u8 {
        if (index >= self.names.len) return "";
        return self.names[index];
    }

    pub fn setRoot(self: *FileSystemModel, io: std.Io, path: [:0]const u8) !void {
        const arena = self.arena orelse return error.NoAllocator;
        self.root = path;
        var dir = try std.Io.Dir.openDirAbsolute(io, path, .{ .iterate = true });
        defer dir.close(io);
        var list: std.ArrayList([:0]const u8) = .empty;
        var it = dir.iterate();
        while (try it.next(io)) |entry| {
            if (entry.name.len == 0 or entry.name[0] == '.') continue;
            const copy = try arena.dupeZ(u8, entry.name);
            try list.append(arena, copy);
        }
        self.names = try list.toOwnedSlice(arena);
    }
};

/// Push, undo, and redo of commands. Qt: `QUndoStack`.
pub const UndoStack = struct {
    commands: []const [:0]const u8 = &.{},
    index: usize = 0,
    arena: ?std.mem.Allocator = null,
    on_change: ?*const fn (ctx: ?*anyopaque) void = null,
    ctx: ?*anyopaque = null,
    views: []const View = &.{},

    pub fn addView(self: *UndoStack, view: View) !void {
        try addViewTo(&self.views, self.arena, view);
    }

    fn changed(self: *UndoStack) void {
        refreshViews(self.views);
        if (self.on_change) |handler| handler(self.ctx);
    }

    /// Undoes or redoes until `index` commands are applied, which is what
    /// clicking a row of an `UndoView` does.
    pub fn moveTo(self: *UndoStack, index: usize) void {
        const target = @min(index, self.commands.len);
        while (self.index > target) self.undo();
        while (self.index < target) self.redo();
    }

    pub fn count(self: *const UndoStack) usize {
        return self.commands.len;
    }

    pub fn currentText(self: *const UndoStack) [:0]const u8 {
        if (self.index == 0 or self.index > self.commands.len) return "";
        return self.commands[self.index - 1];
    }

    pub fn push(self: *UndoStack, text: [:0]const u8) !void {
        const arena = self.arena orelse return error.NoAllocator;
        const kept = self.commands[0..self.index];
        const next = try arena.alloc([:0]const u8, kept.len + 1);
        @memcpy(next[0..kept.len], kept);
        next[kept.len] = text;
        self.commands = next;
        self.index = next.len;
        self.changed();
    }

    pub fn undo(self: *UndoStack) void {
        if (self.index == 0) return;
        self.index -= 1;
        self.changed();
    }

    pub fn redo(self: *UndoStack) void {
        if (self.index >= self.commands.len) return;
        self.index += 1;
        self.changed();
    }
};

/// One command shared by menu, toolbar, and shortcut. Qt: `QAction`.
pub const Action = struct {
    text: [:0]const u8,
    enabled: bool = true,
    checkable: bool = false,
    checked: bool = false,
    shortcut: [:0]const u8 = "",
    icon_path: [:0]const u8 = "",
    on_trigger: ?event.ClickHandler = null,
    ctx: ?*anyopaque = null,
    group: ?*ActionGroup = null,

    pub fn setEnabled(self: *Action, enabled: bool) void {
        self.enabled = enabled;
    }

    pub fn setChecked(self: *Action, checked: bool) void {
        self.checked = checked;
    }

    pub fn trigger(self: *Action) void {
        if (!self.enabled) return;
        if (self.checkable) {
            const exclusive = if (self.group) |group| group.exclusive else false;
            self.checked = exclusive or !self.checked;
        }
        if (self.group) |group| group.notifyTriggered(self);
        if (self.on_trigger) |handler| handler(self.ctx);
    }
};

/// Exclusive or independent actions. Qt: `QActionGroup`.
pub const ActionGroup = struct {
    exclusive: bool = true,
    actions: []const *Action = &.{},
    arena: ?std.mem.Allocator = null,

    pub fn add(self: *ActionGroup, action: *Action) !void {
        const arena = self.arena orelse return error.NoAllocator;
        const next = try arena.alloc(*Action, self.actions.len + 1);
        @memcpy(next[0..self.actions.len], self.actions);
        next[self.actions.len] = action;
        self.actions = next;
        action.group = self;
        action.checkable = true;
    }

    pub fn notifyTriggered(self: *ActionGroup, chosen: *Action) void {
        if (!self.exclusive) return;
        for (self.actions) |action| {
            action.checked = action == chosen;
        }
    }
};

pub const Color = struct {
    r: u8 = 0,
    g: u8 = 0,
    b: u8 = 0,
};

pub const Palette = struct {
    window: Color = .{ .r = 245, .g = 245, .b = 245 },
    text: Color = .{ .r = 20, .g = 20, .b = 20 },
    accent: Color = .{ .r = 40, .g = 110, .b = 220 },
};

pub const FontChoice = struct {
    family: [:0]const u8 = "Sans",
    size: u16 = 12,
    bold: bool = false,
    italic: bool = false,
};
