const std = @import("std");
const zigui = @import("zigui");

var clicks: u32 = 0;

fn onClick(ctx: ?*anyopaque) void {
    _ = ctx;
    clicks += 1;
    std.debug.print("clicked {d} time(s)\n", .{clicks});
}

pub fn main() !void {
    var debug_alloc: std.heap.DebugAllocator(.{}) = .init;
    defer _ = debug_alloc.deinit();
    const gpa = debug_alloc.allocator();

    const app = try zigui.App.create(gpa, .{ .id = "org.zigui.hello" });
    defer app.destroy();

    const win = try app.createWindow(.{
        .title = "zigui hello",
        .size = .{ .width = 360, .height = 200 },
    });

    const title = try win.label(.{ .text = "Hello from zigui" });
    const button = try win.button(.{ .label = "Click me", .on_click = onClick });
    const input = try win.textInput(.{ .placeholder = "Type here..." });

    win.setContent(.{ .box = try win.box(.{
        .orientation = .vertical,
        .spacing = 12,
        .children = &.{
            .{ .label = title },
            .{ .button = button },
            .{ .text_input = input },
        },
    }) });
    win.show();

    std.debug.print("running with backend: {s}\n", .{zigui.backend.Impl.name});
    try app.run();
}
