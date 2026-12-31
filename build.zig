const std = @import("std");

/// UI backend selection. `auto` resolves per target OS:
/// linux -> gtk4, windows -> win32, macos -> cocoa, otherwise headless.
const Backend = enum { auto, headless, gtk4, win32, cocoa };

/// Locates a system shared library by base name (e.g. "gtk-4").
///
/// Prefers the unversioned `libfoo.so` symlink that -dev packages ship, but
/// falls back to the highest-numbered `libfoo.so.N` SONAME so the plain
/// runtime package is enough to build against. That fallback is why this
/// exists instead of `linkSystemLibrary`, which only ever looks for
/// `libfoo.so`.
fn findSharedLibrary(b: *std.Build, name: []const u8) ?[]const u8 {
    const dirs = [_][]const u8{
        "/usr/lib/x86_64-linux-gnu",
        "/lib/x86_64-linux-gnu",
        "/usr/lib64",
        "/usr/lib",
        "/usr/local/lib",
    };

    const io = b.graph.io;

    const unversioned = b.fmt("lib{s}.so", .{name});
    for (dirs) |dir| {
        const path = b.pathJoin(&.{ dir, unversioned });
        if (std.Io.Dir.accessAbsolute(io, path, .{})) |_| return path else |_| {}
    }

    const prefix = b.fmt("lib{s}.so.", .{name});
    for (dirs) |dir| {
        var handle = std.Io.Dir.openDirAbsolute(io, dir, .{ .iterate = true }) catch continue;
        defer handle.close(io);

        var best_name: ?[]const u8 = null;
        var best_version: u32 = 0;
        var it = handle.iterate();
        while (it.next(io) catch null) |entry| {
            if (!std.mem.startsWith(u8, entry.name, prefix)) continue;
            // Only the SONAME symlink (libfoo.so.1), not libfoo.so.1.2.3.
            const version = std.fmt.parseInt(u32, entry.name[prefix.len..], 10) catch continue;
            if (best_name != null and version <= best_version) continue;
            best_version = version;
            best_name = b.dupe(entry.name);
        }
        if (best_name) |found| return b.pathJoin(&.{ dir, found });
    }

    return null;
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const requested = b.option(Backend, "backend", "UI backend to compile (default: auto)") orelse .auto;
    const backend: Backend = if (requested == .auto) hostBackend(target) else requested;

    const options = b.addOptions();
    options.addOption(Backend, "backend", backend);

    const mod = b.addModule("zigui", .{
        .root_source_file = b.path("src/zigui.zig"),
        .target = target,
        .optimize = optimize,
    });
    mod.addOptions("build_options", options);

    linkBackend(mod, backend);

    const test_mod = b.addModule("zigui-test", .{
        .root_source_file = b.path("src/zigui.zig"),
        .target = target,
        .optimize = optimize,
    });
    const test_options = b.addOptions();
    test_options.addOption(Backend, "backend", .headless);
    test_mod.addOptions("build_options", test_options);

    const examples = [_]struct {
        name: []const u8,
        description: []const u8,
    }{
        .{ .name = "form", .description = "Run the form demo" },
        .{ .name = "counter", .description = "Run the counter demo" },
        .{ .name = "hello", .description = "Run the minimal hello example" },
        .{ .name = "gallery", .description = "Run the widget gallery" },
    };
    // `zig build run` is an alias for the flagship demo.
    const run_step = b.step("run", examples[0].description);

    for (examples) |example| {
        const exe = b.addExecutable(.{
            .name = b.fmt("zigui-{s}", .{example.name}),
            // Read for Windows targets only.
            .win32_manifest = b.path("examples/windows.manifest"),
            .root_module = b.createModule(.{
                .root_source_file = b.path(b.fmt("examples/{s}.zig", .{example.name})),
                .target = target,
                .optimize = optimize,
                .imports = &.{.{ .name = "zigui", .module = mod }},
            }),
        });
        b.installArtifact(exe);

        const run_cmd = b.addRunArtifact(exe);
        run_cmd.step.dependOn(b.getInstallStep());
        if (b.args) |args| run_cmd.addArgs(args);

        const step = b.step(b.fmt("run-{s}", .{example.name}), example.description);
        step.dependOn(&run_cmd.step);
        if (std.mem.eql(u8, example.name, examples[0].name)) run_step.dependOn(&run_cmd.step);
    }

    const tests = b.addTest(.{ .root_module = test_mod });
    const run_tests = b.addRunArtifact(tests);
    const test_step = b.step("test", "Run unit tests");
    test_step.dependOn(&run_tests.step);

    // These drive real native widgets. They need a display, so they are not
    // part of `test`.
    nativeTests(b, mod, backend, .gtk4);
    nativeTests(b, mod, backend, .win32);
    nativeTests(b, mod, backend, .cocoa);

    // Captures a PNG of every visual widget into docs/screenshots/.
    const screenshots_step = b.step("screenshots", "Capture screenshots of every visual component (Cocoa)");
    if (backend == .cocoa) {
        const exe = b.addExecutable(.{
            .name = "zigui-screenshots",
            .root_module = b.createModule(.{
                .root_source_file = b.path("tools/screenshots.zig"),
                .target = mod.resolved_target,
                .optimize = mod.optimize,
                .imports = &.{.{ .name = "zigui", .module = mod }},
            }),
        });
        if (mod.import_table.get("objc")) |objc| exe.root_module.addImport("objc", objc);
        const run = b.addRunArtifact(exe);
        run.has_side_effects = true;
        if (b.args) |args| run.addArgs(args);
        screenshots_step.dependOn(&run.step);
    } else {
        screenshots_step.dependOn(&b.addFail("screenshots needs -Dbackend=cocoa on macOS").step);
    }
}

fn nativeTests(b: *std.Build, mod: *std.Build.Module, backend: Backend, wanted: Backend) void {
    const name = @tagName(wanted);
    const step = b.step(b.fmt("test-{s}", .{name}), b.fmt("Run the {s} peer tests (needs a display)", .{name}));
    if (backend != wanted) {
        step.dependOn(&b.addFail(b.fmt("test-{s} needs -Dbackend={s}", .{ name, name })).step);
        return;
    }
    const exe = b.addExecutable(.{
        .name = b.fmt("zigui-test-{s}", .{name}),
        .root_module = b.createModule(.{
            .root_source_file = b.path(b.fmt("tests/{s}.zig", .{name})),
            .target = mod.resolved_target,
            .optimize = mod.optimize,
            .imports = &.{.{ .name = "zigui", .module = mod }},
        }),
        .win32_manifest = b.path("examples/windows.manifest"),
    });
    if (mod.import_table.get("objc")) |objc| exe.root_module.addImport("objc", objc);
    const run = b.addRunArtifact(exe);
    run.has_side_effects = true;
    step.dependOn(&run.step);
    // Built without running, for a machine of the other kind.
    b.step(b.fmt("build-test-{s}", .{name}), b.fmt("Build the {s} peer tests", .{name})).dependOn(&b.addInstallArtifact(exe, .{}).step);
}

fn hostBackend(target: std.Build.ResolvedTarget) Backend {
    return switch (target.result.os.tag) {
        .linux => .gtk4,
        .macos => .cocoa,
        .windows => .win32,
        else => .headless,
    };
}

fn linkBackend(mod: *std.Build.Module, backend: Backend) void {
    switch (backend) {
        .gtk4 => {
            mod.link_libc = true;
            for ([_][]const u8{ "gtk-4", "gobject-2.0", "gio-2.0", "glib-2.0", "cairo", "pango-1.0" }) |lib| {
                const path = findSharedLibrary(mod.owner, lib) orelse {
                    std.log.err(
                        "gtk4 backend: no lib{s}.so found. Install the GTK4 runtime " ++
                            "(libgtk-4-1 on Debian/Ubuntu) or the dev package.",
                        .{lib},
                    );
                    std.process.exit(1);
                };
                mod.addObjectFile(.{ .cwd_relative = path });
            }
        },
        .cocoa => {
            mod.link_libc = true;
            mod.addImport("objc", mod.owner.createModule(.{
                .root_source_file = mod.owner.path("src/backend/cocoa/objc.zig"),
                .target = mod.resolved_target,
                .optimize = mod.optimize,
            }));
            mod.linkSystemLibrary("objc", .{});
            mod.linkFramework("AppKit", .{});
            mod.linkFramework("Foundation", .{});
        },
        .win32 => {
            mod.link_libc = true;
            for ([_][]const u8{ "user32", "gdi32", "kernel32", "comctl32", "comdlg32", "shell32", "ole32" }) |lib| {
                mod.linkSystemLibrary(lib, .{});
            }
        },
        else => {},
    }
}
