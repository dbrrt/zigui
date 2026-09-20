//! Counter demo: nested layout, live label updates, and shared mutable state
//! driven from button callbacks.
//!
//! Under the GTK4 backend this opens a real window. Under the default
//! headless backend there is no OS event loop, so the demo scripts a few
//! clicks itself and prints the resulting state.

const std = @import("std");
const zigui = @import("zigui");

/// Demo state. Owns the buffers the labels' text points into, so it must
/// outlive `app.run()`.
const Counter = struct {
    value: i32 = 0,
    display: *zigui.Label,
    status: *zigui.Label,
    value_buf: [64]u8 = undefined,
    status_buf: [64]u8 = undefined,

    fn from(ctx: ?*anyopaque) *Counter {
        return @ptrCast(@alignCast(ctx.?));
    }

    fn render(self: *Counter, action: []const u8) void {
        const value_text = std.fmt.bufPrintZ(&self.value_buf, "{d}", .{self.value}) catch return;
        self.display.setText(value_text);

        const status_text = std.fmt.bufPrintZ(&self.status_buf, "last action: {s}", .{action}) catch return;
        self.status.setText(status_text);
    }

    fn onIncrement(ctx: ?*anyopaque) void {
        const self = from(ctx);
        self.value +|= 1;
        self.render("increment");
    }

    fn onDecrement(ctx: ?*anyopaque) void {
        const self = from(ctx);
        self.value -|= 1;
        self.render("decrement");
    }

    fn onReset(ctx: ?*anyopaque) void {
        const self = from(ctx);
        self.value = 0;
        self.render("reset");
    }
};

pub fn main() !void {
    var debug_alloc: std.heap.DebugAllocator(.{}) = .init;
    defer _ = debug_alloc.deinit();
    const gpa = debug_alloc.allocator();

    const app = try zigui.App.create(gpa, .{ .id = "org.zigui.counter" });
    defer app.destroy();

    const win = try app.createWindow(.{
        .title = "zigui counter",
        .size = .{ .width = 320, .height = 220 },
    });

    const heading = try win.label(.{ .text = "Counter" });
    const display = try win.label(.{ .text = "0" });
    const status = try win.label(.{ .text = "last action: none" });

    var counter: Counter = .{ .display = display, .status = status };

    const dec = try win.button(.{ .label = "-", .on_click = Counter.onDecrement, .ctx = &counter });
    const inc = try win.button(.{ .label = "+", .on_click = Counter.onIncrement, .ctx = &counter });
    const reset = try win.button(.{ .label = "Reset", .on_click = Counter.onReset, .ctx = &counter });

    const controls = try win.box(.{
        .orientation = .horizontal,
        .spacing = 8,
        .children = &.{
            .{ .button = dec },
            .{ .button = inc },
            .{ .button = reset },
        },
    });

    win.setContent(.{ .box = try win.box(.{
        .orientation = .vertical,
        .spacing = 12,
        .children = &.{
            .{ .label = heading },
            .{ .label = display },
            .{ .box = controls },
            .{ .label = status },
        },
    }) });
    win.show();

    std.debug.print("backend: {s}\n", .{zigui.backend.Impl.name});
    try app.run();

    if (zigui.backend.kind == .headless) {
        // No OS event loop to block on, so drive the widgets directly. This is
        // the same path the unit tests use.
        std.debug.print("\nno window system in use; scripting clicks instead:\n", .{});
        const script = [_]struct { name: []const u8, button: *zigui.Button }{
            .{ .name = "+", .button = inc },
            .{ .name = "+", .button = inc },
            .{ .name = "+", .button = inc },
            .{ .name = "-", .button = dec },
            .{ .name = "Reset", .button = reset },
        };
        for (script) |entry| {
            entry.button.click();
            std.debug.print("  click {s:<5} -> display = {s:<4} ({s})\n", .{
                entry.name,
                counter.display.text,
                counter.status.text,
            });
        }
    }
}
