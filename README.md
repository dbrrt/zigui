# zigui

A native UI toolkit for Zig (requires Zig 0.16). The public API builds a
backend-agnostic widget tree; a platform backend selected at build time
realizes it with native widgets.

## Layout

```
build.zig               backend selection (-Dbackend=...), demo + test steps
src/zigui.zig           public API surface (root module)
src/app.zig             App: backend context, widget arena, event loop entry
src/window.zig          Window + widget factory methods
src/widget.zig          widget tree and the state/event conventions
src/event.zig           callback types
src/geometry.zig        Size / Point / Rect
src/backend/backend.zig comptime backend selection + backend contract
src/backend/headless.zig fully working, no OS deps (default; drives tests)
src/backend/gtk4.zig    real GTK4 backend (Linux), opt-in
src/backend/win32.zig   stub (TODO)
src/backend/cocoa.zig   stub (TODO)
examples/form.zig       form demo: every input, validation, reset
examples/counter.zig    counter demo: nested layout, live label updates
examples/hello.zig      minimal example
Justfile                common tasks
```

## Widgets

| Widget      | GTK4 peer          | Reads          | Change callback |
| ----------- | ------------------ | -------------- | --------------- |
| `Label`     | `GtkLabel`         | `.text`        | —               |
| `Button`    | `GtkButton`        | —              | `on_click`      |
| `TextInput` | `GtkEntry`         | `.value`       | `on_change`     |
| `Checkbox`  | `GtkCheckButton`   | `.checked`     | `on_toggle`     |
| `Dropdown`  | `GtkDropDown`      | `.selected`    | `on_change`     |
| `Slider`    | `GtkScale`         | `.value`       | `on_change`     |
| `Box`       | `GtkBox`           | —              | —               |
| `Form`      | `GtkGrid`          | —              | —               |

`Box` is a linear container; `Form` is a two-column grid of caption/field
rows that keeps fields aligned, which nested `Box`es cannot do.
`TextInput` with `.password = true` renders as dots.

## Usage

With [`just`](https://github.com/casey/just):

```sh
just            # list recipes
just test       # unit tests against the headless backend
just demo       # form demo
just demo-gtk   # form demo in a real GTK4 window
just counter    # counter demo
just check      # fmt-check + test + build (what CI should run)
```

Or directly:

```sh
zig build test
zig build run                     # alias for run-form
zig build run-form -Dbackend=gtk4 # real GTK4 window
zig build run-counter
```

Any recipe takes a backend override: `just backend=gtk4 build`.

The GTK4 backend needs only the GTK4 **runtime** libraries, not the `-dev`
packages: it declares the C functions it uses as externs (so no headers), and
`build.zig` links the versioned SONAME (`libgtk-4.so.1`) when no unversioned
`libgtk-4.so` symlink exists.

Under the headless backend there is no OS event loop, so `app.run()` realizes
the tree and returns. The demos detect this and script their own interactions:

```
backend: headless

no window system in use; filling the form instead:
  submit empty      -> name is required
  submit bad email  -> email must contain @
  submit valid      -> submitted as ada@example.com
```

## State and events

Every interactive widget follows one convention:

- The Zig-side field is the source of truth and is always current, so reads
  (`input.value`, `checkbox.checked`) never cross into the backend.
- `setX` updates state and pushes to the native peer **without** firing the
  change callback — a programmatic update is not a user edit.
- `notifyX` is what a backend calls from a native signal: it records the new
  state and fires the callback. A value equal to the current one is dropped,
  because native toolkits emit change signals while realizing a widget.
- The simulation helpers (`click`, `toggle`, `select`, `slide`, `typeText`)
  go through `notifyX`, so tests exercise the same path a real user would.

```zig
const email = try win.textInput(.{ .placeholder = "you@example.com" });
email.on_change = onEdit;      // fires on user edits only
email.setText("ada@x.com");    // updates the widget, no callback
email.typeText("ada@x.com");   // simulates typing, fires the callback
```

## Backend contract

Each backend module exposes `name`, a `Context` with
`init / deinit / run(windows) / quit`, and the `setX` property updates
(see `src/backend/backend.zig`). Widgets carry an opaque `native` handle the
backend fills in when the tree is realized; `setX` is only forwarded once
that handle exists, so the setters are safe to call at any point.

## Roadmap

- [x] Property updates after realization (`setText`, `setChecked`, ...)
- [x] Form inputs: text, password, checkbox, dropdown, slider
- [x] Two-column `Form` layout
- [ ] Multi-line text area, radio groups, date picker
- [ ] Dynamic children (append/remove after `run`)
- [ ] Enable/disable and validation styling on widgets
- [ ] `auto` backend resolving per-OS once win32/cocoa exist
- [ ] Win32 backend (RegisterClassW / CreateWindowExW / GetMessageW loop)
- [ ] Cocoa backend (objc runtime)

## Notes

- `GtkApplication` is created with `G_APPLICATION_NON_UNIQUE`. Without it,
  GApplication registers the app id on the session bus and a second launch
  does not start its own UI — it asks the running instance to activate and
  exits, which makes repeated runs behave unpredictably.
- Clicking through the GTK widgets has not been driven by an automated test;
  the GTK backend is verified by rendering and by the shared widget logic
  that the headless tests cover.
