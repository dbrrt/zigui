# Changelog

All notable changes to this project are documented in this file.

## [Unreleased]

### Added

- `TextArea` holds multi-line text. `typeText("a\nb")` stores the newline and fires `on_change` once. `setText` stays quiet. Default buffer capacity is 4096 bytes.
- `RadioGroup` is one choice from a visible set. `.selected` is the index, or none when the list is empty. `select` fires `on_change`. Selecting the same index again drops.
- `DatePicker`, `TimePicker`, and `DateTimePicker` store integer year, month, day, hour, minute, and second. `setDate` and `setTime` stay quiet. `pick` is the user path. An impossible date or time is rejected and the previous value stays.
- Interactive widgets take `.enabled` and `setEnabled`. A disabled widget stays in the layout and ignores user input. Programmatic setters still update the field.
- `TextInput` and `TextArea` take `.valid` and `setValid`. The toolkit marks the field. It does not run the rule. A later edit leaves `.valid` unchanged.
- `Box.append`, `Box.remove`, `Form.append`, and `Form.remove` add or drop children after the window is realized.
- Keyboard focus: `setFocus`, `.focused`, and `on_focus`. Focusing one widget clears the previous one. A disabled widget refuses focus.
- `Window.setTabOrder` sets the Tab walk. The default is tree order. Tab from the last widget wraps to the first.
- Every widget takes `.tooltip`. The string survives realization. GTK4 sets the native tooltip.
- `Window.on_close` can refuse a close by returning false. Closing the last window ends `run`.
- A focused widget receives `on_key` with a key code, text, and modifiers. An unfocused widget does not see the key.
- A widget receives `on_pointer` for press, release, and move, with button and position.
- Headless tests cover each of those paths. GTK4 realizes the same widgets. Win32 and Cocoa stay stubs and implement the new backend contract as no-ops.
- [`WAVES.md`](WAVES.md) plans the next 150 waves toward parity with Qt Widgets and Qt Quick Controls.

### Changed

- The README lists the new widgets and the enable, validation, and append calls. Form screenshots match the current demo.
- The form demo placeholders use generic names.

## [0.0.1] - 2026-09-20

First scaffold. Zig 0.16.0.

- One widget tree. `-Dbackend=gtk4` realizes it with GTK4 widgets. The default headless backend runs that tree with no window system.
- `App`, `Window`, `Label`, `Button`, `TextInput` (including password), `Checkbox`, `Dropdown`, `Slider`, `Box`, and `Form`.
- Zig fields are the source of truth. `setText`, `setChecked`, and the other setters update the window and leave the change callback quiet.
- `click`, `typeText`, `toggle`, `select`, and `slide` take the user path in a test.
- Win32 and Cocoa modules return `error.BackendNotImplemented`.
