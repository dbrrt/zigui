const std = @import("std");
const App = @import("app.zig").App;
const widget = @import("widget.zig");
const extra = @import("extra.zig");
const model = @import("model.zig");
const geometry = @import("geometry.zig");
const event = @import("event.zig");
const backend = @import("backend/backend.zig");

pub const Window = struct {
    app: *App,
    options: Options,
    content: ?widget.Widget = null,
    /// Backend-owned handle, set when the window is realized.
    native: ?*anyopaque = null,
    visible: bool = false,
    on_close: ?CloseHandler = null,
    tab_order: []const widget.Widget = &.{},
    focused: ?widget.Widget = null,
    focus_host: widget.FocusHost = undefined,
    focus_host_ready: bool = false,
    scale: f64 = 1,
    icon: [:0]const u8 = "",
    whats_this_mode: bool = false,
    focus_frame: ?*extra.FocusFrame = null,

    pub const CloseHandler = *const fn (win: *Window) bool;

    pub const Options = struct {
        title: [:0]const u8 = "zigui",
        size: geometry.Size = .{ .width = 640, .height = 480 },
        resizable: bool = true,
        minimizable: bool = true,
        maximizable: bool = true,
        stay_on_top: bool = false,
        icon: [:0]const u8 = "",
    };

    /// Default capacity of a `TextInput` buffer, in bytes (including the
    /// NUL terminator). Override per widget with a caller-supplied `buffer`.
    pub const default_input_capacity = 256;
    pub const default_textarea_capacity = 4096;

    pub fn setContent(self: *Window, root: widget.Widget) void {
        self.ensureHost();
        widget.setHost(root, &self.focus_host);
        const previous = self.content;
        self.content = root;
        if (self.native != null) backend.Impl.setWindowContent(self, previous);
    }

    /// Presents the window: when the app's event loop starts, or right away
    /// if it is already running.
    pub fn show(self: *Window) void {
        self.visible = true;
        backend.Impl.presentWindow(self);
    }

    pub fn setTabOrder(self: *Window, order: []const widget.Widget) !void {
        self.tab_order = try self.app.arena().dupe(widget.Widget, order);
    }

    pub fn focus(self: *Window, node: widget.Widget) void {
        if (!widget.enabledOf(node)) return;
        self.clearFocus();
        widget.applyFocus(node);
        self.markFocused(node);
    }

    fn markFocused(self: *Window, node: widget.Widget) void {
        self.focused = node;
        if (self.focus_frame) |frame_widget| frame_widget.track(node);
    }

    /// The native toolkit moved focus to `node`. Same bookkeeping as `focus`
    /// without asking the toolkit to move it again.
    pub fn notifyFocused(self: *Window, node: widget.Widget) void {
        if (widget.focusedOf(node)) return;
        self.clearFocus();
        widget.markFocus(node);
        self.markFocused(node);
    }

    /// Help text for `node` while "What's this?" mode is on. Reading it ends
    /// the mode, like the single click it stands for.
    pub fn takeWhatsThis(self: *Window, node: widget.Widget) ?[:0]const u8 {
        if (!self.whats_this_mode) return null;
        self.whats_this_mode = false;
        const text = widget.whatsThisOf(node);
        return if (text.len == 0) null else text;
    }

    /// Runs the `Action` whose shortcut is `key`, if a menu in this window
    /// holds one. Returns whether it did.
    pub fn triggerShortcut(self: *Window, key: event.Key) bool {
        if (!key.pressed) return false;
        const root = self.content orelse return false;
        const found = findAction(root, key) orelse return false;
        if (!found.enabled or self.app.modalBlocked()) return false;
        found.trigger();
        return true;
    }

    /// Clicks the `.cancel` button, which is what Escape does.
    pub fn activateCancel(self: *Window) bool {
        const cancel_button = self.findButton(false, true) orelse return false;
        cancel_button.click();
        return true;
    }

    pub fn defaultButton(self: *Window) ?*widget.Button {
        return self.findButton(true, false);
    }

    pub fn clearFocus(self: *Window) void {
        if (self.content) |root| widget.clearFocus(root);
        self.focused = null;
    }

    /// Moves focus to the next enabled widget in tab order, wrapping at the end.
    pub fn tab(self: *Window) void {
        var tab_list: std.ArrayList(widget.Widget) = .empty;
        defer tab_list.deinit(self.app.gpa);
        self.fillTabList(&tab_list) catch return;
        if (tab_list.items.len == 0) return;

        var start: usize = 0;
        if (self.focused) |current| {
            for (tab_list.items, 0..) |item, i| {
                if (sameWidget(item, current)) {
                    start = i + 1;
                    break;
                }
            }
        }
        var i: usize = 0;
        while (i < tab_list.items.len) : (i += 1) {
            const node = tab_list.items[(start + i) % tab_list.items.len];
            if (widget.enabledOf(node)) {
                self.focus(node);
                return;
            }
        }
    }

    pub fn sendKey(self: *Window, key: event.Key) void {
        if (key.pressed and key.code == event.key_tab) {
            self.tab();
            return;
        }
        if (self.triggerShortcut(key)) return;
        if (key.pressed and key.code == event.key_return) {
            if (self.findButton(true, false)) |default_button| {
                default_button.click();
                return;
            }
        }
        if (key.pressed and key.code == event.key_escape) {
            if (self.activateCancel()) return;
        }
        if (key.pressed and key.alt and key.text.len > 0) {
            if (self.activateMnemonic(key.text[0])) return;
        }
        if (self.focused) |node| widget.deliverKey(node, key);
    }

    pub fn setTitle(self: *Window, title: [:0]const u8) void {
        self.options.title = title;
        if (self.native != null) backend.Impl.setWindowTitle(self, title);
    }

    pub fn setIcon(self: *Window, icon: [:0]const u8) void {
        self.icon = icon;
        self.options.icon = icon;
        if (self.native != null) backend.Impl.setWindowIcon(self, icon);
    }

    pub fn snapshot(self: *Window, allocator: std.mem.Allocator) ![]u8 {
        var dump: std.ArrayList(u8) = .empty;
        errdefer dump.deinit(allocator);
        try dump.print(allocator, "window {s}\n", .{self.options.title});
        if (self.content) |root| try snapshotNode(root, &dump, allocator, 0);
        return dump.toOwnedSlice(allocator);
    }

    fn findButton(self: *Window, default: bool, cancel: bool) ?*widget.Button {
        const root = self.content orelse return null;
        return findButtonNode(root, default, cancel);
    }

    fn activateMnemonic(self: *Window, letter: u8) bool {
        const root = self.content orelse return false;
        return activateMnemonicNode(root, std.ascii.toLower(letter));
    }

    /// Asks to close the window. Returns true when the window closed.
    pub fn requestClose(self: *Window) bool {
        if (self.on_close) |handler| {
            if (!handler(self)) return false;
        }
        self.visible = false;
        if (self.native != null) backend.Impl.hideWindow(self);
        var any_visible = false;
        for (self.app.windows.items) |win| {
            if (win.visible) any_visible = true;
        }
        if (!any_visible) self.app.quit();
        return true;
    }

    // Widget factories. Widgets are arena-allocated and owned by the App.

    pub fn label(self: *Window, opts: widget.Label) !*widget.Label {
        return self.create(widget.Label, opts);
    }

    pub fn button(self: *Window, opts: widget.Button) !*widget.Button {
        return self.create(widget.Button, opts);
    }

    pub fn checkbox(self: *Window, opts: widget.Checkbox) !*widget.Checkbox {
        return self.create(widget.Checkbox, opts);
    }

    pub fn slider(self: *Window, opts: widget.Slider) !*widget.Slider {
        var copy = opts;
        copy.value = std.math.clamp(opts.value, opts.min, opts.max);
        return self.create(widget.Slider, copy);
    }

    /// Seeds the input with `opts.value`, allocating backing storage of
    /// `default_input_capacity` unless the caller supplied its own `buffer`.
    pub fn textInput(self: *Window, opts: widget.TextInput) !*widget.TextInput {
        return self.makeText(widget.TextInput, opts, default_input_capacity);
    }

    pub fn textArea(self: *Window, opts: widget.TextArea) !*widget.TextArea {
        return self.makeText(widget.TextArea, opts, default_textarea_capacity);
    }

    /// Copies `opts.items` into the arena and builds the NULL-terminated
    /// mirror that C toolkits expect.
    pub fn dropdown(self: *Window, opts: widget.Dropdown) !*widget.Dropdown {
        const arena = self.app.arena();
        var copy = opts;
        copy.items = try arena.dupe([:0]const u8, opts.items);

        const items_c = try arena.allocSentinel(?[*:0]const u8, copy.items.len, null);
        for (copy.items, 0..) |item, i| items_c[i] = item.ptr;
        copy.items_c = items_c;

        if (copy.selected >= copy.items.len) copy.selected = 0;
        copy.text_buffer = try arena.alloc(u8, default_input_capacity);
        const dropdown_widget = try self.create(widget.Dropdown, copy);
        if (dropdown_widget.selected < dropdown_widget.items.len) widget.storeText(&dropdown_widget.text_buffer, &dropdown_widget.text, dropdown_widget.items[dropdown_widget.selected]);
        return dropdown_widget;
    }

    pub fn radioGroup(self: *Window, opts: widget.RadioGroup) !*widget.RadioGroup {
        const arena = self.app.arena();
        var copy = opts;
        copy.items = try arena.dupe([:0]const u8, opts.items);
        copy.option_natives = try arena.alloc(?*anyopaque, copy.items.len);
        @memset(copy.option_natives, null);
        if (copy.items.len == 0) {
            copy.selected = null;
        } else if (copy.selected) |index| {
            if (index >= copy.items.len) copy.selected = 0;
        } else {
            copy.selected = 0;
        }
        return self.create(widget.RadioGroup, copy);
    }

    pub fn datePicker(self: *Window, opts: widget.DatePicker) !*widget.DatePicker {
        var copy = opts;
        if (!widget.validDate(copy.year, copy.month, copy.day)) {
            copy.year = 1970;
            copy.month = 1;
            copy.day = 1;
        }
        return self.create(widget.DatePicker, copy);
    }

    pub fn timePicker(self: *Window, opts: widget.TimePicker) !*widget.TimePicker {
        var copy = opts;
        if (!widget.validTime(copy.hour, copy.minute, copy.second)) {
            copy.hour = 0;
            copy.minute = 0;
            copy.second = 0;
        }
        return self.create(widget.TimePicker, copy);
    }

    pub fn dateTimePicker(self: *Window, opts: widget.DateTimePicker) !*widget.DateTimePicker {
        var copy = opts;
        if (!widget.validDate(copy.year, copy.month, copy.day)) {
            copy.year = 1970;
            copy.month = 1;
            copy.day = 1;
        }
        if (!widget.validTime(copy.hour, copy.minute, copy.second)) {
            copy.hour = 0;
            copy.minute = 0;
            copy.second = 0;
        }
        return self.create(widget.DateTimePicker, copy);
    }

    pub fn box(self: *Window, opts: widget.Box) !*widget.Box {
        var copy = opts;
        copy.arena = self.app.arena();
        copy.children = try self.app.arena().dupe(widget.Widget, opts.children);
        const created = try self.create(widget.Box, copy);
        self.ensureHost();
        for (created.children) |child| widget.setHost(child, &self.focus_host);
        return created;
    }

    pub fn form(self: *Window, opts: widget.Form) !*widget.Form {
        var copy = opts;
        copy.arena = self.app.arena();
        copy.rows = try self.app.arena().dupe(widget.Form.Row, opts.rows);
        const created = try self.create(widget.Form, copy);
        self.ensureHost();
        for (created.rows) |row| widget.setHost(row.field, &self.focus_host);
        return created;
    }

    fn makeText(
        self: *Window,
        comptime T: type,
        opts: T,
        default_capacity: usize,
    ) !*T {
        var copy = opts;
        if (opts.buffer.len == 0) {
            copy.buffer = try self.app.arena().alloc(u8, default_capacity);
        }
        copy.value = "";
        if (@hasField(T, "password") and copy.password and copy.echo == .normal) copy.echo = .password;
        const input = try self.create(T, copy);
        if (opts.value.len > 0) input.setText(opts.value);
        return input;
    }

    pub fn spinBox(self: *Window, opts: extra.SpinBox) !*extra.SpinBox {
        var copy = opts;
        copy.value = std.math.clamp(opts.value, opts.min, opts.max);
        return self.create(extra.SpinBox, copy);
    }

    pub fn doubleSpinBox(self: *Window, opts: extra.DoubleSpinBox) !*extra.DoubleSpinBox {
        var copy = opts;
        copy.value = std.math.clamp(opts.value, opts.min, opts.max);
        return self.create(extra.DoubleSpinBox, copy);
    }

    pub fn progressBar(self: *Window, opts: extra.ProgressBar) !*extra.ProgressBar {
        var copy = opts;
        copy.value = std.math.clamp(opts.value, opts.min, opts.max);
        return self.create(extra.ProgressBar, copy);
    }

    pub fn scrollBar(self: *Window, opts: extra.ScrollBar) !*extra.ScrollBar {
        var copy = opts;
        copy.value = std.math.clamp(opts.value, opts.min, opts.max);
        const span = copy.max - copy.min;
        if (copy.page > span) copy.page = span;
        return self.create(extra.ScrollBar, copy);
    }

    pub fn dial(self: *Window, opts: extra.Dial) !*extra.Dial {
        var copy = opts;
        copy.value = std.math.clamp(opts.value, opts.min, opts.max);
        return self.create(extra.Dial, copy);
    }

    pub fn toggleSwitch(self: *Window, opts: extra.Switch) !*extra.Switch {
        return self.create(extra.Switch, opts);
    }

    pub fn toolButton(self: *Window, opts: extra.ToolButton) !*extra.ToolButton {
        return self.create(extra.ToolButton, opts);
    }

    pub fn commandLink(self: *Window, opts: extra.CommandLinkButton) !*extra.CommandLinkButton {
        return self.create(extra.CommandLinkButton, opts);
    }

    pub fn roundButton(self: *Window, opts: extra.RoundButton) !*extra.RoundButton {
        return self.create(extra.RoundButton, opts);
    }

    pub fn delayButton(self: *Window, opts: extra.DelayButton) !*extra.DelayButton {
        return self.create(extra.DelayButton, opts);
    }

    pub fn lcdNumber(self: *Window, opts: extra.LCDNumber) !*extra.LCDNumber {
        return self.create(extra.LCDNumber, opts);
    }

    pub fn searchField(self: *Window, opts: extra.SearchField) !*extra.SearchField {
        var copy = opts;
        if (copy.buffer.len == 0) copy.buffer = try self.app.arena().alloc(u8, default_input_capacity);
        copy.value = "";
        const field = try self.create(extra.SearchField, copy);
        if (opts.value.len > 0) field.setText(opts.value);
        return field;
    }

    pub fn fontComboBox(self: *Window, opts: extra.FontComboBox) !*extra.FontComboBox {
        var copy = opts;
        copy.families = try self.app.arena().dupe([:0]const u8, opts.families);
        if (copy.selected >= copy.families.len) copy.selected = 0;
        return self.create(extra.FontComboBox, copy);
    }

    pub fn keySequenceEdit(self: *Window, opts: extra.KeySequenceEdit) !*extra.KeySequenceEdit {
        var copy = opts;
        if (copy.buffer.len == 0) copy.buffer = try self.app.arena().alloc(u8, 64);
        copy.sequence = "";
        const edit = try self.create(extra.KeySequenceEdit, copy);
        if (opts.sequence.len > 0) edit.setSequence(opts.sequence);
        return edit;
    }

    pub fn rangeSlider(self: *Window, opts: extra.RangeSlider) !*extra.RangeSlider {
        const range = try self.create(extra.RangeSlider, opts);
        range.setRange(opts.first, opts.second);
        return range;
    }

    pub fn scrollIndicator(self: *Window, opts: extra.ScrollIndicator) !*extra.ScrollIndicator {
        return self.create(extra.ScrollIndicator, opts);
    }

    pub fn busyIndicator(self: *Window, opts: extra.BusyIndicator) !*extra.BusyIndicator {
        return self.create(extra.BusyIndicator, opts);
    }

    pub fn pageIndicator(self: *Window, opts: extra.PageIndicator) !*extra.PageIndicator {
        const indicator = try self.create(extra.PageIndicator, opts);
        indicator.setCurrent(opts.current);
        return indicator;
    }

    pub fn tumbler(self: *Window, opts: extra.Tumbler) !*extra.Tumbler {
        var copy = opts;
        copy.items = try self.app.arena().dupe([:0]const u8, opts.items);
        if (copy.current >= copy.items.len) copy.current = 0;
        return self.create(extra.Tumbler, copy);
    }

    pub fn grid(self: *Window, opts: extra.Grid) !*extra.Grid {
        var copy = opts;
        copy.arena = self.app.arena();
        copy.cells = try self.app.arena().dupe(extra.Grid.Cell, opts.cells);
        const created = try self.create(extra.Grid, copy);
        self.ensureHost();
        for (created.cells) |cell| widget.setHost(cell.child, &self.focus_host);
        return created;
    }

    pub fn spacer(self: *Window, opts: extra.Spacer) !*extra.Spacer {
        return self.create(extra.Spacer, opts);
    }

    pub fn frame(self: *Window, opts: extra.Frame) !*extra.Frame {
        const created = try self.create(extra.Frame, opts);
        self.ensureHost();
        if (created.child) |child| widget.setHost(child, &self.focus_host);
        return created;
    }

    pub fn groupBox(self: *Window, opts: extra.GroupBox) !*extra.GroupBox {
        const created = try self.create(extra.GroupBox, opts);
        self.ensureHost();
        if (created.child) |child| widget.setHost(child, &self.focus_host);
        return created;
    }

    pub fn pane(self: *Window, opts: extra.Pane) !*extra.Pane {
        const created = try self.create(extra.Pane, opts);
        self.ensureHost();
        if (created.child) |child| widget.setHost(child, &self.focus_host);
        return created;
    }

    pub fn stack(self: *Window, opts: extra.Stack) !*extra.Stack {
        var copy = opts;
        copy.arena = self.app.arena();
        copy.children = try self.app.arena().dupe(widget.Widget, opts.children);
        const created = try self.create(extra.Stack, copy);
        self.ensureHost();
        for (created.children) |child| widget.setHost(child, &self.focus_host);
        return created;
    }

    pub fn tabBar(self: *Window, opts: extra.TabBar) !*extra.TabBar {
        var copy = opts;
        copy.tabs = try self.app.arena().dupe([:0]const u8, opts.tabs);
        if (copy.current >= copy.tabs.len) copy.current = 0;
        return self.create(extra.TabBar, copy);
    }

    pub fn tabWidget(self: *Window, bar: *extra.TabBar, stack_widget: *extra.Stack) !*extra.TabWidget {
        bar.stack = stack_widget;
        if (bar.current < stack_widget.children.len) stack_widget.current = bar.current;
        return self.create(extra.TabWidget, .{ .bar = bar, .stack = stack_widget });
    }

    pub fn toolBox(self: *Window, opts: extra.ToolBox) !*extra.ToolBox {
        var copy = opts;
        copy.titles = try self.app.arena().dupe([:0]const u8, opts.titles);
        copy.pages = try self.app.arena().dupe(widget.Widget, opts.pages);
        const created = try self.create(extra.ToolBox, copy);
        self.ensureHost();
        for (created.pages) |child| widget.setHost(child, &self.focus_host);
        return created;
    }

    pub fn splitter(self: *Window, opts: extra.Splitter) !*extra.Splitter {
        const created = try self.create(extra.Splitter, opts);
        self.ensureHost();
        widget.setHost(created.first, &self.focus_host);
        widget.setHost(created.second, &self.focus_host);
        return created;
    }

    pub fn scrollArea(self: *Window, opts: extra.ScrollArea) !*extra.ScrollArea {
        const created = try self.create(extra.ScrollArea, opts);
        self.ensureHost();
        if (created.child) |child| widget.setHost(child, &self.focus_host);
        return created;
    }

    pub fn sizeGrip(self: *Window, opts: extra.SizeGrip) !*extra.SizeGrip {
        return self.create(extra.SizeGrip, opts);
    }

    pub fn stringListModel(self: *Window, rows: []const [:0]const u8) !*model.StringListModel {
        const created = try self.app.arena().create(model.StringListModel);
        created.* = .{
            .arena = self.app.arena(),
            .rows = try self.app.arena().dupe([:0]const u8, rows),
        };
        return created;
    }

    pub fn list(self: *Window, opts: extra.List) !*extra.List {
        var copy = opts;
        copy.arena = self.app.arena();
        copy.row_checked = try self.app.arena().alloc(bool, copy.model.rowCount());
        @memset(copy.row_checked, false);
        const created = try self.create(extra.List, copy);
        try copy.model.addView(viewOf(extra.List, created));
        return created;
    }

    pub fn table(self: *Window, rows: usize, columns: usize) !*extra.Table {
        const arena = self.app.arena();
        const created = try arena.create(extra.Table);
        const cells = try arena.alloc([:0]const u8, rows * columns);
        @memset(cells, "");
        const visible = try arena.alloc(bool, rows);
        @memset(visible, true);
        created.* = .{
            .rows = rows,
            .columns = columns,
            .cells = cells,
            .visible = visible,
            .arena = arena,
        };
        return created;
    }

    pub fn tree(self: *Window, roots: []const extra.Tree.Node) !*extra.Tree {
        const created = try self.create(extra.Tree, .{
            .roots = try dupNodes(self.app.arena(), roots),
            .arena = self.app.arena(),
        });
        return created;
    }

    pub fn columnView(self: *Window, tree_widget: *extra.Tree) !*extra.ColumnView {
        return self.create(extra.ColumnView, .{ .tree = tree_widget, .arena = self.app.arena() });
    }

    pub fn undoView(self: *Window, undo_stack: *model.UndoStack) !*extra.UndoView {
        const created = try self.create(extra.UndoView, .{ .stack = undo_stack });
        try undo_stack.addView(viewOf(extra.UndoView, created));
        return created;
    }

    pub fn dialogButtonBox(self: *Window, opts: extra.DialogButtonBox) !*extra.DialogButtonBox {
        return self.create(extra.DialogButtonBox, opts);
    }

    pub fn menu(self: *Window, opts: extra.Menu) !*extra.Menu {
        var copy = opts;
        copy.items = try self.app.arena().dupe(extra.MenuItem, opts.items);
        return self.create(extra.Menu, copy);
    }

    pub fn menuBar(self: *Window, menus: []const *extra.Menu) !*extra.MenuBar {
        return self.create(extra.MenuBar, .{ .menus = try self.app.arena().dupe(*extra.Menu, menus) });
    }

    pub fn toolBar(self: *Window, children: []const widget.Widget) !*extra.ToolBar {
        const created = try self.create(extra.ToolBar, .{
            .children = try self.app.arena().dupe(widget.Widget, children),
            .arena = self.app.arena(),
            .visible_count = children.len,
        });
        self.ensureHost();
        for (created.children) |child| widget.setHost(child, &self.focus_host);
        return created;
    }

    pub fn statusBar(self: *Window, text: [:0]const u8) !*extra.StatusBar {
        const bar = try self.create(extra.StatusBar, .{});
        bar.setText(text);
        return bar;
    }

    pub fn dockWidget(self: *Window, opts: extra.DockWidget) !*extra.DockWidget {
        const created = try self.create(extra.DockWidget, opts);
        self.ensureHost();
        widget.setHost(created.child, &self.focus_host);
        return created;
    }

    pub fn tabButton(self: *Window, opts: extra.TabButton) !*extra.TabButton {
        return self.create(extra.TabButton, opts);
    }

    pub fn drawer(self: *Window, opts: extra.Drawer) !*extra.Drawer {
        const created = try self.create(extra.Drawer, opts);
        self.ensureHost();
        if (created.child) |child| widget.setHost(child, &self.focus_host);
        return created;
    }

    pub fn page(self: *Window, opts: extra.Page) !*extra.Page {
        const created = try self.create(extra.Page, opts);
        self.ensureHost();
        if (created.header) |child| widget.setHost(child, &self.focus_host);
        if (created.content) |child| widget.setHost(child, &self.focus_host);
        if (created.footer) |child| widget.setHost(child, &self.focus_host);
        return created;
    }

    pub fn stackView(self: *Window, first: widget.Widget) !*extra.StackView {
        const pages = try self.app.arena().alloc(widget.Widget, 1);
        pages[0] = first;
        const created = try self.create(extra.StackView, .{ .pages = pages, .arena = self.app.arena() });
        self.ensureHost();
        widget.setHost(first, &self.focus_host);
        return created;
    }

    pub fn swipeView(self: *Window, children: []const widget.Widget) !*extra.SwipeView {
        const created = try self.create(extra.SwipeView, .{
            .children = try self.app.arena().dupe(widget.Widget, children),
        });
        self.ensureHost();
        for (created.children) |child| widget.setHost(child, &self.focus_host);
        return created;
    }

    pub fn popup(self: *Window, opts: extra.Popup) !*extra.Popup {
        const created = try self.create(extra.Popup, opts);
        self.ensureHost();
        if (created.child) |child| widget.setHost(child, &self.focus_host);
        return created;
    }

    pub fn textEdit(self: *Window, opts: extra.TextEdit) !*extra.TextEdit {
        var copy = opts;
        if (copy.buffer.len == 0) copy.buffer = try self.app.arena().alloc(u8, default_textarea_capacity);
        copy.value = "";
        const edit = try self.create(extra.TextEdit, copy);
        if (opts.value.len > 0) edit.setText(opts.value);
        return edit;
    }

    pub fn textBrowser(self: *Window, opts: extra.TextBrowser) !*extra.TextBrowser {
        return self.create(extra.TextBrowser, opts);
    }

    pub fn calendar(self: *Window, opts: extra.CalendarWidget) !*extra.CalendarWidget {
        var copy = opts;
        if (!widget.validDate(copy.year, copy.month, copy.day)) {
            copy.year = 1970;
            copy.month = 1;
            copy.day = 1;
        }
        return self.create(extra.CalendarWidget, copy);
    }

    pub fn monthGrid(self: *Window, opts: extra.MonthGrid) !*extra.MonthGrid {
        return self.create(extra.MonthGrid, opts);
    }

    pub fn dayOfWeekRow(self: *Window, opts: extra.DayOfWeekRow) !*extra.DayOfWeekRow {
        return self.create(extra.DayOfWeekRow, opts);
    }

    pub fn weekNumberColumn(self: *Window, opts: extra.WeekNumberColumn) !*extra.WeekNumberColumn {
        return self.create(extra.WeekNumberColumn, opts);
    }

    pub fn rubberBand(self: *Window, opts: extra.RubberBand) !*extra.RubberBand {
        return self.create(extra.RubberBand, opts);
    }

    pub fn mdiArea(self: *Window) !*extra.MdiArea {
        return self.create(extra.MdiArea, .{ .arena = self.app.arena() });
    }

    pub fn focusFrame(self: *Window) !*extra.FocusFrame {
        const created = try self.create(extra.FocusFrame, .{});
        self.focus_frame = created;
        return created;
    }

    pub fn graphicsView(self: *Window, scene: *extra.GraphicsScene) !*extra.GraphicsView {
        const created = try self.create(extra.GraphicsView, .{ .scene = scene });
        try scene.addView(created);
        return created;
    }

    pub fn gpuView(self: *Window, opts: extra.GpuView) !*extra.GpuView {
        return self.create(extra.GpuView, opts);
    }

    pub fn wizard(self: *Window, pages: []const widget.Widget) !*extra.Wizard {
        const created = try self.create(extra.Wizard, .{
            .pages = try self.app.arena().dupe(widget.Widget, pages),
        });
        self.ensureHost();
        for (created.pages) |child| widget.setHost(child, &self.focus_host);
        return created;
    }

    pub fn mainWindow(self: *Window, opts: extra.MainWindow) !*extra.MainWindow {
        var copy = opts;
        copy.arena = self.app.arena();
        const created = try self.create(extra.MainWindow, copy);
        self.ensureHost();
        widget.setHost(created.central, &self.focus_host);
        return created;
    }

    fn create(self: *Window, comptime T: type, value: T) !*T {
        const ptr = try self.app.arena().create(T);
        ptr.* = value;
        if (@hasField(T, "host")) {
            self.ensureHost();
            ptr.host = &self.focus_host;
        }
        return ptr;
    }

    fn ensureHost(self: *Window) void {
        if (self.focus_host_ready) return;
        self.focus_host = .{
            .ctx = self,
            .clear = clearFocusHost,
            .set = setFocusHost,
            .blocked = blockedHost,
            .mark = markFocusHost,
            .help = helpHost,
        };
        self.focus_host_ready = true;
    }

    fn fillTabList(self: *Window, tab_list: *std.ArrayList(widget.Widget)) !void {
        if (self.tab_order.len > 0) {
            for (self.tab_order) |node| try tab_list.append(self.app.gpa, node);
            return;
        }
        if (self.content) |root| try widget.collectFocusable(root, tab_list, self.app.gpa);
    }
};

fn viewOf(comptime T: type, ptr: *T) model.View {
    return .{ .ctx = ptr, .refresh = struct {
        fn refresh(ctx: *anyopaque) void {
            const self: *T = @ptrCast(@alignCast(ctx));
            self.refresh();
        }
    }.refresh };
}

fn findAction(node: widget.Widget, key: event.Key) ?*model.Action {
    switch (node) {
        .menu_bar => |bar| {
            for (bar.menus) |item| if (findMenuAction(item, key)) |found| return found;
            return null;
        },
        .menu => |item| return findMenuAction(item, key),
        else => {},
    }
    const Ctx = struct {
        key: event.Key,
        found: ?*model.Action = null,
        fn visit(self: *@This(), child: widget.Widget) void {
            if (self.found == null) self.found = findAction(child, self.key);
        }
    };
    var ctx = Ctx{ .key = key };
    widget.forEachChild(node, &ctx, Ctx.visit);
    return ctx.found;
}

fn findMenuAction(menu_widget: *extra.Menu, key: event.Key) ?*model.Action {
    for (menu_widget.items) |item| {
        if (item.action) |action| if (event.matchesChord(key, action.shortcut)) return action;
        if (item.submenu) |sub| if (findMenuAction(sub, key)) |found| return found;
    }
    return null;
}

fn clearFocusHost(ctx: *anyopaque) void {
    const win: *Window = @ptrCast(@alignCast(ctx));
    win.clearFocus();
}

fn setFocusHost(ctx: *anyopaque, node: widget.Widget) void {
    const win: *Window = @ptrCast(@alignCast(ctx));
    win.focus(node);
}

fn markFocusHost(ctx: *anyopaque, node: widget.Widget) void {
    const win: *Window = @ptrCast(@alignCast(ctx));
    win.notifyFocused(node);
}

fn helpHost(ctx: *anyopaque, node: widget.Widget) ?[:0]const u8 {
    const win: *Window = @ptrCast(@alignCast(ctx));
    return win.takeWhatsThis(node);
}

fn blockedHost(ctx: *anyopaque) bool {
    const win: *Window = @ptrCast(@alignCast(ctx));
    return win.app.modalBlocked();
}

fn dupNodes(arena: std.mem.Allocator, nodes: []const extra.Tree.Node) ![]extra.Tree.Node {
    const copy = try arena.alloc(extra.Tree.Node, nodes.len);
    for (nodes, 0..) |node, i| {
        copy[i] = node;
        copy[i].children = try dupNodes(arena, node.children);
    }
    return copy;
}

fn snapshotNode(node: widget.Widget, list: *std.ArrayList(u8), allocator: std.mem.Allocator, depth: usize) !void {
    var i: usize = 0;
    while (i < depth) : (i += 1) try list.appendSlice(allocator, "  ");
    switch (node) {
        .label => |l| try list.print(allocator, "label {s}\n", .{l.text}),
        .button => |b| try list.print(allocator, "button {s}\n", .{b.label}),
        .text_input => |t| try list.print(allocator, "text_input {s}\n", .{t.value}),
        .text_area => |t| try list.print(allocator, "text_area {s}\n", .{t.value}),
        .checkbox => |c| try list.print(allocator, "checkbox {s} {}\n", .{ c.label, c.checked }),
        .dropdown => |d| try list.print(allocator, "dropdown {s}\n", .{d.selectedItem()}),
        .slider => |s| try list.print(allocator, "slider {d}\n", .{s.value}),
        .box => try list.appendSlice(allocator, "box\n"),
        .form => try list.appendSlice(allocator, "form\n"),
        inline else => |_, tag| try list.print(allocator, "{s}\n", .{@tagName(tag)}),
    }
    const Ctx = struct {
        list: *std.ArrayList(u8),
        allocator: std.mem.Allocator,
        depth: usize,
        err: ?anyerror = null,
        fn visit(self: *@This(), child: widget.Widget) void {
            snapshotNode(child, self.list, self.allocator, self.depth + 1) catch |e| {
                self.err = e;
            };
        }
    };
    var ctx = Ctx{ .list = list, .allocator = allocator, .depth = depth };
    widget.forEachChild(node, &ctx, Ctx.visit);
    if (ctx.err) |e| return e;
}

fn findButtonNode(node: widget.Widget, default: bool, cancel: bool) ?*widget.Button {
    switch (node) {
        .button => |b| {
            if (default and b.default) return b;
            if (cancel and b.cancel) return b;
        },
        else => {},
    }
    const Ctx = struct {
        default: bool,
        cancel: bool,
        found: ?*widget.Button = null,
        fn visit(self: *@This(), child: widget.Widget) void {
            if (self.found != null) return;
            self.found = findButtonNode(child, self.default, self.cancel);
        }
    };
    var ctx = Ctx{ .default = default, .cancel = cancel };
    widget.forEachChild(node, &ctx, Ctx.visit);
    return ctx.found;
}

fn activateMnemonicNode(node: widget.Widget, letter: u8) bool {
    switch (node) {
        .button => |b| {
            if (widget.mnemonicOf(b.label)) |m| {
                if (m == letter) {
                    b.click();
                    return true;
                }
            }
        },
        .label => |l| {
            if (widget.mnemonicOf(l.text)) |m| {
                if (m == letter) {
                    l.setFocus();
                    return true;
                }
            }
        },
        else => {},
    }
    const Ctx = struct {
        letter: u8,
        found: bool = false,
        fn visit(self: *@This(), child: widget.Widget) void {
            if (self.found) return;
            self.found = activateMnemonicNode(child, self.letter);
        }
    };
    var ctx = Ctx{ .letter = letter };
    widget.forEachChild(node, &ctx, Ctx.visit);
    return ctx.found;
}

fn sameWidget(a: widget.Widget, b: widget.Widget) bool {
    return widget.widgetsEqual(a, b);
}
