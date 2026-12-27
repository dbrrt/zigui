//! Form demo: every input widget, a two-column `Form` layout, validation on
//! submit, and a reset that pushes values back into the widgets.
//!
//! Under the GTK4 backend this opens a real window. Under the default
//! headless backend there is no OS event loop, so the demo fills the form
//! itself and prints what a submit would collect.

const std = @import("std");
const zigui = @import("zigui");

const countries = [_][:0]const u8{ "Switzerland", "France", "Germany", "Italy" };

/// Demo state. Holds every field so the submit handler can read them, plus
/// the buffer backing the status label's text.
const Signup = struct {
    name: *zigui.TextInput,
    email: *zigui.TextInput,
    password: *zigui.TextInput,
    country: *zigui.Dropdown,
    experience: *zigui.Slider,
    subscribe: *zigui.Checkbox,
    notes: *zigui.TextArea,
    plan: *zigui.RadioGroup,
    start: *zigui.DatePicker,
    status: *zigui.Label,
    status_buf: [160]u8 = undefined,

    fn from(ctx: ?*anyopaque) *Signup {
        return @ptrCast(@alignCast(ctx.?));
    }

    fn setStatus(self: *Signup, comptime fmt: []const u8, args: anytype) void {
        const text = std.fmt.bufPrintZ(&self.status_buf, fmt, args) catch return;
        self.status.setText(text);
    }

    /// Every field routes its change callback here, which is how a real form
    /// tracks unsaved edits.
    fn onEdit(ctx: ?*anyopaque, _: []const u8) void {
        from(ctx).setStatus("unsaved changes", .{});
    }

    fn onToggle(ctx: ?*anyopaque, checked: bool) void {
        from(ctx).setStatus("newsletter {s}", .{if (checked) "on" else "off"});
    }

    fn onSelect(ctx: ?*anyopaque, index: usize) void {
        const self = from(ctx);
        self.setStatus("country: {s}", .{self.country.items[index]});
    }

    fn onSlide(ctx: ?*anyopaque, value: f64) void {
        from(ctx).setStatus("experience: {d:.0} years", .{value});
    }

    fn onSubmit(ctx: ?*anyopaque) void {
        const self = from(ctx);

        if (self.name.value.len == 0) return self.setStatus("name is required", .{});
        if (std.mem.indexOfScalar(u8, self.email.value, '@') == null) {
            return self.setStatus("email must contain @", .{});
        }
        if (self.password.value.len < 8) {
            return self.setStatus("password needs 8+ characters", .{});
        }

        std.debug.print(
            \\
            \\submitted:
            \\  name       {s}
            \\  email      {s}
            \\  password   {d} chars (not printed)
            \\  country    {s}
            \\  experience {d:.0} years
            \\  newsletter {}
            \\  notes      {s}
            \\  plan       {s}
            \\  start      {d}-{d}-{d}
            \\
        , .{
            self.name.value,
            self.email.value,
            self.password.value.len,
            self.country.selectedItem(),
            self.experience.value,
            self.subscribe.checked,
            self.notes.value,
            self.plan.selectedItem(),
            self.start.year,
            self.start.month,
            self.start.day,
        });

        self.setStatus("submitted as {s}", .{self.email.value});
    }

    /// Uses the `setX` family, which updates the native widgets without
    /// firing the change callbacks.
    fn onReset(ctx: ?*anyopaque) void {
        const self = from(ctx);
        self.name.setText("");
        self.email.setText("");
        self.password.setText("");
        self.country.setSelected(0);
        self.experience.setValue(0);
        self.subscribe.setChecked(false);
        self.notes.setText("");
        self.plan.setSelected(0);
        self.start.setDate(2026, 9, 20);
        self.setStatus("form reset", .{});
    }
};

pub fn main() !void {
    var debug_alloc: std.heap.DebugAllocator(.{}) = .init;
    defer _ = debug_alloc.deinit();
    const gpa = debug_alloc.allocator();

    const app = try zigui.App.create(gpa, .{ .id = "org.zigui.form" });
    defer app.destroy();

    const win = try app.createWindow(.{
        .title = "zigui form",
        .size = .{ .width = 420, .height = 380 },
    });

    const heading = try win.label(.{ .text = "Create account" });
    const status = try win.label(.{ .text = "fill in the form" });

    const name = try win.textInput(.{ .placeholder = "Full name" });
    const email = try win.textInput(.{ .placeholder = "you@example.com" });
    const password = try win.textInput(.{ .placeholder = "at least 8 characters", .password = true });
    const country = try win.dropdown(.{ .items = &countries });
    const experience = try win.slider(.{ .min = 0, .max = 20, .step = 1 });
    const subscribe = try win.checkbox(.{ .label = "Send me the newsletter" });
    const notes = try win.textArea(.{ .placeholder = "Notes" });
    const plan = try win.radioGroup(.{ .items = &.{ "Free", "Pro" } });
    const start = try win.datePicker(.{ .year = 2026, .month = 9, .day = 20 });

    var signup: Signup = .{
        .name = name,
        .email = email,
        .password = password,
        .country = country,
        .experience = experience,
        .subscribe = subscribe,
        .notes = notes,
        .plan = plan,
        .start = start,
        .status = status,
    };

    for ([_]*zigui.TextInput{ name, email, password }) |field| {
        field.on_change = Signup.onEdit;
        field.ctx = &signup;
    }
    country.on_change = Signup.onSelect;
    country.ctx = &signup;
    experience.on_change = Signup.onSlide;
    experience.ctx = &signup;
    subscribe.on_toggle = Signup.onToggle;
    subscribe.ctx = &signup;

    const fields = try win.form(.{ .rows = &.{
        .{ .label = "Name", .field = .{ .text_input = name } },
        .{ .label = "Email", .field = .{ .text_input = email } },
        .{ .label = "Password", .field = .{ .text_input = password } },
        .{ .label = "Country", .field = .{ .dropdown = country } },
        .{ .label = "Experience", .field = .{ .slider = experience } },
        .{ .label = "Notes", .field = .{ .text_area = notes } },
        .{ .label = "Plan", .field = .{ .radio_group = plan } },
        .{ .label = "Start", .field = .{ .date_picker = start } },
    } });

    const submit = try win.button(.{ .label = "Submit", .on_click = Signup.onSubmit, .ctx = &signup });
    const reset = try win.button(.{ .label = "Reset", .on_click = Signup.onReset, .ctx = &signup });

    const actions = try win.box(.{
        .orientation = .horizontal,
        .spacing = 8,
        .children = &.{ .{ .button = submit }, .{ .button = reset } },
    });

    win.setContent(.{ .box = try win.box(.{
        .orientation = .vertical,
        .spacing = 12,
        .children = &.{
            .{ .label = heading },
            .{ .form = fields },
            .{ .checkbox = subscribe },
            .{ .box = actions },
            .{ .label = status },
        },
    }) });
    win.show();

    std.debug.print("backend: {s}\n", .{zigui.backend.Impl.name});
    try app.run();

    if (zigui.backend.kind == .headless) {
        // No OS event loop, so drive the widgets directly. This is the same
        // path the unit tests use.
        std.debug.print("\nno window system in use; filling the form instead:\n", .{});

        submit.click();
        std.debug.print("  submit empty      -> {s}\n", .{status.text});

        name.typeText("Jordan Hale");
        email.typeText("jordan");
        submit.click();
        std.debug.print("  submit bad email  -> {s}\n", .{status.text});

        email.typeText("jordan@example.com");
        password.typeText("hunter2!");
        country.select(2);
        experience.slide(7);
        subscribe.toggle();
        notes.typeText("hello");
        plan.select(1);
        start.pick(2026, 10, 1);
        std.debug.print("  after edits       -> {s}\n", .{status.text});

        submit.click();
        std.debug.print("  submit valid      -> {s}\n", .{status.text});

        reset.click();
        std.debug.print("  reset             -> {s} (name={s} country={s} sub={})\n", .{
            status.text,
            name.value,
            country.selectedItem(),
            subscribe.checked,
        });
    }
}
