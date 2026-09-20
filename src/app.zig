const std = @import("std");
const backend = @import("backend/backend.zig");
const Window = @import("window.zig").Window;

/// Application root: owns the backend context, the widget arena, and all
/// windows. Create one per process.
pub const App = struct {
    gpa: std.mem.Allocator,
    arena_state: std.heap.ArenaAllocator,
    backend_ctx: backend.Impl.Context,
    windows: std.ArrayList(*Window),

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
};
