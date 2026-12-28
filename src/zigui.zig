//! zigui — a native UI toolkit for Zig.
//!
//! Public API surface. The widget tree is backend-agnostic; the concrete
//! backend (headless, gtk4, win32, cocoa) is selected at build time via
//! `-Dbackend=...`.

const std = @import("std");

pub const App = @import("app.zig").App;
pub const Window = @import("window.zig").Window;

pub const widget = @import("widget.zig");
pub const extra = @import("extra.zig");
pub const model = @import("model.zig");
pub const kind = @import("kind.zig");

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

pub const SpinBox = extra.SpinBox;
pub const DoubleSpinBox = extra.DoubleSpinBox;
pub const ProgressBar = extra.ProgressBar;
pub const ScrollBar = extra.ScrollBar;
pub const Dial = extra.Dial;
pub const Switch = extra.Switch;
pub const ToolButton = extra.ToolButton;
pub const CommandLinkButton = extra.CommandLinkButton;
pub const RoundButton = extra.RoundButton;
pub const DelayButton = extra.DelayButton;
pub const LCDNumber = extra.LCDNumber;
pub const SearchField = extra.SearchField;
pub const FontComboBox = extra.FontComboBox;
pub const KeySequenceEdit = extra.KeySequenceEdit;
pub const RangeSlider = extra.RangeSlider;
pub const ScrollIndicator = extra.ScrollIndicator;
pub const BusyIndicator = extra.BusyIndicator;
pub const PageIndicator = extra.PageIndicator;
pub const Grid = extra.Grid;
pub const Spacer = extra.Spacer;
pub const Frame = extra.Frame;
pub const GroupBox = extra.GroupBox;
pub const Pane = extra.Pane;
pub const Stack = extra.Stack;
pub const TabBar = extra.TabBar;
pub const TabWidget = extra.TabWidget;
pub const ToolBox = extra.ToolBox;
pub const Splitter = extra.Splitter;
pub const ScrollArea = extra.ScrollArea;
pub const SizeGrip = extra.SizeGrip;
pub const List = extra.List;
pub const Table = extra.Table;
pub const Tree = extra.Tree;
pub const ColumnView = extra.ColumnView;
pub const UndoView = extra.UndoView;
pub const Mapper = extra.Mapper;
pub const Dialog = extra.Dialog;
pub const DialogButtonBox = extra.DialogButtonBox;
pub const Wizard = extra.Wizard;
pub const Menu = extra.Menu;
pub const MenuItem = extra.MenuItem;
pub const MenuBar = extra.MenuBar;
pub const ToolBar = extra.ToolBar;
pub const StatusBar = extra.StatusBar;
pub const DockWidget = extra.DockWidget;
pub const TabButton = extra.TabButton;
pub const Drawer = extra.Drawer;
pub const Page = extra.Page;
pub const StackView = extra.StackView;
pub const SwipeView = extra.SwipeView;
pub const Popup = extra.Popup;
pub const Tumbler = extra.Tumbler;
pub const TextEdit = extra.TextEdit;
pub const TextBrowser = extra.TextBrowser;
pub const CalendarWidget = extra.CalendarWidget;
pub const MonthGrid = extra.MonthGrid;
pub const DayOfWeekRow = extra.DayOfWeekRow;
pub const WeekNumberColumn = extra.WeekNumberColumn;
pub const SplashScreen = extra.SplashScreen;
pub const SystemTrayIcon = extra.SystemTrayIcon;
pub const RubberBand = extra.RubberBand;
pub const MdiArea = extra.MdiArea;
pub const FocusFrame = extra.FocusFrame;
pub const GraphicsScene = extra.GraphicsScene;
pub const GraphicsView = extra.GraphicsView;
pub const GraphicsItem = extra.GraphicsItem;
pub const GpuView = extra.GpuView;
pub const MainWindow = extra.MainWindow;

pub const StringListModel = model.StringListModel;
pub const FileSystemModel = model.FileSystemModel;
pub const UndoStack = model.UndoStack;
pub const Action = model.Action;
pub const ActionGroup = model.ActionGroup;
pub const Palette = model.Palette;
pub const Color = model.Color;
pub const FontChoice = model.FontChoice;

pub const geometry = @import("geometry.zig");
pub const event = @import("event.zig");
pub const backend = @import("backend/backend.zig");

test {
    std.testing.refAllDecls(@This());
    _ = @import("tests.zig");
    _ = @import("markup.zig");
}
