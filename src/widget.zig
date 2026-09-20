const std = @import("std");
const event = @import("event.zig");
const backend = @import("backend/backend.zig");

pub const Orientation = enum { horizontal, vertical };

/// A node in the widget tree. Widgets are allocated from the owning App's
/// arena via the factory methods on `Window`, so they live until the App is
/// destroyed.
pub const Widget = union(enum) {
    label: *Label,
    button: *Button,
    text_input: *TextInput,
    checkbox: *Checkbox,
    dropdown: *Dropdown,
    slider: *Slider,
    box: *Box,
    form: *Form,
};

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
    /// Backend-owned handle, set when the widget is realized.
    native: ?*anyopaque = null,

    /// Updates the displayed text. Safe to call before the widget is
    /// realized; the new text is picked up when the tree is built.
    ///
    /// The caller retains ownership of `text`, which must stay valid until
    /// the next `setText` call.
    pub fn setText(self: *Label, text: [:0]const u8) void {
        self.text = text;
        if (self.native != null) backend.Impl.setLabelText(self, text);
    }
};

pub const Button = struct {
    label: [:0]const u8,
    on_click: ?event.ClickHandler = null,
    ctx: ?*anyopaque = null,
    native: ?*anyopaque = null,

    /// Fires the click handler. Backends call this when the native button is
    /// activated; tests can call it directly against the headless backend.
    pub fn click(self: *Button) void {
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
    on_change: ?event.TextHandler = null,
    ctx: ?*anyopaque = null,
    native: ?*anyopaque = null,
    /// Set while pushing a programmatic update, so the resulting native
    /// signal is not mistaken for a user edit.
    suppress_change: bool = false,

    /// Replaces the contents, truncating if they exceed the buffer. Does not
    /// fire `on_change`.
    pub fn setText(self: *TextInput, text: []const u8) void {
        self.store(text);
        if (self.native != null) {
            self.suppress_change = true;
            defer self.suppress_change = false;
            backend.Impl.setInputText(self, self.value);
        }
    }

    /// Records a user edit and fires `on_change`. Backends call this from the
    /// native "text changed" signal.
    pub fn notifyChanged(self: *TextInput, text: []const u8) void {
        if (self.suppress_change or std.mem.eql(u8, self.value, text)) return;
        self.store(text);
        if (self.on_change) |handler| handler(self.ctx, self.value);
    }

    /// Simulates a user typing `text`.
    pub fn typeText(self: *TextInput, text: []const u8) void {
        self.notifyChanged(text);
    }

    fn store(self: *TextInput, text: []const u8) void {
        if (self.buffer.len == 0) return;
        const len = @min(text.len, self.buffer.len - 1);
        @memcpy(self.buffer[0..len], text[0..len]);
        self.buffer[len] = 0;
        self.value = self.buffer[0..len :0];
    }
};

pub const Checkbox = struct {
    label: [:0]const u8,
    checked: bool = false,
    on_toggle: ?event.ToggleHandler = null,
    ctx: ?*anyopaque = null,
    native: ?*anyopaque = null,
    suppress_change: bool = false,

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
        if (self.suppress_change or self.checked == checked) return;
        self.checked = checked;
        if (self.on_toggle) |handler| handler(self.ctx, checked);
    }

    /// Simulates a user clicking the checkbox.
    pub fn toggle(self: *Checkbox) void {
        self.notifyToggled(!self.checked);
    }
};

/// Single-choice list. `items` is fixed at construction.
pub const Dropdown = struct {
    items: []const [:0]const u8 = &.{},
    selected: usize = 0,
    on_change: ?event.SelectHandler = null,
    ctx: ?*anyopaque = null,
    native: ?*anyopaque = null,
    suppress_change: bool = false,
    /// NULL-terminated mirror of `items` for C APIs that want `char **`.
    /// Built by `Window.dropdown`.
    items_c: [:null]const ?[*:0]const u8 = &.{},

    pub fn selectedItem(self: *const Dropdown) [:0]const u8 {
        if (self.selected >= self.items.len) return "";
        return self.items[self.selected];
    }

    /// Sets the selection without firing `on_change`. Out-of-range indices
    /// are ignored.
    pub fn setSelected(self: *Dropdown, index: usize) void {
        if (index >= self.items.len) return;
        self.selected = index;
        if (self.native != null) {
            self.suppress_change = true;
            defer self.suppress_change = false;
            backend.Impl.setDropdownSelected(self, index);
        }
    }

    pub fn notifySelected(self: *Dropdown, index: usize) void {
        if (self.suppress_change or index >= self.items.len or self.selected == index) return;
        self.selected = index;
        if (self.on_change) |handler| handler(self.ctx, index);
    }

    /// Simulates a user choosing item `index`.
    pub fn select(self: *Dropdown, index: usize) void {
        self.notifySelected(index);
    }
};

/// Numeric range control.
pub const Slider = struct {
    min: f64 = 0,
    max: f64 = 100,
    step: f64 = 1,
    value: f64 = 0,
    on_change: ?event.ValueHandler = null,
    ctx: ?*anyopaque = null,
    native: ?*anyopaque = null,
    suppress_change: bool = false,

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
        const clamped = std.math.clamp(value, self.min, self.max);
        if (self.suppress_change or self.value == clamped) return;
        self.value = clamped;
        if (self.on_change) |handler| handler(self.ctx, self.value);
    }

    /// Simulates a user dragging the slider to `value`.
    pub fn slide(self: *Slider, value: f64) void {
        self.notifyValue(value);
    }
};

/// Linear layout container. Children are fixed at construction time for now;
/// dynamic insertion/removal is on the roadmap and needs backend support.
pub const Box = struct {
    orientation: Orientation = .vertical,
    spacing: u16 = 8,
    children: []const Widget = &.{},
    native: ?*anyopaque = null,
};

/// Two-column layout of caption/field pairs with the fields aligned, which is
/// what a `Box` of `Box`es cannot give you.
pub const Form = struct {
    rows: []const Row = &.{},
    row_spacing: u16 = 8,
    column_spacing: u16 = 12,
    native: ?*anyopaque = null,

    pub const Row = struct {
        label: [:0]const u8,
        field: Widget,
    };
};
