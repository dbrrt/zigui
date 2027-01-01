# Changelog

All notable changes to this project are documented in this file.

## [Unreleased]

### Added

- Waves `154` through `156`, on Cocoa: `Label.v_align` places text, list icons show on rows with check marks, and `SystemTrayIcon` appears in the menu bar. `SystemTrayIcon.hide` is new on every backend.
- Waves `151` through `153`: native Cocoa screenshot runner (`tools/screenshots.zig`, `zig build screenshots`) with comptime coverage verification across all `zigui.Widget` variants generating 81 PNGs in `docs/screenshots/`; complete OpenMint documentation site in `docs/` covering guides, all components with screenshots, and API reference; GitHub Actions workflows (`.github/workflows/docs.yml` and `.github/workflows/pages.yml`) checking and deploying the site to GitHub Pages via `dbrrt/openmint@v0.1.1`.
- Waves `016` through `150`: SpinBox, DoubleSpinBox, ProgressBar, ScrollBar, Dial, Switch, ToolButton, CommandLinkButton, RoundButton, DelayButton, LCDNumber, SearchField, FontComboBox, KeySequenceEdit, RangeSlider, ScrollIndicator, BusyIndicator, PageIndicator, Grid, Spacer, Frame, GroupBox, Pane, Stack, TabBar, TabWidget, ToolBox, Splitter, ScrollArea, SizeGrip, List, Table, Tree, ColumnView, dialogs, MainWindow chrome, TextEdit, CalendarWidget, GraphicsView, GpuView, and the remaining Qt parity surface in [`WAVES.md`](WAVES.md).
- Label wrap, image, and alignment. TextInput max length, read-only, echo modes, and completions. Editable Dropdown.
- Native peers for every widget on GTK4, Win32, and Cocoa. Win32 is tested in Wine and Cocoa against GNUstep; neither has run on its own system yet. [`docs/qt-parity.md`](docs/qt-parity.md#native-limits) lists what each backend leaves out. `auto` picks gtk4 on Linux, cocoa on macOS, win32 on Windows, and headless otherwise. `zig build test` stays on headless.
- `Window.snapshot`, `examples/gallery.zig`, form demo refresh, mnemonics, default and cancel buttons, window title and icon, multiple windows, modal dialogs, undo stack, table cell edit, tree checks, icons, toolbar overflow, dock tabbing, and print dialogs.
- [`docs/qt-parity.md`](docs/qt-parity.md) lists every coverage row and the zigui type that covers it.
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
- Headless tests cover each of those paths. GTK4, Win32, and Cocoa realize the same widgets.
- `zig build test-gtk4`, `test-win32`, and `test-cocoa` drive real controls and read them back. `build-test-*` only builds them.
- [`WAVES.md`](WAVES.md) plans the next 150 waves toward parity with Qt Widgets and Qt Quick Controls.

### Fixed

- Cocoa backend: make `KeySequenceEdit` `NSTextField` editable so AppKit allows `makeFirstResponder:` while `input.key` intercepts chords and `typed()` preserves the formatted sequence; fall back to `tableRow` and column index in `Table.setCellValue` when AppKit clears `w.editing` before `tableView:setObjectValue:forTableColumn:row:`. All 20 native Cocoa peer tests pass on macOS.

### Changed

- Restyled widgets on GTK4, Win32, and Cocoa: rounded group boxes and frames, capsule tracks with white knobs on dials and range sliders, and softer borders. Cocoa also gets large push buttons, SF Symbols in tool boxes and command links, rounded scroll views, inset lists, and a transparent title bar.
- GTK 4.10 is the oldest GTK4 supported.
- `WeekNumberColumn.weekNumber` returns the ISO 8601 week.
- Backend contract: `setWindowContent` also takes the content it replaces.
- The README lists the new widgets and the enable, validation, and append calls. Form screenshots match the current demo.
- The form demo placeholders use generic names.

## [0.0.1] - 2026-09-20

First scaffold. Zig 0.16.0.

- One widget tree. `-Dbackend=gtk4` realizes it with GTK4 widgets. The default headless backend runs that tree with no window system.
- `App`, `Window`, `Label`, `Button`, `TextInput` (including password), `Checkbox`, `Dropdown`, `Slider`, `Box`, and `Form`.
- Zig fields are the source of truth. `setText`, `setChecked`, and the other setters update the window and leave the change callback quiet.
- `click`, `typeText`, `toggle`, `select`, and `slide` take the user path in a test.
- Win32 and Cocoa modules return `error.BackendNotImplemented`.
