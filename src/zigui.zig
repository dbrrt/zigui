//! zigui — a native UI toolkit for Zig.
//!
//! Public API surface. The widget tree is backend-agnostic; the concrete
//! backend (headless, gtk4, win32, cocoa) is selected at build time via
//! `-Dbackend=...`.

const std = @import("std");

pub const App = @import("app.zig").App;
pub const Window = @import("window.zig").Window;

pub const widget = @import("widget.zig");
pub const Widget = widget.Widget;
pub const Label = widget.Label;
pub const Button = widget.Button;
pub const TextInput = widget.TextInput;
pub const TextArea = widget.TextArea;
pub const Checkbox = widget.Checkbox;
pub const RadioGroup = widget.RadioGroup;
pub const Dropdown = widget.Dropdown;
pub const Slider = widget.Slider;
pub const DatePicker = widget.DatePicker;
pub const TimePicker = widget.TimePicker;
pub const DateTimePicker = widget.DateTimePicker;
pub const Box = widget.Box;
pub const Form = widget.Form;
pub const Orientation = widget.Orientation;

pub const geometry = @import("geometry.zig");
pub const event = @import("event.zig");
pub const backend = @import("backend/backend.zig");

test {
    std.testing.refAllDecls(@This());
    _ = @import("tests.zig");
}
