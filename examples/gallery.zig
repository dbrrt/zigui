//! Widget gallery: constructs every public widget type and realizes the tree.

const std = @import("std");
const zigui = @import("zigui");

pub fn main() !void {
    var debug_alloc: std.heap.DebugAllocator(.{}) = .init;
    defer _ = debug_alloc.deinit();
    const gpa = debug_alloc.allocator();

    const app = try zigui.App.create(gpa, .{ .id = "org.zigui.gallery" });
    defer app.destroy();

    const win = try app.createWindow(.{
        .title = "zigui gallery",
        .size = .{ .width = 720, .height = 900 },
    });

    const label = try win.label(.{ .text = "Label", .wrap = true });
    const button = try win.button(.{ .label = "Button" });
    const input = try win.textInput(.{ .placeholder = "TextInput" });
    const area = try win.textArea(.{ .placeholder = "TextArea" });
    const check = try win.checkbox(.{ .label = "Checkbox" });
    const radios = try win.radioGroup(.{ .items = &.{ "A", "B" } });
    const dropdown = try win.dropdown(.{ .items = &.{ "One", "Two" } });
    const slider = try win.slider(.{});
    const date = try win.datePicker(.{});
    const time = try win.timePicker(.{});
    const stamp = try win.dateTimePicker(.{});
    const spin = try win.spinBox(.{});
    const dspin = try win.doubleSpinBox(.{});
    const progress = try win.progressBar(.{ .value = 40 });
    const scroll = try win.scrollBar(.{});
    const dial = try win.dial(.{});
    const sw = try win.toggleSwitch(.{ .label = "Switch" });
    const tool = try win.toolButton(.{ .label = "Tool" });
    const link = try win.commandLink(.{ .title = "Command", .description = "Link" });
    const round = try win.roundButton(.{ .label = "R" });
    const delay = try win.delayButton(.{ .label = "Hold" });
    const lcd = try win.lcdNumber(.{});
    const search = try win.searchField(.{});
    const fonts = try win.fontComboBox(.{ .families = &.{ "Sans", "Mono" } });
    const keys = try win.keySequenceEdit(.{});
    const range = try win.rangeSlider(.{});
    const indicator = try win.scrollIndicator(.{});
    const busy = try win.busyIndicator(.{ .running = true });
    const pages = try win.pageIndicator(.{ .count = 3, .current = 1 });
    const tumbler = try win.tumbler(.{ .items = &.{ "X", "Y" } });
    const spacer = try win.spacer(.{});
    const grip = try win.sizeGrip(.{});
    const frame = try win.frame(.{ .child = .{ .label = label } });
    const group = try win.groupBox(.{ .title = "Group", .child = .{ .button = button } });
    const pane = try win.pane(.{ .child = .{ .text_input = input } });
    const stack = try win.stack(.{ .children = &.{ .{ .label = label }, .{ .button = button } } });
    const tabs = try win.tabBar(.{ .tabs = &.{ "A", "B" } });
    const tabbed = try win.tabWidget(tabs, stack);
    const toolbox = try win.toolBox(.{ .titles = &.{ "A", "B" }, .pages = &.{ .{ .label = label }, .{ .button = button } } });
    const split = try win.splitter(.{ .first = .{ .label = label }, .second = .{ .button = button } });
    const scroller = try win.scrollArea(.{ .child = .{ .text_area = area } });
    const grid = try win.grid(.{ .cells = &.{
        .{ .row = 0, .column = 0, .child = .{ .label = label } },
        .{ .row = 0, .column = 1, .child = .{ .spin_box = spin } },
    } });
    const model = try win.stringListModel(&.{ "ant", "bear" });
    const list = try win.list(.{ .model = model });
    const table = try win.table(2, 2);
    table.setCell(0, 0, "cell");
    const tree = try win.tree(&.{.{ .text = "root", .children = &.{.{ .text = "child" }} }});
    const columns = try win.columnView(tree);
    const undo = try app.undoStack();
    const undo_view = try win.undoView(undo);
    const dialog_buttons = try win.dialogButtonBox(.{});
    var menu_items = [_]zigui.MenuItem{.{ .text = "Open" }};
    const menu = try win.menu(.{ .title = "File", .items = &menu_items });
    const menubar = try win.menuBar(&.{menu});
    const toolbar = try win.toolBar(&.{.{ .tool_button = tool }});
    const status = try win.statusBar("ready");
    const dock = try win.dockWidget(.{ .title = "Dock", .child = .{ .label = label } });
    const tab_btn = try win.tabButton(.{ .label = "A", .bar = tabs, .index = 0 });
    const drawer = try win.drawer(.{ .child = .{ .label = label } });
    const page = try win.page(.{ .title = "Page", .content = .{ .label = label } });
    const stack_view = try win.stackView(.{ .page = page });
    const swipe = try win.swipeView(&.{ .{ .label = label }, .{ .button = button } });
    const popup = try win.popup(.{ .child = .{ .label = label } });
    const edit = try win.textEdit(.{});
    const browser = try win.textBrowser(.{ .html = "Hello" });
    const calendar = try win.calendar(.{});
    const month = try win.monthGrid(.{});
    const dow = try win.dayOfWeekRow(.{});
    const weeks = try win.weekNumberColumn(.{});
    const band = try win.rubberBand(.{});
    const mdi = try win.mdiArea();
    try mdi.addSubWindow("A", .{ .label = label });
    const focus_frame = try win.focusFrame();
    const scene = try app.graphicsScene();
    try scene.add(.{ .kind = .rect, .w = 10, .h = 10 });
    const view = try win.graphicsView(scene);
    const gpu = try win.gpuView(.{});
    const wizard = try win.wizard(&.{ .{ .label = label }, .{ .button = button } });
    const shell = try win.mainWindow(.{
        .menu = menubar,
        .toolbar = toolbar,
        .central = .{ .label = label },
        .status = status,
    });
    try shell.addDock(dock);

    const root = try win.box(.{ .children = &.{
        .{ .label = label },
        .{ .button = button },
        .{ .text_input = input },
        .{ .text_area = area },
        .{ .checkbox = check },
        .{ .radio_group = radios },
        .{ .dropdown = dropdown },
        .{ .slider = slider },
        .{ .date_picker = date },
        .{ .time_picker = time },
        .{ .date_time_picker = stamp },
        .{ .spin_box = spin },
        .{ .double_spin_box = dspin },
        .{ .progress_bar = progress },
        .{ .scroll_bar = scroll },
        .{ .dial = dial },
        .{ .toggle_switch = sw },
        .{ .tool_button = tool },
        .{ .command_link = link },
        .{ .round_button = round },
        .{ .delay_button = delay },
        .{ .lcd_number = lcd },
        .{ .search_field = search },
        .{ .font_combo = fonts },
        .{ .key_sequence = keys },
        .{ .range_slider = range },
        .{ .scroll_indicator = indicator },
        .{ .busy_indicator = busy },
        .{ .page_indicator = pages },
        .{ .tumbler = tumbler },
        .{ .spacer = spacer },
        .{ .size_grip = grip },
        .{ .frame = frame },
        .{ .group_box = group },
        .{ .pane = pane },
        .{ .stack = stack },
        .{ .tab_bar = tabs },
        .{ .tab_widget = tabbed },
        .{ .tool_box = toolbox },
        .{ .splitter = split },
        .{ .scroll_area = scroller },
        .{ .grid = grid },
        .{ .list = list },
        .{ .table = table },
        .{ .tree = tree },
        .{ .column_view = columns },
        .{ .undo_view = undo_view },
        .{ .dialog_button_box = dialog_buttons },
        .{ .menu = menu },
        .{ .menu_bar = menubar },
        .{ .tool_bar = toolbar },
        .{ .status_bar = status },
        .{ .dock = dock },
        .{ .tab_button = tab_btn },
        .{ .drawer = drawer },
        .{ .page = page },
        .{ .stack_view = stack_view },
        .{ .swipe_view = swipe },
        .{ .popup = popup },
        .{ .text_edit = edit },
        .{ .text_browser = browser },
        .{ .calendar = calendar },
        .{ .month_grid = month },
        .{ .day_of_week_row = dow },
        .{ .week_number_column = weeks },
        .{ .rubber_band = band },
        .{ .mdi_area = mdi },
        .{ .focus_frame = focus_frame },
        .{ .graphics_view = view },
        .{ .gpu_view = gpu },
        .{ .wizard = wizard },
        .{ .main_window = shell },
    } });

    win.setContent(.{ .box = root });
    win.show();
    std.debug.print("gallery backend: {s}\n", .{zigui.backend.Impl.name});
    try app.run();
}
