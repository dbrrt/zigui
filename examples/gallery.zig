//! Widget gallery: every public widget type, grouped into tabs.
//!
//! A widget has one parent, so each container gets children of its own.

const std = @import("std");
const zigui = @import("zigui");
const Widget = zigui.Widget;
const Window = zigui.Window;

pub fn main() !void {
    var debug_alloc: std.heap.DebugAllocator(.{}) = .init;
    defer _ = debug_alloc.deinit();
    const gpa = debug_alloc.allocator();

    const app = try zigui.App.create(gpa, .{ .id = "org.zigui.gallery" });
    defer app.destroy();
    const win = try app.createWindow(.{
        .title = "zigui gallery",
        .size = .{ .width = 760, .height = 720 },
    });

    const bar = try win.tabBar(.{ .tabs = &.{ "Fields", "Buttons", "Values", "Dates", "Layout", "Data", "Text", "Graphics", "Shell" } });
    const stack = try win.stack(.{ .children = &.{
        try fields(win),
        try buttons(win, bar),
        try values(win),
        try dates(win),
        try layout(win),
        try data(app, win),
        try text(win),
        try graphics(app, win),
        try shell(app, win),
    } });
    win.setContent(.{ .tab_widget = try win.tabWidget(bar, stack) });
    win.show();
    std.debug.print("gallery backend: {s}\n", .{zigui.backend.Impl.name});
    try app.run();
}

fn label(win: *Window, caption: [:0]const u8) !Widget {
    return .{ .label = try win.label(.{ .text = caption }) };
}

/// One tab: its content in a scroll area, for small screens.
fn tab(win: *Window, content: Widget) !Widget {
    return .{ .scroll_area = try win.scrollArea(.{ .child = content }) };
}

fn fields(win: *Window) !Widget {
    return tab(win, .{ .form = try win.form(.{ .rows = &.{
        .{ .label = "&Text", .field = .{ .text_input = try win.textInput(.{ .placeholder = "TextInput" }) } },
        .{ .label = "&Password", .field = .{ .text_input = try win.textInput(.{ .value = "secret", .echo = .password }) } },
        .{ .label = "&Completion", .field = .{ .text_input = try win.textInput(.{ .placeholder = "Type a", .completions = &.{ "ant", "aardvark", "bear" } }) } },
        .{ .label = "&Search", .field = .{ .search_field = try win.searchField(.{ .placeholder = "Search" }) } },
        .{ .label = "Text &area", .field = .{ .text_area = try win.textArea(.{ .value = "Several\nlines" }) } },
        .{ .label = "&Dropdown", .field = .{ .dropdown = try win.dropdown(.{ .items = &.{ "One", "Two" } }) } },
        .{ .label = "&Editable", .field = .{ .dropdown = try win.dropdown(.{ .items = &.{ "Red", "Blue" }, .editable = true }) } },
        .{ .label = "&Font", .field = .{ .font_combo = try win.fontComboBox(.{ .families = &.{ "Sans", "Serif", "Monospace" } }) } },
        .{ .label = "Short&cut", .field = .{ .key_sequence = try win.keySequenceEdit(.{}) } },
        .{ .label = "Radio", .field = .{ .radio_group = try win.radioGroup(.{ .items = &.{ "First", "Second" }, .selected = 0 }) } },
        .{ .label = "", .field = .{ .checkbox = try win.checkbox(.{ .label = "Check&box", .checked = true }) } },
        .{ .label = "", .field = .{ .toggle_switch = try win.toggleSwitch(.{ .label = "S&witch" }) } },
    } }) });
}

fn buttons(win: *Window, bar: *zigui.TabBar) !Widget {
    return tab(win, .{ .box = try win.box(.{ .children = &.{
        .{ .button = try win.button(.{ .label = "&Button" }) },
        .{ .button = try win.button(.{ .label = "&Default", .default = true }) },
        .{ .tool_button = try win.toolButton(.{ .label = "Tool button" }) },
        .{ .command_link = try win.commandLink(.{ .title = "Command link", .description = "With a longer description" }) },
        .{ .delay_button = try win.delayButton(.{ .label = "Hold me" }) },
        .{ .round_button = try win.roundButton(.{ .label = "R" }) },
        .{ .tab_button = try win.tabButton(.{ .label = "Back to the first tab", .bar = bar, .index = 0 }) },
        .{ .dialog_button_box = try win.dialogButtonBox(.{}) },
    } }) });
}

fn values(win: *Window) !Widget {
    const lcd = try win.lcdNumber(.{});
    lcd.setValue(12.5);
    return tab(win, .{ .form = try win.form(.{ .rows = &.{
        .{ .label = "Slider", .field = .{ .slider = try win.slider(.{ .value = 30 }) } },
        .{ .label = "Range", .field = .{ .range_slider = try win.rangeSlider(.{ .first = 20, .second = 70 }) } },
        .{ .label = "Spin", .field = .{ .spin_box = try win.spinBox(.{ .value = 3 }) } },
        .{ .label = "Decimal", .field = .{ .double_spin_box = try win.doubleSpinBox(.{ .value = 1.5 }) } },
        .{ .label = "Progress", .field = .{ .progress_bar = try win.progressBar(.{ .value = 40 }) } },
        .{ .label = "Working", .field = .{ .progress_bar = try win.progressBar(.{ .indeterminate = true }) } },
        .{ .label = "Scroll bar", .field = .{ .scroll_bar = try win.scrollBar(.{ .orientation = .horizontal, .value = 50 }) } },
        .{ .label = "Scroll mark", .field = .{ .scroll_indicator = try win.scrollIndicator(.{ .orientation = .horizontal, .position = 0.5 }) } },
        .{ .label = "Dial", .field = .{ .dial = try win.dial(.{ .value = 40 }) } },
        .{ .label = "LCD", .field = .{ .lcd_number = lcd } },
        .{ .label = "Pages", .field = .{ .page_indicator = try win.pageIndicator(.{ .count = 3, .current = 1 }) } },
        .{ .label = "Tumbler", .field = .{ .tumbler = try win.tumbler(.{ .items = &.{ "08", "09", "10", "11" }, .current = 1 }) } },
        .{ .label = "Busy", .field = .{ .busy_indicator = try win.busyIndicator(.{ .running = true }) } },
    } }) });
}

fn dates(win: *Window) !Widget {
    return tab(win, .{ .box = try win.box(.{ .children = &.{
        .{ .date_picker = try win.datePicker(.{ .year = 2026, .month = 3, .day = 14 }) },
        .{ .time_picker = try win.timePicker(.{ .hour = 9, .minute = 30 }) },
        .{ .date_time_picker = try win.dateTimePicker(.{ .year = 2026, .month = 3, .day = 14 }) },
        .{ .calendar = try win.calendar(.{ .year = 2026, .month = 3, .day = 14 }) },
        .{ .grid = try win.grid(.{ .cells = &.{
            .{ .row = 0, .column = 1, .child = .{ .day_of_week_row = try win.dayOfWeekRow(.{}) } },
            .{ .row = 1, .column = 0, .child = .{ .week_number_column = try win.weekNumberColumn(.{ .year = 2026, .month = 3 }) } },
            .{ .row = 1, .column = 1, .child = .{ .month_grid = try win.monthGrid(.{ .year = 2026, .month = 3 }) } },
        } }) },
    } }) });
}

fn layout(win: *Window) !Widget {
    const drawer = try win.drawer(.{ .child = try label(win, "Drawer") });
    drawer.open();
    return tab(win, .{ .box = try win.box(.{ .children = &.{
        .{ .box = try win.box(.{ .orientation = .horizontal, .children = &.{
            try label(win, "Left"),
            .{ .spacer = try win.spacer(.{}) },
            try label(win, "Right, after a spacer"),
        } }) },
        .{ .frame = try win.frame(.{ .child = try label(win, "Frame") }) },
        .{ .group_box = try win.groupBox(.{ .title = "Group box", .checkable = true, .child = try label(win, "Content") }) },
        .{ .pane = try win.pane(.{ .child = try label(win, "Pane") }) },
        .{ .tool_box = try win.toolBox(.{ .titles = &.{ "Tool box A", "Tool box B" }, .pages = &.{ try label(win, "Page A"), try label(win, "Page B") } }) },
        .{ .splitter = try win.splitter(.{ .first = try label(win, "Split 30%"), .second = try label(win, "Split 70%"), .position = 0.3 }) },
        .{ .drawer = drawer },
        .{ .page = try win.page(.{ .title = "Page", .content = try label(win, "Page content") }) },
        .{ .stack_view = try win.stackView(try label(win, "Stack view")) },
        .{ .swipe_view = try win.swipeView(&.{ try label(win, "Swipe view 1"), try label(win, "Swipe view 2") }) },
        .{ .popup = try win.popup(.{ .child = try label(win, "Popup") }) },
        .{ .wizard = try win.wizard(&.{ try label(win, "Wizard step 1"), try label(win, "Wizard step 2") }) },
        .{ .size_grip = try win.sizeGrip(.{}) },
    } }) });
}

fn data(app: *zigui.App, win: *Window) !Widget {
    const animals = try win.stringListModel(&.{ "Ant", "Bear", "Cat" });
    const table = try win.table(3, 2);
    table.column_headers = &.{ "Animal", "Legs" };
    for ([_][2][:0]const u8{ .{ "Ant", "6" }, .{ "Bear", "4" }, .{ "Bird", "2" } }, 0..) |cells, row| {
        for (cells, 0..) |cell, column| table.setCell(row, column, cell);
    }
    const nodes: []const zigui.Tree.Node = &.{
        .{ .text = "Mammals", .children = &.{ .{ .text = "Bear", .checkable = true }, .{ .text = "Cat" } } },
        .{ .text = "Insects", .children = &.{.{ .text = "Ant" }} },
    };
    const browse = try win.tree(nodes);
    browse.select(&.{0});
    const undo = try app.undoStack();
    try undo.push("Type");
    try undo.push("Bold");
    return tab(win, .{ .box = try win.box(.{ .children = &.{
        .{ .list = try win.list(.{ .model = animals, .selected = 1 }) },
        .{ .list = try win.list(.{ .model = animals, .check_rows = true }) },
        .{ .table = table },
        .{ .tree = try win.tree(nodes) },
        .{ .column_view = try win.columnView(browse) },
        .{ .undo_view = try win.undoView(undo) },
    } }) });
}

fn text(win: *Window) !Widget {
    const edit = try win.textEdit(.{ .value = "Bold and italic text" });
    edit.setBold(0, 4);
    edit.setItalic(9, 15);
    return tab(win, .{ .box = try win.box(.{ .children = &.{
        .{ .text_edit = edit },
        .{ .text_browser = try win.textBrowser(.{ .html = "<h2>Text browser</h2><p>Some <b>bold</b> and <i>italic</i> text, and a <a href=\"https://ziglang.org\">link</a>.</p><ul><li>one</li><li>two</li></ul>" }) },
    } }) });
}

fn graphics(app: *zigui.App, win: *Window) !Widget {
    const scene = try app.graphicsScene();
    try scene.add(.{ .kind = .rect, .x = 10, .y = 10, .w = 60, .h = 40 });
    try scene.add(.{ .kind = .ellipse, .x = 90, .y = 10, .w = 60, .h = 40 });
    try scene.add(.{ .kind = .line, .x = 10, .y = 70, .x2 = 150, .y2 = 100 });
    try scene.add(.{ .kind = .text, .x = 20, .y = 22, .text = "Scene" });
    const mdi = try win.mdiArea();
    try mdi.addSubWindow("First", try label(win, "Sub-window 1"));
    try mdi.addSubWindow("Second", try label(win, "Sub-window 2"));
    mdi.cascade();
    const band = try win.rubberBand(.{});
    band.setGeometry(.{ .origin = .{ .x = 10, .y = 4 }, .size = .{ .width = 90, .height = 30 } });
    band.show();
    return tab(win, .{ .box = try win.box(.{ .children = &.{
        .{ .graphics_view = try win.graphicsView(scene) },
        .{ .mdi_area = mdi },
        .{ .rubber_band = band },
        .{ .focus_frame = try win.focusFrame() },
        .{ .gpu_view = try win.gpuView(.{}) },
    } }) });
}

fn shell(app: *zigui.App, win: *Window) !Widget {
    const wrap = try app.action(.{ .text = "&Wrap lines", .checkable = true, .shortcut = "Ctrl+W" });
    const items = try app.arena().dupe(zigui.MenuItem, &.{ .{ .text = "&Open" }, .{ .separator = true }, .{ .action = wrap } });
    const window = try win.mainWindow(.{
        .menu = try win.menuBar(&.{try win.menu(.{ .title = "&File", .items = items })}),
        .toolbar = try win.toolBar(&.{
            .{ .tool_button = try win.toolButton(.{ .label = "New" }) },
            .{ .tool_button = try win.toolButton(.{ .label = "Save" }) },
        }),
        .central = try label(win, "Central widget"),
        .status = try win.statusBar("Ready"),
    });
    const files = try win.dockWidget(.{ .title = "Files", .child = try label(win, "Dock") });
    const outline = try win.dockWidget(.{ .title = "Outline", .child = try label(win, "Tabbed dock") });
    try window.addDock(files);
    try window.addDock(outline);
    window.tabify(files, outline);
    return tab(win, .{ .main_window = window });
}
