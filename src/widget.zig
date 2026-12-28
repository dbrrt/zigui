const std = @import("std");
const event = @import("event.zig");
const backend = @import("backend/backend.zig");
const extra = @import("extra.zig");
const kind = @import("kind.zig");
const model = @import("model.zig");

pub const Orientation = enum { horizontal, vertical };
pub const SizePolicy = kind.SizePolicy;
pub const Align = kind.Align;
pub const EchoMode = kind.EchoMode;
pub const Cursor = kind.Cursor;
pub const AccessibleRole = kind.AccessibleRole;

/// Window-owned focus bookkeeping. Widgets call through this so `setFocus`
/// can clear the previous focus without a process-wide global.
pub const FocusHost = struct {
    ctx: *anyopaque,
    clear: *const fn (*anyopaque) void,
    set: *const fn (*anyopaque, Widget) void,
    blocked: ?*const fn (*anyopaque) bool = null,
    /// Records a focus change the native toolkit already made.
    mark: ?*const fn (*anyopaque, Widget) void = null,
    /// "What's this?" text for a pressed widget, while that mode is on.
    help: ?*const fn (*anyopaque, Widget) ?[:0]const u8 = null,
};

/// Called by a backend when the user moved focus to `node`.
pub fn nativeFocused(node: Widget) void {
    if (focusedOf(node)) return;
    if (hostOf(node)) |host| {
        if (host.mark) |mark| return mark(host.ctx, node);
    }
    markFocus(node);
}

pub fn inputBlocked(host: ?*FocusHost) bool {
    const h = host orelse return false;
    const check = h.blocked orelse return false;
    return check(h.ctx);
}

/// A node in the widget tree. Widgets are allocated from the owning App's
/// arena via the factory methods on `Window`, so they live until the App is
/// destroyed.
pub const Widget = union(enum) {
    label: *Label,
    button: *Button,
    text_input: *TextInput,
    text_area: *TextArea,
    checkbox: *Checkbox,
    radio_group: *RadioGroup,
    dropdown: *Dropdown,
    slider: *Slider,
    date_picker: *DatePicker,
    time_picker: *TimePicker,
    date_time_picker: *DateTimePicker,
    box: *Box,
    form: *Form,
    spin_box: *extra.SpinBox,
    double_spin_box: *extra.DoubleSpinBox,
    progress_bar: *extra.ProgressBar,
    scroll_bar: *extra.ScrollBar,
    dial: *extra.Dial,
    toggle_switch: *extra.Switch,
    tool_button: *extra.ToolButton,
    command_link: *extra.CommandLinkButton,
    round_button: *extra.RoundButton,
    delay_button: *extra.DelayButton,
    lcd_number: *extra.LCDNumber,
    search_field: *extra.SearchField,
    font_combo: *extra.FontComboBox,
    key_sequence: *extra.KeySequenceEdit,
    range_slider: *extra.RangeSlider,
    scroll_indicator: *extra.ScrollIndicator,
    busy_indicator: *extra.BusyIndicator,
    page_indicator: *extra.PageIndicator,
    grid: *extra.Grid,
    spacer: *extra.Spacer,
    frame: *extra.Frame,
    group_box: *extra.GroupBox,
    pane: *extra.Pane,
    stack: *extra.Stack,
    tab_bar: *extra.TabBar,
    tab_widget: *extra.TabWidget,
    tool_box: *extra.ToolBox,
    splitter: *extra.Splitter,
    scroll_area: *extra.ScrollArea,
    size_grip: *extra.SizeGrip,
    list: *extra.List,
    table: *extra.Table,
    tree: *extra.Tree,
    column_view: *extra.ColumnView,
    undo_view: *extra.UndoView,
    dialog_button_box: *extra.DialogButtonBox,
    menu_bar: *extra.MenuBar,
    menu: *extra.Menu,
    tool_bar: *extra.ToolBar,
    status_bar: *extra.StatusBar,
    dock: *extra.DockWidget,
    tab_button: *extra.TabButton,
    drawer: *extra.Drawer,
    page: *extra.Page,
    stack_view: *extra.StackView,
    swipe_view: *extra.SwipeView,
    popup: *extra.Popup,
    tumbler: *extra.Tumbler,
    text_edit: *extra.TextEdit,
    text_browser: *extra.TextBrowser,
    calendar: *extra.CalendarWidget,
    month_grid: *extra.MonthGrid,
    day_of_week_row: *extra.DayOfWeekRow,
    week_number_column: *extra.WeekNumberColumn,
    rubber_band: *extra.RubberBand,
    mdi_area: *extra.MdiArea,
    focus_frame: *extra.FocusFrame,
    graphics_view: *extra.GraphicsView,
    gpu_view: *extra.GpuView,
    main_window: *extra.MainWindow,
    wizard: *extra.Wizard,
};

pub fn from(comptime T: type, ptr: *T) Widget {
    inline for (@typeInfo(Widget).@"union".fields) |field| {
        if (field.type == *T) return @unionInit(Widget, field.name, ptr);
    }
    @compileError("type is not a widget");
}

/// State convention shared by every interactive widget:
///
///   * The Zig-side field is the source of truth and is always current, so
///     reads never have to cross into the backend.
///   * `setX` mutates state and pushes it to the native peer without firing
///     the change callback (programmatic updates are not user edits).
///   * `notifyX` is what a backend calls from a native signal: it records the
///     new state and fires the callback. A value equal to the current one is
///     dropped, because native toolkits emit change signals while realizing a
///     widget and a "changed" callback must mean something actually changed.
///   * The simulation helpers (`click`, `toggle`, `select`, ...) go through
///     `notifyX`, so tests and the headless backend exercise the same path a
///     real user would.
pub const Label = struct {
    text: [:0]const u8,
    tooltip: [:0]const u8 = "",
    wrap: bool = false,
    image_path: [:0]const u8 = "",
    h_align: Align = .start,
    v_align: Align = .center,
    focused: bool = false,
    on_focus: ?event.FocusHandler = null,
    on_key: ?event.KeyHandler = null,
    on_pointer: ?event.PointerHandler = null,
    on_wheel: ?event.WheelHandler = null,
    on_drop: ?event.DropHandler = null,
    on_gesture: ?event.GestureHandler = null,
    ctx: ?*anyopaque = null,
    host: ?*FocusHost = null,
    /// Backend-owned handle, set when the widget is realized.
    native: ?*anyopaque = null,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .label,
    cursor: Cursor = .arrow,
    h_policy: SizePolicy = .fixed,
    v_policy: SizePolicy = .fixed,
    context_menu: ?*extra.Menu = null,
    /// Text handed over when the user drags this label. Empty: not a source.
    drag_text: [:0]const u8 = "",

    /// Updates the displayed text. Safe to call before the widget is
    /// realized; the new text is picked up when the tree is built.
    ///
    /// The caller retains ownership of `text`, which must stay valid until
    /// the next `setText` call.
    pub fn setText(self: *Label, text: [:0]const u8) void {
        self.text = text;
        if (self.native != null) backend.Impl.setLabelText(self, text);
    }

    pub fn setTooltip(self: *Label, tooltip: [:0]const u8) void {
        self.tooltip = tooltip;
        if (self.native != null) backend.Impl.setTooltip(self.native.?, tooltip);
    }

    pub fn setFocus(self: *Label) void {
        focusWidget(.{ .label = self });
    }

    pub fn notifyFocus(self: *Label, focused: bool) void {
        notifyFocusField(&self.focused, self.on_focus, self.ctx, focused);
    }

    pub fn notifyKey(self: *Label, key: event.Key) void {
        if (!self.focused) return;
        if (self.on_key) |handler| handler(self.ctx, key);
    }

    pub fn pointer(self: *Label, ev: event.Pointer) void {
        if (self.on_pointer) |handler| handler(self.ctx, ev);
    }

    pub fn wheel(self: *Label, ev: event.Wheel) void {
        if (self.on_wheel) |handler| handler(self.ctx, ev);
    }

    pub fn drop(self: *Label, text: []const u8) void {
        if (self.on_drop) |handler| handler(self.ctx, text);
    }

    pub fn gesture(self: *Label, ev: event.Gesture) void {
        if (self.on_gesture) |handler| handler(self.ctx, ev);
    }

    pub fn requestContextMenu(self: *Label) bool {
        if (self.context_menu) |menu| {
            menu.open_flag = true;
            return true;
        }
        return false;
    }
};

pub const Button = struct {
    label: [:0]const u8,
    enabled: bool = true,
    tooltip: [:0]const u8 = "",
    focused: bool = false,
    on_click: ?event.ClickHandler = null,
    on_focus: ?event.FocusHandler = null,
    on_key: ?event.KeyHandler = null,
    on_pointer: ?event.PointerHandler = null,
    ctx: ?*anyopaque = null,
    host: ?*FocusHost = null,
    native: ?*anyopaque = null,
    icon_path: [:0]const u8 = "",
    default: bool = false,
    cancel: bool = false,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .button,
    cursor: Cursor = .hand,
    h_policy: SizePolicy = .fixed,
    v_policy: SizePolicy = .fixed,
    context_menu: ?*extra.Menu = null,

    pub fn setEnabled(self: *Button, enabled: bool) void {
        setEnabledField(&self.enabled, self.native, enabled);
        if (!enabled and self.focused) self.notifyFocus(false);
    }

    pub fn setTooltip(self: *Button, tooltip: [:0]const u8) void {
        self.tooltip = tooltip;
        if (self.native != null) backend.Impl.setTooltip(self.native.?, tooltip);
    }

    pub fn setFocus(self: *Button) void {
        focusWidget(.{ .button = self });
    }

    pub fn notifyFocus(self: *Button, focused: bool) void {
        notifyFocusField(&self.focused, self.on_focus, self.ctx, focused);
    }

    pub fn notifyKey(self: *Button, key: event.Key) void {
        if (!self.focused or !self.enabled) return;
        if (self.on_key) |handler| handler(self.ctx, key);
    }

    pub fn pointer(self: *Button, ev: event.Pointer) void {
        if (!self.enabled) return;
        if (self.on_pointer) |handler| handler(self.ctx, ev);
    }

    /// Fires the click handler. Backends call this when the native button is
    /// activated; tests can call it directly against the headless backend.
    pub fn click(self: *Button) void {
        if (!self.enabled or inputBlocked(self.host)) return;
        if (self.on_click) |handler| handler(self.ctx);
    }
};

/// Single-line text field. Unlike `Label`, the contents are copied into a
/// widget-owned buffer, so the text stays valid regardless of where it came
/// from (a native peer, a temporary format buffer, ...).
pub const TextInput = struct {
    placeholder: [:0]const u8 = "",
    /// Current contents; always points into `buffer` (or is empty).
    value: [:0]const u8 = "",
    /// Backing storage, allocated by `Window.textInput` from the App arena.
    buffer: []u8 = &.{},
    /// Renders as dots and keeps the value out of screenshots.
    password: bool = false,
    echo: EchoMode = .normal,
    max_length: usize = 0,
    read_only: bool = false,
    completions: []const [:0]const u8 = &.{},
    enabled: bool = true,
    valid: bool = true,
    tooltip: [:0]const u8 = "",
    focused: bool = false,
    on_change: ?event.TextHandler = null,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .text,
    cursor: Cursor = .text,
    h_policy: SizePolicy = .expand,
    v_policy: SizePolicy = .fixed,
    context_menu: ?*extra.Menu = null,
    on_focus: ?event.FocusHandler = null,
    on_key: ?event.KeyHandler = null,
    on_pointer: ?event.PointerHandler = null,
    ctx: ?*anyopaque = null,
    host: ?*FocusHost = null,
    native: ?*anyopaque = null,
    /// Set while pushing a programmatic update, so the resulting native
    /// signal is not mistaken for a user edit.
    suppress_change: bool = false,

    pub fn setEnabled(self: *TextInput, enabled: bool) void {
        setEnabledField(&self.enabled, self.native, enabled);
        if (!enabled and self.focused) self.notifyFocus(false);
    }

    pub fn setValid(self: *TextInput, valid: bool) void {
        self.valid = valid;
        if (self.native != null) backend.Impl.setValid(self.native.?, valid);
    }

    pub fn setTooltip(self: *TextInput, tooltip: [:0]const u8) void {
        self.tooltip = tooltip;
        if (self.native != null) backend.Impl.setTooltip(self.native.?, tooltip);
    }

    pub fn setFocus(self: *TextInput) void {
        focusWidget(.{ .text_input = self });
    }

    pub fn notifyFocus(self: *TextInput, focused: bool) void {
        notifyFocusField(&self.focused, self.on_focus, self.ctx, focused);
    }

    pub fn notifyKey(self: *TextInput, key: event.Key) void {
        if (!self.focused or !self.enabled) return;
        if (self.on_key) |handler| handler(self.ctx, key);
    }

    pub fn pointer(self: *TextInput, ev: event.Pointer) void {
        if (!self.enabled) return;
        if (self.on_pointer) |handler| handler(self.ctx, ev);
    }

    /// Replaces the contents, truncating if they exceed the buffer. Does not
    /// fire `on_change`.
    pub fn setText(self: *TextInput, text: []const u8) void {
        self.store(clipText(text, self.max_length));
        if (self.native != null) {
            self.suppress_change = true;
            defer self.suppress_change = false;
            backend.Impl.setInputText(self, self.value);
        }
    }

    /// Records a user edit and fires `on_change`. Backends call this from the
    /// native "text changed" signal.
    pub fn notifyChanged(self: *TextInput, text: []const u8) void {
        if (!self.enabled or self.read_only) return;
        const clipped = clipText(text, self.max_length);
        if (self.suppress_change or std.mem.eql(u8, self.value, clipped)) return;
        self.store(clipped);
        if (self.on_change) |handler| handler(self.ctx, self.value);
    }

    pub fn matchingCompletions(self: *const TextInput, prefix: []const u8, out: [][:0]const u8) usize {
        var n: usize = 0;
        for (self.completions) |item| {
            if (prefix.len == 0 or std.mem.startsWith(u8, item, prefix)) {
                if (n < out.len) out[n] = item;
                n += 1;
            }
        }
        return n;
    }

    pub fn chooseCompletion(self: *TextInput, index: usize) void {
        if (index >= self.completions.len) return;
        self.notifyChanged(self.completions[index]);
    }

    /// Simulates a user typing `text`.
    pub fn typeText(self: *TextInput, text: []const u8) void {
        self.notifyChanged(text);
    }

    fn store(self: *TextInput, text: []const u8) void {
        storeText(&self.buffer, &self.value, text);
    }
};

/// Multi-line text field. Same state convention as `TextInput`, including
/// embedded newlines.
pub const TextArea = struct {
    placeholder: [:0]const u8 = "",
    value: [:0]const u8 = "",
    buffer: []u8 = &.{},
    enabled: bool = true,
    valid: bool = true,
    tooltip: [:0]const u8 = "",
    focused: bool = false,
    on_change: ?event.TextHandler = null,
    on_focus: ?event.FocusHandler = null,
    on_key: ?event.KeyHandler = null,
    on_pointer: ?event.PointerHandler = null,
    ctx: ?*anyopaque = null,
    host: ?*FocusHost = null,
    native: ?*anyopaque = null,
    suppress_change: bool = false,

    pub fn setEnabled(self: *TextArea, enabled: bool) void {
        setEnabledField(&self.enabled, self.native, enabled);
        if (!enabled and self.focused) self.notifyFocus(false);
    }

    pub fn setValid(self: *TextArea, valid: bool) void {
        self.valid = valid;
        if (self.native != null) backend.Impl.setValid(self.native.?, valid);
    }

    pub fn setTooltip(self: *TextArea, tooltip: [:0]const u8) void {
        self.tooltip = tooltip;
        if (self.native != null) backend.Impl.setTooltip(self.native.?, tooltip);
    }

    pub fn setFocus(self: *TextArea) void {
        focusWidget(.{ .text_area = self });
    }

    pub fn notifyFocus(self: *TextArea, focused: bool) void {
        notifyFocusField(&self.focused, self.on_focus, self.ctx, focused);
    }

    pub fn notifyKey(self: *TextArea, key: event.Key) void {
        if (!self.focused or !self.enabled) return;
        if (self.on_key) |handler| handler(self.ctx, key);
    }

    pub fn pointer(self: *TextArea, ev: event.Pointer) void {
        if (!self.enabled) return;
        if (self.on_pointer) |handler| handler(self.ctx, ev);
    }

    pub fn setText(self: *TextArea, text: []const u8) void {
        storeText(&self.buffer, &self.value, text);
        if (self.native != null) {
            self.suppress_change = true;
            defer self.suppress_change = false;
            backend.Impl.setTextAreaText(self, self.value);
        }
    }

    pub fn notifyChanged(self: *TextArea, text: []const u8) void {
        if (!self.enabled) return;
        if (self.suppress_change or std.mem.eql(u8, self.value, text)) return;
        storeText(&self.buffer, &self.value, text);
        if (self.on_change) |handler| handler(self.ctx, self.value);
    }

    pub fn typeText(self: *TextArea, text: []const u8) void {
        self.notifyChanged(text);
    }
};

pub const Checkbox = struct {
    label: [:0]const u8,
    checked: bool = false,
    enabled: bool = true,
    tooltip: [:0]const u8 = "",
    focused: bool = false,
    on_toggle: ?event.ToggleHandler = null,
    on_focus: ?event.FocusHandler = null,
    on_key: ?event.KeyHandler = null,
    on_pointer: ?event.PointerHandler = null,
    ctx: ?*anyopaque = null,
    host: ?*FocusHost = null,
    native: ?*anyopaque = null,
    suppress_change: bool = false,

    pub fn setEnabled(self: *Checkbox, enabled: bool) void {
        setEnabledField(&self.enabled, self.native, enabled);
        if (!enabled and self.focused) self.notifyFocus(false);
    }

    pub fn setTooltip(self: *Checkbox, tooltip: [:0]const u8) void {
        self.tooltip = tooltip;
        if (self.native != null) backend.Impl.setTooltip(self.native.?, tooltip);
    }

    pub fn setFocus(self: *Checkbox) void {
        focusWidget(.{ .checkbox = self });
    }

    pub fn notifyFocus(self: *Checkbox, focused: bool) void {
        notifyFocusField(&self.focused, self.on_focus, self.ctx, focused);
    }

    pub fn notifyKey(self: *Checkbox, key: event.Key) void {
        if (!self.focused or !self.enabled) return;
        if (self.on_key) |handler| handler(self.ctx, key);
    }

    pub fn pointer(self: *Checkbox, ev: event.Pointer) void {
        if (!self.enabled) return;
        if (self.on_pointer) |handler| handler(self.ctx, ev);
    }

    /// Sets the state without firing `on_toggle`.
    pub fn setChecked(self: *Checkbox, checked: bool) void {
        self.checked = checked;
        if (self.native != null) {
            self.suppress_change = true;
            defer self.suppress_change = false;
            backend.Impl.setCheckboxChecked(self, checked);
        }
    }

    pub fn notifyToggled(self: *Checkbox, checked: bool) void {
        if (!self.enabled) return;
        if (self.suppress_change or self.checked == checked) return;
        self.checked = checked;
        if (self.on_toggle) |handler| handler(self.ctx, checked);
    }

    /// Simulates a user clicking the checkbox.
    pub fn toggle(self: *Checkbox) void {
        self.notifyToggled(!self.checked);
    }
};

/// Mutually exclusive visible options. `selected` is null when the group is
/// empty or nothing is chosen.
pub const RadioGroup = struct {
    items: []const [:0]const u8 = &.{},
    selected: ?usize = null,
    enabled: bool = true,
    tooltip: [:0]const u8 = "",
    focused: bool = false,
    on_change: ?event.SelectHandler = null,
    on_focus: ?event.FocusHandler = null,
    on_key: ?event.KeyHandler = null,
    on_pointer: ?event.PointerHandler = null,
    ctx: ?*anyopaque = null,
    host: ?*FocusHost = null,
    native: ?*anyopaque = null,
    suppress_change: bool = false,
    /// Native handle of each radio button, filled by the backend.
    option_natives: []?*anyopaque = &.{},

    pub fn selectedItem(self: *const RadioGroup) [:0]const u8 {
        const index = self.selected orelse return "";
        if (index >= self.items.len) return "";
        return self.items[index];
    }

    pub fn setEnabled(self: *RadioGroup, enabled: bool) void {
        setEnabledField(&self.enabled, self.native, enabled);
        if (!enabled and self.focused) self.notifyFocus(false);
    }

    pub fn setTooltip(self: *RadioGroup, tooltip: [:0]const u8) void {
        self.tooltip = tooltip;
        if (self.native != null) backend.Impl.setTooltip(self.native.?, tooltip);
    }

    pub fn setFocus(self: *RadioGroup) void {
        focusWidget(.{ .radio_group = self });
    }

    pub fn notifyFocus(self: *RadioGroup, focused: bool) void {
        notifyFocusField(&self.focused, self.on_focus, self.ctx, focused);
    }

    pub fn notifyKey(self: *RadioGroup, key: event.Key) void {
        if (!self.focused or !self.enabled) return;
        if (self.on_key) |handler| handler(self.ctx, key);
    }

    pub fn pointer(self: *RadioGroup, ev: event.Pointer) void {
        if (!self.enabled) return;
        if (self.on_pointer) |handler| handler(self.ctx, ev);
    }

    pub fn setSelected(self: *RadioGroup, index: usize) void {
        if (index >= self.items.len) return;
        self.selected = index;
        if (self.native != null) {
            self.suppress_change = true;
            defer self.suppress_change = false;
            backend.Impl.setRadioSelected(self, index);
        }
    }

    pub fn notifySelected(self: *RadioGroup, index: usize) void {
        if (!self.enabled) return;
        if (self.suppress_change or index >= self.items.len) return;
        if (self.selected) |current| {
            if (current == index) return;
        }
        self.selected = index;
        if (self.on_change) |handler| handler(self.ctx, index);
    }

    pub fn select(self: *RadioGroup, index: usize) void {
        self.notifySelected(index);
    }
};

/// Single-choice list. `items` is fixed at construction.
pub const Dropdown = struct {
    items: []const [:0]const u8 = &.{},
    selected: usize = 0,
    editable: bool = false,
    text: [:0]const u8 = "",
    text_buffer: []u8 = &.{},
    enabled: bool = true,
    tooltip: [:0]const u8 = "",
    focused: bool = false,
    on_change: ?event.SelectHandler = null,
    on_focus: ?event.FocusHandler = null,
    on_key: ?event.KeyHandler = null,
    on_pointer: ?event.PointerHandler = null,
    ctx: ?*anyopaque = null,
    host: ?*FocusHost = null,
    native: ?*anyopaque = null,
    suppress_change: bool = false,
    /// NULL-terminated mirror of `items` for C APIs that want `char **`.
    /// Built by `Window.dropdown`.
    items_c: [:null]const ?[*:0]const u8 = &.{},

    pub fn selectedItem(self: *const Dropdown) [:0]const u8 {
        if (self.selected >= self.items.len) return "";
        return self.items[self.selected];
    }

    pub fn setEnabled(self: *Dropdown, enabled: bool) void {
        setEnabledField(&self.enabled, self.native, enabled);
        if (!enabled and self.focused) self.notifyFocus(false);
    }

    pub fn setTooltip(self: *Dropdown, tooltip: [:0]const u8) void {
        self.tooltip = tooltip;
        if (self.native != null) backend.Impl.setTooltip(self.native.?, tooltip);
    }

    pub fn setFocus(self: *Dropdown) void {
        focusWidget(.{ .dropdown = self });
    }

    pub fn notifyFocus(self: *Dropdown, focused: bool) void {
        notifyFocusField(&self.focused, self.on_focus, self.ctx, focused);
    }

    pub fn notifyKey(self: *Dropdown, key: event.Key) void {
        if (!self.focused or !self.enabled) return;
        if (self.on_key) |handler| handler(self.ctx, key);
    }

    pub fn pointer(self: *Dropdown, ev: event.Pointer) void {
        if (!self.enabled) return;
        if (self.on_pointer) |handler| handler(self.ctx, ev);
    }

    /// Sets the selection without firing `on_change`. Out-of-range indices
    /// are ignored.
    pub fn setSelected(self: *Dropdown, index: usize) void {
        if (index >= self.items.len) return;
        self.selected = index;
        storeText(&self.text_buffer, &self.text, self.items[index]);
        if (self.native != null) {
            self.suppress_change = true;
            defer self.suppress_change = false;
            backend.Impl.setDropdownSelected(self, index);
        }
    }

    pub fn notifySelected(self: *Dropdown, index: usize) void {
        if (!self.enabled) return;
        if (self.suppress_change or index >= self.items.len) return;
        // An edited caption is a different value even on the same row.
        const edited = self.editable and !std.mem.eql(u8, self.text, self.items[index]);
        if (self.selected == index and !edited) return;
        self.selected = index;
        storeText(&self.text_buffer, &self.text, self.items[index]);
        if (self.on_change) |handler| handler(self.ctx, index);
    }

    /// Simulates a user choosing item `index`.
    pub fn select(self: *Dropdown, index: usize) void {
        self.notifySelected(index);
    }

    pub fn typeText(self: *Dropdown, text: []const u8) void {
        if (!self.enabled or !self.editable or self.suppress_change) return;
        if (std.mem.eql(u8, self.text, text)) return;
        storeText(&self.text_buffer, &self.text, text);
        if (self.on_change) |handler| handler(self.ctx, self.selected);
    }
};

/// Numeric range control.
pub const Slider = struct {
    min: f64 = 0,
    max: f64 = 100,
    step: f64 = 1,
    value: f64 = 0,
    enabled: bool = true,
    tooltip: [:0]const u8 = "",
    focused: bool = false,
    on_change: ?event.ValueHandler = null,
    on_focus: ?event.FocusHandler = null,
    on_key: ?event.KeyHandler = null,
    on_pointer: ?event.PointerHandler = null,
    ctx: ?*anyopaque = null,
    host: ?*FocusHost = null,
    native: ?*anyopaque = null,
    suppress_change: bool = false,

    pub fn setEnabled(self: *Slider, enabled: bool) void {
        setEnabledField(&self.enabled, self.native, enabled);
        if (!enabled and self.focused) self.notifyFocus(false);
    }

    pub fn setTooltip(self: *Slider, tooltip: [:0]const u8) void {
        self.tooltip = tooltip;
        if (self.native != null) backend.Impl.setTooltip(self.native.?, tooltip);
    }

    pub fn setFocus(self: *Slider) void {
        focusWidget(.{ .slider = self });
    }

    pub fn notifyFocus(self: *Slider, focused: bool) void {
        notifyFocusField(&self.focused, self.on_focus, self.ctx, focused);
    }

    pub fn notifyKey(self: *Slider, key: event.Key) void {
        if (!self.focused or !self.enabled) return;
        if (self.on_key) |handler| handler(self.ctx, key);
    }

    pub fn pointer(self: *Slider, ev: event.Pointer) void {
        if (!self.enabled) return;
        if (self.on_pointer) |handler| handler(self.ctx, ev);
    }

    /// Sets the value (clamped to the range) without firing `on_change`.
    pub fn setValue(self: *Slider, value: f64) void {
        self.value = std.math.clamp(value, self.min, self.max);
        if (self.native != null) {
            self.suppress_change = true;
            defer self.suppress_change = false;
            backend.Impl.setSliderValue(self, self.value);
        }
    }

    pub fn notifyValue(self: *Slider, value: f64) void {
        if (!self.enabled) return;
        const clamped = std.math.clamp(value, self.min, self.max);
        if (self.suppress_change or self.value == clamped) return;
        self.value = clamped;
        if (self.on_change) |handler| handler(self.ctx, self.value);
    }

    /// Simulates a user dragging the slider to `value`.
    pub fn slide(self: *Slider, value: f64) void {
        self.notifyValue(value);
    }

    pub fn wheel(self: *Slider, ev: event.Wheel) void {
        if (!self.enabled) return;
        const next = self.value + @as(f64, @floatFromInt(ev.delta_y)) * self.step;
        self.notifyValue(next);
    }
};

pub const DatePicker = struct {
    year: u16 = 1970,
    month: u8 = 1,
    day: u8 = 1,
    enabled: bool = true,
    tooltip: [:0]const u8 = "",
    focused: bool = false,
    on_change: ?event.DateHandler = null,
    on_focus: ?event.FocusHandler = null,
    on_key: ?event.KeyHandler = null,
    on_pointer: ?event.PointerHandler = null,
    ctx: ?*anyopaque = null,
    host: ?*FocusHost = null,
    native: ?*anyopaque = null,
    suppress_change: bool = false,
    part_natives: [3]?*anyopaque = .{ null, null, null },

    pub fn setEnabled(self: *DatePicker, enabled: bool) void {
        setEnabledField(&self.enabled, self.native, enabled);
        if (!enabled and self.focused) self.notifyFocus(false);
    }

    pub fn setTooltip(self: *DatePicker, tooltip: [:0]const u8) void {
        self.tooltip = tooltip;
        if (self.native != null) backend.Impl.setTooltip(self.native.?, tooltip);
    }

    pub fn setFocus(self: *DatePicker) void {
        focusWidget(.{ .date_picker = self });
    }

    pub fn notifyFocus(self: *DatePicker, focused: bool) void {
        notifyFocusField(&self.focused, self.on_focus, self.ctx, focused);
    }

    pub fn notifyKey(self: *DatePicker, key: event.Key) void {
        if (!self.focused or !self.enabled) return;
        if (self.on_key) |handler| handler(self.ctx, key);
    }

    pub fn pointer(self: *DatePicker, ev: event.Pointer) void {
        if (!self.enabled) return;
        if (self.on_pointer) |handler| handler(self.ctx, ev);
    }

    pub fn setDate(self: *DatePicker, year: u16, month: u8, day: u8) void {
        if (!validDate(year, month, day)) return;
        self.year = year;
        self.month = month;
        self.day = day;
        if (self.native != null) {
            self.suppress_change = true;
            defer self.suppress_change = false;
            backend.Impl.setDate(self, year, month, day);
        }
    }

    pub fn notifyDate(self: *DatePicker, year: u16, month: u8, day: u8) void {
        if (!self.enabled) return;
        if (self.suppress_change or !validDate(year, month, day)) return;
        if (self.year == year and self.month == month and self.day == day) return;
        self.year = year;
        self.month = month;
        self.day = day;
        if (self.on_change) |handler| handler(self.ctx, year, month, day);
    }

    pub fn pick(self: *DatePicker, year: u16, month: u8, day: u8) void {
        self.notifyDate(year, month, day);
    }
};

pub const TimePicker = struct {
    hour: u8 = 0,
    minute: u8 = 0,
    second: u8 = 0,
    enabled: bool = true,
    tooltip: [:0]const u8 = "",
    focused: bool = false,
    on_change: ?event.TimeHandler = null,
    on_focus: ?event.FocusHandler = null,
    on_key: ?event.KeyHandler = null,
    on_pointer: ?event.PointerHandler = null,
    ctx: ?*anyopaque = null,
    host: ?*FocusHost = null,
    native: ?*anyopaque = null,
    suppress_change: bool = false,
    part_natives: [3]?*anyopaque = .{ null, null, null },

    pub fn setEnabled(self: *TimePicker, enabled: bool) void {
        setEnabledField(&self.enabled, self.native, enabled);
        if (!enabled and self.focused) self.notifyFocus(false);
    }

    pub fn setTooltip(self: *TimePicker, tooltip: [:0]const u8) void {
        self.tooltip = tooltip;
        if (self.native != null) backend.Impl.setTooltip(self.native.?, tooltip);
    }

    pub fn setFocus(self: *TimePicker) void {
        focusWidget(.{ .time_picker = self });
    }

    pub fn notifyFocus(self: *TimePicker, focused: bool) void {
        notifyFocusField(&self.focused, self.on_focus, self.ctx, focused);
    }

    pub fn notifyKey(self: *TimePicker, key: event.Key) void {
        if (!self.focused or !self.enabled) return;
        if (self.on_key) |handler| handler(self.ctx, key);
    }

    pub fn pointer(self: *TimePicker, ev: event.Pointer) void {
        if (!self.enabled) return;
        if (self.on_pointer) |handler| handler(self.ctx, ev);
    }

    pub fn setTime(self: *TimePicker, hour: u8, minute: u8, second: u8) void {
        if (!validTime(hour, minute, second)) return;
        self.hour = hour;
        self.minute = minute;
        self.second = second;
        if (self.native != null) {
            self.suppress_change = true;
            defer self.suppress_change = false;
            backend.Impl.setTime(self, hour, minute, second);
        }
    }

    pub fn notifyTime(self: *TimePicker, hour: u8, minute: u8, second: u8) void {
        if (!self.enabled) return;
        if (self.suppress_change or !validTime(hour, minute, second)) return;
        if (self.hour == hour and self.minute == minute and self.second == second) return;
        self.hour = hour;
        self.minute = minute;
        self.second = second;
        if (self.on_change) |handler| handler(self.ctx, hour, minute, second);
    }

    pub fn pick(self: *TimePicker, hour: u8, minute: u8, second: u8) void {
        self.notifyTime(hour, minute, second);
    }
};

pub const DateTimePicker = struct {
    year: u16 = 1970,
    month: u8 = 1,
    day: u8 = 1,
    hour: u8 = 0,
    minute: u8 = 0,
    second: u8 = 0,
    enabled: bool = true,
    tooltip: [:0]const u8 = "",
    focused: bool = false,
    on_change: ?event.DateTimeHandler = null,
    on_focus: ?event.FocusHandler = null,
    on_key: ?event.KeyHandler = null,
    on_pointer: ?event.PointerHandler = null,
    ctx: ?*anyopaque = null,
    host: ?*FocusHost = null,
    native: ?*anyopaque = null,
    suppress_change: bool = false,
    part_natives: [6]?*anyopaque = .{ null, null, null, null, null, null },

    pub fn setEnabled(self: *DateTimePicker, enabled: bool) void {
        setEnabledField(&self.enabled, self.native, enabled);
        if (!enabled and self.focused) self.notifyFocus(false);
    }

    pub fn setTooltip(self: *DateTimePicker, tooltip: [:0]const u8) void {
        self.tooltip = tooltip;
        if (self.native != null) backend.Impl.setTooltip(self.native.?, tooltip);
    }

    pub fn setFocus(self: *DateTimePicker) void {
        focusWidget(.{ .date_time_picker = self });
    }

    pub fn notifyFocus(self: *DateTimePicker, focused: bool) void {
        notifyFocusField(&self.focused, self.on_focus, self.ctx, focused);
    }

    pub fn notifyKey(self: *DateTimePicker, key: event.Key) void {
        if (!self.focused or !self.enabled) return;
        if (self.on_key) |handler| handler(self.ctx, key);
    }

    pub fn pointer(self: *DateTimePicker, ev: event.Pointer) void {
        if (!self.enabled) return;
        if (self.on_pointer) |handler| handler(self.ctx, ev);
    }

    pub fn setDate(self: *DateTimePicker, year: u16, month: u8, day: u8) void {
        if (!validDate(year, month, day)) return;
        self.year = year;
        self.month = month;
        self.day = day;
        self.pushNative();
    }

    pub fn setTime(self: *DateTimePicker, hour: u8, minute: u8, second: u8) void {
        if (!validTime(hour, minute, second)) return;
        self.hour = hour;
        self.minute = minute;
        self.second = second;
        self.pushNative();
    }

    pub fn setDateTime(
        self: *DateTimePicker,
        year: u16,
        month: u8,
        day: u8,
        hour: u8,
        minute: u8,
        second: u8,
    ) void {
        if (!validDate(year, month, day) or !validTime(hour, minute, second)) return;
        self.year = year;
        self.month = month;
        self.day = day;
        self.hour = hour;
        self.minute = minute;
        self.second = second;
        self.pushNative();
    }

    pub fn notifyDateTime(
        self: *DateTimePicker,
        year: u16,
        month: u8,
        day: u8,
        hour: u8,
        minute: u8,
        second: u8,
    ) void {
        if (!self.enabled) return;
        if (self.suppress_change) return;
        if (!validDate(year, month, day) or !validTime(hour, minute, second)) return;
        if (self.year == year and self.month == month and self.day == day and
            self.hour == hour and self.minute == minute and self.second == second) return;
        self.year = year;
        self.month = month;
        self.day = day;
        self.hour = hour;
        self.minute = minute;
        self.second = second;
        if (self.on_change) |handler| handler(self.ctx, year, month, day, hour, minute, second);
    }

    pub fn pick(
        self: *DateTimePicker,
        year: u16,
        month: u8,
        day: u8,
        hour: u8,
        minute: u8,
        second: u8,
    ) void {
        self.notifyDateTime(year, month, day, hour, minute, second);
    }

    fn pushNative(self: *DateTimePicker) void {
        if (self.native == null) return;
        self.suppress_change = true;
        defer self.suppress_change = false;
        backend.Impl.setDateTime(self, self.year, self.month, self.day, self.hour, self.minute, self.second);
    }
};

/// Linear layout container. Children can be appended or removed after the
/// window is realized.
pub const Box = struct {
    orientation: Orientation = .vertical,
    spacing: u16 = 8,
    margin: u16 = 0,
    children: []const Widget = &.{},
    tooltip: [:0]const u8 = "",
    native: ?*anyopaque = null,
    arena: ?std.mem.Allocator = null,

    pub fn setTooltip(self: *Box, tooltip: [:0]const u8) void {
        self.tooltip = tooltip;
        if (self.native != null) backend.Impl.setTooltip(self.native.?, tooltip);
    }

    pub fn append(self: *Box, child: Widget) !void {
        const arena = self.arena orelse return error.NoAllocator;
        const next = try arena.alloc(Widget, self.children.len + 1);
        @memcpy(next[0..self.children.len], self.children);
        next[self.children.len] = child;
        self.children = next;
        if (self.native != null) backend.Impl.appendBoxChild(self, child);
    }

    pub fn remove(self: *Box, child: Widget) void {
        const index = indexOfChild(self.children, child) orelse return;
        const arena = self.arena orelse return;
        const next = arena.alloc(Widget, self.children.len - 1) catch return;
        @memcpy(next[0..index], self.children[0..index]);
        @memcpy(next[index..], self.children[index + 1 ..]);
        if (self.native != null) backend.Impl.removeBoxChild(self, child);
        self.children = next;
    }
};

/// Two-column layout of caption/field pairs with the fields aligned, which is
/// what a `Box` of `Box`es cannot give you.
pub const Form = struct {
    rows: []const Row = &.{},
    row_spacing: u16 = 8,
    column_spacing: u16 = 12,
    margin: u16 = 0,
    tooltip: [:0]const u8 = "",
    native: ?*anyopaque = null,
    arena: ?std.mem.Allocator = null,
    /// Native caption labels, filled by the backend so a row can be removed.
    caption_natives: []?*anyopaque = &.{},

    pub const Row = struct {
        label: [:0]const u8 = "",
        field: Widget,
        span: bool = false,
    };

    pub fn setTooltip(self: *Form, tooltip: [:0]const u8) void {
        self.tooltip = tooltip;
        if (self.native != null) backend.Impl.setTooltip(self.native.?, tooltip);
    }

    pub fn append(self: *Form, row: Row) !void {
        const arena = self.arena orelse return error.NoAllocator;
        const next = try arena.alloc(Row, self.rows.len + 1);
        @memcpy(next[0..self.rows.len], self.rows);
        next[self.rows.len] = row;
        self.rows = next;
        if (self.caption_natives.len > 0 or self.native != null) {
            const captions = try arena.alloc(?*anyopaque, self.rows.len);
            if (self.caption_natives.len > 0) {
                @memcpy(captions[0..self.caption_natives.len], self.caption_natives);
            } else {
                @memset(captions, null);
            }
            captions[self.rows.len - 1] = null;
            self.caption_natives = captions;
        }
        if (self.native != null) backend.Impl.appendFormRow(self, row);
    }

    pub fn remove(self: *Form, index: usize) void {
        if (index >= self.rows.len) return;
        const arena = self.arena orelse return;
        if (self.native != null) backend.Impl.removeFormRow(self, index);
        const next = arena.alloc(Row, self.rows.len - 1) catch return;
        @memcpy(next[0..index], self.rows[0..index]);
        @memcpy(next[index..], self.rows[index + 1 ..]);
        if (self.caption_natives.len == self.rows.len) {
            const captions = arena.alloc(?*anyopaque, next.len) catch {
                self.rows = next;
                return;
            };
            @memcpy(captions[0..index], self.caption_natives[0..index]);
            @memcpy(captions[index..], self.caption_natives[index + 1 ..]);
            self.caption_natives = captions;
        }
        self.rows = next;
    }
};

pub fn whatsThisOf(node: Widget) [:0]const u8 {
    return switch (node) {
        inline else => |w| if (@hasField(@TypeOf(w.*), "whats_this")) w.whats_this else "",
    };
}

pub fn nativeOf(node: Widget) ?*anyopaque {
    return switch (node) {
        inline else => |w| w.native,
    };
}

pub fn tooltipOf(node: Widget) [:0]const u8 {
    return switch (node) {
        inline else => |w| if (@hasField(@TypeOf(w.*), "tooltip")) w.tooltip else "",
    };
}

pub fn focusedOf(node: Widget) bool {
    return switch (node) {
        inline else => |w| if (@hasField(@TypeOf(w.*), "focused")) w.focused else false,
    };
}

pub fn enabledOf(node: Widget) bool {
    return switch (node) {
        inline else => |w| if (@hasField(@TypeOf(w.*), "enabled")) w.enabled else true,
    };
}

pub fn forEachChild(node: Widget, ctx: anytype, comptime visit: fn (@TypeOf(ctx), Widget) void) void {
    switch (node) {
        .box => |b| for (b.children) |child| visit(ctx, child),
        .form => |f| for (f.rows) |row| visit(ctx, row.field),
        .grid => |g| for (g.cells) |cell| visit(ctx, cell.child),
        .frame => |f| if (f.child) |child| visit(ctx, child),
        .group_box => |g| if (g.child) |child| visit(ctx, child),
        .pane => |p| if (p.child) |child| visit(ctx, child),
        .stack => |s| for (s.children) |child| visit(ctx, child),
        .tab_widget => |t| {
            visit(ctx, .{ .tab_bar = t.bar });
            visit(ctx, .{ .stack = t.stack });
        },
        .tool_box => |t| for (t.pages) |child| visit(ctx, child),
        .splitter => |s| {
            visit(ctx, s.first);
            visit(ctx, s.second);
        },
        .scroll_area => |s| if (s.child) |child| visit(ctx, child),
        .tool_bar => |t| for (t.children) |child| visit(ctx, child),
        .dock => |d| visit(ctx, d.child),
        .drawer => |d| if (d.child) |child| visit(ctx, child),
        .page => |p| {
            if (p.header) |child| visit(ctx, child);
            if (p.content) |child| visit(ctx, child);
            if (p.footer) |child| visit(ctx, child);
        },
        .stack_view => |s| for (s.pages) |child| visit(ctx, child),
        .swipe_view => |s| for (s.children) |child| visit(ctx, child),
        .popup => |p| if (p.child) |child| visit(ctx, child),
        .mdi_area => |m| for (m.windows) |sub| visit(ctx, sub.child),
        .main_window => |m| {
            if (m.menu) |bar| visit(ctx, .{ .menu_bar = bar });
            if (m.toolbar) |bar| visit(ctx, .{ .tool_bar = bar });
            visit(ctx, m.central);
            if (m.status) |bar| visit(ctx, .{ .status_bar = bar });
            for (m.docks) |slot| visit(ctx, .{ .dock = slot.dock });
        },
        .wizard => |w| for (w.pages) |child| visit(ctx, child),
        else => {},
    }
}

pub fn isContainer(node: Widget) bool {
    return switch (node) {
        .box, .form, .grid, .frame, .group_box, .pane, .stack, .tab_widget, .tool_box, .splitter, .scroll_area, .tool_bar, .dock, .drawer, .page, .stack_view, .swipe_view, .popup, .mdi_area, .main_window, .wizard => true,
        else => false,
    };
}

pub fn clearFocus(node: Widget) void {
    const Ctx = struct {
        fn visit(_: void, child: Widget) void {
            clearFocus(child);
        }
    };
    if (isContainer(node)) {
        forEachChild(node, {}, Ctx.visit);
        return;
    }
    switch (node) {
        inline else => |w| {
            if (@hasField(@TypeOf(w.*), "focused") and w.focused) w.notifyFocus(false);
        },
    }
}

/// Records focus without moving the native focus.
pub fn markFocus(node: Widget) void {
    switch (node) {
        inline else => |w| {
            if (@hasDecl(@TypeOf(w.*), "notifyFocus")) w.notifyFocus(true);
        },
    }
}

pub fn applyFocus(node: Widget) void {
    markFocus(node);
    if (nativeOf(node)) |native| backend.Impl.grabFocus(native);
}

pub fn deliverKey(node: Widget, key: event.Key) void {
    switch (node) {
        inline else => |w| {
            if (@hasDecl(@TypeOf(w.*), "notifyKey")) w.notifyKey(key);
        },
    }
}

pub fn collectFocusable(node: Widget, list: *std.ArrayList(Widget), allocator: std.mem.Allocator) !void {
    if (isContainer(node)) {
        const Ctx = struct {
            list: *std.ArrayList(Widget),
            allocator: std.mem.Allocator,
            err: ?anyerror = null,
            fn visit(self: *@This(), child: Widget) void {
                collectFocusable(child, self.list, self.allocator) catch |e| {
                    self.err = e;
                };
            }
        };
        var ctx = Ctx{ .list = list, .allocator = allocator };
        forEachChild(node, &ctx, Ctx.visit);
        if (ctx.err) |e| return e;
        return;
    }
    if (focusedFieldExists(node)) try list.append(allocator, node);
}

fn focusedFieldExists(node: Widget) bool {
    return switch (node) {
        inline else => |w| @hasField(@TypeOf(w.*), "focused"),
    };
}

pub fn widgetsEqual(a: Widget, b: Widget) bool {
    if (std.meta.activeTag(a) != std.meta.activeTag(b)) return false;
    return widgetPtr(a) == widgetPtr(b);
}

fn widgetPtr(node: Widget) usize {
    return switch (node) {
        inline else => |w| @intFromPtr(w),
    };
}

fn nativePtr(node: Widget) usize {
    return if (nativeOf(node)) |n| @intFromPtr(n) else 0;
}

fn indexOfChild(children: []const Widget, child: Widget) ?usize {
    for (children, 0..) |item, i| {
        if (widgetPtr(item) == widgetPtr(child)) return i;
    }
    return null;
}

pub fn storeText(buffer: *[]u8, value: *[:0]const u8, text: []const u8) void {
    if (buffer.len == 0) return;
    const len = @min(text.len, buffer.len - 1);
    @memcpy(buffer.*[0..len], text[0..len]);
    buffer.*[len] = 0;
    value.* = buffer.*[0..len :0];
}

fn setEnabledField(enabled: *bool, native: ?*anyopaque, value: bool) void {
    enabled.* = value;
    if (native) |handle| backend.Impl.setSensitive(handle, value);
}

fn notifyFocusField(focused: *bool, handler: ?event.FocusHandler, ctx: ?*anyopaque, value: bool) void {
    if (focused.* == value) return;
    focused.* = value;
    if (handler) |h| h(ctx, value);
}

fn focusWidget(node: Widget) void {
    if (!enabledOf(node)) return;
    if (hostOf(node)) |host| {
        host.clear(host.ctx);
        host.set(host.ctx, node);
        return;
    }
    applyFocus(node);
}

pub fn hostOf(node: Widget) ?*FocusHost {
    return switch (node) {
        inline else => |w| if (@hasField(@TypeOf(w.*), "host")) w.host else null,
    };
}

pub fn setHost(node: Widget, host: *FocusHost) void {
    const Ctx = struct {
        host: *FocusHost,
        fn visit(h: *FocusHost, child: Widget) void {
            setHost(child, h);
        }
    };
    if (isContainer(node)) forEachChild(node, host, Ctx.visit);
    switch (node) {
        inline else => |w| {
            if (@hasField(@TypeOf(w.*), "host")) w.host = host;
        },
    }
}

pub fn validDate(year: u16, month: u8, day: u8) bool {
    if (year == 0 or month < 1 or month > 12 or day < 1) return false;
    return day <= daysInMonth(year, month);
}

pub fn validTime(hour: u8, minute: u8, second: u8) bool {
    return hour <= 23 and minute <= 59 and second <= 59;
}

pub fn daysInMonth(year: u16, month: u8) u8 {
    return switch (month) {
        1, 3, 5, 7, 8, 10, 12 => 31,
        4, 6, 9, 11 => 30,
        2 => if (isLeap(year)) 29 else 28,
        else => 0,
    };
}

fn isLeap(year: u16) bool {
    return (year % 4 == 0 and year % 100 != 0) or (year % 400 == 0);
}

fn clipText(text: []const u8, max_length: usize) []const u8 {
    if (max_length == 0 or text.len <= max_length) return text;
    return text[0..max_length];
}

pub fn mnemonicOf(caption: []const u8) ?u8 {
    var i: usize = 0;
    while (i + 1 < caption.len) : (i += 1) {
        if (caption[i] != '&') continue;
        // "&&" is a literal ampersand, and so is the one in "Tom & Jerry".
        if (std.ascii.isAlphanumeric(caption[i + 1])) return std.ascii.toLower(caption[i + 1]);
        if (caption[i + 1] == '&') i += 1;
    }
    return null;
}

/// Rewrites `&` mnemonics for a native toolkit: `marker` goes before the
/// mnemonic letter (GTK wants `_`), or null strips it. `&&` becomes `&`.
/// Output longer than `buf` is cut at a character boundary.
pub fn nativeCaption(buf: []u8, caption: []const u8, marker: ?u8) [:0]const u8 {
    var n: usize = 0;
    var i: usize = 0;
    var marked = false;
    while (i < caption.len) {
        const len = std.unicode.utf8ByteSequenceLength(caption[i]) catch 1;
        const end = @min(i + len, caption.len);
        if (n + (end - i) + 2 > buf.len) break;
        if (caption[i] == '&' and i + 1 < caption.len) {
            if (caption[i + 1] == '&') {
                buf[n] = '&';
                n += 1;
                i += 2;
                continue;
            }
            if (std.ascii.isAlphanumeric(caption[i + 1])) {
                if (marker) |m| if (!marked) {
                    buf[n] = m;
                    n += 1;
                };
                marked = true;
                i += 1;
                continue;
            }
        }
        if (marker) |m| if (caption[i] == m) {
            buf[n] = m;
            n += 1;
        };
        @memcpy(buf[n..][0 .. end - i], caption[i..end]);
        n += end - i;
        i = end;
    }
    buf[n] = 0;
    return buf[0..n :0];
}

/// Day of the week, Monday = 1 through Sunday = 7.
pub fn weekday(year: u16, month: u8, day: u8) u8 {
    const offsets = [_]u32{ 0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4 };
    const y: u32 = if (month < 3) @as(u32, year) -| 1 else year;
    const sunday_based = (y + y / 4 - y / 100 + y / 400 + offsets[month - 1] + day) % 7;
    return if (sunday_based == 0) 7 else @intCast(sunday_based);
}

/// ISO 8601 week number.
pub fn isoWeek(year: u16, month: u8, day: u8) u8 {
    var ordinal: i32 = day;
    var m: u8 = 1;
    while (m < month) : (m += 1) ordinal += daysInMonth(year, m);
    const week = @divFloor(ordinal - weekday(year, month, day) + 10, 7);
    if (week < 1) return isoWeek(year - 1, 12, 31);
    if (week == 53 and weekday(year, 12, 31) < 4) return 1;
    return @intCast(week);
}
