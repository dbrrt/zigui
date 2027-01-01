# zigui waves

This file began as the plan for 150 waves. Waves `001` through `156` landed. The tree ships the Qt Widgets and Qt Quick Controls listed in the coverage table, with headless tests and peers on GTK4, Win32, and Cocoa. Win32 is tested in Wine and Cocoa against GNUstep, not yet on Windows or macOS. [`docs/qt-parity.md`](docs/qt-parity.md#native-limits) lists what a native backend leaves out.

Do not restore `specs/`, `.specify/`, or a Spec Kit tree. Tests stay in Zig sources. A wave lands with `zig build test`. Each new widget follows the state and event convention in `README.md` and `src/widget.zig`. Headless is the test backend. GTK4, Cocoa, and Win32 realize the same tree.

Each wave is one shippable slice. Later waves wait on the depends line. A wave that is only docs or a measurement says so.

Parity means a caller can build the same screen with a zigui widget, layout, dialog, or window chrome. Abstract Qt bases (`QWidget`, `QAbstractButton`, `Control`, `Container`) map onto types zigui already has. `QStyleOption*` structs, Graphics View event subclasses, and model-adapter iterators are implementation detail of the owning component.

## Already in `src/`

- `App` and `Window`. One widget tree, backend chosen at comptime.
- `Label`, `Button`, `TextInput`, `TextArea`, `Checkbox`, `RadioGroup`, `Dropdown`, `Slider`, `DatePicker`, `TimePicker`, `DateTimePicker`.
- `Box` (horizontal and vertical) and two-column `Form`. Both can append and remove children after realization.
- Enable/disable, validation styling, tooltips, focus, tab order, window close, key events, and pointer events.
- Headless realization, simulation helpers (`click`, `typeText`, `toggle`, `select`, `slide`, `pick`), and GTK4 peers for that set, with native tests in `tests/`.
- Win32 and Cocoa peers for the same set.
- Waves `001` through `156` are done.
- [`docs/qt-parity.md`](docs/qt-parity.md) maps every coverage row to a zigui type.

## Rules for every wave

- Name the Qt Widgets class, the Qt Quick Controls type, or both.
- Keep the public API small. Export a new type from `src/zigui.zig` only when a caller needs it.
- Follow the state and event convention: Zig fields are the source of truth, `setX` stays quiet, `notifyX` drops an equal value, simulation helpers go through `notifyX`.
- Cover `setX` and `notifyX` with headless tests. Realize the same widget on GTK4, Win32, and Cocoa, with a case in `tests/` for each.
- A native backend that cannot do something says so in `docs/qt-parity.md`. Do not add a half peer.
- Do not leak backend types through the public API.
- Docs for a wave name what the caller constructs and what the widget reads back.

## Coverage

| Qt component | Wave |
| --- | --- |
| `QPlainTextEdit`, `TextArea` | 001 |
| `QRadioButton`, `RadioButton`, `QButtonGroup`, `ButtonGroup` | 002 |
| `QDateEdit` | 003 |
| `QTimeEdit` | 004 |
| `QDateTimeEdit` | 005 |
| enable / disable | 006 |
| validation styling | 007 |
| dynamic append | 008 |
| dynamic remove | 009 |
| keyboard focus | 010 |
| tab order | 011 |
| `QToolTip`, `ToolTip` | 012 |
| window close | 013 |
| key events | 014 |
| pointer events | 015 |
| `QSpinBox`, `SpinBox` | 016 |
| `QDoubleSpinBox`, `DoubleSpinBox` | 017 |
| `QProgressBar`, `ProgressBar` | 018 |
| `QScrollBar`, `ScrollBar` | 019 |
| `QDial`, `Dial` | 020 |
| `Switch` | 021 |
| `QToolButton`, `ToolButton` | 022 |
| `QCommandLinkButton` | 023 |
| `RoundButton` | 024 |
| `DelayButton` | 025 |
| `QLCDNumber` | 026 |
| `SearchField` | 027 |
| `QLabel` wrap | 028 |
| `QLabel` image | 029 |
| `QLabel` alignment | 030 |
| `QLineEdit` max length | 031 |
| `QLineEdit` read-only | 032 |
| `QLineEdit` echo modes | 033 |
| `QCompleter` | 034 |
| `QFontComboBox` | 035 |
| `QKeySequenceEdit` | 036 |
| `RangeSlider` | 037 |
| `ScrollIndicator` | 038 |
| `BusyIndicator` | 039 |
| `PageIndicator` | 040 |
| `QGridLayout` | 041 |
| `QSpacerItem` | 042 |
| `QSizePolicy` | 043 |
| `QFrame`, `Frame` | 044 |
| `QGroupBox`, `GroupBox` | 045 |
| `Pane` | 046 |
| `QStackedWidget`, `QStackedLayout` | 047 |
| `QTabBar`, `TabBar` | 048 |
| `QTabWidget` | 049 |
| `QToolBox` | 050 |
| `QSplitter`, `QSplitterHandle`, `SplitView`, `SplitHandle` | 051 |
| `QScrollArea`, `ScrollView` | 052 |
| `QSizeGrip` | 053 |
| `QFormLayout` spanning rows | 054 |
| layout margins | 055 |
| `QStringListModel` | 056 |
| `QListWidget`, `QListView` | 057 |
| list selection | 058 |
| list icons | 059 |
| `QTableWidget`, `QTableView` | 060 |
| `QHeaderView`, `HorizontalHeaderView`, `VerticalHeaderView` | 061 |
| table sort | 062 |
| `QSortFilterProxyModel` | 063 |
| `QTreeWidget`, `QTreeView` | 064 |
| tree expand | 065 |
| `QColumnView` | 066 |
| `ItemDelegate` | 067 |
| `CheckDelegate` | 068 |
| `RadioDelegate` | 069 |
| `SwitchDelegate` | 070 |
| `SwipeDelegate` | 071 |
| `TableViewDelegate`, `TreeViewDelegate`, header delegates | 072 |
| `SelectionRectangle` | 073 |
| `QUndoView` | 074 |
| `QDataWidgetMapper` | 075 |
| `QFileSystemModel` | 076 |
| editable `QComboBox` | 077 |
| `QDialog`, `Dialog` | 078 |
| `QDialogButtonBox`, `DialogButtonBox` | 079 |
| `QMessageBox` | 080 |
| `QInputDialog` | 081 |
| `QFileDialog` open | 082 |
| `QFileDialog` save | 083 |
| `QFileDialog` directory | 084 |
| `QColorDialog` | 085 |
| `QFontDialog` | 086 |
| `QProgressDialog` | 087 |
| `QErrorMessage` | 088 |
| `QWizard`, `QWizardPage` | 089 |
| `QMainWindow`, `ApplicationWindow` | 090 |
| `QMenuBar`, `MenuBar`, `MenuBarItem` | 091 |
| `QMenu`, `Menu`, `MenuItem` | 092 |
| `ContextMenu` | 093 |
| `QToolBar`, `ToolBar` | 094 |
| `QStatusBar` | 095 |
| `QDockWidget` | 096 |
| `QAction`, `Action` | 097 |
| `QActionGroup`, `ActionGroup` | 098 |
| `MenuSeparator` | 099 |
| `ToolSeparator` | 100 |
| `TabButton` | 101 |
| `Drawer` | 102 |
| `Page` | 103 |
| `StackView` | 104 |
| `SwipeView` | 105 |
| `Popup`, `Overlay` | 106 |
| `Tumbler` | 107 |
| `QTextEdit` | 108 |
| `QTextBrowser` | 109 |
| `QCalendarWidget`, `Calendar`, `CalendarModel` | 110 |
| `MonthGrid`, `DayOfWeekRow`, `WeekNumberColumn` | 111 |
| `QSplashScreen` | 112 |
| `QSystemTrayIcon` | 113 |
| `QRubberBand` | 114 |
| `QWhatsThis` | 115 |
| `QMdiArea`, `QMdiSubWindow` | 116 |
| `QFocusFrame` | 117 |
| window flags | 118 |
| wheel events | 119 |
| drag and drop | 120 |
| clipboard | 121 |
| gestures | 122 |
| `QAccessibleWidget` | 123 |
| cursor shapes | 124 |
| palette | 125 |
| high DPI | 126 |
| `QGraphicsView`, `QGraphicsScene` | 127 |
| graphics shapes | 128 |
| graphics pixmap and text | 129 |
| graphics zoom and pan | 130 |
| `QRhiWidget` | 131 |
| Cocoa backend | 132 |
| Win32 backend | 133 |
| `auto` backend | 134 |
| headless snapshot | 135 |
| widget gallery | 136 |
| form example refresh | 137 |
| mnemonics | 138 |
| default and cancel buttons | 139 |
| window title and icon | 140 |
| multiple windows | 141 |
| modal dialogs | 142 |
| undo stack | 143 |
| table cell edit | 144 |
| tree check items | 145 |
| button and menu icons | 146 |
| toolbar overflow | 147 |
| dock tabbing | 148 |
| print dialogs | 149 |
| parity checklist | 150 |
| native component screenshots | 151 |
| OpenMint component documentation | 152 |
| GitHub Pages docs deployment | 153 |
| label vertical alignment on Cocoa | 154 |
| icons on check rows on Cocoa | 155 |
| tray icon on Cocoa | 156 |

`QApplication`, `QWidget`, `QPushButton`, `QCheckBox`, `QComboBox`, `QSlider`, `QLineEdit`, `QLabel`, `QHBoxLayout`, `QVBoxLayout`, `QBoxLayout`, `QFormLayout`, `Button`, `CheckBox`, `ComboBox`, `Slider`, `TextField`, `Label`, and `AbstractButton` are already in the tree.

---

## Form widgets

Waves `001` through `015` landed. `zig build test` covers each gate.

### 001 — TextArea

A multi-line field holds text with newlines. Qt: `QPlainTextEdit`, `TextArea`.

- In: `TextArea` with `.value`, `setText`, `notifyChanged`, `typeText`, and `on_change`.
- Out: rich text. That is 108.
- Depends: none.
- Gate: `typeText("a\nb")` stores `"a\nb"` and fires `on_change` once. `setText` stays quiet.
- Done when: headless tests cover both paths, and GTK4 realizes a `GtkTextView`.

### 002 — RadioGroup

One choice from a visible set. Qt: `QRadioButton`, `RadioButton`, `QButtonGroup`, `ButtonGroup`.

- In: `RadioGroup` built from option labels. `.selected` is the index, or none when the list is empty.
- Out: per-option disable.
- Depends: none.
- Gate: `select(1)` sets `.selected` to 1 and fires `on_change` once. Selecting 1 again drops.
- Done when: headless tests cover select, equal-value drop, and an empty group. GTK4 shows one checked radio.

### 003 — DatePicker

A calendar date with year, month, and day. Qt: `QDateEdit`.

- In: `DatePicker` with `setDate`, `notifyDate`, and rejection of an impossible date.
- Out: locale format strings. The public API stays integer year, month, day.
- Depends: none.
- Gate: `setDate(2026, 9, 20)` reads back the same date and stays quiet. 31 April keeps the previous date.
- Done when: headless tests cover set, notify, and reject. GTK4 realizes a date peer.

### 004 — TimePicker

A time of day. Qt: `QTimeEdit`.

- In: hour, minute, and second fields with the same set/notify split as 003.
- Out: time zones.
- Depends: 003.
- Gate: `setTime(9, 30, 0)` reads back. Minute 60 is rejected.
- Done when: headless tests cover set, notify, and reject.

### 005 — DateTimePicker

Date and time in one control. Qt: `QDateTimeEdit`.

- In: the 003 date plus the 004 time.
- Out: a calendar popup. That is 110.
- Depends: 003, 004.
- Gate: setting either half leaves the other half unchanged.
- Done when: headless tests cover a combined set and a combined notify.

### 006 — Enable and disable

A disabled widget stays in the layout and ignores user input. Qt: `QWidget::setEnabled`.

- In: `.enabled` and `setEnabled` on every interactive widget.
- Out: per-option disable inside a group.
- Depends: none.
- Gate: `click` on a disabled `Button` does not fire `on_click`. `typeText` on a disabled `TextInput` leaves `.value` unchanged. `setText` still updates a disabled field.
- Done when: headless tests cover Button, TextInput, Checkbox, Dropdown, and Slider.

### 007 — Validation styling

The caller marks a field valid or invalid. Qt: a widget property plus a style hint.

- In: `.valid` and `setValid` on input widgets. The toolkit does not run the rule.
- Out: automatic validation on each keystroke.
- Depends: none.
- Gate: `setValid(false)` sets `.valid` false. A later user edit leaves `.valid` unchanged.
- Done when: headless tests cover TextInput and TextArea. GTK4 applies an error class.

### 008 — Append children

A realized `Box` or `Form` accepts a new child. Qt: layout `addWidget`.

- In: `Box.append` and `Form.append`.
- Out: insert at an index.
- Depends: none.
- Gate: a `Box` with two children has three after append, in order. A `Form` append adds row N+1.
- Done when: headless tests cover both containers before and after realization. GTK4 shows the new child.

### 009 — Remove children

A realized container drops a child. Qt: layout `removeWidget`.

- In: `Box.remove` and `Form.remove` of a whole row.
- Out: destroy of the widget. The arena still owns it.
- Depends: 008.
- Gate: removing the middle child of `[A, B, C]` leaves `[A, C]`. A second remove is a no-op.
- Done when: headless tests cover Box and Form.

### 010 — Keyboard focus

One widget holds focus. Qt: `QWidget::setFocus`.

- In: `setFocus`, `.focused`, and a focus-change callback.
- Out: a custom focus ring. GTK4 uses the native ring.
- Depends: 006.
- Gate: focusing B clears focus on A. A disabled widget refuses focus.
- Done when: headless tests cover the move and the disabled refusal.

### 011 — Tab order

Tab moves focus through a declared order. Qt: `QWidget::setTabOrder`.

- In: `Window.setTabOrder` as a list of widgets. Default order is tree order.
- Out: Shift-Tab wrapping policy beyond reverse of the same list.
- Depends: 010.
- Gate: Tab from the first widget focuses the second. Tab from the last wraps to the first.
- Done when: headless tests drive Tab through the list.

### 012 — Tooltip

Hover text on a widget. Qt: `QToolTip`, `ToolTip`.

- In: `.tooltip` on every widget.
- Out: rich tooltip content.
- Depends: none.
- Gate: a widget constructed with a tooltip keeps that string after realization.
- Done when: headless tests read the tooltip back. GTK4 sets the native tooltip.

### 013 — Window close

Closing the last window ends `run`. Qt: `QWidget` close event.

- In: `Window.on_close`. Returning false keeps the window open.
- Out: unsaved-change prompts. The caller builds those with 080.
- Depends: none.
- Gate: a close with no handler ends the headless run. A handler that returns false leaves the window presented.
- Done when: headless tests cover both outcomes.

### 014 — Key events

A focused widget receives key press and release. Qt: key events.

- In: `on_key` with a key code, text, and modifiers.
- Out: input-method composition.
- Depends: 010.
- Gate: a key sent to the focused widget reaches `on_key`. An unfocused widget does not see it.
- Done when: headless tests cover focus routing.

### 015 — Pointer events

A widget receives press, release, and move. Qt: mouse events.

- In: `on_pointer` with button, position, and kind.
- Out: hover cursors. That is 124.
- Depends: none.
- Gate: a press on a `Label` fires `on_pointer` with that position.
- Done when: headless tests cover press, release, and move.

---

## Basic controls

### 016 — SpinBox

An integer stepper. Qt: `QSpinBox`, `SpinBox`.

- In: min, max, step, `.value`, `setValue`, `notifyValue`, `stepBy`.
- Out: prefix and suffix text.
- Depends: none.
- Gate: `setValue` clamps. `stepBy(1)` fires `on_change` once. An equal notify drops.
- Done when: headless tests cover clamp, step, and drop. GTK4 realizes a `GtkSpinButton`.

### 017 — DoubleSpinBox

A floating stepper. Qt: `QDoubleSpinBox`, `DoubleSpinBox`.

- In: the 016 surface with `f64` and a decimal count.
- Out: scientific notation.
- Depends: 016.
- Gate: step respects the decimal count. Clamp matches min and max.
- Done when: headless tests cover a fractional step.

### 018 — ProgressBar

A read-only completion bar. Qt: `QProgressBar`, `ProgressBar`.

- In: min, max, `.value`, `setValue`. Optional indeterminate flag.
- Out: a text format string.
- Depends: none.
- Gate: `setValue` clamps and does not fire a change callback.
- Done when: headless tests cover clamp and the indeterminate flag. GTK4 realizes a `GtkProgressBar`.

### 019 — ScrollBar

A standalone scroll bar. Qt: `QScrollBar`, `ScrollBar`.

- In: orientation, min, max, page, `.value`, `setValue`, `notifyValue`, `slide`.
- Out: kinetic scrolling.
- Depends: none.
- Gate: `slide` fires `on_change`. `setValue` stays quiet. Page cannot exceed the range.
- Done when: headless tests cover both orientations.

### 020 — Dial

A circular value. Qt: `QDial`, `Dial`.

- In: the `Slider` value convention on a dial.
- Out: wrapping from max back to min.
- Depends: none.
- Gate: `slide` and `setValue` match the `Slider` rules.
- Done when: headless tests cover clamp and equal-value drop.

### 021 — Switch

An on/off switch. Qt Quick: `Switch`.

- In: `Switch` with `.checked`, `setChecked`, `notifyToggled`, `toggle`.
- Out: a third mixed state.
- Depends: none.
- Gate: `toggle` fires `on_toggle`. `setChecked` stays quiet.
- Done when: headless tests match the `Checkbox` convention. GTK4 realizes a `GtkSwitch`.

### 022 — ToolButton

A compact button for a toolbar. Qt: `QToolButton`, `ToolButton`.

- In: `ToolButton` with label, optional icon name, and `on_click`.
- Out: a menu attached to the button. That waits on 092.
- Depends: none.
- Gate: `click` fires `on_click`. A disabled tool button does not.
- Done when: headless tests cover click and disable. Disable waits on 006 if that wave has landed; otherwise this wave adds disable only for `ToolButton`.

### 023 — CommandLinkButton

A button with a title and a description. Qt: `QCommandLinkButton`.

- In: title, description, `on_click`.
- Out: a custom glyph.
- Depends: none.
- Gate: `click` fires once. The description is readable on the widget.
- Done when: headless tests cover click. GTK4 realizes a button with both strings.

### 024 — RoundButton

A circular push button. Qt Quick: `RoundButton`.

- In: `RoundButton` with the `Button` click convention.
- Out: a custom radius.
- Depends: none.
- Gate: `click` fires `on_click`.
- Done when: headless tests cover click. GTK4 realizes a circular button.

### 025 — DelayButton

A button that fires after a hold. Qt Quick: `DelayButton`.

- In: hold duration, progress 0..1, `on_activate`.
- Out: a cancel on pointer leave beyond resetting progress.
- Depends: 015.
- Gate: a hold shorter than the duration does not fire. A completed hold fires once.
- Done when: headless tests drive both holds.

### 026 — LCDNumber

A numeric readout. Qt: `QLCDNumber`.

- In: `.value`, `setValue`, digit count.
- Out: hexadecimal and binary modes.
- Depends: none.
- Gate: `setValue` stores the number. There is no change callback.
- Done when: headless tests cover set and digit overflow.

### 027 — SearchField

A single-line field with a clear action. Qt Quick: `SearchField`.

- In: `TextInput` plus a clear that sets the value to empty through `notifyChanged`.
- Out: search-submit on Enter. That waits on 014.
- Depends: none.
- Gate: clear empties `.value` and fires `on_change` once. Clear on an empty field drops.
- Done when: headless tests cover clear and drop.

### 028 — Label wrap

A label wraps onto more than one line. Qt: `QLabel::setWordWrap`.

- In: `.wrap` on `Label`.
- Out: ellipsis.
- Depends: none.
- Gate: a wrapping label keeps its full text. Wrap does not change `setText`.
- Done when: headless tests read wrap and text. GTK4 turns wrap on.

### 029 — Label image

A label shows an image. Qt: `QLabel::setPixmap`.

- In: `.image_path` on `Label`. Text and image may both be set.
- Out: in-memory pixel buffers.
- Depends: none.
- Gate: constructing a label with an image path stores that path.
- Done when: headless tests read the path. GTK4 loads the file.

### 030 — Label alignment

A label aligns its text. Qt: `QLabel::setAlignment`.

- In: horizontal and vertical alignment on `Label`.
- Out: justified text.
- Depends: none.
- Gate: the constructed alignment is readable after realization.
- Done when: headless tests cover left, center, and right.

### 031 — TextInput max length

A field refuses text past a character cap. Qt: `QLineEdit::setMaxLength`.

- In: `.max_length` on `TextInput`.
- Out: a cap on `TextArea`.
- Depends: none.
- Gate: `typeText` past the cap stores only the prefix and fires once.
- Done when: headless tests cover type and set.

### 032 — TextInput read-only

A field shows text the user cannot edit. Qt: `QLineEdit::setReadOnly`.

- In: `.read_only` on `TextInput`.
- Out: read-only `TextArea`.
- Depends: none.
- Gate: `typeText` on a read-only field leaves `.value` unchanged. `setText` still updates it.
- Done when: headless tests cover both paths.

### 033 — TextInput echo modes

A field can hide, show, or reveal text. Qt: `QLineEdit::EchoMode`.

- In: echo mode `normal`, `password`, `no_echo`, `password_on_edit`. Existing `.password = true` maps to `password`.
- Out: a custom mask character.
- Depends: none.
- Gate: each mode stores the real `.value`. Password mode still keeps the value off the public print path used by the form demo.
- Done when: headless tests cover all four modes.

### 034 — Completer

A field offers completions from a string list. Qt: `QCompleter`.

- In: a completion list on `TextInput`. Typing filters the list. Choosing a completion sets the value through `notifyChanged`.
- Out: a model-backed completer. That waits on 056.
- Depends: none.
- Gate: typing a prefix yields the matching completions. Choosing one updates `.value`.
- Done when: headless tests cover filter and choose.

### 035 — FontComboBox

A dropdown of font family names. Qt: `QFontComboBox`.

- In: `FontComboBox` with `.selected` family name.
- Out: writing-system filters.
- Depends: none.
- Gate: `select` fires `on_change` with the family. `setSelected` stays quiet.
- Done when: headless tests use a fixed family list so the test does not depend on installed fonts.

### 036 — KeySequenceEdit

A field that records a key chord. Qt: `QKeySequenceEdit`.

- In: `.sequence` as a string such as `"Ctrl+S"`, `setSequence`, `notifySequence`.
- Out: multi-chord sequences.
- Depends: 014.
- Gate: a recorded chord updates `.sequence` and fires once. `setSequence` stays quiet.
- Done when: headless tests cover set and notify.

### 037 — RangeSlider

Two handles on one track. Qt Quick: `RangeSlider`.

- In: `.first`, `.second`, min, max, `setRange`, `notifyRange`.
- Out: a vertical range slider.
- Depends: none.
- Gate: first cannot pass second. `setRange` stays quiet. A user move fires once.
- Done when: headless tests cover clamp and drop.

### 038 — ScrollIndicator

A non-interactive position mark. Qt Quick: `ScrollIndicator`.

- In: orientation, size, and position. No change callback.
- Out: animation of the indicator.
- Depends: 019.
- Gate: position is readable after `setPosition`.
- Done when: headless tests cover both orientations.

### 039 — BusyIndicator

A running activity mark. Qt Quick: `BusyIndicator`.

- In: `.running` and `setRunning`.
- Out: a custom spinner drawing.
- Depends: none.
- Gate: `setRunning(true)` sets `.running`. There is no change callback.
- Done when: headless tests cover start and stop. GTK4 realizes a `GtkSpinner`.

### 040 — PageIndicator

Dots for the current page. Qt Quick: `PageIndicator`.

- In: count, `.current`, `setCurrent`, `notifyCurrent`.
- Out: interactive dots that change the page. Read-only is enough for this wave.
- Depends: none.
- Gate: `setCurrent` clamps to `0 .. count-1`.
- Done when: headless tests cover clamp.

---

## Layout

### 041 — Grid

Children in rows and columns. Qt: `QGridLayout`.

- In: `Grid` with row, column, and optional span.
- Out: row and column stretch. That is 043.
- Depends: none.
- Gate: a 2×2 grid realizes four children in place.
- Done when: headless tests count realized children. GTK4 realizes a `GtkGrid`.

### 042 — Spacer

Empty stretch in a `Box` or `Grid`. Qt: `QSpacerItem`.

- In: `Spacer` with orientation and stretch.
- Out: a fixed-pixel spacer.
- Depends: none.
- Gate: a box with a spacer realizes the spacer as a child.
- Done when: headless tests count the spacer. GTK4 expands it.

### 043 — SizePolicy

A child says whether it grows. Qt: `QSizePolicy`.

- In: horizontal and vertical policy `fixed`, `minimum`, `expand` on widgets.
- Out: stretch factors beyond expand versus fixed.
- Depends: none.
- Gate: the policy is readable after construction.
- Done when: headless tests store the policy. GTK4 sets hexpand and vexpand.

### 044 — Frame

A bordered container. Qt: `QFrame`, `Frame`.

- In: `Frame` with one child.
- Out: shadow styles beyond a plain border.
- Depends: none.
- Gate: the child is realized inside the frame.
- Done when: headless tests realize frame and child. GTK4 realizes a `GtkFrame`.

### 045 — GroupBox

A titled group. Qt: `QGroupBox`, `GroupBox`.

- In: `GroupBox` with title and one child. Optional checkable title.
- Out: a radio title.
- Depends: 044.
- Gate: the title is readable. A checkable group exposes `.checked` with the checkbox convention.
- Done when: headless tests cover title and check.

### 046 — Pane

A padded container. Qt Quick: `Pane`.

- In: `Pane` with one child and padding.
- Out: a custom background color. That is 125.
- Depends: none.
- Gate: the child is realized inside the pane.
- Done when: headless tests realize pane and child.

### 047 — Stack

One visible child from a list. Qt: `QStackedWidget`, `QStackedLayout`.

- In: `Stack` with `.current`, `setCurrent`, `notifyCurrent`.
- Out: animation between pages.
- Depends: none.
- Gate: `setCurrent(1)` shows child 1. An out-of-range index is ignored.
- Done when: headless tests cover set, notify, and ignore.

### 048 — TabBar

A row of tabs without the pages. Qt: `QTabBar`, `TabBar`.

- In: tab labels, `.current`, `setCurrent`, `notifyCurrent`.
- Out: closable tabs.
- Depends: none.
- Gate: `select` fires once. `setCurrent` stays quiet.
- Done when: headless tests cover select and drop.

### 049 — TabWidget

Tabs plus a stack of pages. Qt: `QTabWidget`.

- In: `TabWidget` pairing 048 with 047.
- Out: tab icons. That is 146.
- Depends: 047, 048.
- Gate: selecting a tab shows the matching page.
- Done when: headless tests cover the pair.

### 050 — ToolBox

A column of titled pages. Qt: `QToolBox`.

- In: `ToolBox` with item titles and `.current`.
- Out: item icons.
- Depends: 047.
- Gate: opening item 2 sets `.current` to 2 and fires once.
- Done when: headless tests cover the change.

### 051 — Splitter

Two children with a drag handle. Qt: `QSplitter`, `QSplitterHandle`, `SplitView`, `SplitHandle`.

- In: `Splitter` with orientation, two children, and a split position.
- Out: more than two panes. Nested splitters cover that.
- Depends: 015.
- Gate: `setPosition` stores the position. A drag notify updates it and fires once.
- Done when: headless tests cover set and notify.

### 052 — ScrollArea

A viewport onto a larger child. Qt: `QScrollArea`, `QAbstractScrollArea`, `ScrollView`.

- In: `ScrollArea` with one child and scroll offsets.
- Out: overlay scroll bars. Pair with 019 when both exist.
- Depends: none.
- Gate: offsets are readable after `setOffset`.
- Done when: headless tests cover the child and the offsets. GTK4 realizes a `GtkScrolledWindow`.

### 053 — SizeGrip

A resize handle for a window. Qt: `QSizeGrip`.

- In: `SizeGrip` placed in a corner.
- Out: a custom grip drawing.
- Depends: none.
- Gate: the grip realizes as a widget in the tree.
- Done when: headless tests realize it. GTK4 shows a resize handle when the window allows resize.

### 054 — Form spanning rows

A form row can span both columns. Qt: `QFormLayout` spanning item.

- In: a `Form` row with a field and no caption, spanning the grid.
- Out: wrap-all-rows layout.
- Depends: none.
- Gate: a spanning row realizes its field. Captioned rows still align.
- Done when: headless tests cover a mixed form.

### 055 — Layout margins

A container insets its children. Qt: layout contents margins.

- In: margin on `Box`, `Grid`, `Form`, `Frame`, and `Pane`.
- Out: per-side margins.
- Depends: none.
- Gate: the constructed margin is readable after realization.
- Done when: headless tests store the margin. GTK4 applies it.

---

## Item views

### 056 — String list model

A list of strings a view can read. Qt: `QStringListModel`.

- In: `StringListModel` with rows, `setRows`, and a change callback.
- Out: insert and remove of one row. That is 008 applied to model data.
- Depends: none.
- Gate: row count and row text are readable. `setRows` replaces the list.
- Done when: headless tests cover read and replace.

### 057 — List

A vertical list of strings. Qt: `QListWidget`, `QListView`.

- In: `List` bound to a `StringListModel`, `.selected`, `select`.
- Out: multi-select. That is 058.
- Depends: 056.
- Gate: `select(2)` sets `.selected` to 2 and fires once.
- Done when: headless tests cover select and drop. GTK4 realizes a `GtkListView` or `GtkListBox`.

### 058 — List selection modes

Single, multiple, or no selection. Qt: `QAbstractItemView` selection mode.

- In: selection mode on `List`, and a selected-index list.
- Out: extended selection with Shift.
- Depends: 057.
- Gate: in multiple mode, selecting two rows keeps both. In none mode, `select` is a no-op.
- Done when: headless tests cover all three modes.

### 059 — List icons

A list row can show an icon. Qt: decoration role.

- In: an optional icon path per row.
- Out: in-memory icons.
- Depends: 057.
- Gate: a row with an icon path reads that path back.
- Done when: headless tests cover a row with and without an icon.

### 060 — Table

Rows and columns of strings. Qt: `QTableWidget`, `QTableView`.

- In: `Table` with row and column counts, cell text, `setCell`.
- Out: cell edit. That is 144.
- Depends: none.
- Gate: `setCell(1, 2, "x")` reads back `"x"`.
- Done when: headless tests cover set and read. GTK4 realizes a table peer.

### 061 — Headers

Column and row titles. Qt: `QHeaderView`, `HorizontalHeaderView`, `VerticalHeaderView`.

- In: header labels on `Table`.
- Out: header resize. That waits on 015.
- Depends: 060.
- Gate: a column title reads back after construction.
- Done when: headless tests cover both header orientations.

### 062 — Table sort

Clicking a header sorts rows. Qt: `QTableView` sorting.

- In: `sortBy(column, ascending)`.
- Out: stable sort of equal keys.
- Depends: 060, 061.
- Gate: sorting column 0 ascending orders the rows by that cell.
- Done when: headless tests cover both directions.

### 063 — Table filter

A filter hides rows that do not match. Qt: `QSortFilterProxyModel`.

- In: `setFilter(column, text)`. Empty text shows every row.
- Out: regular expressions.
- Depends: 060.
- Gate: a filter of `"an"` keeps rows whose cell contains `an`.
- Done when: headless tests cover match, miss, and clear.

### 064 — Tree

A tree of string nodes. Qt: `QTreeWidget`, `QTreeView`.

- In: `Tree` with nested nodes, `.selected`, `select`.
- Out: columns beyond the first. That waits on 061 applied to trees.
- Depends: none.
- Gate: `select` of a child node fires once with that node.
- Done when: headless tests cover select. GTK4 realizes a tree peer.

### 065 — Tree expand

A node opens and closes. Qt: `QTreeView` expand.

- In: `expand`, `collapse`, `.expanded`.
- Out: expand-all.
- Depends: 064.
- Gate: collapse hides children from the visible walk. Expand restores them.
- Done when: headless tests cover both.

### 066 — ColumnView

Miller columns. Qt: `QColumnView`.

- In: `ColumnView` on a tree model, with one selected node per column.
- Out: a preview column.
- Depends: 064.
- Gate: selecting a parent fills the next column with its children.
- Done when: headless tests cover two columns.

### 067 — ItemDelegate

A list row uses a caller-chosen display. Qt Quick: `ItemDelegate`.

- In: a delegate that maps a row to a `Label` or `Button`.
- Out: arbitrary widget delegates.
- Depends: 057.
- Gate: the realized row shows the delegate text.
- Done when: headless tests realize a list with the delegate.

### 068 — CheckDelegate

A list row with a checkbox. Qt Quick: `CheckDelegate`.

- In: a checkable row with the checkbox convention.
- Out: tri-state.
- Depends: 057.
- Gate: toggling the row check fires `on_toggle` and leaves selection unchanged.
- Done when: headless tests cover toggle and drop.

### 069 — RadioDelegate

A list row with a radio mark. Qt Quick: `RadioDelegate`.

- In: exclusive check among radio rows.
- Out: radio rows across two lists.
- Depends: 057, 002.
- Gate: checking row 2 unchecks row 1.
- Done when: headless tests cover the exclusive change.

### 070 — SwitchDelegate

A list row with a switch. Qt Quick: `SwitchDelegate`.

- In: a switch on the row, same convention as 021.
- Out: none beyond the row.
- Depends: 057, 021.
- Gate: toggling the row switch fires once.
- Done when: headless tests cover toggle.

### 071 — SwipeDelegate

A list row reveals an action when swiped. Qt Quick: `SwipeDelegate`.

- In: a swipe that exposes one action button.
- Out: swipe from both sides.
- Depends: 057, 015.
- Gate: a completed swipe shows the action. Activating it fires the action callback.
- Done when: headless tests drive the swipe.

### 072 — Table and tree delegates

Table cells and tree rows use the same delegate idea. Qt Quick: `TableViewDelegate`, `TreeViewDelegate`, `HorizontalHeaderViewDelegate`, `VerticalHeaderViewDelegate`.

- In: delegates for table cells, tree rows, and headers.
- Out: edit delegates. That is 144.
- Depends: 060, 064, 067.
- Gate: a table cell and a tree row realize the delegate text.
- Done when: headless tests cover both.

### 073 — SelectionRectangle

A drag rectangle selects table cells. Qt Quick: `SelectionRectangle`.

- In: a rectangle that selects the cells it covers.
- Out: additive selection with Ctrl.
- Depends: 060, 015.
- Gate: a rectangle over cells `(0,0)` through `(1,1)` selects those four cells.
- Done when: headless tests cover the rectangle.

### 074 — UndoView

A list of undo commands. Qt: `QUndoView`.

- In: `UndoView` bound to the stack from 143 if that wave has landed; otherwise this wave includes a minimal stack with push and undo.
- Out: redo labels beyond the command text.
- Depends: none.
- Gate: pushing two commands lists both. Undo moves the current index.
- Done when: headless tests cover push and undo.

### 075 — DataWidgetMapper

A model row fills a set of widgets. Qt: `QDataWidgetMapper`.

- In: `Mapper` from a table row onto `TextInput` and `Label` widgets.
- Out: submit policy beyond manual `submit`.
- Depends: 060.
- Gate: `setCurrent(1)` writes row 1 into the mapped widgets without firing their change callbacks.
- Done when: headless tests cover the map and a manual submit.

### 076 — FileSystemModel

A model of files in a directory. Qt: `QFileSystemModel`.

- In: `FileSystemModel` rooted at a path, listing names.
- Out: file icons. That is 059 applied to this model.
- Depends: 056.
- Gate: a temp directory with two files yields two rows.
- Done when: headless tests use a temp directory.

### 077 — Editable ComboBox

A dropdown the user can also type into. Qt: `QComboBox::setEditable`.

- In: `.editable` on `Dropdown`, plus `.text`.
- Out: insert of a typed value into the list.
- Depends: none.
- Gate: typing sets `.text` and fires `on_change`. Choosing an item sets both `.selected` and `.text`.
- Done when: headless tests cover type and choose.

---

## Dialogs and chrome

### 078 — Dialog

A secondary window. Qt: `QDialog`, `Dialog`.

- In: `Dialog` with title, content, `open`, `close`.
- Out: modality. That is 142.
- Depends: none.
- Gate: `open` presents the dialog. `close` hides it.
- Done when: headless tests cover open and close.

### 079 — DialogButtonBox

Standard dialog buttons. Qt: `QDialogButtonBox`, `DialogButtonBox`.

- In: a box with OK, Cancel, and optional Apply, each a `Button`.
- Out: platform button order beyond OK then Cancel.
- Depends: none.
- Gate: clicking OK fires the OK handler.
- Done when: headless tests cover OK and Cancel.

### 080 — MessageBox

A short message with buttons. Qt: `QMessageBox`.

- In: `MessageBox.information`, `.warning`, `.question` returning the chosen button.
- Out: custom button labels beyond OK, Yes, No, Cancel.
- Depends: 078, 079.
- Gate: a question answered Yes reads back Yes.
- Done when: headless tests drive each kind.

### 081 — InputDialog

One value from the user. Qt: `QInputDialog`.

- In: text, integer, and item prompts.
- Out: double prompts. That reuses 017.
- Depends: 078.
- Gate: accepting a text prompt returns the typed string. Cancel returns none.
- Done when: headless tests cover accept and cancel.

### 082 — FileDialog open

Pick an existing file. Qt: `QFileDialog::getOpenFileName`.

- In: `FileDialog.open` returning a path or none.
- Out: multi-select.
- Depends: 078.
- Gate: a headless dialog given a path returns that path. Cancel returns none.
- Done when: headless tests cover both. GTK4 may use `GtkFileDialog`.

### 083 — FileDialog save

Pick a save path. Qt: `QFileDialog::getSaveFileName`.

- In: `FileDialog.save`.
- Out: overwrite confirmation. The caller can use 080.
- Depends: 082.
- Gate: a chosen path reads back.
- Done when: headless tests cover save and cancel.

### 084 — Directory dialog

Pick a directory. Qt: `QFileDialog::getExistingDirectory`.

- In: `FileDialog.directory`.
- Out: a sidebar of places.
- Depends: 082.
- Gate: a chosen directory reads back.
- Done when: headless tests cover choose and cancel.

### 085 — ColorDialog

Pick a color. Qt: `QColorDialog`.

- In: `ColorDialog` returning RGB.
- Out: alpha.
- Depends: 078.
- Gate: accepting `(255, 0, 0)` reads back that triple.
- Done when: headless tests cover accept and cancel.

### 086 — FontDialog

Pick a font. Qt: `QFontDialog`.

- In: family, size, bold, italic.
- Out: writing-system filters.
- Depends: 078, 035.
- Gate: accepting a family and size reads both back.
- Done when: headless tests use a fixed family list.

### 087 — ProgressDialog

A dialog with a progress bar and cancel. Qt: `QProgressDialog`.

- In: label, progress, cancel button.
- Out: auto-close and auto-reset.
- Depends: 018, 078.
- Gate: `setValue` updates the bar. Cancel fires `on_cancel`.
- Done when: headless tests cover both.

### 088 — ErrorMessage

A dialog that can hide repeats. Qt: `QErrorMessage`.

- In: `ErrorMessage.show(text)`. A "do not show again" check suppresses the next identical text.
- Out: a log of suppressed messages.
- Depends: 078.
- Gate: the second identical show is skipped after the check is set.
- Done when: headless tests cover show and suppress.

### 089 — Wizard

A sequence of pages. Qt: `QWizard`, `QWizardPage`.

- In: `Wizard` with pages, Next, Back, Finish.
- Out: a side bar of page titles.
- Depends: 047, 078.
- Gate: Next moves to page 2. Back returns to page 1. Finish on the last page closes.
- Done when: headless tests cover the three actions.

### 090 — MainWindow

A window with menu, toolbar, central content, and status. Qt: `QMainWindow`, `ApplicationWindow`.

- In: `MainWindow` slots for those four regions. Central content is required.
- Out: dock regions. That is 096.
- Depends: none.
- Gate: a main window realizes its central child.
- Done when: headless tests realize a main window with central content.

### 091 — MenuBar

A menu bar on a window. Qt: `QMenuBar`, `MenuBar`, `MenuBarItem`.

- In: `MenuBar` with named menus.
- Out: native macOS menu bar placement. Cocoa wave 132 owns that.
- Depends: 090.
- Gate: the bar realizes with the constructed menu titles.
- Done when: headless tests read the titles.

### 092 — Menu

A popup menu of items. Qt: `QMenu`, `Menu`, `MenuItem`.

- In: `Menu` with items that fire `on_click`. Nested menus.
- Out: checkable menu items. That can reuse 068.
- Depends: 091.
- Gate: activating an item fires its handler once.
- Done when: headless tests cover activate and a nested item.

### 093 — ContextMenu

A menu opened from a widget. Qt Quick: `ContextMenu`.

- In: `.context_menu` on a widget.
- Out: platform placement beyond at the pointer.
- Depends: 092, 015.
- Gate: a context request on the widget opens the menu.
- Done when: headless tests open the menu from the widget.

### 094 — ToolBar

A strip of tool buttons. Qt: `QToolBar`, `ToolBar`.

- In: `ToolBar` with `ToolButton` children.
- Out: overflow. That is 147.
- Depends: 022, 090.
- Gate: a toolbar realizes its buttons in order.
- Done when: headless tests count the buttons.

### 095 — StatusBar

A status line on a main window. Qt: `QStatusBar`.

- In: `StatusBar.setText` and a temporary message.
- Out: permanent widgets in the bar.
- Depends: 090.
- Gate: `setText` updates the readable text.
- Done when: headless tests cover set and temporary message.

### 096 — DockWidget

A panel docked to a main window. Qt: `QDockWidget`.

- In: `DockWidget` with title, child, and dock side.
- Out: floating. Tabbing is 148.
- Depends: 090.
- Gate: a dock on the left realizes with its child.
- Done when: headless tests cover left and right.

### 097 — Action

One command shared by menu, toolbar, and shortcut. Qt: `QAction`, `Action`.

- In: `Action` with text, `on_trigger`, enabled, and optional shortcut.
- Out: icons. That is 146.
- Depends: 006.
- Gate: triggering the action fires once. A disabled action does not fire.
- Done when: headless tests cover trigger and disable.

### 098 — ActionGroup

Exclusive or independent actions. Qt: `QActionGroup`, `ActionGroup`.

- In: `ActionGroup` with exclusive flag.
- Out: none beyond the group.
- Depends: 097.
- Gate: in exclusive mode, triggering B unchecks A.
- Done when: headless tests cover exclusive and independent.

### 099 — MenuSeparator

A separator in a menu. Qt Quick: `MenuSeparator`.

- In: a separator item in `Menu`.
- Out: none.
- Depends: 092.
- Gate: a menu with two items and a separator realizes three entries.
- Done when: headless tests count the entries.

### 100 — ToolSeparator

A separator in a toolbar. Qt Quick: `ToolSeparator`.

- In: a separator child in `ToolBar`.
- Out: none.
- Depends: 094.
- Gate: a toolbar realizes the separator between two buttons.
- Done when: headless tests count the children.

### 101 — TabButton

A button styled for a tab bar. Qt Quick: `TabButton`.

- In: `TabButton` used as a `TabBar` child.
- Out: none beyond the tab.
- Depends: 048.
- Gate: clicking the tab button selects that tab.
- Done when: headless tests cover the click.

### 102 — Drawer

A side panel that opens and closes. Qt Quick: `Drawer`.

- In: `Drawer` with side, `.open`, `open`, `close`.
- Out: swipe to open. That waits on 122.
- Depends: 090.
- Gate: `open` sets `.open`. `close` clears it.
- Done when: headless tests cover both.

### 103 — Page

A page with optional header and footer. Qt Quick: `Page`.

- In: `Page` with title, content, header, footer.
- Out: none beyond the slots.
- Depends: none.
- Gate: the content child realizes inside the page.
- Done when: headless tests realize a page with a title.

### 104 — StackView

Push and pop of pages. Qt Quick: `StackView`.

- In: `StackView.push`, `pop`, `.depth`.
- Out: replace and pop-to-root beyond one pop.
- Depends: 103.
- Gate: push increases depth. Pop restores the previous page.
- Done when: headless tests cover push and pop.

### 105 — SwipeView

Pages moved by swipe. Qt Quick: `SwipeView`.

- In: `SwipeView` with `.current` and a swipe that changes it.
- Out: interactive drag of the page.
- Depends: 047, 015.
- Gate: a swipe to the next page increments `.current` and fires once.
- Done when: headless tests drive the swipe.

### 106 — Popup and Overlay

A popup layered above the window. Qt Quick: `Popup`, `Overlay`.

- In: `Popup.open` and `close`, with one child.
- Out: modal dimming. That is 142.
- Depends: none.
- Gate: `open` presents the popup. `close` hides it.
- Done when: headless tests cover both.

### 107 — Tumbler

A wheel of items. Qt Quick: `Tumbler`.

- In: `Tumbler` with items, `.current`, `setCurrent`, `notifyCurrent`.
- Out: wrap-around.
- Depends: none.
- Gate: `select` fires once. An equal notify drops.
- Done when: headless tests cover select and drop.

---

## Text, calendar, extras

### 108 — Rich TextEdit

A multi-line editor with bold and italic. Qt: `QTextEdit`.

- In: `TextEdit` with plain `.value` plus `setBold` and `setItalic` on the selection.
- Out: fonts, colors, and lists.
- Depends: 001.
- Gate: the plain value round-trips. Bold on a range is readable as a span.
- Done when: headless tests cover plain text and one bold span.

### 109 — TextBrowser

A read-only rich view with links. Qt: `QTextBrowser`.

- In: `TextBrowser` with HTML-subset text and `on_link`.
- Out: a history of visited links.
- Depends: 108.
- Gate: activating a link fires `on_link` with the href. The view is read-only.
- Done when: headless tests cover the link.

### 110 — CalendarWidget

A month view that picks a date. Qt: `QCalendarWidget`, `Calendar`, `CalendarModel`.

- In: `CalendarWidget` with the 003 date convention.
- Out: date ranges.
- Depends: 003.
- Gate: picking a day updates the date and fires once.
- Done when: headless tests cover pick and drop.

### 111 — Calendar chrome

Weekday names, the day grid, and week numbers. Qt Quick: `MonthGrid`, `DayOfWeekRow`, `WeekNumberColumn`.

- In: those three pieces usable on their own and inside 110.
- Out: locale week start beyond a constructor option.
- Depends: 110.
- Gate: a March 2026 grid reports 31 days. Week numbers are readable.
- Done when: headless tests cover the three pieces.

### 112 — SplashScreen

A startup window. Qt: `QSplashScreen`.

- In: `SplashScreen` with an image path and a message, `show`, `finish`.
- Out: a progress message that updates.
- Depends: 029.
- Gate: `show` presents the splash. `finish` hides it.
- Done when: headless tests cover show and finish.

### 113 — SystemTrayIcon

An icon in the system tray. Qt: `QSystemTrayIcon`.

- In: `SystemTrayIcon` with icon path, tooltip, and `on_activate`.
- Out: a tray menu. That waits on 092.
- Depends: none.
- Gate: activate fires `on_activate`. Headless records the icon without a tray.
- Done when: headless tests cover activate.

### 114 — RubberBand

A rectangle drawn during a drag. Qt: `QRubberBand`.

- In: `RubberBand` with geometry, `show`, `hide`.
- Out: a line shape.
- Depends: 015.
- Gate: geometry is readable after `setGeometry`.
- Done when: headless tests cover show and hide.

### 115 — WhatsThis

A longer help string on a widget. Qt: `QWhatsThis`.

- In: `.whats_this` on widgets, and a mode that shows it.
- Out: a help browser.
- Depends: 012.
- Gate: the string is readable after construction.
- Done when: headless tests read it back.

### 116 — MDI area

Child windows inside one area. Qt: `QMdiArea`, `QMdiSubWindow`.

- In: `MdiArea` with `addSubWindow`, cascade, and tile.
- Out: tabbed MDI.
- Depends: none.
- Gate: adding two subwindows realizes both. Cascade keeps both visible.
- Done when: headless tests cover add and cascade.

### 117 — FocusFrame

A frame around the focused widget. Qt: `QFocusFrame`.

- In: `FocusFrame` that tracks the focused widget.
- Out: a custom frame drawing.
- Depends: 010.
- Gate: focusing a widget moves the frame to that widget.
- Done when: headless tests cover the move.

### 118 — Window flags

Resize, minimize, maximize, and stay-on-top. Qt: `QWidget` window flags.

- In: flags on `Window.Options`.
- Out: frameless windows.
- Depends: none.
- Gate: a non-resizable window stores that flag.
- Done when: headless tests read the flags. GTK4 applies resizable.

---

## Input and platform

### 119 — Wheel

Wheel motion on a widget. Qt: wheel events.

- In: `on_wheel` with delta and position.
- Out: pixel-precise touchpad deltas beyond integer steps.
- Depends: 015.
- Gate: a wheel event on a `Slider` can change its value through the existing notify path.
- Done when: headless tests deliver one wheel event.

### 120 — Drag and drop

A widget can start a drag and accept a drop of text. Qt: drag and drop.

- In: `on_drop` and a drag source of plain text.
- Out: file drops and custom MIME types.
- Depends: 015.
- Gate: dropping `"hello"` on a target fires `on_drop` with that text.
- Done when: headless tests cover drop.

### 121 — Clipboard

Copy and paste of plain text. Qt: clipboard.

- In: `App.clipboard` get and set.
- Out: image clipboard.
- Depends: none.
- Gate: set then get returns the same string.
- Done when: headless tests cover set and get. GTK4 uses the display clipboard when one exists.

### 122 — Gestures

Tap, swipe, and pinch. Qt: gesture events. Qt Quick swipe.

- In: `on_gesture` with kind and delta.
- Out: pan and tap-and-hold beyond those three.
- Depends: 015.
- Gate: a swipe gesture reaches `on_gesture`.
- Done when: headless tests deliver tap, swipe, and pinch.

### 123 — Accessibility

A widget exposes a name and a role. Qt: `QAccessibleWidget`.

- In: `.accessible_name` and `.accessible_role` on widgets.
- Out: a full accessibility tree walk.
- Depends: none.
- Gate: the name and role are readable after construction.
- Done when: headless tests cover a button and a text input.

### 124 — Cursor

A widget sets the pointer shape. Qt: `QCursor`.

- In: `.cursor` on widgets: arrow, hand, text, wait.
- Out: custom cursor images.
- Depends: none.
- Gate: the constructed cursor is readable.
- Done when: headless tests store the cursor. GTK4 applies it.

### 125 — Palette

Window background and text colors. Qt: `QPalette`.

- In: `App.palette` with window, text, and accent colors.
- Out: per-widget palettes.
- Depends: none.
- Gate: setting the palette stores the colors.
- Done when: headless tests read them back. GTK4 applies a CSS provider.

### 126 — High DPI

Sizes scale with the display factor. Qt: high-DPI scaling.

- In: `Window.scale` readable after realize. Widget sizes stay in logical pixels.
- Out: per-monitor scale changes while running.
- Depends: none.
- Gate: headless reports scale 1. A size of 100 stays 100 logical pixels.
- Done when: headless tests read the scale.

---

## Graphics

### 127 — GraphicsView

A scene of items in a view. Qt: `QGraphicsView`, `QGraphicsScene`.

- In: `GraphicsScene` and `GraphicsView` with add and remove of items.
- Out: BSP indexing.
- Depends: none.
- Gate: adding two items yields a scene count of 2.
- Done when: headless tests cover add and remove.

### 128 — Graphics shapes

Rectangle, ellipse, and line items. Qt: `QGraphicsRectItem`, `QGraphicsEllipseItem`, `QGraphicsLineItem`.

- In: those three item types with geometry.
- Out: polygon and path. Those can follow in a later patch if a caller needs them.
- Depends: 127.
- Gate: each item stores its geometry.
- Done when: headless tests cover all three.

### 129 — Graphics pixmap and text

Image and text items. Qt: `QGraphicsPixmapItem`, `QGraphicsSimpleTextItem`, `QGraphicsTextItem`.

- In: pixmap path and text items.
- Out: rich text items.
- Depends: 127.
- Gate: a text item reads back its string.
- Done when: headless tests cover pixmap and text.

### 130 — Graphics zoom and pan

The view scales and scrolls. Qt: `QGraphicsView` transform.

- In: `setScale` and `setOffset`.
- Out: rotate.
- Depends: 127.
- Gate: scale 2 is readable. Offset is readable.
- Done when: headless tests cover both.

### 131 — RhiWidget

A widget that owns a GPU surface. Qt: `QRhiWidget`.

- In: `GpuView` with a size. Headless records the size and does not create a device.
- Out: a drawing API. This wave only creates the surface.
- Depends: none.
- Gate: the widget realizes with the constructed size.
- Done when: headless tests realize it. GTK4 creates a native GL or Vulkan area if the platform has one; otherwise the wave stops at headless plus a GTK4 placeholder the size of the widget.

---

## Backends and closeout

### 132 — Cocoa backend

The shipped widget set runs in a native macOS window. Qt: the macOS platform plugin.

- In: Cocoa peers for every widget that exists when this wave starts.
- Out: a half backend. Constitution Principle IV still holds.
- Depends: none. Start after the widget set the form demo needs is stable; later widgets add their Cocoa peer in the same wave that adds the widget, once this backend exists.
- Gate: `examples/form.zig` builds with `-Dbackend=cocoa` on macOS and opens a window. Headless tests still pass.
- Done when: the form, counter, and hello examples run on Cocoa.

### 133 — Win32 backend

The shipped widget set runs in a native Windows window. Qt: the Windows platform plugin.

- In: Win32 peers for every widget that exists when this wave starts.
- Out: a half backend.
- Depends: none.
- Gate: `examples/form.zig` builds with `-Dbackend=win32` on Windows and opens a window. Headless tests still pass.
- Done when: the form, counter, and hello examples run on Win32.

### 134 — Auto backend

`zig build` without `-Dbackend` picks the host backend. Qt: platform plugin selection.

- In: Linux → gtk4, macOS → cocoa, Windows → win32, otherwise headless.
- Out: runtime switching.
- Depends: 132, 133.
- Gate: a Linux build without `-Dbackend` selects gtk4. Headless remains available by name.
- Done when: `build.zig` resolves `auto` per target OS.

### 135 — Headless snapshot

A headless window can dump its widget tree as text. This wave is a measurement.

- In: `Window.snapshot` listing widget kinds and values.
- Out: pixel snapshots.
- Depends: none.
- Gate: the form demo tree dumps labels, values, and layout kinds.
- Done when: a headless test compares the dump to a fixture.

### 136 — Widget gallery

An example window shows every shipped widget. This wave is docs.

- In: `examples/gallery.zig`.
- Out: a screenshot of every widget. Add those as each widget lands.
- Depends: none. Update the gallery in each later widget wave.
- Gate: `zig build run-gallery` realizes the gallery headless.
- Done when: the gallery constructs every public widget type.

### 137 — Form example refresh

The form demo uses the new form widgets. This wave is docs.

- In: `TextArea`, `RadioGroup`, and `DatePicker` on `examples/form.zig` once 001–003 have landed.
- Out: every later widget. Those stay in the gallery.
- Depends: 001, 002, 003.
- Gate: the headless form fill still submits.
- Done when: the form example constructs the three widgets.

### 138 — Mnemonics

Alt plus a letter activates a labeled widget. Qt: shortcut underline.

- In: `&` in a label or button caption marks the mnemonic.
- Out: conflict resolution beyond first match.
- Depends: 014.
- Gate: the mnemonic key activates the button.
- Done when: headless tests fire the mnemonic.

### 139 — Default and cancel buttons

Enter activates default. Escape activates cancel. Qt: `QPushButton` default and auto-default.

- In: `.default` and `.cancel` on `Button`.
- Out: default moving with focus.
- Depends: 014.
- Gate: Enter clicks the default button. Escape clicks the cancel button.
- Done when: headless tests cover both keys.

### 140 — Window title and icon

A realized window can change title and icon. Qt: `QWidget::setWindowTitle`, `setWindowIcon`.

- In: `Window.setTitle` and `Window.setIcon`.
- Out: a document-modified mark.
- Depends: none.
- Gate: `setTitle` updates the readable title.
- Done when: headless tests cover title. GTK4 updates the native title.

### 141 — Multiple windows

One app presents more than one window. Qt: several top-level `QWidget`s.

- In: two `createWindow` calls, both shown.
- Out: window parenting.
- Depends: none.
- Gate: headless presents two windows. Closing one leaves the other.
- Done when: headless tests cover two windows. Close waits on 013 if that wave has landed.

### 142 — Modal dialogs

A modal dialog blocks its parent. Qt: `QDialog::exec` modality.

- In: `.modal` on `Dialog`.
- Out: window-modal versus application-modal beyond one flag.
- Depends: 078.
- Gate: while a modal dialog is open, a click on the parent button does not fire.
- Done when: headless tests cover the block and the release after close.

### 143 — Undo stack

Push, undo, and redo of commands. Qt: `QUndoStack`.

- In: `UndoStack` with `push`, `undo`, `redo`, and command text.
- Out: command merging.
- Depends: none.
- Gate: push two, undo once, redo once restores the second command as current.
- Done when: headless tests cover the three operations.

### 144 — Table cell edit

A cell can be edited in place. Qt: item view edit triggers.

- In: edit of one cell through a `TextInput` overlay, committing through `notify`.
- Out: custom edit widgets.
- Depends: 060.
- Gate: committing `"z"` writes cell text `"z"` and fires once.
- Done when: headless tests cover commit and cancel.

### 145 — Tree check items

A tree node can be checked. Qt: `QTreeWidgetItem` check state.

- In: check state on tree nodes, with the checkbox convention.
- Out: tri-state parent checks.
- Depends: 064.
- Gate: checking a node fires once. Unchecking drops if already unchecked.
- Done when: headless tests cover check and drop.

### 146 — Button and menu icons

Buttons, tool buttons, and menu items show an icon. Qt: `QIcon` on those types.

- In: `.icon_path` on `Button`, `ToolButton`, `Action`, and menu items.
- Out: icon themes.
- Depends: 029.
- Gate: the icon path is readable after construction.
- Done when: headless tests cover a button and a menu item.

### 147 — Toolbar overflow

A narrow toolbar hides extra buttons behind an overflow menu. Qt: `QToolBar` overflow.

- In: overflow when the toolbar is narrower than its children.
- Out: a custom overflow icon.
- Depends: 094, 092.
- Gate: a toolbar given a width that fits one button places the rest in overflow.
- Done when: headless tests cover a fitting width and a narrow width.

### 148 — Dock tabbing

Two docks on the same side become tabs. Qt: `QMainWindow` tabified docks.

- In: `tabify(a, b)` and the current dock tab.
- Out: drag to retab.
- Depends: 096, 048.
- Gate: tabifying two left docks shows one tab bar with two tabs.
- Done when: headless tests cover tabify and select.

### 149 — Print dialogs

Print and page setup. Qt Print Support: `QPrintDialog`, `QPageSetupDialog`. These are UI components even though they live outside Qt Widgets.

- In: `PrintDialog` and `PageSetupDialog` returning accepted or cancelled, plus page size.
- Out: an actual print pipeline.
- Depends: 078.
- Gate: headless accept returns the chosen page size. Cancel returns none.
- Done when: headless tests cover both dialogs.

### 150 — Parity checklist

A docs page lists every Qt component in the coverage table and the zigui type that covers it. This wave is docs.

- In: `docs/qt-parity.md`.
- Out: new widgets.
- Depends: 136.
- Gate: every row in the coverage table above appears on the page with a zigui name.
- Done when: the page matches this file and the public API.

### 151 — Native component screenshots

Automated capture of every visual component and full-window demo on native macOS Cocoa Aqua.

- In: `tools/screenshots.zig`, `zig build screenshots`, `docs/screenshots/*.png` (81 PNGs), comptime coverage check over every `zigui.Widget` variant.
- Out: manual screenshot capture.
- Depends: 132, 136.
- Gate: `zig build screenshots` succeeds with zero leaks and covers every `Widget` variant at comptime.
- Done when: all 81 PNGs are generated under `docs/screenshots/`.

### 152 — OpenMint component documentation

A static documentation site in `docs/` using OpenMint (`docs/docs.json` + MDX) documenting every component with its screenshot, Zig usage snippet, key fields/methods, and Qt equivalent.

- In: `docs/docs.json`, `docs/logo*.svg`, guides, 11 component catalog pages, API reference, and frontmatter on `docs/qt-parity.md`.
- Out: custom web framework code.
- Depends: 150, 151.
- Gate: `omint validate docs`, `omint broken-links docs --check-anchors`, and `omint a11y docs` report zero errors; all 81 screenshots are referenced.
- Done when: `omint build docs` succeeds cleanly.

### 153 — GitHub Pages docs deployment

Automated PR documentation checks and GitHub Pages publishing via `dbrrt/openmint@v0.1.1`.

- In: `.github/workflows/docs.yml`, `.github/workflows/pages.yml`.
- Out: manual site uploads.
- Depends: 152.
- Gate: workflows pass validation and build the site with the configured `base-path`.
- Done when: both workflows are in `.github/workflows/`.

## Native limits

These waves close rows of the native limits table in `docs/qt-parity.md`.

### 154 — Label vertical alignment on Cocoa

AppKit draws text at the top of its cell. `Label.v_align` places it.

- In: `.start`, `.center`, and `.end` for text labels taller than their text.
- Out: Win32, and labels that show an image.
- Depends: 030, 132.
- Gate: a tall label draws its text in the top, middle, or bottom third.
- Done when: `test-cocoa` reads the drawn pixels back.

### 155 — Icons on check rows on Cocoa

`StringListModel` icons next to the check box, radio button, or switch of a row.

- In: the icon between the mark and the text.
- Out: icons larger than 16 points.
- Depends: 059, 068, 132.
- Gate: a row with an icon shows it, and a row without one keeps its plain text.
- Done when: `test-cocoa` covers both rows.

### 156 — Tray icon on Cocoa

`SystemTrayIcon` as an item in the menu bar.

- In: icon, tooltip, click, and `hide`. Without a picture the item shows the tooltip text.
- Out: a menu on the icon. GTK4 has no tray, and Win32 still shows nothing.
- Depends: 113, 132.
- Gate: a click on the item fires `on_activate` once. `hide` removes the item.
- Done when: headless tests cover `hide` and `test-cocoa` covers the click.

---

## Deferred

- `QStyle`, `QStyleOption*`, `QCommonStyle`, and style sheets. Native backends keep the platform look.
- Graphics View event subclasses, anchors, and effects. The scene waves cover items, view, zoom, and pan.
- `QRangeModel` and C++ iterator adapters. zigui models are Zig slices and trees.
- Qt Charts, Qt Data Visualization, Qt 3D, Qt Graphs, Qt WebEngine, and ActiveX.
- Qt Quick scene-graph primitives (`Rectangle`, `Image`, `ShaderEffect`) beyond the controls listed above.
- A visual designer.

## Order

`001` through `156` landed.

A wave that misses its gate does not start the waves that depend on it.
