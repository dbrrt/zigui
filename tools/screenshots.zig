//! Captures native Cocoa screenshots of every visual widget and demo in zigui
//! into `docs/screenshots/<name>.png`.
//!
//! Run on macOS with `zig build screenshots`.

const std = @import("std");
const zigui = @import("zigui");
const o = @import("objc");

const Widget = zigui.Widget;
const Window = zigui.Window;
const App = zigui.App;
const send = o.send;
const Obj = o.Obj;
const Id = o.Id;

extern const NSDefaultRunLoopMode: Id;

fn nsApp() Obj {
    return send(Id, o.class("NSApplication"), "sharedApplication", .{}).?;
}

fn settle(ms: u64) void {
    const until = send(Id, o.class("NSDate"), "dateWithTimeIntervalSinceNow:", .{@as(f64, @floatFromInt(ms)) / 1000});
    while (send(Id, nsApp(), "nextEventMatchingMask:untilDate:inMode:dequeue:", .{ @as(u64, std.math.maxInt(u32)), until, NSDefaultRunLoopMode, true })) |ev| {
        send(void, nsApp(), "sendEvent:", .{ev});
    }
}

fn forceAqua() void {
    const aqua = send(Id, o.class("NSAppearance"), "appearanceNamed:", .{o.string("NSAppearanceNameAqua")});
    if (aqua != null) send(void, nsApp(), "setAppearance:", .{aqua});
}

fn label(win: *Window, caption: [:0]const u8) !Widget {
    return .{ .label = try win.label(.{ .text = caption }) };
}

const Mode = enum { card, window };

const png_type: u64 = 4; // NSBitmapImageFileTypePNG

fn writeViewPng(view: Obj, rect: o.Rect, path: []const u8) !void {
    const rep = send(Id, view, "bitmapImageRepForCachingDisplayInRect:", .{rect}) orelse return error.BitmapFailed;
    send(void, view, "cacheDisplayInRect:toBitmapImageRep:", .{ rect, rep });
    const props = send(Id, o.class("NSDictionary"), "dictionary", .{});
    const data = send(Id, rep, "representationUsingType:properties:", .{ png_type, props }) orelse return error.EncodeFailed;
    if (!send(bool, data, "writeToFile:atomically:", .{ o.string(path), true })) return error.WriteFailed;
}

fn captureWindowHandle(ns_win: Obj, mode: Mode, path: []const u8) !void {
    send(void, ns_win, "display", .{});
    settle(20);
    const content = send(Id, ns_win, "contentView", .{}).?;
    const frame_view = send(Id, content, "superview", .{}) orelse content;
    const rect = switch (mode) {
        .card => if (frame_view != content) send(o.Rect, content, "frame", .{}) else send(o.Rect, content, "bounds", .{}),
        .window => send(o.Rect, frame_view, "bounds", .{}),
    };
    try writeViewPng(frame_view, rect, path);
}

const Shot = struct {
    name: []const u8,
    width: u32 = 340,
    height: u32 = 120,
    title: [:0]const u8 = "zigui",
    mode: Mode = .card,
    covers: []const std.meta.Tag(Widget) = &.{},
    build: *const fn (*App, *Window) anyerror!Widget,
    after: ?*const fn (*App, *Window) anyerror!void = null,
};

fn shotPath(buf: []u8, dir: []const u8, name: []const u8) ![]const u8 {
    return std.fmt.bufPrint(buf, "{s}/{s}.png", .{ dir, name });
}

fn setAqua(ns_win: Obj) void {
    const aqua = send(Id, o.class("NSAppearance"), "appearanceNamed:", .{o.string("NSAppearanceNameAqua")});
    if (aqua != null) send(void, ns_win, "setAppearance:", .{aqua});
}

fn runShot(app: *App, win: *Window, dir: []const u8, s: Shot) !void {
    const pool = send(Id, send(Id, o.class("NSAutoreleasePool"), "alloc", .{}), "init", .{});
    defer send(void, pool, "drain", .{});

    win.setTitle(s.title);
    win.focus_frame = null;
    const root = try s.build(app, win);
    win.setContent(root);
    const ns_win = win.native.?;
    setAqua(ns_win);
    send(void, ns_win, "setContentSize:", .{o.Size{ .w = @floatFromInt(s.width), .h = @floatFromInt(s.height) }});
    send(void, ns_win, "makeKeyAndOrderFront:", .{null});
    settle(20);
    if (s.after) |hook| try hook(app, win);
    settle(20);

    var path_buf: [256]u8 = undefined;
    const path = try shotPath(&path_buf, dir, s.name);
    try captureWindowHandle(ns_win, s.mode, path);
    std.debug.print("  captured {s}\n", .{path});
}

// --- Special top-level window shots (Dialog, SplashScreen, Popup) ---------

fn runDialogShot(app: *App, win: *Window, dir: []const u8) !void {
    const pool = send(Id, send(Id, o.class("NSAutoreleasePool"), "alloc", .{}), "init", .{});
    defer send(void, pool, "drain", .{});

    const body = try win.box(.{
        .orientation = .vertical,
        .spacing = 12,
        .children = &.{
            try label(win, "Save changes to Untitled.zig before closing?"),
            .{ .dialog_button_box = try win.dialogButtonBox(.{ .ok = true, .cancel = true }) },
        },
    });
    const dialog = try app.createDialog("Save Document", .{ .box = body });
    dialog.open();
    defer dialog.close();
    settle(25);

    const ns_win = dialog.native.?;
    setAqua(ns_win);
    send(void, ns_win, "makeKeyAndOrderFront:", .{null});
    settle(20);

    var path_buf: [256]u8 = undefined;
    const path = try shotPath(&path_buf, dir, "dialog");
    try captureWindowHandle(ns_win, .window, path);
    std.debug.print("  captured {s}\n", .{path});
}

fn runSplashShot(dir: []const u8) !void {
    const pool = send(Id, send(Id, o.class("NSAutoreleasePool"), "alloc", .{}), "init", .{});
    defer send(void, pool, "drain", .{});

    var splash = zigui.SplashScreen{ .message = "Loading zigui workspace..." };
    splash.show();
    defer splash.finish();
    settle(25);

    const ns_win = splash.native.?;
    setAqua(ns_win);
    settle(20);

    var path_buf: [256]u8 = undefined;
    const path = try shotPath(&path_buf, dir, "splash_screen");
    try captureWindowHandle(ns_win, .window, path);
    std.debug.print("  captured {s}\n", .{path});
}

fn runPopupShot(app: *App, win: *Window, dir: []const u8) !void {
    _ = app;
    const pool = send(Id, send(Id, o.class("NSAutoreleasePool"), "alloc", .{}), "init", .{});
    defer send(void, pool, "drain", .{});

    const pop_body = try win.box(.{
        .orientation = .vertical,
        .spacing = 6,
        .children = &.{
            try label(win, "Popover details"),
            .{ .button = try win.button(.{ .label = "Got it" }) },
        },
    });
    const pop = try win.popup(.{ .child = .{ .box = pop_body } });
    win.setContent(.{ .box = try win.box(.{
        .orientation = .vertical,
        .spacing = 8,
        .children = &.{
            .{ .button = try win.button(.{ .label = "Show Info" }) },
            .{ .popup = pop },
        },
    }) });
    const ns_win = win.native.?;
    send(void, ns_win, "setContentSize:", .{o.Size{ .w = 280, .h = 120 }});
    settle(25);
    pop.open();
    defer pop.close();
    settle(35);

    const windows = send(Id, nsApp(), "windows", .{}).?;
    const count = send(u64, windows, "count", .{});
    var target: Obj = ns_win;
    var i: u64 = 0;
    while (i < count) : (i += 1) {
        const w = send(Id, windows, "objectAtIndex:", .{i}).?;
        if (w != ns_win and send(bool, w, "isVisible", .{})) {
            target = w;
            break;
        }
    }
    setAqua(target);
    settle(20);

    var path_buf: [256]u8 = undefined;
    const path = try shotPath(&path_buf, dir, "popup");
    try captureWindowHandle(target, .card, path);
    std.debug.print("  captured {s}\n", .{path});
}

// --- Builders for every component & demo ----------------------------------

fn buildHello(_: *App, win: *Window) !Widget {
    return .{ .box = try win.box(.{
        .orientation = .vertical,
        .spacing = 12,
        .children = &.{
            try label(win, "Hello from zigui"),
            .{ .button = try win.button(.{ .label = "Click me" }) },
            .{ .text_input = try win.textInput(.{ .placeholder = "Type here..." }) },
        },
    }) };
}

fn buildCounter(_: *App, win: *Window) !Widget {
    return .{ .box = try win.box(.{
        .orientation = .vertical,
        .spacing = 10,
        .children = &.{
            try label(win, "Counter"),
            try label(win, "3"),
            .{ .box = try win.box(.{
                .orientation = .horizontal,
                .spacing = 8,
                .children = &.{
                    .{ .button = try win.button(.{ .label = "-" }) },
                    .{ .button = try win.button(.{ .label = "+" }) },
                    .{ .button = try win.button(.{ .label = "Reset" }) },
                },
            }) },
            try label(win, "last action: increment"),
        },
    }) };
}

fn buildFormDemo(_: *App, win: *Window) !Widget {
    const fields = try win.form(.{ .rows = &.{
        .{ .label = "Name", .field = .{ .text_input = try win.textInput(.{ .value = "Jordan Hale", .placeholder = "Full name" }) } },
        .{ .label = "Email", .field = .{ .text_input = try win.textInput(.{ .value = "jordan@example.com", .placeholder = "you@example.com" }) } },
        .{ .label = "Password", .field = .{ .text_input = try win.textInput(.{ .value = "hunter2!", .password = true }) } },
        .{ .label = "Country", .field = .{ .dropdown = try win.dropdown(.{ .items = &.{ "Switzerland", "France", "Germany", "Italy" }, .selected = 0 }) } },
        .{ .label = "Experience", .field = .{ .slider = try win.slider(.{ .min = 0, .max = 20, .step = 1, .value = 7 }) } },
        .{ .label = "Notes", .field = .{ .text_area = try win.textArea(.{ .value = "Building native Zig apps." }) } },
        .{ .label = "Plan", .field = .{ .radio_group = try win.radioGroup(.{ .items = &.{ "Free", "Pro" }, .selected = 1 }) } },
        .{ .label = "Start", .field = .{ .date_picker = try win.datePicker(.{ .year = 2026, .month = 9, .day = 20 }) } },
    } });
    const actions = try win.box(.{
        .orientation = .horizontal,
        .spacing = 8,
        .children = &.{
            .{ .button = try win.button(.{ .label = "Submit", .default = true }) },
            .{ .button = try win.button(.{ .label = "Reset" }) },
        },
    });
    return .{ .box = try win.box(.{
        .orientation = .vertical,
        .spacing = 12,
        .children = &.{
            try label(win, "Create account"),
            .{ .form = fields },
            .{ .checkbox = try win.checkbox(.{ .label = "Send me the newsletter", .checked = true }) },
            .{ .box = actions },
            try label(win, "submitted as jordan@example.com"),
        },
    }) };
}

fn buildGallery(_: *App, win: *Window) !Widget {
    const bar = try win.tabBar(.{ .tabs = &.{ "Fields", "Buttons", "Values", "Dates", "Layout", "Data", "Text", "Graphics", "Shell" } });
    const fields_tab = try win.form(.{ .rows = &.{
        .{ .label = "Text", .field = .{ .text_input = try win.textInput(.{ .placeholder = "TextInput" }) } },
        .{ .label = "Password", .field = .{ .text_input = try win.textInput(.{ .value = "secret", .echo = .password }) } },
        .{ .label = "Search", .field = .{ .search_field = try win.searchField(.{ .placeholder = "Search widgets..." }) } },
        .{ .label = "Text area", .field = .{ .text_area = try win.textArea(.{ .value = "Several\nlines" }) } },
        .{ .label = "Dropdown", .field = .{ .dropdown = try win.dropdown(.{ .items = &.{ "One", "Two", "Three" } }) } },
        .{ .label = "Font", .field = .{ .font_combo = try win.fontComboBox(.{ .families = &.{ "Sans", "Serif", "Monospace" } }) } },
        .{ .label = "Shortcut", .field = .{ .key_sequence = try win.keySequenceEdit(.{ .sequence = "Ctrl+K" }) } },
        .{ .label = "Radio", .field = .{ .radio_group = try win.radioGroup(.{ .items = &.{ "First", "Second" }, .selected = 0 }) } },
        .{ .label = "", .field = .{ .checkbox = try win.checkbox(.{ .label = "Checkbox", .checked = true }) } },
        .{ .label = "", .field = .{ .toggle_switch = try win.toggleSwitch(.{ .label = "Switch", .checked = true }) } },
    } });
    const stack = try win.stack(.{ .children = &.{
        .{ .scroll_area = try win.scrollArea(.{ .child = .{ .form = fields_tab } }) },
    } });
    return .{ .tab_widget = try win.tabWidget(bar, stack) };
}

// --- Text & Input ---

fn buildLabel(_: *App, win: *Window) !Widget {
    return .{ .box = try win.box(.{
        .orientation = .vertical,
        .spacing = 6,
        .children = &.{
            .{ .label = try win.label(.{ .text = "Plain label text" }) },
            .{ .label = try win.label(.{ .text = "Centered alignment", .h_align = .center }) },
            .{ .label = try win.label(.{ .text = "Long text wraps cleanly across lines when wrap is enabled.", .wrap = true }) },
        },
    }) };
}

fn buildTextInput(_: *App, win: *Window) !Widget {
    return .{ .box = try win.box(.{
        .orientation = .vertical,
        .spacing = 8,
        .children = &.{
            .{ .text_input = try win.textInput(.{ .value = "Jordan Hale" }) },
            .{ .text_input = try win.textInput(.{ .placeholder = "Enter email address..." }) },
        },
    }) };
}

fn buildPassword(_: *App, win: *Window) !Widget {
    return .{ .text_input = try win.textInput(.{ .value = "hunter2!", .password = true }) };
}

fn buildSearchField(_: *App, win: *Window) !Widget {
    return .{ .search_field = try win.searchField(.{ .value = "zigui", .placeholder = "Search..." }) };
}

fn buildTextArea(_: *App, win: *Window) !Widget {
    return .{ .text_area = try win.textArea(.{ .value = "First line of notes.\nSecond line with details.\nThird line." }) };
}

fn buildTextEdit(_: *App, win: *Window) !Widget {
    const edit = try win.textEdit(.{ .value = "Bold and italic rich text editor." });
    edit.setBold(0, 4);
    edit.setItalic(9, 15);
    return .{ .text_edit = edit };
}

fn buildTextBrowser(_: *App, win: *Window) !Widget {
    return .{ .text_browser = try win.textBrowser(.{
        .html = "<h2>Release notes</h2><p>Supports <b>bold</b>, <i>italic</i>, and <a href=\"https://ziglang.org\">links</a>.</p><ul><li>GTK4, Win32, and Cocoa</li><li>Headless tests</li></ul>",
    }) };
}

fn buildKeySequenceEdit(_: *App, win: *Window) !Widget {
    return .{ .key_sequence = try win.keySequenceEdit(.{ .sequence = "Ctrl+Shift+P" }) };
}

fn buildDropdown(_: *App, win: *Window) !Widget {
    return .{ .box = try win.box(.{
        .orientation = .vertical,
        .spacing = 8,
        .children = &.{
            .{ .dropdown = try win.dropdown(.{ .items = &.{ "Switzerland", "France", "Germany", "Italy" }, .selected = 0 }) },
            .{ .dropdown = try win.dropdown(.{ .items = &.{ "Red", "Green", "Blue" }, .editable = true }) },
        },
    }) };
}

fn buildFontComboBox(_: *App, win: *Window) !Widget {
    return .{ .font_combo = try win.fontComboBox(.{ .families = &.{ "SF Pro", "Helvetica Neue", "Menlo", "Georgia" }, .selected = 0 }) };
}

fn buildCheckbox(_: *App, win: *Window) !Widget {
    return .{ .box = try win.box(.{
        .orientation = .vertical,
        .spacing = 6,
        .children = &.{
            .{ .checkbox = try win.checkbox(.{ .label = "Enable notifications", .checked = true }) },
            .{ .checkbox = try win.checkbox(.{ .label = "Remember session", .checked = false }) },
        },
    }) };
}

fn buildRadioGroup(_: *App, win: *Window) !Widget {
    return .{ .radio_group = try win.radioGroup(.{ .items = &.{ "Starter", "Pro", "Enterprise" }, .selected = 1 }) };
}

fn buildSwitch(_: *App, win: *Window) !Widget {
    return .{ .box = try win.box(.{
        .orientation = .vertical,
        .spacing = 8,
        .children = &.{
            .{ .toggle_switch = try win.toggleSwitch(.{ .label = "Automatic updates", .checked = true }) },
            .{ .toggle_switch = try win.toggleSwitch(.{ .label = "Telemetry", .checked = false }) },
        },
    }) };
}

// --- Buttons ---

fn buildButton(_: *App, win: *Window) !Widget {
    return .{ .box = try win.box(.{
        .orientation = .horizontal,
        .spacing = 10,
        .children = &.{
            .{ .button = try win.button(.{ .label = "Cancel" }) },
            .{ .button = try win.button(.{ .label = "Save", .default = true }) },
        },
    }) };
}

fn buildToolButton(_: *App, win: *Window) !Widget {
    return .{ .box = try win.box(.{
        .orientation = .horizontal,
        .spacing = 8,
        .children = &.{
            .{ .tool_button = try win.toolButton(.{ .label = "Bold" }) },
            .{ .tool_button = try win.toolButton(.{ .label = "Italic" }) },
            .{ .tool_button = try win.toolButton(.{ .label = "Share" }) },
        },
    }) };
}

fn buildCommandLink(_: *App, win: *Window) !Widget {
    return .{ .command_link = try win.commandLink(.{
        .title = "Import existing project",
        .description = "Scan a folder and build a Zig workspace automatically",
    }) };
}

fn buildRoundButton(_: *App, win: *Window) !Widget {
    return .{ .box = try win.box(.{
        .orientation = .horizontal,
        .spacing = 10,
        .children = &.{
            .{ .round_button = try win.roundButton(.{ .label = "+" }) },
            .{ .round_button = try win.roundButton(.{ .label = "-" }) },
            .{ .round_button = try win.roundButton(.{ .label = "?" }) },
        },
    }) };
}

fn buildDelayButton(_: *App, win: *Window) !Widget {
    return .{ .delay_button = try win.delayButton(.{ .label = "Hold to Delete" }) };
}

fn buildTabButton(_: *App, win: *Window) !Widget {
    const bar = try win.tabBar(.{ .tabs = &.{ "General", "Security", "Billing" }, .current = 1 });
    return .{ .box = try win.box(.{
        .orientation = .vertical,
        .spacing = 10,
        .children = &.{
            .{ .tab_bar = bar },
            .{ .tab_button = try win.tabButton(.{ .label = "Jump to General", .bar = bar, .index = 0 }) },
        },
    }) };
}

fn buildDialogButtonBox(_: *App, win: *Window) !Widget {
    return .{ .dialog_button_box = try win.dialogButtonBox(.{ .ok = true, .cancel = true, .apply = true }) };
}

// --- Values & Indicators ---

fn buildSlider(_: *App, win: *Window) !Widget {
    return .{ .slider = try win.slider(.{ .min = 0, .max = 100, .value = 62 }) };
}

fn buildRangeSlider(_: *App, win: *Window) !Widget {
    return .{ .range_slider = try win.rangeSlider(.{ .min = 0, .max = 100, .first = 25, .second = 75 }) };
}

fn buildSpinBox(_: *App, win: *Window) !Widget {
    return .{ .spin_box = try win.spinBox(.{ .min = 0, .max = 100, .value = 42 }) };
}

fn buildDoubleSpinBox(_: *App, win: *Window) !Widget {
    return .{ .double_spin_box = try win.doubleSpinBox(.{ .min = 0, .max = 10, .step = 0.25, .decimals = 2, .value = 3.75 }) };
}

fn buildDial(_: *App, win: *Window) !Widget {
    return .{ .dial = try win.dial(.{ .min = 0, .max = 100, .value = 65 }) };
}

fn buildProgressBar(_: *App, win: *Window) !Widget {
    return .{ .box = try win.box(.{
        .orientation = .vertical,
        .spacing = 10,
        .children = &.{
            .{ .progress_bar = try win.progressBar(.{ .min = 0, .max = 100, .value = 68 }) },
            .{ .progress_bar = try win.progressBar(.{ .indeterminate = true }) },
        },
    }) };
}

fn buildBusyIndicator(_: *App, win: *Window) !Widget {
    return .{ .box = try win.box(.{
        .orientation = .horizontal,
        .spacing = 10,
        .children = &.{
            .{ .busy_indicator = try win.busyIndicator(.{ .running = true }) },
            try label(win, "Syncing packages..."),
        },
    }) };
}

fn buildScrollBar(_: *App, win: *Window) !Widget {
    return .{ .scroll_bar = try win.scrollBar(.{ .orientation = .horizontal, .min = 0, .max = 100, .page = 25, .value = 40 }) };
}

fn buildScrollIndicator(_: *App, win: *Window) !Widget {
    return .{ .scroll_indicator = try win.scrollIndicator(.{ .orientation = .horizontal, .position = 0.35, .size = 0.3 }) };
}

fn buildLcdNumber(_: *App, win: *Window) !Widget {
    const lcd = try win.lcdNumber(.{ .digits = 6 });
    lcd.setValue(42.75);
    return .{ .lcd_number = lcd };
}

fn buildPageIndicator(_: *App, win: *Window) !Widget {
    return .{ .page_indicator = try win.pageIndicator(.{ .count = 5, .current = 2 }) };
}

fn buildTumbler(_: *App, win: *Window) !Widget {
    return .{ .tumbler = try win.tumbler(.{ .items = &.{ "08:00", "09:00", "10:00", "11:00", "12:00" }, .current = 2 }) };
}

// --- Dates & Calendars ---

fn buildDatePicker(_: *App, win: *Window) !Widget {
    return .{ .date_picker = try win.datePicker(.{ .year = 2026, .month = 9, .day = 20 }) };
}

fn buildTimePicker(_: *App, win: *Window) !Widget {
    return .{ .time_picker = try win.timePicker(.{ .hour = 14, .minute = 30, .second = 0 }) };
}

fn buildDateTimePicker(_: *App, win: *Window) !Widget {
    return .{ .date_time_picker = try win.dateTimePicker(.{ .year = 2026, .month = 9, .day = 20, .hour = 14, .minute = 30 }) };
}

fn buildCalendarWidget(_: *App, win: *Window) !Widget {
    return .{ .calendar = try win.calendar(.{ .year = 2026, .month = 9, .day = 20 }) };
}

fn buildMonthGrid(_: *App, win: *Window) !Widget {
    return .{ .month_grid = try win.monthGrid(.{ .year = 2026, .month = 9 }) };
}

fn buildDayOfWeekRow(_: *App, win: *Window) !Widget {
    return .{ .day_of_week_row = try win.dayOfWeekRow(.{}) };
}

fn buildWeekNumberColumn(_: *App, win: *Window) !Widget {
    return .{ .grid = try win.grid(.{ .cells = &.{
        .{ .row = 0, .column = 1, .child = .{ .day_of_week_row = try win.dayOfWeekRow(.{}) } },
        .{ .row = 1, .column = 0, .child = .{ .week_number_column = try win.weekNumberColumn(.{ .year = 2026, .month = 9 }) } },
        .{ .row = 1, .column = 1, .child = .{ .month_grid = try win.monthGrid(.{ .year = 2026, .month = 9 }) } },
    } }) };
}

// --- Layouts & Containers ---

fn buildBox(_: *App, win: *Window) !Widget {
    return .{ .box = try win.box(.{
        .orientation = .horizontal,
        .spacing = 10,
        .children = &.{
            .{ .button = try win.button(.{ .label = "One" }) },
            .{ .button = try win.button(.{ .label = "Two" }) },
            .{ .button = try win.button(.{ .label = "Three" }) },
        },
    }) };
}

fn buildFormLayout(_: *App, win: *Window) !Widget {
    return .{ .form = try win.form(.{ .rows = &.{
        .{ .label = "Name", .field = .{ .text_input = try win.textInput(.{ .value = "Ada Lovelace" }) } },
        .{ .label = "Role", .field = .{ .dropdown = try win.dropdown(.{ .items = &.{ "Engineer", "Designer", "Maintainer" } }) } },
        .{ .label = "", .span = true, .field = .{ .checkbox = try win.checkbox(.{ .label = "Full-width spanning row", .checked = true }) } },
    } }) };
}

fn buildGrid(_: *App, win: *Window) !Widget {
    return .{ .grid = try win.grid(.{
        .row_spacing = 8,
        .column_spacing = 8,
        .cells = &.{
            .{ .row = 0, .column = 0, .child = .{ .button = try win.button(.{ .label = "(0, 0)" }) } },
            .{ .row = 0, .column = 1, .child = .{ .button = try win.button(.{ .label = "(0, 1)" }) } },
            .{ .row = 1, .column = 0, .column_span = 2, .child = .{ .button = try win.button(.{ .label = "Spans 2 columns" }) } },
        },
    }) };
}

fn buildSpacer(_: *App, win: *Window) !Widget {
    return .{ .box = try win.box(.{
        .orientation = .horizontal,
        .children = &.{
            .{ .button = try win.button(.{ .label = "Left" }) },
            .{ .spacer = try win.spacer(.{}) },
            .{ .button = try win.button(.{ .label = "Right" }) },
        },
    }) };
}

fn buildFrame(_: *App, win: *Window) !Widget {
    return .{ .frame = try win.frame(.{ .child = try label(win, "Content inside a bordered Frame") }) };
}

fn buildGroupBox(_: *App, win: *Window) !Widget {
    return .{ .group_box = try win.groupBox(.{
        .title = "Network Proxy",
        .checkable = true,
        .checked = true,
        .child = .{ .box = try win.box(.{
            .orientation = .vertical,
            .spacing = 6,
            .children = &.{
                .{ .text_input = try win.textInput(.{ .value = "proxy.internal:8080" }) },
                .{ .checkbox = try win.checkbox(.{ .label = "Bypass local addresses", .checked = true }) },
            },
        }) },
    }) };
}

fn buildPane(_: *App, win: *Window) !Widget {
    return .{ .pane = try win.pane(.{
        .padding = 14,
        .child = try label(win, "Padded surface inside a Pane"),
    }) };
}

fn buildStack(_: *App, win: *Window) !Widget {
    const stack = try win.stack(.{
        .current = 1,
        .children = &.{
            try label(win, "Page 0"),
            .{ .frame = try win.frame(.{ .child = try label(win, "Active Stack Page (index 1)") }) },
        },
    });
    return .{ .stack = stack };
}

fn buildTabBar(_: *App, win: *Window) !Widget {
    return .{ .tab_bar = try win.tabBar(.{ .tabs = &.{ "Overview", "Components", "Settings" }, .current = 1 }) };
}

fn buildTabWidget(_: *App, win: *Window) !Widget {
    const bar = try win.tabBar(.{ .tabs = &.{ "General", "Appearance", "Shortcuts" }, .current = 0 });
    const stack = try win.stack(.{ .children = &.{
        .{ .form = try win.form(.{ .rows = &.{
            .{ .label = "Theme", .field = .{ .dropdown = try win.dropdown(.{ .items = &.{ "System", "Light", "Dark" } }) } },
            .{ .label = "", .field = .{ .checkbox = try win.checkbox(.{ .label = "Launch on startup", .checked = true }) } },
        } }) },
        try label(win, "Appearance settings"),
        try label(win, "Keyboard shortcuts"),
    } });
    return .{ .tab_widget = try win.tabWidget(bar, stack) };
}

fn buildToolBox(_: *App, win: *Window) !Widget {
    return .{ .tool_box = try win.toolBox(.{
        .titles = &.{ "Typography", "Colors", "Spacing" },
        .pages = &.{
            try label(win, "System UI 13pt, line height 1.4"),
            try label(win, "Accent #0B7F64"),
            try label(win, "8px grid"),
        },
    }) };
}

fn buildSplitter(_: *App, win: *Window) !Widget {
    return .{ .splitter = try win.splitter(.{
        .position = 0.35,
        .first = .{ .frame = try win.frame(.{ .child = try label(win, "Sidebar (35%)") }) },
        .second = .{ .frame = try win.frame(.{ .child = try label(win, "Editor Pane (65%)") }) },
    }) };
}

fn buildScrollArea(_: *App, win: *Window) !Widget {
    return .{ .scroll_area = try win.scrollArea(.{
        .child = .{ .box = try win.box(.{
            .orientation = .vertical,
            .spacing = 6,
            .children = &.{
                try label(win, "Line 1 — scrollable content"),
                try label(win, "Line 2 — scrollable content"),
                try label(win, "Line 3 — scrollable content"),
                try label(win, "Line 4 — scrollable content"),
                try label(win, "Line 5 — scrollable content"),
                try label(win, "Line 6 — scrollable content"),
            },
        }) },
    }) };
}

fn buildSizeGrip(_: *App, win: *Window) !Widget {
    return .{ .box = try win.box(.{
        .orientation = .horizontal,
        .children = &.{
            try label(win, "Resize corner:"),
            .{ .spacer = try win.spacer(.{}) },
            .{ .size_grip = try win.sizeGrip(.{}) },
        },
    }) };
}

fn buildDrawer(_: *App, win: *Window) !Widget {
    const d = try win.drawer(.{
        .child = .{ .box = try win.box(.{
            .orientation = .vertical,
            .spacing = 6,
            .children = &.{
                try label(win, "Navigation Drawer"),
                .{ .button = try win.button(.{ .label = "Dashboard" }) },
                .{ .button = try win.button(.{ .label = "Settings" }) },
            },
        }) },
    });
    d.open();
    return .{ .drawer = d };
}

fn buildPage(_: *App, win: *Window) !Widget {
    return .{ .page = try win.page(.{
        .title = "Account Settings",
        .content = try label(win, "Manage your profile, notifications, and keys."),
        .footer = .{ .button = try win.button(.{ .label = "Save changes", .default = true }) },
    }) };
}

fn buildStackView(_: *App, win: *Window) !Widget {
    const sv = try win.stackView(try label(win, "Home"));
    try sv.push(try label(win, "Detail View (depth 2)"));
    return .{ .stack_view = sv };
}

fn buildSwipeView(_: *App, win: *Window) !Widget {
    const sv = try win.swipeView(&.{
        try label(win, "Slide 1: Welcome"),
        try label(win, "Slide 2: Native Controls"),
        try label(win, "Slide 3: Headless Tests"),
    });
    sv.setCurrent(1);
    return .{ .swipe_view = sv };
}

fn buildWizard(_: *App, win: *Window) !Widget {
    return .{ .wizard = try win.wizard(&.{
        try label(win, "Step 1 of 3 — Choose installation folder"),
        try label(win, "Step 2 of 3 — Select components"),
        try label(win, "Step 3 of 3 — Complete"),
    }) };
}

// --- Data Views ---

fn buildList(_: *App, win: *Window) !Widget {
    const items = try win.stringListModel(&.{ "Ant", "Bear", "Cat", "Dolphin" });
    const checks = try win.list(.{ .model = items, .check_rows = true });
    checks.toggleRow(0);
    checks.toggleRow(2);
    return .{ .box = try win.box(.{
        .orientation = .horizontal,
        .spacing = 12,
        .children = &.{
            .{ .list = try win.list(.{ .model = items, .selected = 1 }) },
            .{ .list = checks },
        },
    }) };
}

fn buildTable(_: *App, win: *Window) !Widget {
    const tbl = try win.table(4, 3);
    tbl.column_headers = &.{ "Backend", "Platform", "Status" };
    const data = [_][3][:0]const u8{
        .{ "gtk4", "Linux", "Native" },
        .{ "cocoa", "macOS", "Native" },
        .{ "win32", "Windows", "Native" },
        .{ "headless", "Any", "Test" },
    };
    for (data, 0..) |row, r| {
        for (row, 0..) |val, c| tbl.setCell(r, c, val);
    }
    return .{ .table = tbl };
}

fn buildTree(_: *App, win: *Window) !Widget {
    const nodes: []const zigui.Tree.Node = &.{
        .{ .text = "src", .children = &.{
            .{ .text = "zigui.zig", .checkable = true, .checked = true },
            .{ .text = "widget.zig", .checkable = true },
            .{ .text = "window.zig" },
        } },
        .{ .text = "examples", .children = &.{
            .{ .text = "gallery.zig" },
            .{ .text = "form.zig" },
        } },
    };
    return .{ .tree = try win.tree(nodes) };
}

fn buildColumnView(_: *App, win: *Window) !Widget {
    const nodes: []const zigui.Tree.Node = &.{
        .{ .text = "Mammals", .children = &.{ .{ .text = "Bear" }, .{ .text = "Cat" }, .{ .text = "Fox" } } },
        .{ .text = "Birds", .children = &.{ .{ .text = "Hawk" }, .{ .text = "Owl" } } },
    };
    const tree = try win.tree(nodes);
    tree.select(&.{0});
    return .{ .column_view = try win.columnView(tree) };
}

fn buildUndoView(app: *App, win: *Window) !Widget {
    const undo = try app.undoStack();
    try undo.push("Create window");
    try undo.push("Add button");
    try undo.push("Rename label");
    return .{ .undo_view = try win.undoView(undo) };
}

// --- Window Chrome ---

fn buildMainWindow(app: *App, win: *Window) !Widget {
    const wrap = try app.action(.{ .text = "Wrap Lines", .checkable = true, .checked = true, .shortcut = "Ctrl+W" });
    const items = try app.arena().dupe(zigui.MenuItem, &.{
        .{ .text = "Open" },
        .{ .separator = true },
        .{ .action = wrap },
    });
    const mw = try win.mainWindow(.{
        .menu = try win.menuBar(&.{
            try win.menu(.{ .title = "File", .items = items }),
            try win.menu(.{ .title = "Edit", .items = &.{} }),
            try win.menu(.{ .title = "View", .items = &.{} }),
        }),
        .toolbar = try win.toolBar(&.{
            .{ .tool_button = try win.toolButton(.{ .label = "New" }) },
            .{ .tool_button = try win.toolButton(.{ .label = "Open" }) },
            .{ .tool_button = try win.toolButton(.{ .label = "Save" }) },
        }),
        .central = .{ .text_area = try win.textArea(.{ .value = "const zigui = @import(\"zigui\");\n// Main workspace content" }) },
        .status = try win.statusBar("Ln 1, Col 1  —  Ready"),
    });
    const files = try win.dockWidget(.{ .title = "Files", .child = try label(win, "src/\nexamples/\ndocs/") });
    const outline = try win.dockWidget(.{ .title = "Outline", .child = try label(win, "main()") });
    try mw.addDock(files);
    try mw.addDock(outline);
    mw.tabify(files, outline);
    return .{ .main_window = mw };
}

fn buildMenuBar(app: *App, win: *Window) !Widget {
    const file_items = try app.arena().dupe(zigui.MenuItem, &.{ .{ .text = "New" }, .{ .text = "Open" }, .{ .separator = true }, .{ .text = "Quit" } });
    return .{ .menu_bar = try win.menuBar(&.{
        try win.menu(.{ .title = "File", .items = file_items }),
        try win.menu(.{ .title = "Edit", .items = &.{} }),
        try win.menu(.{ .title = "View", .items = &.{} }),
        try win.menu(.{ .title = "Help", .items = &.{} }),
    }) };
}

fn buildMenu(app: *App, win: *Window) !Widget {
    const items = try app.arena().dupe(zigui.MenuItem, &.{
        .{ .text = "New File" },
        .{ .text = "Open..." },
        .{ .separator = true },
        .{ .text = "Export" },
    });
    return .{ .menu = try win.menu(.{ .title = "Actions ▾", .items = items }) };
}

fn buildToolBar(_: *App, win: *Window) !Widget {
    return .{ .tool_bar = try win.toolBar(&.{
        .{ .tool_button = try win.toolButton(.{ .label = "New" }) },
        .{ .tool_button = try win.toolButton(.{ .label = "Open" }) },
        .{ .tool_button = try win.toolButton(.{ .label = "Save" }) },
        .{ .tool_button = try win.toolButton(.{ .label = "Build" }) },
    }) };
}

fn buildStatusBar(_: *App, win: *Window) !Widget {
    return .{ .status_bar = try win.statusBar("Ready — 0 warnings, 0 errors") };
}

fn buildDockWidget(_: *App, win: *Window) !Widget {
    return .{ .dock = try win.dockWidget(.{
        .title = "Inspector",
        .child = .{ .form = try win.form(.{ .rows = &.{
            .{ .label = "Width", .field = .{ .spin_box = try win.spinBox(.{ .min = 0, .max = 2000, .value = 640 }) } },
            .{ .label = "Height", .field = .{ .spin_box = try win.spinBox(.{ .min = 0, .max = 2000, .value = 480 }) } },
        } }) },
    }) };
}

// --- Graphics & Special ---

fn buildGraphicsView(app: *App, win: *Window) !Widget {
    const scene = try app.graphicsScene();
    try scene.add(.{ .kind = .rect, .x = 16, .y = 16, .w = 90, .h = 56 });
    try scene.add(.{ .kind = .ellipse, .x = 132, .y = 16, .w = 88, .h = 56 });
    try scene.add(.{ .kind = .line, .x = 16, .y = 92, .x2 = 220, .y2 = 122 });
    try scene.add(.{ .kind = .text, .x = 28, .y = 36, .text = "Rect" });
    try scene.add(.{ .kind = .text, .x = 152, .y = 36, .text = "Ellipse" });
    return .{ .graphics_view = try win.graphicsView(scene) };
}

fn buildMdiArea(_: *App, win: *Window) !Widget {
    const mdi = try win.mdiArea();
    try mdi.addSubWindow("Document 1", try label(win, "First sub-window"));
    try mdi.addSubWindow("Document 2", try label(win, "Second sub-window"));
    mdi.cascade();
    return .{ .mdi_area = mdi };
}

fn buildRubberBand(_: *App, win: *Window) !Widget {
    const band = try win.rubberBand(.{});
    band.setGeometry(.{ .origin = .{ .x = 18, .y = 12 }, .size = .{ .width = 180, .height = 64 } });
    band.show();
    return .{ .rubber_band = band };
}

var focus_target: ?*zigui.Button = null;

fn buildFocusFrame(_: *App, win: *Window) !Widget {
    const btn = try win.button(.{ .label = "Focused Control" });
    focus_target = btn;
    return .{ .box = try win.box(.{
        .orientation = .vertical,
        .spacing = 10,
        .children = &.{
            .{ .button = btn },
            .{ .focus_frame = try win.focusFrame() },
        },
    }) };
}

fn afterFocusFrame(_: *App, _: *Window) !void {
    if (focus_target) |btn| btn.setFocus();
}

fn buildGpuView(_: *App, win: *Window) !Widget {
    return .{ .gpu_view = try win.gpuView(.{ .width = 240, .height = 120 }) };
}

const shots = [_]Shot{
    // Examples / full window demos
    .{ .name = "hello", .width = 360, .height = 150, .title = "zigui hello", .mode = .window, .build = buildHello },
    .{ .name = "counter", .width = 280, .height = 165, .title = "zigui counter", .mode = .window, .build = buildCounter },
    .{ .name = "form", .width = 430, .height = 460, .title = "zigui form", .mode = .window, .build = buildFormDemo },
    .{ .name = "gallery", .width = 680, .height = 490, .title = "zigui gallery", .mode = .window, .build = buildGallery },

    // Text & Input
    .{ .name = "label", .width = 300, .height = 110, .covers = &.{.label}, .build = buildLabel },
    .{ .name = "text_input", .width = 280, .height = 90, .covers = &.{.text_input}, .build = buildTextInput },
    .{ .name = "password", .width = 260, .height = 56, .build = buildPassword },
    .{ .name = "search_field", .width = 280, .height = 56, .covers = &.{.search_field}, .build = buildSearchField },
    .{ .name = "text_area", .width = 300, .height = 110, .covers = &.{.text_area}, .build = buildTextArea },
    .{ .name = "text_edit", .width = 320, .height = 120, .covers = &.{.text_edit}, .build = buildTextEdit },
    .{ .name = "text_browser", .width = 340, .height = 160, .covers = &.{.text_browser}, .build = buildTextBrowser },
    .{ .name = "key_sequence_edit", .width = 260, .height = 56, .covers = &.{.key_sequence}, .build = buildKeySequenceEdit },
    .{ .name = "dropdown", .width = 280, .height = 92, .covers = &.{.dropdown}, .build = buildDropdown },
    .{ .name = "font_combo_box", .width = 280, .height = 56, .covers = &.{.font_combo}, .build = buildFontComboBox },
    .{ .name = "checkbox", .width = 260, .height = 76, .covers = &.{.checkbox}, .build = buildCheckbox },
    .{ .name = "radio_group", .width = 220, .height = 100, .covers = &.{.radio_group}, .build = buildRadioGroup },
    .{ .name = "switch", .width = 260, .height = 84, .covers = &.{.toggle_switch}, .build = buildSwitch },

    // Buttons
    .{ .name = "button", .width = 240, .height = 60, .covers = &.{.button}, .build = buildButton },
    .{ .name = "tool_button", .width = 260, .height = 60, .covers = &.{.tool_button}, .build = buildToolButton },
    .{ .name = "command_link_button", .width = 360, .height = 80, .covers = &.{.command_link}, .build = buildCommandLink },
    .{ .name = "round_button", .width = 200, .height = 66, .covers = &.{.round_button}, .build = buildRoundButton },
    .{ .name = "delay_button", .width = 220, .height = 64, .covers = &.{.delay_button}, .build = buildDelayButton },
    .{ .name = "tab_button", .width = 300, .height = 92, .covers = &.{.tab_button}, .build = buildTabButton },
    .{ .name = "dialog_button_box", .width = 320, .height = 60, .covers = &.{.dialog_button_box}, .build = buildDialogButtonBox },

    // Values & Indicators
    .{ .name = "slider", .width = 280, .height = 54, .covers = &.{.slider}, .build = buildSlider },
    .{ .name = "range_slider", .width = 280, .height = 56, .covers = &.{.range_slider}, .build = buildRangeSlider },
    .{ .name = "spin_box", .width = 180, .height = 56, .covers = &.{.spin_box}, .build = buildSpinBox },
    .{ .name = "double_spin_box", .width = 180, .height = 56, .covers = &.{.double_spin_box}, .build = buildDoubleSpinBox },
    .{ .name = "dial", .width = 120, .height = 110, .covers = &.{.dial}, .build = buildDial },
    .{ .name = "progress_bar", .width = 300, .height = 76, .covers = &.{.progress_bar}, .build = buildProgressBar },
    .{ .name = "busy_indicator", .width = 240, .height = 60, .covers = &.{.busy_indicator}, .build = buildBusyIndicator },
    .{ .name = "scroll_bar", .width = 280, .height = 50, .covers = &.{.scroll_bar}, .build = buildScrollBar },
    .{ .name = "scroll_indicator", .width = 280, .height = 46, .covers = &.{.scroll_indicator}, .build = buildScrollIndicator },
    .{ .name = "lcd_number", .width = 220, .height = 72, .covers = &.{.lcd_number}, .build = buildLcdNumber },
    .{ .name = "page_indicator", .width = 200, .height = 52, .covers = &.{.page_indicator}, .build = buildPageIndicator },
    .{ .name = "tumbler", .width = 160, .height = 110, .covers = &.{.tumbler}, .build = buildTumbler },

    // Dates & Calendars
    .{ .name = "date_picker", .width = 220, .height = 56, .covers = &.{.date_picker}, .build = buildDatePicker },
    .{ .name = "time_picker", .width = 220, .height = 56, .covers = &.{.time_picker}, .build = buildTimePicker },
    .{ .name = "date_time_picker", .width = 280, .height = 56, .covers = &.{.date_time_picker}, .build = buildDateTimePicker },
    .{ .name = "calendar_widget", .width = 290, .height = 220, .covers = &.{.calendar}, .build = buildCalendarWidget },
    .{ .name = "month_grid", .width = 260, .height = 175, .covers = &.{.month_grid}, .build = buildMonthGrid },
    .{ .name = "day_of_week_row", .width = 260, .height = 52, .covers = &.{.day_of_week_row}, .build = buildDayOfWeekRow },
    .{ .name = "week_number_column", .width = 290, .height = 200, .covers = &.{.week_number_column}, .build = buildWeekNumberColumn },

    // Layouts & Containers
    .{ .name = "box", .width = 260, .height = 60, .covers = &.{.box}, .build = buildBox },
    .{ .name = "form_layout", .width = 340, .height = 128, .covers = &.{.form}, .build = buildFormLayout },
    .{ .name = "grid", .width = 280, .height = 96, .covers = &.{.grid}, .build = buildGrid },
    .{ .name = "spacer", .width = 320, .height = 60, .covers = &.{.spacer}, .build = buildSpacer },
    .{ .name = "frame", .width = 300, .height = 68, .covers = &.{.frame}, .build = buildFrame },
    .{ .name = "group_box", .width = 320, .height = 115, .covers = &.{.group_box}, .build = buildGroupBox },
    .{ .name = "pane", .width = 300, .height = 72, .covers = &.{.pane}, .build = buildPane },
    .{ .name = "stack", .width = 300, .height = 76, .covers = &.{.stack}, .build = buildStack },
    .{ .name = "tab_bar", .width = 320, .height = 58, .covers = &.{.tab_bar}, .build = buildTabBar },
    .{ .name = "tab_widget", .width = 360, .height = 148, .covers = &.{.tab_widget}, .build = buildTabWidget },
    .{ .name = "tool_box", .width = 320, .height = 155, .covers = &.{.tool_box}, .build = buildToolBox },
    .{ .name = "splitter", .width = 380, .height = 110, .covers = &.{.splitter}, .build = buildSplitter },
    .{ .name = "scroll_area", .width = 300, .height = 110, .covers = &.{.scroll_area}, .build = buildScrollArea },
    .{ .name = "size_grip", .width = 220, .height = 56, .covers = &.{.size_grip}, .build = buildSizeGrip },
    .{ .name = "drawer", .width = 260, .height = 130, .covers = &.{.drawer}, .build = buildDrawer },
    .{ .name = "page", .width = 340, .height = 130, .covers = &.{.page}, .build = buildPage },
    .{ .name = "stack_view", .width = 320, .height = 84, .covers = &.{.stack_view}, .build = buildStackView },
    .{ .name = "swipe_view", .width = 320, .height = 84, .covers = &.{.swipe_view}, .build = buildSwipeView },
    .{ .name = "wizard", .width = 380, .height = 120, .covers = &.{.wizard}, .build = buildWizard },

    // Data Views
    .{ .name = "list", .width = 480, .height = 155, .covers = &.{.list}, .build = buildList },
    .{ .name = "table", .width = 380, .height = 165, .covers = &.{.table}, .build = buildTable },
    .{ .name = "tree", .width = 300, .height = 185, .covers = &.{.tree}, .build = buildTree },
    .{ .name = "column_view", .width = 420, .height = 155, .covers = &.{.column_view}, .build = buildColumnView },
    .{ .name = "undo_view", .width = 280, .height = 140, .covers = &.{.undo_view}, .build = buildUndoView },

    // Window Chrome
    .{ .name = "main_window", .width = 520, .height = 310, .title = "Workspace — zigui", .mode = .window, .covers = &.{.main_window}, .build = buildMainWindow },
    .{ .name = "menu_bar", .width = 300, .height = 56, .covers = &.{.menu_bar}, .build = buildMenuBar },
    .{ .name = "menu", .width = 180, .height = 56, .covers = &.{.menu}, .build = buildMenu },
    .{ .name = "tool_bar", .width = 320, .height = 60, .covers = &.{.tool_bar}, .build = buildToolBar },
    .{ .name = "status_bar", .width = 320, .height = 50, .covers = &.{.status_bar}, .build = buildStatusBar },
    .{ .name = "dock_widget", .width = 280, .height = 125, .covers = &.{.dock}, .build = buildDockWidget },

    // Graphics & Special
    .{ .name = "graphics_view", .width = 280, .height = 165, .covers = &.{.graphics_view}, .build = buildGraphicsView },
    .{ .name = "mdi_area", .width = 380, .height = 200, .covers = &.{.mdi_area}, .build = buildMdiArea },
    .{ .name = "rubber_band", .width = 260, .height = 115, .covers = &.{.rubber_band}, .build = buildRubberBand },
    .{ .name = "focus_frame", .width = 240, .height = 84, .covers = &.{.focus_frame}, .build = buildFocusFrame, .after = afterFocusFrame },
    .{ .name = "gpu_view", .width = 280, .height = 155, .covers = &.{.gpu_view}, .build = buildGpuView },
};

// Verify at comptime that every visual widget variant in `zigui.Widget` has a screenshot.
comptime {
    @setEvalBranchQuota(20_000);
    const fields = @typeInfo(Widget).@"union".fields;
    for (fields) |f| {
        const tag = @field(std.meta.Tag(Widget), f.name);
        if (tag == .popup) continue; // Captured by `runPopupShot`.
        var found = false;
        for (shots) |s| {
            for (s.covers) |c| {
                if (c == tag) found = true;
            }
        }
        if (!found) @compileError("missing screenshot for widget: " ++ f.name);
    }
}

const Runner = struct {
    app: *App,
    win: *Window,
    dir: []const u8,
    err: ?anyerror = null,
};

var runner: Runner = undefined;

fn onTimer(self: Obj, _: o.Sel, _: Obj) callconv(.c) void {
    _ = self;
    captureAll() catch |err| {
        runner.err = err;
    };
    runner.app.quit();
}

fn captureAll() !void {
    forceAqua();
    for (shots) |s| {
        try runShot(runner.app, runner.win, runner.dir, s);
    }
    try runPopupShot(runner.app, runner.win, runner.dir);
    try runDialogShot(runner.app, runner.win, runner.dir);
    try runSplashShot(runner.dir);
    std.debug.print("done: {d} screenshots written to {s}/\n", .{ shots.len + 3, runner.dir });
}

pub fn main() !void {
    var debug_alloc: std.heap.DebugAllocator(.{}) = .init;
    const gpa = debug_alloc.allocator();

    const app = try App.create(gpa, .{ .id = "org.zigui.screenshots" });
    o.subclass("NSObject", "ZigUIScreenshotTimer", &.{.{ "fire:", &onTimer, "v@:@" }});

    const win = try app.createWindow(.{
        .title = "zigui",
        .size = .{ .width = 360, .height = 200 },
    });
    win.setContent(try label(win, "Capturing..."));
    win.show();

    runner = .{ .app = app, .win = win, .dir = "docs/screenshots" };
    const helper = o.make("ZigUIScreenshotTimer");
    const timer = send(Id, o.class("NSTimer"), "timerWithTimeInterval:target:selector:userInfo:repeats:", .{
        @as(f64, 0.05), helper, o.sel("fire:"), null, false,
    });
    const loop = send(Id, o.class("NSRunLoop"), "currentRunLoop", .{});
    send(void, loop, "addTimer:forMode:", .{ timer, NSDefaultRunLoopMode });

    try app.run();
    app.destroy();

    if (runner.err) |err| return err;
    if (debug_alloc.deinit() == .leak) return error.MemoryLeak;
}
