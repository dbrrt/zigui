const std = @import("std");
const event = @import("event.zig");
const kind = @import("kind.zig");
const widget = @import("widget.zig");
const backend = @import("backend/backend.zig");
const model = @import("model.zig");
const geometry = @import("geometry.zig");

pub const SizePolicy = kind.SizePolicy;
pub const Align = kind.Align;
pub const EchoMode = kind.EchoMode;
pub const Cursor = kind.Cursor;
pub const AccessibleRole = kind.AccessibleRole;

fn Chrome(comptime Self: type) type {
    return struct {
        pub fn setTooltip(self: *Self, tooltip: [:0]const u8) void {
            self.tooltip = tooltip;
            if (self.native != null) backend.Impl.setTooltip(self.native.?, tooltip);
        }

        pub fn setEnabled(self: *Self, enabled: bool) void {
            self.enabled = enabled;
            if (self.native) |handle| backend.Impl.setSensitive(handle, enabled);
            if (!enabled and @hasField(Self, "focused") and self.focused) self.notifyFocus(false);
        }

        pub fn setFocus(self: *Self) void {
            if (@hasField(Self, "enabled") and !self.enabled) return;
            if (@hasField(Self, "host")) {
                if (self.host) |host| {
                    host.clear(host.ctx);
                    host.set(host.ctx, widget.Widget.from(Self, self));
                    return;
                }
            }
            self.notifyFocus(true);
        }

        pub fn notifyFocus(self: *Self, focused: bool) void {
            if (self.focused == focused) return;
            self.focused = focused;
            if (self.on_focus) |handler| handler(self.ctx, focused);
        }

        pub fn notifyKey(self: *Self, key: event.Key) void {
            if (!self.focused) return;
            if (@hasField(Self, "enabled") and !self.enabled) return;
            if (self.on_key) |handler| handler(self.ctx, key);
        }

        pub fn pointer(self: *Self, ev: event.Pointer) void {
            if (@hasField(Self, "enabled") and !self.enabled) return;
            if (self.on_pointer) |handler| handler(self.ctx, ev);
        }
    };
}

// --- Basic controls -------------------------------------------------------

pub const SpinBox = struct {
    min: i32 = 0,
    max: i32 = 99,
    step: i32 = 1,
    value: i32 = 0,
    enabled: bool = true,
    tooltip: [:0]const u8 = "",
    focused: bool = false,
    on_change: ?event.IntHandler = null,
    on_focus: ?event.FocusHandler = null,
    on_key: ?event.KeyHandler = null,
    on_pointer: ?event.PointerHandler = null,
    ctx: ?*anyopaque = null,
    host: ?*widget.FocusHost = null,
    native: ?*anyopaque = null,
    suppress_change: bool = false,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .spin_box,
    cursor: Cursor = .arrow,
    h_policy: SizePolicy = .minimum,
    v_policy: SizePolicy = .fixed,

    pub const setTooltip = Chrome(SpinBox).setTooltip;
    pub const setEnabled = Chrome(SpinBox).setEnabled;
    pub const setFocus = Chrome(SpinBox).setFocus;
    pub const notifyFocus = Chrome(SpinBox).notifyFocus;
    pub const notifyKey = Chrome(SpinBox).notifyKey;
    pub const pointer = Chrome(SpinBox).pointer;

    pub fn setValue(self: *SpinBox, value: i32) void {
        self.value = std.math.clamp(value, self.min, self.max);
        if (self.native != null) {
            self.suppress_change = true;
            defer self.suppress_change = false;
            backend.Impl.pushWidget(.{ .spin_box = self });
        }
    }

    pub fn notifyValue(self: *SpinBox, value: i32) void {
        if (!self.enabled) return;
        const clamped = std.math.clamp(value, self.min, self.max);
        if (self.suppress_change or self.value == clamped) return;
        self.value = clamped;
        if (self.on_change) |handler| handler(self.ctx, self.value);
    }

    pub fn stepBy(self: *SpinBox, steps: i32) void {
        self.notifyValue(self.value + steps * self.step);
    }
};

pub const DoubleSpinBox = struct {
    min: f64 = 0,
    max: f64 = 99,
    step: f64 = 0.1,
    decimals: u8 = 2,
    value: f64 = 0,
    enabled: bool = true,
    tooltip: [:0]const u8 = "",
    focused: bool = false,
    on_change: ?event.ValueHandler = null,
    on_focus: ?event.FocusHandler = null,
    on_key: ?event.KeyHandler = null,
    on_pointer: ?event.PointerHandler = null,
    ctx: ?*anyopaque = null,
    host: ?*widget.FocusHost = null,
    native: ?*anyopaque = null,
    suppress_change: bool = false,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .spin_box,
    cursor: Cursor = .arrow,
    h_policy: SizePolicy = .minimum,
    v_policy: SizePolicy = .fixed,

    pub const setTooltip = Chrome(DoubleSpinBox).setTooltip;
    pub const setEnabled = Chrome(DoubleSpinBox).setEnabled;
    pub const setFocus = Chrome(DoubleSpinBox).setFocus;
    pub const notifyFocus = Chrome(DoubleSpinBox).notifyFocus;
    pub const notifyKey = Chrome(DoubleSpinBox).notifyKey;
    pub const pointer = Chrome(DoubleSpinBox).pointer;

    fn roundTo(self: *const DoubleSpinBox, value: f64) f64 {
        var scale: f64 = 1;
        var i: u8 = 0;
        while (i < self.decimals) : (i += 1) scale *= 10;
        return @round(value * scale) / scale;
    }

    pub fn setValue(self: *DoubleSpinBox, value: f64) void {
        self.value = self.roundTo(std.math.clamp(value, self.min, self.max));
        if (self.native != null) {
            self.suppress_change = true;
            defer self.suppress_change = false;
            backend.Impl.pushWidget(.{ .double_spin_box = self });
        }
    }

    pub fn notifyValue(self: *DoubleSpinBox, value: f64) void {
        if (!self.enabled) return;
        const clamped = self.roundTo(std.math.clamp(value, self.min, self.max));
        if (self.suppress_change or self.value == clamped) return;
        self.value = clamped;
        if (self.on_change) |handler| handler(self.ctx, self.value);
    }

    pub fn stepBy(self: *DoubleSpinBox, steps: i32) void {
        self.notifyValue(self.value + @as(f64, @floatFromInt(steps)) * self.step);
    }
};

pub const ProgressBar = struct {
    min: f64 = 0,
    max: f64 = 100,
    value: f64 = 0,
    indeterminate: bool = false,
    tooltip: [:0]const u8 = "",
    native: ?*anyopaque = null,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .progress_bar,
    cursor: Cursor = .arrow,
    h_policy: SizePolicy = .expand,
    v_policy: SizePolicy = .fixed,

    pub const setTooltip = Chrome(ProgressBar).setTooltip;

    pub fn setValue(self: *ProgressBar, value: f64) void {
        self.value = std.math.clamp(value, self.min, self.max);
        if (self.native != null) backend.Impl.pushWidget(.{ .progress_bar = self });
    }

    pub fn setIndeterminate(self: *ProgressBar, indeterminate: bool) void {
        self.indeterminate = indeterminate;
        if (self.native != null) backend.Impl.pushWidget(.{ .progress_bar = self });
    }
};

pub const ScrollBar = struct {
    orientation: widget.Orientation = .vertical,
    min: f64 = 0,
    max: f64 = 100,
    page: f64 = 10,
    value: f64 = 0,
    enabled: bool = true,
    tooltip: [:0]const u8 = "",
    focused: bool = false,
    on_change: ?event.ValueHandler = null,
    on_focus: ?event.FocusHandler = null,
    on_key: ?event.KeyHandler = null,
    on_pointer: ?event.PointerHandler = null,
    ctx: ?*anyopaque = null,
    host: ?*widget.FocusHost = null,
    native: ?*anyopaque = null,
    suppress_change: bool = false,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .scroll_bar,
    cursor: Cursor = .arrow,
    h_policy: SizePolicy = .fixed,
    v_policy: SizePolicy = .expand,

    pub const setTooltip = Chrome(ScrollBar).setTooltip;
    pub const setEnabled = Chrome(ScrollBar).setEnabled;
    pub const setFocus = Chrome(ScrollBar).setFocus;
    pub const notifyFocus = Chrome(ScrollBar).notifyFocus;
    pub const notifyKey = Chrome(ScrollBar).notifyKey;
    pub const pointer = Chrome(ScrollBar).pointer;

    pub fn setPage(self: *ScrollBar, page: f64) void {
        const span = self.max - self.min;
        self.page = std.math.clamp(page, 0, span);
    }

    pub fn setValue(self: *ScrollBar, value: f64) void {
        self.value = std.math.clamp(value, self.min, self.max);
        if (self.native != null) {
            self.suppress_change = true;
            defer self.suppress_change = false;
            backend.Impl.pushWidget(.{ .scroll_bar = self });
        }
    }

    pub fn notifyValue(self: *ScrollBar, value: f64) void {
        if (!self.enabled) return;
        const clamped = std.math.clamp(value, self.min, self.max);
        if (self.suppress_change or self.value == clamped) return;
        self.value = clamped;
        if (self.on_change) |handler| handler(self.ctx, self.value);
    }

    pub fn slide(self: *ScrollBar, value: f64) void {
        self.notifyValue(value);
    }
};

pub const Dial = struct {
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
    host: ?*widget.FocusHost = null,
    native: ?*anyopaque = null,
    suppress_change: bool = false,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .slider,
    cursor: Cursor = .arrow,
    h_policy: SizePolicy = .fixed,
    v_policy: SizePolicy = .fixed,

    pub const setTooltip = Chrome(Dial).setTooltip;
    pub const setEnabled = Chrome(Dial).setEnabled;
    pub const setFocus = Chrome(Dial).setFocus;
    pub const notifyFocus = Chrome(Dial).notifyFocus;
    pub const notifyKey = Chrome(Dial).notifyKey;
    pub const pointer = Chrome(Dial).pointer;

    pub fn setValue(self: *Dial, value: f64) void {
        self.value = std.math.clamp(value, self.min, self.max);
        if (self.native != null) {
            self.suppress_change = true;
            defer self.suppress_change = false;
            backend.Impl.pushWidget(.{ .dial = self });
        }
    }

    pub fn notifyValue(self: *Dial, value: f64) void {
        if (!self.enabled) return;
        const clamped = std.math.clamp(value, self.min, self.max);
        if (self.suppress_change or self.value == clamped) return;
        self.value = clamped;
        if (self.on_change) |handler| handler(self.ctx, self.value);
    }

    pub fn slide(self: *Dial, value: f64) void {
        self.notifyValue(value);
    }
};

pub const Switch = struct {
    label: [:0]const u8 = "",
    checked: bool = false,
    enabled: bool = true,
    tooltip: [:0]const u8 = "",
    focused: bool = false,
    on_toggle: ?event.ToggleHandler = null,
    on_focus: ?event.FocusHandler = null,
    on_key: ?event.KeyHandler = null,
    on_pointer: ?event.PointerHandler = null,
    ctx: ?*anyopaque = null,
    host: ?*widget.FocusHost = null,
    native: ?*anyopaque = null,
    suppress_change: bool = false,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .check_box,
    cursor: Cursor = .hand,
    h_policy: SizePolicy = .fixed,
    v_policy: SizePolicy = .fixed,

    pub const setTooltip = Chrome(Switch).setTooltip;
    pub const setEnabled = Chrome(Switch).setEnabled;
    pub const setFocus = Chrome(Switch).setFocus;
    pub const notifyFocus = Chrome(Switch).notifyFocus;
    pub const notifyKey = Chrome(Switch).notifyKey;
    pub const pointer = Chrome(Switch).pointer;

    pub fn setChecked(self: *Switch, checked: bool) void {
        self.checked = checked;
        if (self.native != null) {
            self.suppress_change = true;
            defer self.suppress_change = false;
            backend.Impl.pushWidget(.{ .toggle_switch = self });
        }
    }

    pub fn notifyToggled(self: *Switch, checked: bool) void {
        if (!self.enabled) return;
        if (self.suppress_change or self.checked == checked) return;
        self.checked = checked;
        if (self.on_toggle) |handler| handler(self.ctx, checked);
    }

    pub fn toggle(self: *Switch) void {
        self.notifyToggled(!self.checked);
    }
};

pub const ToolButton = struct {
    label: [:0]const u8,
    icon_path: [:0]const u8 = "",
    enabled: bool = true,
    tooltip: [:0]const u8 = "",
    focused: bool = false,
    on_click: ?event.ClickHandler = null,
    on_focus: ?event.FocusHandler = null,
    on_key: ?event.KeyHandler = null,
    on_pointer: ?event.PointerHandler = null,
    ctx: ?*anyopaque = null,
    host: ?*widget.FocusHost = null,
    native: ?*anyopaque = null,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .button,
    cursor: Cursor = .hand,
    h_policy: SizePolicy = .fixed,
    v_policy: SizePolicy = .fixed,

    pub const setTooltip = Chrome(ToolButton).setTooltip;
    pub const setEnabled = Chrome(ToolButton).setEnabled;
    pub const setFocus = Chrome(ToolButton).setFocus;
    pub const notifyFocus = Chrome(ToolButton).notifyFocus;
    pub const notifyKey = Chrome(ToolButton).notifyKey;
    pub const pointer = Chrome(ToolButton).pointer;

    pub fn click(self: *ToolButton) void {
        if (!self.enabled) return;
        if (self.on_click) |handler| handler(self.ctx);
    }
};

pub const CommandLinkButton = struct {
    title: [:0]const u8,
    description: [:0]const u8 = "",
    enabled: bool = true,
    tooltip: [:0]const u8 = "",
    focused: bool = false,
    on_click: ?event.ClickHandler = null,
    on_focus: ?event.FocusHandler = null,
    on_key: ?event.KeyHandler = null,
    on_pointer: ?event.PointerHandler = null,
    ctx: ?*anyopaque = null,
    host: ?*widget.FocusHost = null,
    native: ?*anyopaque = null,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .button,
    cursor: Cursor = .hand,
    h_policy: SizePolicy = .expand,
    v_policy: SizePolicy = .fixed,

    pub const setTooltip = Chrome(CommandLinkButton).setTooltip;
    pub const setEnabled = Chrome(CommandLinkButton).setEnabled;
    pub const setFocus = Chrome(CommandLinkButton).setFocus;
    pub const notifyFocus = Chrome(CommandLinkButton).notifyFocus;
    pub const notifyKey = Chrome(CommandLinkButton).notifyKey;
    pub const pointer = Chrome(CommandLinkButton).pointer;

    pub fn click(self: *CommandLinkButton) void {
        if (!self.enabled) return;
        if (self.on_click) |handler| handler(self.ctx);
    }
};

pub const RoundButton = struct {
    label: [:0]const u8,
    enabled: bool = true,
    tooltip: [:0]const u8 = "",
    focused: bool = false,
    on_click: ?event.ClickHandler = null,
    on_focus: ?event.FocusHandler = null,
    on_key: ?event.KeyHandler = null,
    on_pointer: ?event.PointerHandler = null,
    ctx: ?*anyopaque = null,
    host: ?*widget.FocusHost = null,
    native: ?*anyopaque = null,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .button,
    cursor: Cursor = .hand,
    h_policy: SizePolicy = .fixed,
    v_policy: SizePolicy = .fixed,

    pub const setTooltip = Chrome(RoundButton).setTooltip;
    pub const setEnabled = Chrome(RoundButton).setEnabled;
    pub const setFocus = Chrome(RoundButton).setFocus;
    pub const notifyFocus = Chrome(RoundButton).notifyFocus;
    pub const notifyKey = Chrome(RoundButton).notifyKey;
    pub const pointer = Chrome(RoundButton).pointer;

    pub fn click(self: *RoundButton) void {
        if (!self.enabled) return;
        if (self.on_click) |handler| handler(self.ctx);
    }
};

pub const DelayButton = struct {
    label: [:0]const u8,
    delay_ms: u32 = 300,
    progress: f64 = 0,
    enabled: bool = true,
    tooltip: [:0]const u8 = "",
    focused: bool = false,
    on_activate: ?event.ActivateHandler = null,
    on_focus: ?event.FocusHandler = null,
    on_key: ?event.KeyHandler = null,
    on_pointer: ?event.PointerHandler = null,
    ctx: ?*anyopaque = null,
    host: ?*widget.FocusHost = null,
    native: ?*anyopaque = null,
    fired: bool = false,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .button,
    cursor: Cursor = .hand,
    h_policy: SizePolicy = .fixed,
    v_policy: SizePolicy = .fixed,

    pub const setTooltip = Chrome(DelayButton).setTooltip;
    pub const setEnabled = Chrome(DelayButton).setEnabled;
    pub const setFocus = Chrome(DelayButton).setFocus;
    pub const notifyFocus = Chrome(DelayButton).notifyFocus;
    pub const notifyKey = Chrome(DelayButton).notifyKey;
    pub const pointer = Chrome(DelayButton).pointer;

    pub fn hold(self: *DelayButton, elapsed_ms: u32) void {
        if (!self.enabled) return;
        if (self.delay_ms == 0) {
            self.progress = 1;
        } else {
            self.progress = @min(1, @as(f64, @floatFromInt(elapsed_ms)) / @as(f64, @floatFromInt(self.delay_ms)));
        }
        if (self.progress >= 1 and !self.fired) {
            self.fired = true;
            if (self.on_activate) |handler| handler(self.ctx);
        }
    }

    pub fn release(self: *DelayButton) void {
        if (self.progress < 1) self.progress = 0;
        self.fired = false;
    }
};

pub const LCDNumber = struct {
    value: f64 = 0,
    digits: u8 = 5,
    overflow: bool = false,
    tooltip: [:0]const u8 = "",
    native: ?*anyopaque = null,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .label,
    cursor: Cursor = .arrow,
    h_policy: SizePolicy = .fixed,
    v_policy: SizePolicy = .fixed,

    pub const setTooltip = Chrome(LCDNumber).setTooltip;

    pub fn setValue(self: *LCDNumber, value: f64) void {
        self.value = value;
        const limit = std.math.pow(f64, 10, @floatFromInt(self.digits));
        self.overflow = @abs(value) >= limit;
        if (self.native != null) backend.Impl.pushWidget(.{ .lcd_number = self });
    }
};

pub const SearchField = struct {
    placeholder: [:0]const u8 = "",
    value: [:0]const u8 = "",
    buffer: []u8 = &.{},
    enabled: bool = true,
    tooltip: [:0]const u8 = "",
    focused: bool = false,
    on_change: ?event.TextHandler = null,
    on_focus: ?event.FocusHandler = null,
    on_key: ?event.KeyHandler = null,
    on_pointer: ?event.PointerHandler = null,
    ctx: ?*anyopaque = null,
    host: ?*widget.FocusHost = null,
    native: ?*anyopaque = null,
    suppress_change: bool = false,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .text,
    cursor: Cursor = .text,
    h_policy: SizePolicy = .expand,
    v_policy: SizePolicy = .fixed,

    pub const setTooltip = Chrome(SearchField).setTooltip;
    pub const setEnabled = Chrome(SearchField).setEnabled;
    pub const setFocus = Chrome(SearchField).setFocus;
    pub const notifyFocus = Chrome(SearchField).notifyFocus;
    pub const notifyKey = Chrome(SearchField).notifyKey;
    pub const pointer = Chrome(SearchField).pointer;

    pub fn setText(self: *SearchField, text: []const u8) void {
        widget.storeText(&self.buffer, &self.value, text);
        if (self.native != null) {
            self.suppress_change = true;
            defer self.suppress_change = false;
            backend.Impl.pushWidget(.{ .search_field = self });
        }
    }

    pub fn notifyChanged(self: *SearchField, text: []const u8) void {
        if (!self.enabled) return;
        if (self.suppress_change or std.mem.eql(u8, self.value, text)) return;
        widget.storeText(&self.buffer, &self.value, text);
        if (self.on_change) |handler| handler(self.ctx, self.value);
    }

    pub fn typeText(self: *SearchField, text: []const u8) void {
        self.notifyChanged(text);
    }

    pub fn clear(self: *SearchField) void {
        self.notifyChanged("");
    }
};

pub const FontComboBox = struct {
    families: []const [:0]const u8 = &.{},
    selected: usize = 0,
    enabled: bool = true,
    tooltip: [:0]const u8 = "",
    focused: bool = false,
    on_change: ?event.SelectHandler = null,
    on_focus: ?event.FocusHandler = null,
    on_key: ?event.KeyHandler = null,
    on_pointer: ?event.PointerHandler = null,
    ctx: ?*anyopaque = null,
    host: ?*widget.FocusHost = null,
    native: ?*anyopaque = null,
    suppress_change: bool = false,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .combo_box,
    cursor: Cursor = .arrow,
    h_policy: SizePolicy = .minimum,
    v_policy: SizePolicy = .fixed,

    pub const setTooltip = Chrome(FontComboBox).setTooltip;
    pub const setEnabled = Chrome(FontComboBox).setEnabled;
    pub const setFocus = Chrome(FontComboBox).setFocus;
    pub const notifyFocus = Chrome(FontComboBox).notifyFocus;
    pub const notifyKey = Chrome(FontComboBox).notifyKey;
    pub const pointer = Chrome(FontComboBox).pointer;

    pub fn selectedFamily(self: *const FontComboBox) [:0]const u8 {
        if (self.selected >= self.families.len) return "";
        return self.families[self.selected];
    }

    pub fn setSelected(self: *FontComboBox, index: usize) void {
        if (index >= self.families.len) return;
        self.selected = index;
        if (self.native != null) {
            self.suppress_change = true;
            defer self.suppress_change = false;
            backend.Impl.pushWidget(.{ .font_combo = self });
        }
    }

    pub fn notifySelected(self: *FontComboBox, index: usize) void {
        if (!self.enabled) return;
        if (self.suppress_change or index >= self.families.len or self.selected == index) return;
        self.selected = index;
        if (self.on_change) |handler| handler(self.ctx, index);
    }

    pub fn select(self: *FontComboBox, index: usize) void {
        self.notifySelected(index);
    }
};

pub const KeySequenceEdit = struct {
    sequence: [:0]const u8 = "",
    buffer: []u8 = &.{},
    enabled: bool = true,
    tooltip: [:0]const u8 = "",
    focused: bool = false,
    on_change: ?event.TextHandler = null,
    on_focus: ?event.FocusHandler = null,
    on_key: ?event.KeyHandler = null,
    on_pointer: ?event.PointerHandler = null,
    ctx: ?*anyopaque = null,
    host: ?*widget.FocusHost = null,
    native: ?*anyopaque = null,
    suppress_change: bool = false,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .text,
    cursor: Cursor = .text,
    h_policy: SizePolicy = .minimum,
    v_policy: SizePolicy = .fixed,

    pub const setTooltip = Chrome(KeySequenceEdit).setTooltip;
    pub const setEnabled = Chrome(KeySequenceEdit).setEnabled;
    pub const setFocus = Chrome(KeySequenceEdit).setFocus;
    pub const notifyFocus = Chrome(KeySequenceEdit).notifyFocus;
    pub const notifyKey = Chrome(KeySequenceEdit).notifyKey;
    pub const pointer = Chrome(KeySequenceEdit).pointer;

    pub fn setSequence(self: *KeySequenceEdit, sequence: []const u8) void {
        widget.storeText(&self.buffer, &self.sequence, sequence);
        if (self.native != null) {
            self.suppress_change = true;
            defer self.suppress_change = false;
            backend.Impl.pushWidget(.{ .key_sequence = self });
        }
    }

    pub fn notifySequence(self: *KeySequenceEdit, sequence: []const u8) void {
        if (!self.enabled) return;
        if (self.suppress_change or std.mem.eql(u8, self.sequence, sequence)) return;
        widget.storeText(&self.buffer, &self.sequence, sequence);
        if (self.on_change) |handler| handler(self.ctx, self.sequence);
    }

    pub fn record(self: *KeySequenceEdit, sequence: []const u8) void {
        self.notifySequence(sequence);
    }
};

pub const RangeSlider = struct {
    min: f64 = 0,
    max: f64 = 100,
    first: f64 = 0,
    second: f64 = 100,
    enabled: bool = true,
    tooltip: [:0]const u8 = "",
    focused: bool = false,
    on_change: ?event.RangeHandler = null,
    on_focus: ?event.FocusHandler = null,
    on_key: ?event.KeyHandler = null,
    on_pointer: ?event.PointerHandler = null,
    ctx: ?*anyopaque = null,
    host: ?*widget.FocusHost = null,
    native: ?*anyopaque = null,
    suppress_change: bool = false,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .slider,
    cursor: Cursor = .arrow,
    h_policy: SizePolicy = .expand,
    v_policy: SizePolicy = .fixed,

    pub const setTooltip = Chrome(RangeSlider).setTooltip;
    pub const setEnabled = Chrome(RangeSlider).setEnabled;
    pub const setFocus = Chrome(RangeSlider).setFocus;
    pub const notifyFocus = Chrome(RangeSlider).notifyFocus;
    pub const notifyKey = Chrome(RangeSlider).notifyKey;
    pub const pointer = Chrome(RangeSlider).pointer;

    fn clampPair(self: *RangeSlider, first: f64, second: f64) struct { f64, f64 } {
        var a = std.math.clamp(first, self.min, self.max);
        var b = std.math.clamp(second, self.min, self.max);
        if (a > b) {
            const tmp = a;
            a = b;
            b = tmp;
        }
        return .{ a, b };
    }

    pub fn setRange(self: *RangeSlider, first: f64, second: f64) void {
        const pair = self.clampPair(first, second);
        self.first = pair[0];
        self.second = pair[1];
        if (self.native != null) {
            self.suppress_change = true;
            defer self.suppress_change = false;
            backend.Impl.pushWidget(.{ .range_slider = self });
        }
    }

    pub fn notifyRange(self: *RangeSlider, first: f64, second: f64) void {
        if (!self.enabled) return;
        const pair = self.clampPair(first, second);
        if (self.suppress_change or (self.first == pair[0] and self.second == pair[1])) return;
        self.first = pair[0];
        self.second = pair[1];
        if (self.on_change) |handler| handler(self.ctx, self.first, self.second);
    }

    pub fn slide(self: *RangeSlider, first: f64, second: f64) void {
        self.notifyRange(first, second);
    }
};

pub const ScrollIndicator = struct {
    orientation: widget.Orientation = .vertical,
    size: f64 = 0.2,
    position: f64 = 0,
    tooltip: [:0]const u8 = "",
    native: ?*anyopaque = null,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .scroll_bar,
    cursor: Cursor = .arrow,
    h_policy: SizePolicy = .fixed,
    v_policy: SizePolicy = .expand,

    pub const setTooltip = Chrome(ScrollIndicator).setTooltip;

    pub fn setPosition(self: *ScrollIndicator, position: f64) void {
        self.position = std.math.clamp(position, 0, 1);
        if (self.native != null) backend.Impl.pushWidget(.{ .scroll_indicator = self });
    }

    pub fn setSize(self: *ScrollIndicator, size: f64) void {
        self.size = std.math.clamp(size, 0, 1);
    }
};

pub const BusyIndicator = struct {
    running: bool = false,
    tooltip: [:0]const u8 = "",
    native: ?*anyopaque = null,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .widget,
    cursor: Cursor = .wait,
    h_policy: SizePolicy = .fixed,
    v_policy: SizePolicy = .fixed,

    pub const setTooltip = Chrome(BusyIndicator).setTooltip;

    pub fn setRunning(self: *BusyIndicator, running: bool) void {
        self.running = running;
        if (self.native != null) backend.Impl.pushWidget(.{ .busy_indicator = self });
    }
};

pub const PageIndicator = struct {
    count: usize = 0,
    current: usize = 0,
    tooltip: [:0]const u8 = "",
    native: ?*anyopaque = null,
    on_change: ?event.SelectHandler = null,
    ctx: ?*anyopaque = null,
    suppress_change: bool = false,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .widget,
    cursor: Cursor = .arrow,
    h_policy: SizePolicy = .fixed,
    v_policy: SizePolicy = .fixed,

    pub const setTooltip = Chrome(PageIndicator).setTooltip;

    pub fn setCurrent(self: *PageIndicator, current: usize) void {
        if (self.count == 0) {
            self.current = 0;
            return;
        }
        self.current = @min(current, self.count - 1);
        if (self.native != null) {
            self.suppress_change = true;
            defer self.suppress_change = false;
            backend.Impl.pushWidget(.{ .page_indicator = self });
        }
    }

    pub fn notifyCurrent(self: *PageIndicator, current: usize) void {
        if (self.count == 0) return;
        const clamped = @min(current, self.count - 1);
        if (self.suppress_change or self.current == clamped) return;
        self.current = clamped;
        if (self.on_change) |handler| handler(self.ctx, self.current);
    }
};

pub const Tumbler = struct {
    items: []const [:0]const u8 = &.{},
    current: usize = 0,
    enabled: bool = true,
    tooltip: [:0]const u8 = "",
    focused: bool = false,
    on_change: ?event.SelectHandler = null,
    on_focus: ?event.FocusHandler = null,
    on_key: ?event.KeyHandler = null,
    on_pointer: ?event.PointerHandler = null,
    ctx: ?*anyopaque = null,
    host: ?*widget.FocusHost = null,
    native: ?*anyopaque = null,
    suppress_change: bool = false,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .list,
    cursor: Cursor = .arrow,
    h_policy: SizePolicy = .minimum,
    v_policy: SizePolicy = .minimum,

    pub const setTooltip = Chrome(Tumbler).setTooltip;
    pub const setEnabled = Chrome(Tumbler).setEnabled;
    pub const setFocus = Chrome(Tumbler).setFocus;
    pub const notifyFocus = Chrome(Tumbler).notifyFocus;
    pub const notifyKey = Chrome(Tumbler).notifyKey;
    pub const pointer = Chrome(Tumbler).pointer;

    pub fn setCurrent(self: *Tumbler, index: usize) void {
        if (index >= self.items.len) return;
        self.current = index;
        if (self.native != null) {
            self.suppress_change = true;
            defer self.suppress_change = false;
            backend.Impl.pushWidget(.{ .tumbler = self });
        }
    }

    pub fn notifyCurrent(self: *Tumbler, index: usize) void {
        if (!self.enabled) return;
        if (self.suppress_change or index >= self.items.len or self.current == index) return;
        self.current = index;
        if (self.on_change) |handler| handler(self.ctx, index);
    }

    pub fn select(self: *Tumbler, index: usize) void {
        self.notifyCurrent(index);
    }
};

// --- Layout ---------------------------------------------------------------

pub const Grid = struct {
    pub const Cell = struct {
        row: u16,
        column: u16,
        row_span: u16 = 1,
        column_span: u16 = 1,
        child: widget.Widget,
    };

    cells: []const Cell = &.{},
    row_spacing: u16 = 8,
    column_spacing: u16 = 8,
    margin: u16 = 0,
    tooltip: [:0]const u8 = "",
    native: ?*anyopaque = null,
    arena: ?std.mem.Allocator = null,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .widget,
    cursor: Cursor = .arrow,

    pub const setTooltip = Chrome(Grid).setTooltip;
};

pub const Spacer = struct {
    orientation: widget.Orientation = .horizontal,
    stretch: u16 = 1,
    tooltip: [:0]const u8 = "",
    native: ?*anyopaque = null,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .widget,
    cursor: Cursor = .arrow,
    h_policy: SizePolicy = .expand,
    v_policy: SizePolicy = .expand,

    pub const setTooltip = Chrome(Spacer).setTooltip;
};

pub const Frame = struct {
    child: ?widget.Widget = null,
    margin: u16 = 8,
    tooltip: [:0]const u8 = "",
    native: ?*anyopaque = null,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .widget,
    cursor: Cursor = .arrow,

    pub const setTooltip = Chrome(Frame).setTooltip;
};

pub const GroupBox = struct {
    title: [:0]const u8,
    child: ?widget.Widget = null,
    checkable: bool = false,
    checked: bool = true,
    enabled: bool = true,
    tooltip: [:0]const u8 = "",
    focused: bool = false,
    on_toggle: ?event.ToggleHandler = null,
    on_focus: ?event.FocusHandler = null,
    on_key: ?event.KeyHandler = null,
    on_pointer: ?event.PointerHandler = null,
    ctx: ?*anyopaque = null,
    host: ?*widget.FocusHost = null,
    native: ?*anyopaque = null,
    suppress_change: bool = false,
    margin: u16 = 8,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .widget,
    cursor: Cursor = .arrow,

    pub const setTooltip = Chrome(GroupBox).setTooltip;
    pub const setEnabled = Chrome(GroupBox).setEnabled;
    pub const setFocus = Chrome(GroupBox).setFocus;
    pub const notifyFocus = Chrome(GroupBox).notifyFocus;
    pub const notifyKey = Chrome(GroupBox).notifyKey;
    pub const pointer = Chrome(GroupBox).pointer;

    pub fn setChecked(self: *GroupBox, checked: bool) void {
        self.checked = checked;
        if (self.native != null) {
            self.suppress_change = true;
            defer self.suppress_change = false;
            backend.Impl.pushWidget(.{ .group_box = self });
        }
    }

    pub fn notifyToggled(self: *GroupBox, checked: bool) void {
        if (!self.enabled or !self.checkable) return;
        if (self.suppress_change or self.checked == checked) return;
        self.checked = checked;
        if (self.on_toggle) |handler| handler(self.ctx, checked);
    }

    pub fn toggle(self: *GroupBox) void {
        self.notifyToggled(!self.checked);
    }
};

pub const Pane = struct {
    child: ?widget.Widget = null,
    padding: u16 = 8,
    margin: u16 = 0,
    tooltip: [:0]const u8 = "",
    native: ?*anyopaque = null,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .widget,
    cursor: Cursor = .arrow,

    pub const setTooltip = Chrome(Pane).setTooltip;
};

pub const Stack = struct {
    children: []const widget.Widget = &.{},
    current: usize = 0,
    tooltip: [:0]const u8 = "",
    native: ?*anyopaque = null,
    on_change: ?event.SelectHandler = null,
    ctx: ?*anyopaque = null,
    suppress_change: bool = false,
    arena: ?std.mem.Allocator = null,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .widget,
    cursor: Cursor = .arrow,

    pub const setTooltip = Chrome(Stack).setTooltip;

    pub fn setCurrent(self: *Stack, index: usize) void {
        if (index >= self.children.len) return;
        self.current = index;
        if (self.native != null) {
            self.suppress_change = true;
            defer self.suppress_change = false;
            backend.Impl.pushWidget(.{ .stack = self });
        }
    }

    pub fn notifyCurrent(self: *Stack, index: usize) void {
        if (self.suppress_change or index >= self.children.len or self.current == index) return;
        self.current = index;
        if (self.on_change) |handler| handler(self.ctx, index);
    }
};

pub const TabBar = struct {
    tabs: []const [:0]const u8 = &.{},
    current: usize = 0,
    enabled: bool = true,
    tooltip: [:0]const u8 = "",
    focused: bool = false,
    on_change: ?event.SelectHandler = null,
    on_focus: ?event.FocusHandler = null,
    on_key: ?event.KeyHandler = null,
    on_pointer: ?event.PointerHandler = null,
    ctx: ?*anyopaque = null,
    host: ?*widget.FocusHost = null,
    native: ?*anyopaque = null,
    suppress_change: bool = false,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .widget,
    cursor: Cursor = .hand,

    pub const setTooltip = Chrome(TabBar).setTooltip;
    pub const setEnabled = Chrome(TabBar).setEnabled;
    pub const setFocus = Chrome(TabBar).setFocus;
    pub const notifyFocus = Chrome(TabBar).notifyFocus;
    pub const notifyKey = Chrome(TabBar).notifyKey;
    pub const pointer = Chrome(TabBar).pointer;

    pub fn setCurrent(self: *TabBar, index: usize) void {
        if (index >= self.tabs.len) return;
        self.current = index;
        if (self.native != null) {
            self.suppress_change = true;
            defer self.suppress_change = false;
            backend.Impl.pushWidget(.{ .tab_bar = self });
        }
    }

    pub fn notifyCurrent(self: *TabBar, index: usize) void {
        if (!self.enabled) return;
        if (self.suppress_change or index >= self.tabs.len or self.current == index) return;
        self.current = index;
        if (self.on_change) |handler| handler(self.ctx, index);
    }

    pub fn select(self: *TabBar, index: usize) void {
        self.notifyCurrent(index);
    }
};

pub const TabWidget = struct {
    bar: *TabBar,
    stack: *Stack,
    tooltip: [:0]const u8 = "",
    native: ?*anyopaque = null,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .widget,
    cursor: Cursor = .arrow,

    pub const setTooltip = Chrome(TabWidget).setTooltip;

    pub fn select(self: *TabWidget, index: usize) void {
        self.bar.select(index);
        self.stack.notifyCurrent(index);
    }
};

pub const ToolBox = struct {
    titles: []const [:0]const u8 = &.{},
    pages: []const widget.Widget = &.{},
    current: usize = 0,
    enabled: bool = true,
    tooltip: [:0]const u8 = "",
    focused: bool = false,
    on_change: ?event.SelectHandler = null,
    on_focus: ?event.FocusHandler = null,
    on_key: ?event.KeyHandler = null,
    on_pointer: ?event.PointerHandler = null,
    ctx: ?*anyopaque = null,
    host: ?*widget.FocusHost = null,
    native: ?*anyopaque = null,
    suppress_change: bool = false,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .widget,
    cursor: Cursor = .arrow,

    pub const setTooltip = Chrome(ToolBox).setTooltip;
    pub const setEnabled = Chrome(ToolBox).setEnabled;
    pub const setFocus = Chrome(ToolBox).setFocus;
    pub const notifyFocus = Chrome(ToolBox).notifyFocus;
    pub const notifyKey = Chrome(ToolBox).notifyKey;
    pub const pointer = Chrome(ToolBox).pointer;

    pub fn setCurrent(self: *ToolBox, index: usize) void {
        if (index >= self.pages.len) return;
        self.current = index;
        if (self.native != null) {
            self.suppress_change = true;
            defer self.suppress_change = false;
            backend.Impl.pushWidget(.{ .tool_box = self });
        }
    }

    pub fn notifyCurrent(self: *ToolBox, index: usize) void {
        if (!self.enabled) return;
        if (self.suppress_change or index >= self.pages.len or self.current == index) return;
        self.current = index;
        if (self.on_change) |handler| handler(self.ctx, index);
    }

    pub fn open(self: *ToolBox, index: usize) void {
        self.notifyCurrent(index);
    }
};

pub const Splitter = struct {
    orientation: widget.Orientation = .horizontal,
    first: widget.Widget,
    second: widget.Widget,
    position: f64 = 0.5,
    tooltip: [:0]const u8 = "",
    native: ?*anyopaque = null,
    on_change: ?event.ValueHandler = null,
    ctx: ?*anyopaque = null,
    suppress_change: bool = false,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .widget,
    cursor: Cursor = .arrow,

    pub const setTooltip = Chrome(Splitter).setTooltip;

    pub fn setPosition(self: *Splitter, position: f64) void {
        self.position = std.math.clamp(position, 0, 1);
        if (self.native != null) {
            self.suppress_change = true;
            defer self.suppress_change = false;
            backend.Impl.pushWidget(.{ .splitter = self });
        }
    }

    pub fn notifyPosition(self: *Splitter, position: f64) void {
        const clamped = std.math.clamp(position, 0, 1);
        if (self.suppress_change or self.position == clamped) return;
        self.position = clamped;
        if (self.on_change) |handler| handler(self.ctx, self.position);
    }

    pub fn drag(self: *Splitter, position: f64) void {
        self.notifyPosition(position);
    }
};

pub const ScrollArea = struct {
    child: ?widget.Widget = null,
    offset_x: i32 = 0,
    offset_y: i32 = 0,
    tooltip: [:0]const u8 = "",
    native: ?*anyopaque = null,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .widget,
    cursor: Cursor = .arrow,

    pub const setTooltip = Chrome(ScrollArea).setTooltip;

    pub fn setOffset(self: *ScrollArea, x: i32, y: i32) void {
        self.offset_x = x;
        self.offset_y = y;
        if (self.native != null) backend.Impl.pushWidget(.{ .scroll_area = self });
    }
};

pub const SizeGrip = struct {
    tooltip: [:0]const u8 = "",
    native: ?*anyopaque = null,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .widget,
    cursor: Cursor = .arrow,

    pub const setTooltip = Chrome(SizeGrip).setTooltip;
};

// --- Item views -----------------------------------------------------------

pub const List = struct {
    model: *model.StringListModel,
    selected: ?usize = null,
    selected_many: []usize = &.{},
    mode: kind.SelectionMode = .single,
    enabled: bool = true,
    tooltip: [:0]const u8 = "",
    focused: bool = false,
    on_change: ?event.SelectHandler = null,
    on_toggle: ?event.ToggleHandler = null,
    on_focus: ?event.FocusHandler = null,
    on_key: ?event.KeyHandler = null,
    on_pointer: ?event.PointerHandler = null,
    on_swipe_action: ?event.ClickHandler = null,
    ctx: ?*anyopaque = null,
    host: ?*widget.FocusHost = null,
    native: ?*anyopaque = null,
    suppress_change: bool = false,
    arena: ?std.mem.Allocator = null,
    delegate: enum { label, button } = .label,
    check_rows: bool = false,
    radio_rows: bool = false,
    switch_rows: bool = false,
    swipe_rows: bool = false,
    row_checked: []bool = &.{},
    swipe_open: ?usize = null,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .list,
    cursor: Cursor = .arrow,

    pub const setTooltip = Chrome(List).setTooltip;
    pub const setEnabled = Chrome(List).setEnabled;
    pub const setFocus = Chrome(List).setFocus;
    pub const notifyFocus = Chrome(List).notifyFocus;
    pub const notifyKey = Chrome(List).notifyKey;
    pub const pointer = Chrome(List).pointer;

    pub fn setSelected(self: *List, index: usize) void {
        if (self.mode == .none) return;
        if (index >= self.model.rowCount()) return;
        self.selected = index;
        if (self.native != null) {
            self.suppress_change = true;
            defer self.suppress_change = false;
            backend.Impl.pushWidget(.{ .list = self });
        }
    }

    pub fn notifySelected(self: *List, index: usize) void {
        if (!self.enabled or self.mode == .none) return;
        if (index >= self.model.rowCount()) return;
        if (self.mode == .multiple) {
            self.toggleMany(index);
            return;
        }
        if (self.suppress_change) return;
        if (self.selected) |current| {
            if (current == index) return;
        }
        self.selected = index;
        if (self.on_change) |handler| handler(self.ctx, index);
    }

    pub fn select(self: *List, index: usize) void {
        self.notifySelected(index);
    }

    fn toggleMany(self: *List, index: usize) void {
        const arena = self.arena orelse return;
        for (self.selected_many, 0..) |item, i| {
            if (item == index) {
                const next = arena.alloc(usize, self.selected_many.len - 1) catch return;
                @memcpy(next[0..i], self.selected_many[0..i]);
                @memcpy(next[i..], self.selected_many[i + 1 ..]);
                self.selected_many = next;
                if (self.on_change) |handler| handler(self.ctx, index);
                return;
            }
        }
        const next = arena.alloc(usize, self.selected_many.len + 1) catch return;
        @memcpy(next[0..self.selected_many.len], self.selected_many);
        next[self.selected_many.len] = index;
        self.selected_many = next;
        self.selected = index;
        if (self.on_change) |handler| handler(self.ctx, index);
    }

    pub fn isSelected(self: *const List, index: usize) bool {
        if (self.mode == .multiple) {
            for (self.selected_many) |item| if (item == index) return true;
            return false;
        }
        return self.selected != null and self.selected.? == index;
    }

    pub fn notifyRowToggled(self: *List, index: usize, checked: bool) void {
        if (!self.enabled or index >= self.row_checked.len) return;
        if (self.radio_rows) {
            if (!checked) return;
            for (self.row_checked, 0..) |_, i| self.row_checked[i] = i == index;
            if (self.on_toggle) |handler| handler(self.ctx, true);
            return;
        }
        if (self.row_checked[index] == checked) return;
        self.row_checked[index] = checked;
        if (self.on_toggle) |handler| handler(self.ctx, checked);
    }

    pub fn toggleRow(self: *List, index: usize) void {
        if (index >= self.row_checked.len) return;
        self.notifyRowToggled(index, !self.row_checked[index]);
    }

    pub fn swipe(self: *List, index: usize) void {
        if (!self.swipe_rows) return;
        self.swipe_open = index;
    }

    pub fn activateSwipe(self: *List) void {
        if (self.swipe_open == null) return;
        if (self.on_swipe_action) |handler| handler(self.ctx);
    }
};

pub const Table = struct {
    rows: usize = 0,
    columns: usize = 0,
    cells: [][:0]const u8 = &.{},
    column_headers: []const [:0]const u8 = &.{},
    row_headers: []const [:0]const u8 = &.{},
    filter_column: usize = 0,
    filter_text: [:0]const u8 = "",
    visible: []bool = &.{},
    selected_cells: []Cell = &.{},
    editing: ?Cell = null,
    tooltip: [:0]const u8 = "",
    native: ?*anyopaque = null,
    arena: ?std.mem.Allocator = null,
    on_cell: ?event.CellHandler = null,
    ctx: ?*anyopaque = null,
    delegate_text: bool = false,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .table,
    cursor: Cursor = .arrow,

    pub const Cell = struct { row: usize, column: usize };

    pub const setTooltip = Chrome(Table).setTooltip;

    fn indexOf(self: *const Table, row: usize, column: usize) ?usize {
        if (row >= self.rows or column >= self.columns) return null;
        return row * self.columns + column;
    }

    pub fn cell(self: *const Table, row: usize, column: usize) [:0]const u8 {
        const i = self.indexOf(row, column) orelse return "";
        if (i >= self.cells.len) return "";
        return self.cells[i];
    }

    pub fn setCell(self: *Table, row: usize, column: usize, text: [:0]const u8) void {
        const i = self.indexOf(row, column) orelse return;
        if (i >= self.cells.len) return;
        self.cells[i] = text;
        if (self.native != null) backend.Impl.pushWidget(.{ .table = self });
    }

    pub fn columnTitle(self: *const Table, column: usize) [:0]const u8 {
        if (column >= self.column_headers.len) return "";
        return self.column_headers[column];
    }

    pub fn rowTitle(self: *const Table, row: usize) [:0]const u8 {
        if (row >= self.row_headers.len) return "";
        return self.row_headers[row];
    }

    pub fn sortBy(self: *Table, column: usize, ascending: bool) void {
        if (column >= self.columns or self.rows < 2) return;
        var i: usize = 0;
        while (i < self.rows) : (i += 1) {
            var j: usize = i + 1;
            while (j < self.rows) : (j += 1) {
                const a = self.cell(i, column);
                const b = self.cell(j, column);
                const order = std.mem.order(u8, a, b);
                const swap = if (ascending) order == .gt else order == .lt;
                if (swap) self.swapRows(i, j);
            }
        }
    }

    fn swapRows(self: *Table, a: usize, b: usize) void {
        var c: usize = 0;
        while (c < self.columns) : (c += 1) {
            const ia = a * self.columns + c;
            const ib = b * self.columns + c;
            const tmp = self.cells[ia];
            self.cells[ia] = self.cells[ib];
            self.cells[ib] = tmp;
        }
    }

    pub fn setFilter(self: *Table, column: usize, text: [:0]const u8) void {
        self.filter_column = column;
        self.filter_text = text;
        for (0..self.rows) |row| {
            if (row >= self.visible.len) break;
            if (text.len == 0) {
                self.visible[row] = true;
            } else {
                self.visible[row] = std.mem.indexOf(u8, self.cell(row, column), text) != null;
            }
        }
    }

    pub fn rowVisible(self: *const Table, row: usize) bool {
        if (row >= self.visible.len) return true;
        return self.visible[row];
    }

    pub fn selectRect(self: *Table, r0: usize, c0: usize, r1: usize, c1: usize) !void {
        const arena = self.arena orelse return error.NoAllocator;
        const row_a = @min(r0, r1);
        const row_b = @max(r0, r1);
        const col_a = @min(c0, c1);
        const col_b = @max(c0, c1);
        var list: std.ArrayList(Cell) = .empty;
        var r = row_a;
        while (r <= row_b and r < self.rows) : (r += 1) {
            var c = col_a;
            while (c <= col_b and c < self.columns) : (c += 1) {
                try list.append(arena, .{ .row = r, .column = c });
            }
        }
        self.selected_cells = try list.toOwnedSlice(arena);
    }

    pub fn beginEdit(self: *Table, row: usize, column: usize) void {
        if (self.indexOf(row, column) == null) return;
        self.editing = .{ .row = row, .column = column };
    }

    pub fn commitEdit(self: *Table, text: [:0]const u8) void {
        const cell_pos = self.editing orelse return;
        self.setCell(cell_pos.row, cell_pos.column, text);
        self.editing = null;
        if (self.on_cell) |handler| handler(self.ctx, cell_pos.row, cell_pos.column, text);
    }

    pub fn cancelEdit(self: *Table) void {
        self.editing = null;
    }
};

pub const Tree = struct {
    pub const Node = struct {
        text: [:0]const u8,
        children: []const Node = &.{},
        expanded: bool = true,
        checkable: bool = false,
        checked: bool = false,
    };

    roots: []Node = &.{},
    selected: []const usize = &.{},
    enabled: bool = true,
    tooltip: [:0]const u8 = "",
    focused: bool = false,
    on_change: ?event.NodeHandler = null,
    on_toggle: ?event.ToggleHandler = null,
    on_focus: ?event.FocusHandler = null,
    on_key: ?event.KeyHandler = null,
    on_pointer: ?event.PointerHandler = null,
    ctx: ?*anyopaque = null,
    host: ?*widget.FocusHost = null,
    native: ?*anyopaque = null,
    arena: ?std.mem.Allocator = null,
    delegate_text: bool = false,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .tree,
    cursor: Cursor = .arrow,

    pub const setTooltip = Chrome(Tree).setTooltip;
    pub const setEnabled = Chrome(Tree).setEnabled;
    pub const setFocus = Chrome(Tree).setFocus;
    pub const notifyFocus = Chrome(Tree).notifyFocus;
    pub const notifyKey = Chrome(Tree).notifyKey;
    pub const pointer = Chrome(Tree).pointer;

    pub fn nodeAt(self: *Tree, path: []const usize) ?*Node {
        if (path.len == 0) return null;
        if (path[0] >= self.roots.len) return null;
        var node = &self.roots[path[0]];
        var i: usize = 1;
        while (i < path.len) : (i += 1) {
            if (path[i] >= node.children.len) return null;
            node = @constCast(&node.children[path[i]]);
        }
        return node;
    }

    pub fn select(self: *Tree, path: []const usize) void {
        if (!self.enabled) return;
        if (self.nodeAt(path) == null) return;
        if (self.selected.len == path.len) {
            var same = true;
            for (self.selected, path) |a, b| {
                if (a != b) same = false;
            }
            if (same) return;
        }
        const arena = self.arena orelse return;
        self.selected = arena.dupe(usize, path) catch return;
        if (self.on_change) |handler| handler(self.ctx, self.selected);
    }

    pub fn expand(self: *Tree, path: []const usize) void {
        if (self.nodeAt(path)) |node| node.expanded = true;
    }

    pub fn collapse(self: *Tree, path: []const usize) void {
        if (self.nodeAt(path)) |node| node.expanded = false;
    }

    pub fn visibleCount(self: *const Tree) usize {
        return countVisible(self.roots);
    }

    fn countVisible(nodes: []const Node) usize {
        var n: usize = 0;
        for (nodes) |node| {
            n += 1;
            if (node.expanded) n += countVisible(node.children);
        }
        return n;
    }

    pub fn notifyChecked(self: *Tree, path: []const usize, checked: bool) void {
        const node = self.nodeAt(path) orelse return;
        if (!node.checkable or node.checked == checked) return;
        node.checked = checked;
        if (self.on_toggle) |handler| handler(self.ctx, checked);
    }

    pub fn toggleCheck(self: *Tree, path: []const usize) void {
        const node = self.nodeAt(path) orelse return;
        self.notifyChecked(path, !node.checked);
    }
};

pub const ColumnView = struct {
    tree: *Tree,
    columns: []const []const usize = &.{},
    tooltip: [:0]const u8 = "",
    native: ?*anyopaque = null,
    arena: ?std.mem.Allocator = null,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .tree,
    cursor: Cursor = .arrow,

    pub const setTooltip = Chrome(ColumnView).setTooltip;

    pub fn select(self: *ColumnView, column: usize, index: usize) !void {
        const arena = self.arena orelse return error.NoAllocator;
        var path_buf: [16]usize = undefined;
        var len: usize = 0;
        var c: usize = 0;
        while (c < column and c < self.columns.len) : (c += 1) {
            if (self.columns[c].len == 0) break;
            path_buf[len] = self.columns[c][0];
            len += 1;
        }
        path_buf[len] = index;
        len += 1;
        const path = path_buf[0..len];
        self.tree.select(path);
        const node = self.tree.nodeAt(path) orelse return;
        var next: std.ArrayList([]const usize) = .empty;
        c = 0;
        while (c < column) : (c += 1) {
            if (c < self.columns.len) try next.append(arena, self.columns[c]);
        }
        const chosen = try arena.dupe(usize, &[_]usize{index});
        try next.append(arena, chosen);
        if (node.children.len > 0) {
            const kids = try arena.alloc(usize, node.children.len);
            for (kids, 0..) |*slot, i| slot.* = i;
            try next.append(arena, kids);
        }
        self.columns = try next.toOwnedSlice(arena);
    }
};

pub const UndoView = struct {
    stack: *model.UndoStack,
    tooltip: [:0]const u8 = "",
    native: ?*anyopaque = null,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .list,
    cursor: Cursor = .arrow,

    pub const setTooltip = Chrome(UndoView).setTooltip;
};

pub const Mapper = struct {
    table: *Table,
    current: usize = 0,
    fields: []const Mapping = &.{},

    pub const Mapping = struct {
        column: usize,
        input: ?*widget.TextInput = null,
        label: ?*widget.Label = null,
    };

    pub fn setCurrent(self: *Mapper, row: usize) void {
        if (row >= self.table.rows) return;
        self.current = row;
        for (self.fields) |field| {
            const text = self.table.cell(row, field.column);
            if (field.input) |input| input.setText(text);
            if (field.label) |label| label.setText(text);
        }
    }

    pub fn submit(self: *Mapper) void {
        for (self.fields) |field| {
            if (field.input) |input| self.table.setCell(self.current, field.column, input.value);
        }
    }
};

// --- Dialogs --------------------------------------------------------------

pub const Dialog = struct {
    title: [:0]const u8 = "Dialog",
    content: ?widget.Widget = null,
    open_flag: bool = false,
    modal: bool = false,
    native: ?*anyopaque = null,

    pub fn open(self: *Dialog) void {
        self.open_flag = true;
        backend.Impl.showDialog(self);
    }

    pub fn close(self: *Dialog) void {
        self.open_flag = false;
        backend.Impl.hideDialog(self);
    }
};

pub const DialogButtonBox = struct {
    ok: bool = true,
    cancel: bool = true,
    apply: bool = false,
    on_ok: ?event.ClickHandler = null,
    on_cancel: ?event.ClickHandler = null,
    on_apply: ?event.ClickHandler = null,
    ctx: ?*anyopaque = null,
    tooltip: [:0]const u8 = "",
    native: ?*anyopaque = null,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .widget,
    cursor: Cursor = .arrow,

    pub const setTooltip = Chrome(DialogButtonBox).setTooltip;

    pub fn clickOk(self: *DialogButtonBox) void {
        if (self.on_ok) |handler| handler(self.ctx);
    }
    pub fn clickCancel(self: *DialogButtonBox) void {
        if (self.on_cancel) |handler| handler(self.ctx);
    }
    pub fn clickApply(self: *DialogButtonBox) void {
        if (self.on_apply) |handler| handler(self.ctx);
    }
};

pub const Wizard = struct {
    pages: []const widget.Widget = &.{},
    current: usize = 0,
    finished: bool = false,
    tooltip: [:0]const u8 = "",
    native: ?*anyopaque = null,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .dialog,
    cursor: Cursor = .arrow,

    pub const setTooltip = Chrome(Wizard).setTooltip;

    pub fn next(self: *Wizard) void {
        if (self.current + 1 < self.pages.len) self.current += 1;
    }

    pub fn back(self: *Wizard) void {
        if (self.current > 0) self.current -= 1;
    }

    pub fn finish(self: *Wizard) void {
        if (self.pages.len == 0 or self.current + 1 == self.pages.len) self.finished = true;
    }
};

// --- Chrome ---------------------------------------------------------------

pub const MenuItem = struct {
    text: [:0]const u8 = "",
    separator: bool = false,
    icon_path: [:0]const u8 = "",
    submenu: ?*Menu = null,
    action: ?*model.Action = null,
    on_click: ?event.ClickHandler = null,
    ctx: ?*anyopaque = null,

    pub fn activate(self: *MenuItem) void {
        if (self.separator) return;
        if (self.action) |action| action.trigger();
        if (self.on_click) |handler| handler(self.ctx);
    }
};

pub const Menu = struct {
    title: [:0]const u8 = "",
    items: []MenuItem = &.{},
    open_flag: bool = false,
    tooltip: [:0]const u8 = "",
    native: ?*anyopaque = null,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .menu,
    cursor: Cursor = .arrow,

    pub const setTooltip = Chrome(Menu).setTooltip;

    pub fn activate(self: *Menu, index: usize) void {
        if (index >= self.items.len) return;
        var item = self.items[index];
        item.activate();
    }
};

pub const MenuBar = struct {
    menus: []const *Menu = &.{},
    tooltip: [:0]const u8 = "",
    native: ?*anyopaque = null,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .menu,
    cursor: Cursor = .arrow,

    pub const setTooltip = Chrome(MenuBar).setTooltip;
};

pub const ToolBar = struct {
    children: []const widget.Widget = &.{},
    width: u32 = 0,
    overflow: []const widget.Widget = &.{},
    visible_count: usize = 0,
    tooltip: [:0]const u8 = "",
    native: ?*anyopaque = null,
    arena: ?std.mem.Allocator = null,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .widget,
    cursor: Cursor = .arrow,

    pub const setTooltip = Chrome(ToolBar).setTooltip;

    pub fn setWidth(self: *ToolBar, width: u32) void {
        self.width = width;
        const slot: u32 = 80;
        if (width == 0 or self.children.len == 0) {
            self.visible_count = self.children.len;
            self.overflow = &.{};
            return;
        }
        const fit = @max(1, width / slot);
        if (fit >= self.children.len) {
            self.visible_count = self.children.len;
            self.overflow = &.{};
            return;
        }
        self.visible_count = fit;
        self.overflow = self.children[fit..];
    }
};

pub const StatusBar = struct {
    text: [:0]const u8 = "",
    temporary: [:0]const u8 = "",
    buffer: [256]u8 = undefined,
    temp_buffer: [256]u8 = undefined,
    tooltip: [:0]const u8 = "",
    native: ?*anyopaque = null,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .label,
    cursor: Cursor = .arrow,

    pub const setTooltip = Chrome(StatusBar).setTooltip;

    pub fn setText(self: *StatusBar, text: []const u8) void {
        const len = @min(text.len, self.buffer.len - 1);
        @memcpy(self.buffer[0..len], text[0..len]);
        self.buffer[len] = 0;
        self.text = self.buffer[0..len :0];
        if (self.native != null) backend.Impl.pushWidget(.{ .status_bar = self });
    }

    pub fn showMessage(self: *StatusBar, text: []const u8) void {
        const len = @min(text.len, self.temp_buffer.len - 1);
        @memcpy(self.temp_buffer[0..len], text[0..len]);
        self.temp_buffer[len] = 0;
        self.temporary = self.temp_buffer[0..len :0];
    }

    pub fn currentText(self: *const StatusBar) [:0]const u8 {
        if (self.temporary.len > 0) return self.temporary;
        return self.text;
    }
};

pub const DockWidget = struct {
    title: [:0]const u8,
    child: widget.Widget,
    side: kind.DockSide = .left,
    tooltip: [:0]const u8 = "",
    native: ?*anyopaque = null,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .widget,
    cursor: Cursor = .arrow,

    pub const setTooltip = Chrome(DockWidget).setTooltip;
};

pub const TabButton = struct {
    label: [:0]const u8,
    bar: ?*TabBar = null,
    index: usize = 0,
    enabled: bool = true,
    tooltip: [:0]const u8 = "",
    focused: bool = false,
    on_click: ?event.ClickHandler = null,
    on_focus: ?event.FocusHandler = null,
    on_key: ?event.KeyHandler = null,
    on_pointer: ?event.PointerHandler = null,
    ctx: ?*anyopaque = null,
    host: ?*widget.FocusHost = null,
    native: ?*anyopaque = null,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .button,
    cursor: Cursor = .hand,

    pub const setTooltip = Chrome(TabButton).setTooltip;
    pub const setEnabled = Chrome(TabButton).setEnabled;
    pub const setFocus = Chrome(TabButton).setFocus;
    pub const notifyFocus = Chrome(TabButton).notifyFocus;
    pub const notifyKey = Chrome(TabButton).notifyKey;
    pub const pointer = Chrome(TabButton).pointer;

    pub fn click(self: *TabButton) void {
        if (!self.enabled) return;
        if (self.bar) |bar| bar.select(self.index);
        if (self.on_click) |handler| handler(self.ctx);
    }
};

pub const Drawer = struct {
    side: kind.DockSide = .left,
    child: ?widget.Widget = null,
    open_flag: bool = false,
    tooltip: [:0]const u8 = "",
    native: ?*anyopaque = null,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .widget,
    cursor: Cursor = .arrow,

    pub const setTooltip = Chrome(Drawer).setTooltip;

    pub fn open(self: *Drawer) void {
        self.open_flag = true;
        if (self.native != null) backend.Impl.pushWidget(.{ .drawer = self });
    }

    pub fn close(self: *Drawer) void {
        self.open_flag = false;
        if (self.native != null) backend.Impl.pushWidget(.{ .drawer = self });
    }
};

pub const Page = struct {
    title: [:0]const u8 = "",
    header: ?widget.Widget = null,
    content: ?widget.Widget = null,
    footer: ?widget.Widget = null,
    tooltip: [:0]const u8 = "",
    native: ?*anyopaque = null,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .widget,
    cursor: Cursor = .arrow,

    pub const setTooltip = Chrome(Page).setTooltip;
};

pub const StackView = struct {
    pages: []widget.Widget = &.{},
    tooltip: [:0]const u8 = "",
    native: ?*anyopaque = null,
    arena: ?std.mem.Allocator = null,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .widget,
    cursor: Cursor = .arrow,

    pub const setTooltip = Chrome(StackView).setTooltip;

    pub fn depth(self: *const StackView) usize {
        return self.pages.len;
    }

    pub fn current(self: *const StackView) ?widget.Widget {
        if (self.pages.len == 0) return null;
        return self.pages[self.pages.len - 1];
    }

    pub fn push(self: *StackView, page: widget.Widget) !void {
        const arena = self.arena orelse return error.NoAllocator;
        const next = try arena.alloc(widget.Widget, self.pages.len + 1);
        @memcpy(next[0..self.pages.len], self.pages);
        next[self.pages.len] = page;
        self.pages = next;
        if (self.native != null) backend.Impl.pushWidget(.{ .stack_view = self });
    }

    pub fn pop(self: *StackView) void {
        if (self.pages.len <= 1) return;
        self.pages = self.pages[0 .. self.pages.len - 1];
        if (self.native != null) backend.Impl.pushWidget(.{ .stack_view = self });
    }
};

pub const SwipeView = struct {
    children: []const widget.Widget = &.{},
    current: usize = 0,
    tooltip: [:0]const u8 = "",
    native: ?*anyopaque = null,
    on_change: ?event.SelectHandler = null,
    ctx: ?*anyopaque = null,
    suppress_change: bool = false,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .widget,
    cursor: Cursor = .arrow,

    pub const setTooltip = Chrome(SwipeView).setTooltip;

    pub fn setCurrent(self: *SwipeView, index: usize) void {
        if (index >= self.children.len) return;
        self.current = index;
        if (self.native != null) {
            self.suppress_change = true;
            defer self.suppress_change = false;
            backend.Impl.pushWidget(.{ .swipe_view = self });
        }
    }

    pub fn notifyCurrent(self: *SwipeView, index: usize) void {
        if (self.suppress_change or index >= self.children.len or self.current == index) return;
        self.current = index;
        if (self.on_change) |handler| handler(self.ctx, index);
    }

    pub fn swipe(self: *SwipeView, delta: i32) void {
        if (delta > 0 and self.current + 1 < self.children.len) self.notifyCurrent(self.current + 1);
        if (delta < 0 and self.current > 0) self.notifyCurrent(self.current - 1);
    }
};

pub const Popup = struct {
    child: ?widget.Widget = null,
    open_flag: bool = false,
    tooltip: [:0]const u8 = "",
    native: ?*anyopaque = null,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .dialog,
    cursor: Cursor = .arrow,

    pub const setTooltip = Chrome(Popup).setTooltip;

    pub fn open(self: *Popup) void {
        self.open_flag = true;
        if (self.native != null) backend.Impl.pushWidget(.{ .popup = self });
    }

    pub fn close(self: *Popup) void {
        self.open_flag = false;
        if (self.native != null) backend.Impl.pushWidget(.{ .popup = self });
    }
};

pub const MainWindow = struct {
    menu: ?*MenuBar = null,
    toolbar: ?*ToolBar = null,
    central: widget.Widget,
    status: ?*StatusBar = null,
    docks: []DockSlot = &.{},
    tooltip: [:0]const u8 = "",
    native: ?*anyopaque = null,
    arena: ?std.mem.Allocator = null,
    dock_tab: usize = 0,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .window,
    cursor: Cursor = .arrow,

    pub const DockSlot = struct {
        dock: *DockWidget,
        tabbed_with: ?*DockWidget = null,
    };

    pub const setTooltip = Chrome(MainWindow).setTooltip;

    pub fn addDock(self: *MainWindow, dock: *DockWidget) !void {
        const arena = self.arena orelse return error.NoAllocator;
        const next = try arena.alloc(DockSlot, self.docks.len + 1);
        @memcpy(next[0..self.docks.len], self.docks);
        next[self.docks.len] = .{ .dock = dock };
        self.docks = next;
    }

    pub fn tabify(self: *MainWindow, a: *DockWidget, b: *DockWidget) void {
        for (self.docks) |*slot| {
            if (slot.dock == b) slot.tabbed_with = a;
        }
    }
};

// --- Text, calendar, extras ----------------------------------------------

pub const TextEdit = struct {
    value: [:0]const u8 = "",
    buffer: []u8 = &.{},
    bold_start: usize = 0,
    bold_end: usize = 0,
    italic_start: usize = 0,
    italic_end: usize = 0,
    enabled: bool = true,
    tooltip: [:0]const u8 = "",
    focused: bool = false,
    on_change: ?event.TextHandler = null,
    on_focus: ?event.FocusHandler = null,
    on_key: ?event.KeyHandler = null,
    on_pointer: ?event.PointerHandler = null,
    ctx: ?*anyopaque = null,
    host: ?*widget.FocusHost = null,
    native: ?*anyopaque = null,
    suppress_change: bool = false,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .text,
    cursor: Cursor = .text,

    pub const setTooltip = Chrome(TextEdit).setTooltip;
    pub const setEnabled = Chrome(TextEdit).setEnabled;
    pub const setFocus = Chrome(TextEdit).setFocus;
    pub const notifyFocus = Chrome(TextEdit).notifyFocus;
    pub const notifyKey = Chrome(TextEdit).notifyKey;
    pub const pointer = Chrome(TextEdit).pointer;

    pub fn setText(self: *TextEdit, text: []const u8) void {
        widget.storeText(&self.buffer, &self.value, text);
        if (self.native != null) {
            self.suppress_change = true;
            defer self.suppress_change = false;
            backend.Impl.pushWidget(.{ .text_edit = self });
        }
    }

    pub fn notifyChanged(self: *TextEdit, text: []const u8) void {
        if (!self.enabled) return;
        if (self.suppress_change or std.mem.eql(u8, self.value, text)) return;
        widget.storeText(&self.buffer, &self.value, text);
        if (self.on_change) |handler| handler(self.ctx, self.value);
    }

    pub fn typeText(self: *TextEdit, text: []const u8) void {
        self.notifyChanged(text);
    }

    pub fn setBold(self: *TextEdit, start: usize, end: usize) void {
        self.bold_start = start;
        self.bold_end = end;
    }

    pub fn setItalic(self: *TextEdit, start: usize, end: usize) void {
        self.italic_start = start;
        self.italic_end = end;
    }

    pub fn boldSpan(self: *const TextEdit) struct { usize, usize } {
        return .{ self.bold_start, self.bold_end };
    }
};

pub const TextBrowser = struct {
    html: [:0]const u8 = "",
    tooltip: [:0]const u8 = "",
    on_link: ?event.LinkHandler = null,
    ctx: ?*anyopaque = null,
    native: ?*anyopaque = null,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .text,
    cursor: Cursor = .arrow,

    pub const setTooltip = Chrome(TextBrowser).setTooltip;

    pub fn activateLink(self: *TextBrowser, href: []const u8) void {
        if (self.on_link) |handler| handler(self.ctx, href);
    }
};

pub const CalendarWidget = struct {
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
    host: ?*widget.FocusHost = null,
    native: ?*anyopaque = null,
    suppress_change: bool = false,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .widget,
    cursor: Cursor = .arrow,

    pub const setTooltip = Chrome(CalendarWidget).setTooltip;
    pub const setEnabled = Chrome(CalendarWidget).setEnabled;
    pub const setFocus = Chrome(CalendarWidget).setFocus;
    pub const notifyFocus = Chrome(CalendarWidget).notifyFocus;
    pub const notifyKey = Chrome(CalendarWidget).notifyKey;
    pub const pointer = Chrome(CalendarWidget).pointer;

    pub fn setDate(self: *CalendarWidget, year: u16, month: u8, day: u8) void {
        if (!widget.validDate(year, month, day)) return;
        self.year = year;
        self.month = month;
        self.day = day;
        if (self.native != null) {
            self.suppress_change = true;
            defer self.suppress_change = false;
            backend.Impl.pushWidget(.{ .calendar = self });
        }
    }

    pub fn notifyDate(self: *CalendarWidget, year: u16, month: u8, day: u8) void {
        if (!self.enabled) return;
        if (self.suppress_change or !widget.validDate(year, month, day)) return;
        if (self.year == year and self.month == month and self.day == day) return;
        self.year = year;
        self.month = month;
        self.day = day;
        if (self.on_change) |handler| handler(self.ctx, year, month, day);
    }

    pub fn pick(self: *CalendarWidget, year: u16, month: u8, day: u8) void {
        self.notifyDate(year, month, day);
    }
};

pub const MonthGrid = struct {
    year: u16 = 2026,
    month: u8 = 3,
    tooltip: [:0]const u8 = "",
    native: ?*anyopaque = null,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .widget,
    cursor: Cursor = .arrow,

    pub const setTooltip = Chrome(MonthGrid).setTooltip;

    pub fn dayCount(self: *const MonthGrid) u8 {
        return widget.daysInMonth(self.year, self.month);
    }
};

pub const DayOfWeekRow = struct {
    week_start: u8 = 1,
    tooltip: [:0]const u8 = "",
    native: ?*anyopaque = null,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .widget,
    cursor: Cursor = .arrow,

    pub const setTooltip = Chrome(DayOfWeekRow).setTooltip;
};

pub const WeekNumberColumn = struct {
    year: u16 = 2026,
    month: u8 = 3,
    tooltip: [:0]const u8 = "",
    native: ?*anyopaque = null,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .widget,
    cursor: Cursor = .arrow,

    pub const setTooltip = Chrome(WeekNumberColumn).setTooltip;

    pub fn weekNumber(self: *const WeekNumberColumn, day: u8) u8 {
        _ = self;
        return @intCast((day - 1) / 7 + 1);
    }
};

pub const SplashScreen = struct {
    image_path: [:0]const u8 = "",
    message: [:0]const u8 = "",
    visible: bool = false,

    pub fn show(self: *SplashScreen) void {
        self.visible = true;
    }

    pub fn finish(self: *SplashScreen) void {
        self.visible = false;
    }
};

pub const SystemTrayIcon = struct {
    icon_path: [:0]const u8 = "",
    tooltip: [:0]const u8 = "",
    on_activate: ?event.ClickHandler = null,
    ctx: ?*anyopaque = null,
    visible: bool = false,

    pub fn show(self: *SystemTrayIcon) void {
        self.visible = true;
    }

    pub fn activate(self: *SystemTrayIcon) void {
        if (self.on_activate) |handler| handler(self.ctx);
    }
};

pub const RubberBand = struct {
    geometry: geometry.Rect = .{ .origin = .{ .x = 0, .y = 0 }, .size = .{ .width = 0, .height = 0 } },
    visible: bool = false,
    tooltip: [:0]const u8 = "",
    native: ?*anyopaque = null,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .widget,
    cursor: Cursor = .arrow,

    pub const setTooltip = Chrome(RubberBand).setTooltip;

    pub fn setGeometry(self: *RubberBand, rect: geometry.Rect) void {
        self.geometry = rect;
    }

    pub fn show(self: *RubberBand) void {
        self.visible = true;
    }

    pub fn hide(self: *RubberBand) void {
        self.visible = false;
    }
};

pub const MdiArea = struct {
    pub const SubWindow = struct {
        title: [:0]const u8,
        child: widget.Widget,
        x: i32 = 0,
        y: i32 = 0,
    };

    windows: []SubWindow = &.{},
    tooltip: [:0]const u8 = "",
    native: ?*anyopaque = null,
    arena: ?std.mem.Allocator = null,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .widget,
    cursor: Cursor = .arrow,

    pub const setTooltip = Chrome(MdiArea).setTooltip;

    pub fn addSubWindow(self: *MdiArea, title: [:0]const u8, child: widget.Widget) !void {
        const arena = self.arena orelse return error.NoAllocator;
        const next = try arena.alloc(SubWindow, self.windows.len + 1);
        @memcpy(next[0..self.windows.len], self.windows);
        next[self.windows.len] = .{ .title = title, .child = child };
        self.windows = next;
    }

    pub fn cascade(self: *MdiArea) void {
        for (self.windows, 0..) |*sub, i| {
            sub.x = @intCast(i * 24);
            sub.y = @intCast(i * 24);
        }
    }

    pub fn tile(self: *MdiArea) void {
        for (self.windows, 0..) |*sub, i| {
            sub.x = @intCast(i * 120);
            sub.y = 0;
        }
    }
};

pub const FocusFrame = struct {
    target: ?widget.Widget = null,
    tooltip: [:0]const u8 = "",
    native: ?*anyopaque = null,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .widget,
    cursor: Cursor = .arrow,

    pub const setTooltip = Chrome(FocusFrame).setTooltip;

    pub fn track(self: *FocusFrame, node: widget.Widget) void {
        self.target = node;
    }
};

// --- Graphics -------------------------------------------------------------

pub const GraphicsItem = struct {
    kind: kind.GraphicsKind,
    x: f64 = 0,
    y: f64 = 0,
    w: f64 = 0,
    h: f64 = 0,
    x2: f64 = 0,
    y2: f64 = 0,
    text: [:0]const u8 = "",
    path: [:0]const u8 = "",
};

pub const GraphicsScene = struct {
    items: []GraphicsItem = &.{},
    arena: ?std.mem.Allocator = null,

    pub fn add(self: *GraphicsScene, item: GraphicsItem) !void {
        const arena = self.arena orelse return error.NoAllocator;
        const next = try arena.alloc(GraphicsItem, self.items.len + 1);
        @memcpy(next[0..self.items.len], self.items);
        next[self.items.len] = item;
        self.items = next;
    }

    pub fn remove(self: *GraphicsScene, index: usize) void {
        if (index >= self.items.len) return;
        const arena = self.arena orelse return;
        const next = arena.alloc(GraphicsItem, self.items.len - 1) catch return;
        @memcpy(next[0..index], self.items[0..index]);
        @memcpy(next[index..], self.items[index + 1 ..]);
        self.items = next;
    }

    pub fn count(self: *const GraphicsScene) usize {
        return self.items.len;
    }
};

pub const GraphicsView = struct {
    scene: *GraphicsScene,
    scale: f64 = 1,
    offset_x: f64 = 0,
    offset_y: f64 = 0,
    tooltip: [:0]const u8 = "",
    native: ?*anyopaque = null,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .widget,
    cursor: Cursor = .arrow,

    pub const setTooltip = Chrome(GraphicsView).setTooltip;

    pub fn setScale(self: *GraphicsView, scale: f64) void {
        self.scale = scale;
    }

    pub fn setOffset(self: *GraphicsView, x: f64, y: f64) void {
        self.offset_x = x;
        self.offset_y = y;
    }
};

pub const GpuView = struct {
    width: u32 = 64,
    height: u32 = 64,
    tooltip: [:0]const u8 = "",
    native: ?*anyopaque = null,
    whats_this: [:0]const u8 = "",
    accessible_name: [:0]const u8 = "",
    accessible_role: AccessibleRole = .widget,
    cursor: Cursor = .arrow,

    pub const setTooltip = Chrome(GpuView).setTooltip;
};
