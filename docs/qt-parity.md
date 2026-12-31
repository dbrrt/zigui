---
title: Qt parity
description: Complete 150-wave mapping from Qt Widgets and Qt Quick Controls to zigui types and native backend limits.
icon: check-check
---

Every coverage row in [`WAVES.md`](https://github.com/dbrrt/zigui/blob/main/WAVES.md) and the zigui type that covers it. The headless backend covers all of them. [Native limits](#native-limits) lists where a native backend does less.

| Qt component | Wave | zigui |
| --- | --- | --- |
| `QPlainTextEdit`, `TextArea` | 001 | `TextArea` |
| `QRadioButton`, `RadioButton`, `QButtonGroup`, `ButtonGroup` | 002 | `RadioGroup` |
| `QDateEdit` | 003 | `DatePicker` |
| `QTimeEdit` | 004 | `TimePicker` |
| `QDateTimeEdit` | 005 | `DateTimePicker` |
| enable / disable | 006 | `setEnabled` |
| validation styling | 007 | `setValid` |
| dynamic append | 008 | `Box.append / Form.append` |
| dynamic remove | 009 | `Box.remove / Form.remove` |
| keyboard focus | 010 | `setFocus` |
| tab order | 011 | `Window.setTabOrder` |
| `QToolTip`, `ToolTip` | 012 | `tooltip` |
| window close | 013 | `Window.on_close` |
| key events | 014 | `on_key` |
| pointer events | 015 | `on_pointer` |
| `QSpinBox`, `SpinBox` | 016 | `SpinBox` |
| `QDoubleSpinBox`, `DoubleSpinBox` | 017 | `DoubleSpinBox` |
| `QProgressBar`, `ProgressBar` | 018 | `ProgressBar` |
| `QScrollBar`, `ScrollBar` | 019 | `ScrollBar` |
| `QDial`, `Dial` | 020 | `Dial` |
| `Switch` | 021 | `Switch` |
| `QToolButton`, `ToolButton` | 022 | `ToolButton` |
| `QCommandLinkButton` | 023 | `CommandLinkButton` |
| `RoundButton` | 024 | `RoundButton` |
| `DelayButton` | 025 | `DelayButton` |
| `QLCDNumber` | 026 | `LCDNumber` |
| `SearchField` | 027 | `SearchField` |
| `QLabel` wrap | 028 | `Label.wrap` |
| `QLabel` image | 029 | `Label.image_path` |
| `QLabel` alignment | 030 | `Label.h_align` |
| `QLineEdit` max length | 031 | `TextInput.max_length` |
| `QLineEdit` read-only | 032 | `TextInput.read_only` |
| `QLineEdit` echo modes | 033 | `TextInput.echo` |
| `QCompleter` | 034 | `TextInput.completions` |
| `QFontComboBox` | 035 | `FontComboBox` |
| `QKeySequenceEdit` | 036 | `KeySequenceEdit` |
| `RangeSlider` | 037 | `RangeSlider` |
| `ScrollIndicator` | 038 | `ScrollIndicator` |
| `BusyIndicator` | 039 | `BusyIndicator` |
| `PageIndicator` | 040 | `PageIndicator` |
| `QGridLayout` | 041 | `Grid` |
| `QSpacerItem` | 042 | `Spacer` |
| `QSizePolicy` | 043 | `SizePolicy` |
| `QFrame`, `Frame` | 044 | `Frame` |
| `QGroupBox`, `GroupBox` | 045 | `GroupBox` |
| `Pane` | 046 | `Pane` |
| `QStackedWidget`, `QStackedLayout` | 047 | `Stack` |
| `QTabBar`, `TabBar` | 048 | `TabBar` |
| `QTabWidget` | 049 | `TabWidget` |
| `QToolBox` | 050 | `ToolBox` |
| `QSplitter`, `QSplitterHandle`, `SplitView`, `SplitHandle` | 051 | `Splitter` |
| `QScrollArea`, `ScrollView` | 052 | `ScrollArea` |
| `QSizeGrip` | 053 | `SizeGrip` |
| `QFormLayout` spanning rows | 054 | `Form.Row.span` |
| layout margins | 055 | `margin` |
| `QStringListModel` | 056 | `StringListModel` |
| `QListWidget`, `QListView` | 057 | `List` |
| list selection | 058 | `List.mode` |
| list icons | 059 | `StringListModel icons` |
| `QTableWidget`, `QTableView` | 060 | `Table` |
| `QHeaderView`, `HorizontalHeaderView`, `VerticalHeaderView` | 061 | `Table headers` |
| table sort | 062 | `Table.sortBy` |
| `QSortFilterProxyModel` | 063 | `Table.setFilter` |
| `QTreeWidget`, `QTreeView` | 064 | `Tree` |
| tree expand | 065 | `Tree.expand` |
| `QColumnView` | 066 | `ColumnView` |
| `ItemDelegate` | 067 | `List.delegate` |
| `CheckDelegate` | 068 | `List check rows` |
| `RadioDelegate` | 069 | `List radio rows` |
| `SwitchDelegate` | 070 | `List switch rows` |
| `SwipeDelegate` | 071 | `List swipe rows` |
| `TableViewDelegate`, `TreeViewDelegate`, header delegates | 072 | `Table/Tree delegates` |
| `SelectionRectangle` | 073 | `Table.selectRect` |
| `QUndoView` | 074 | `UndoView` |
| `QDataWidgetMapper` | 075 | `Mapper` |
| `QFileSystemModel` | 076 | `FileSystemModel` |
| editable `QComboBox` | 077 | `Dropdown.editable` |
| `QDialog`, `Dialog` | 078 | `Dialog` |
| `QDialogButtonBox`, `DialogButtonBox` | 079 | `DialogButtonBox` |
| `QMessageBox` | 080 | `App.messageBox` |
| `QInputDialog` | 081 | `App.inputText` |
| `QFileDialog` open | 082 | `App.fileDialog open` |
| `QFileDialog` save | 083 | `App.fileDialog save` |
| `QFileDialog` directory | 084 | `App.fileDialog directory` |
| `QColorDialog` | 085 | `App.colorDialog` |
| `QFontDialog` | 086 | `App.fontDialog` |
| `QProgressDialog` | 087 | `ProgressBar + cancel` |
| `QErrorMessage` | 088 | `App.showError` |
| `QWizard`, `QWizardPage` | 089 | `Wizard` |
| `QMainWindow`, `ApplicationWindow` | 090 | `MainWindow` |
| `QMenuBar`, `MenuBar`, `MenuBarItem` | 091 | `MenuBar` |
| `QMenu`, `Menu`, `MenuItem` | 092 | `Menu` |
| `ContextMenu` | 093 | `context_menu` |
| `QToolBar`, `ToolBar` | 094 | `ToolBar` |
| `QStatusBar` | 095 | `StatusBar` |
| `QDockWidget` | 096 | `DockWidget` |
| `QAction`, `Action` | 097 | `Action` |
| `QActionGroup`, `ActionGroup` | 098 | `ActionGroup` |
| `MenuSeparator` | 099 | `MenuItem.separator` |
| `ToolSeparator` | 100 | `ToolBar separator` |
| `TabButton` | 101 | `TabButton` |
| `Drawer` | 102 | `Drawer` |
| `Page` | 103 | `Page` |
| `StackView` | 104 | `StackView` |
| `SwipeView` | 105 | `SwipeView` |
| `Popup`, `Overlay` | 106 | `Popup` |
| `Tumbler` | 107 | `Tumbler` |
| `QTextEdit` | 108 | `TextEdit` |
| `QTextBrowser` | 109 | `TextBrowser` |
| `QCalendarWidget`, `Calendar`, `CalendarModel` | 110 | `CalendarWidget` |
| `MonthGrid`, `DayOfWeekRow`, `WeekNumberColumn` | 111 | `MonthGrid / DayOfWeekRow / WeekNumberColumn` |
| `QSplashScreen` | 112 | `SplashScreen` |
| `QSystemTrayIcon` | 113 | `SystemTrayIcon` |
| `QRubberBand` | 114 | `RubberBand` |
| `QWhatsThis` | 115 | `whats_this` |
| `QMdiArea`, `QMdiSubWindow` | 116 | `MdiArea` |
| `QFocusFrame` | 117 | `FocusFrame` |
| window flags | 118 | `Window.Options flags` |
| wheel events | 119 | `on_wheel` |
| drag and drop | 120 | `on_drop` |
| clipboard | 121 | `App.clipboard` |
| gestures | 122 | `on_gesture` |
| `QAccessibleWidget` | 123 | `accessible_name / accessible_role` |
| cursor shapes | 124 | `cursor` |
| palette | 125 | `App.palette` |
| high DPI | 126 | `Window.scale` |
| `QGraphicsView`, `QGraphicsScene` | 127 | `GraphicsScene / GraphicsView` |
| graphics shapes | 128 | `GraphicsItem shapes` |
| graphics pixmap and text | 129 | `GraphicsItem pixmap and text` |
| graphics zoom and pan | 130 | `GraphicsView scale and offset` |
| `QRhiWidget` | 131 | `GpuView` |
| Cocoa backend | 132 | `Cocoa backend` |
| Win32 backend | 133 | `Win32 backend` |
| `auto` backend | 134 | `auto backend` |
| headless snapshot | 135 | `Window.snapshot` |
| widget gallery | 136 | `examples/gallery.zig` |
| form example refresh | 137 | `examples/form.zig` |
| mnemonics | 138 | `mnemonics` |
| default and cancel buttons | 139 | `Button.default / cancel` |
| window title and icon | 140 | `Window.setTitle / setIcon` |
| multiple windows | 141 | `multiple windows` |
| modal dialogs | 142 | `Dialog.modal` |
| undo stack | 143 | `UndoStack` |
| table cell edit | 144 | `Table cell edit` |
| tree check items | 145 | `Tree check items` |
| button and menu icons | 146 | `icon_path` |
| toolbar overflow | 147 | `ToolBar overflow` |
| dock tabbing | 148 | `MainWindow.tabify` |
| print dialogs | 149 | `PrintDialog / PageSetupDialog` |
| parity checklist | 150 | `docs/qt-parity.md` |

Already in the tree before wave 001: `App`, `Window`, `Button`, `Checkbox`, `Dropdown`, `Slider`, `TextInput`, `Label`, `Box`, and `Form`.

## Native limits

Everything not listed here has a native peer on GTK4, Win32, and Cocoa.

| Feature | GTK4 | Win32 | Cocoa |
| --- | --- | --- | --- |
| `SystemTrayIcon` | not shown | not shown | not shown |
| `stay_on_top` | ignored, GTK4 has no such call | yes | yes |
| `minimizable`, `maximizable` | `false` swaps the title bar for a header bar | yes | yes |
| `Window.icon` | name of a themed icon | `.ico` file | picture file, sets the Dock icon |
| `Label.image_path` | yes | not shown | yes |
| `Label.v_align` | yes | ignored | ignored |
| Button and list icons | yes | `.ico` and `.bmp` | yes, but not on rows with check marks |
| Menu icons | yes | not shown | yes |
| Pictures in scenes and splash screens | yes | `.bmp` | yes |
| `on_drop`, `drag_text` | yes | no | yes |
| `on_gesture` | tap, swipe, pinch | tap | tap, swipe, pinch |
| List swipe rows | swipe | right-click menu | right-click menu |
| `List.delegate = .button` | yes | plain text | plain text |
| `TextInput.completions` | yes | completes in place | completes in place |
| `echo = .password_on_edit` | yes | yes | always masked |
| `cursor = .wait` | yes | yes | arrow |
| `accessible_name` | yes | no | yes |
| `accessible_role` | role of the control | role of the control | role of the control |
| `SizeGrip` | yes | yes | blank, windows resize from every edge |
| Mnemonics | yes | yes | mark removed, macOS has none |
| Shortcuts with `Ctrl` | Ctrl | Ctrl | Command or Control |
