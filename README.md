<h1 align="center">zigui</h1>

<p align="center">
<b>A native UI toolkit for Zig.</b>
</p>

<p align="center">
  <a href="https://ziglang.org/download/"><img alt="Zig 0.16.0" src="https://img.shields.io/badge/zig-0.16.0-f7a41d.svg" /></a>
</p>

<p align="center">
<a href="https://dbrrt.github.io/zigui">Docs</a> ·
<a href="#install">Install</a> ·
<a href="#features">Features</a> ·
<a href="#widgets">Widgets</a> ·
<a href="#quick-start">Quick start</a> ·
<a href="#usage">Usage</a> ·
<a href="#build-from-source">Build from source</a>
</p>

```zig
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
```

<p align="center">
  <img src="docs/screenshots/hello.png" alt="Hello window" width="364">
  <img src="docs/screenshots/counter.png" alt="Counter demo" width="245">
</p>

<p align="center">
  <img src="docs/screenshots/form.png" alt="Form demo with every input" width="424">
</p>

## Install

Zig 0.16.0.

```bash
zig fetch --save git+https://github.com/dbrrt/zigui.git
```

```zig
const zigui_dep = b.dependency("zigui", .{
    .target = target,
    .optimize = optimize,
});
exe.root_module.addImport("zigui", zigui_dep.module("zigui"));
```

A checkout can use `.zigui = .{ .path = "../zigui" }` instead of a fetch.

### Platforms

| Backend | Default on | Needs | Tested on |
| --- | --- | --- | --- |
| `gtk4` | Linux | GTK 4.10 or newer, `libgtk-4-1` on Debian and Ubuntu | Linux |
| `win32` | Windows | Windows 10 1703 or newer | Wine |
| `cocoa` | macOS | macOS 10.15 or newer | macOS (Apple Silicon) |
| `headless` | everything else | nothing | everywhere |

Pick another one with `-Dbackend=`. The Win32 backend has not run on Windows yet. [`docs/qt-parity.md`](docs/qt-parity.md#native-limits) lists what each one leaves out.

On Windows, give your program a manifest that asks for version 6 of the common controls, as [`examples/windows.manifest`](examples/windows.manifest) does. Without it there are no placeholders, button icons, or moving progress bars.

## Features

- One widget tree, realized with GTK4, Win32, or Cocoa controls.
- The headless backend runs that tree with no window system, so tests click and type in process.
- `Form` keeps each caption beside its field in two columns.
- Read the value on the Zig widget. `setText`, `setChecked`, and the other setters update the window and leave the change callback quiet.

## Widgets

| | | |
| --- | --- | --- |
| ![Label](docs/screenshots/label.png) | ![Button](docs/screenshots/button.png) | ![TextInput](docs/screenshots/text_input.png) |
| `Label` | `Button` | `TextInput` |
| ![Password](docs/screenshots/password.png) | ![Checkbox](docs/screenshots/checkbox.png) | ![Dropdown](docs/screenshots/dropdown.png) |
| `TextInput` password | `Checkbox` | `Dropdown` |
| ![Slider](docs/screenshots/slider.png) | ![Box](docs/screenshots/box.png) | ![Form](docs/screenshots/form_layout.png) |
| `Slider` | `Box` | `Form` |
| `TextArea` | `RadioGroup` | `DatePicker` |
| `TimePicker` | `DateTimePicker` | `SpinBox` |
| `Switch` | `ProgressBar` | `SearchField` |
| `Grid` | `TabWidget` | `List` |
| `Table` | `Tree` | `Dialog` |

The full component catalog with native screenshots is published at [dbrrt.github.io/zigui](https://dbrrt.github.io/zigui), and the Qt mapping is in [`docs/qt-parity.md`](docs/qt-parity.md). `examples/gallery.zig` constructs every public widget.

## Quick start

Clone the repository, then run a demo.

Tests:

```bash
zig build test
```

The form demo, in a native window:

```bash
zig build run
```

Every widget:

```bash
zig build run-gallery
```

## Usage

`checkbox`, `dropdown`, `slider`, `textArea`, `radioGroup`, `datePicker`, `timePicker`, `dateTimePicker`, and `form` follow the same factory pattern as the sample.

`on_change` and `on_toggle` run when the user edits the widget.

`click`, `typeText`, `toggle`, `select`, `slide`, and `pick` take that same path in a test.

`TextInput` with `.password = true` draws dots.

Read `.text`, `.value`, `.checked`, `.selected`, `.year`, `.month`, `.day`, `.hour`, `.minute`, and `.second` on the Zig widget.

`setEnabled(false)` leaves a widget in the layout and ignores user input. `setValid(false)` marks an input. `Box.append` and `Form.append` add children after `run`.

## Build from source

Clone the repository. Tasks go through `build.zig`.

| Task | Description |
| --- | --- |
| `zig build` | Build the library and the examples |
| `zig build test` | Run the headless tests |
| `zig build test-gtk4 -Dbackend=gtk4` | Run the GTK4 tests. Needs a display |
| `zig build test-win32 -Dbackend=win32 -Dtarget=x86_64-windows` | Run the Win32 tests. On another system, add `-fwine` |
| `zig build test-cocoa -Dbackend=cocoa` | Run the Cocoa tests on a Mac |
| `zig build build-test-win32 ...` | Install a native test program without running it. Also `-gtk4` and `-cocoa` |
| `zig build run` | Run the form demo |
| `zig build run -Dbackend=headless` | Run the form demo without a window |
| `zig build run-counter` | Run the counter demo |
| `zig build run-hello` | Run the hello example |
| `zig build run-gallery` | Run the widget gallery |
| `zig build screenshots` | Capture native Cocoa screenshots of every component into `docs/screenshots/` |
| `omint dev docs` | Preview the OpenMint documentation site locally |

## Roadmap

[`WAVES.md`](WAVES.md) records the 153 waves covering Qt Widgets and Qt Quick Controls parity, native screenshot coverage, and the OpenMint documentation site. [`docs/qt-parity.md`](docs/qt-parity.md) maps each Qt component to a zigui type and lists the native limits.
