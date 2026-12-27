//! Shared enums used by widgets and the public API.

pub const SizePolicy = enum { fixed, minimum, expand };

pub const Align = enum { start, center, end };

pub const EchoMode = enum { normal, password, no_echo, password_on_edit };

pub const Cursor = enum { arrow, hand, text, wait };

pub const AccessibleRole = enum {
    widget,
    label,
    button,
    text,
    check_box,
    radio,
    combo_box,
    slider,
    spin_box,
    progress_bar,
    scroll_bar,
    list,
    table,
    tree,
    menu,
    dialog,
    window,
};

pub const SelectionMode = enum { single, multiple, none };

pub const DockSide = enum { left, right, top, bottom };

pub const DialogButton = enum { ok, cancel, yes, no, apply };

pub const MessageKind = enum { information, warning, question };

pub const FileDialogMode = enum { open, save, directory };

pub const GraphicsKind = enum { rect, ellipse, line, pixmap, text };
