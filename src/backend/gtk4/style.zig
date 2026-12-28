//! Style sheet for the peers GTK does not style itself, plus `App.palette`.

const std = @import("std");
const c = @import("c.zig");
const model = @import("../../model.zig");

/// GTK_STYLE_PROVIDER_PRIORITY_APPLICATION.
pub const priority: c_uint = 600;

const sheet =
    \\.zigui-lcd { font-family: monospace; font-size: 24px; font-weight: bold; padding: 4px 8px;
    \\  border: 1px solid alpha(currentColor, 0.3); border-radius: 4px; }
    \\.zigui-selected { background-color: alpha(@theme_selected_bg_color, 0.35); }
    \\.zigui-cell { padding: 2px 6px; border-right: 1px solid alpha(currentColor, 0.15);
    \\  border-bottom: 1px solid alpha(currentColor, 0.15); }
    \\.zigui-header { font-weight: bold; }
    \\.zigui-dim { opacity: 0.6; }
    \\.zigui-current { font-weight: bold; }
    \\.zigui-title { font-size: 1.3em; font-weight: bold; }
    \\.zigui-status { padding: 2px 6px; border-top: 1px solid alpha(currentColor, 0.2); }
    \\.zigui-focus-frame { outline: 2px solid @theme_selected_bg_color; outline-offset: 2px; }
    \\.zigui-band { background-color: alpha(@theme_selected_bg_color, 0.25);
    \\  border: 1px solid @theme_selected_bg_color; }
    \\.zigui-sub { background-color: @theme_bg_color; }
    \\.zigui-sub-title { padding: 4px 8px; background-color: alpha(currentColor, 0.08); }
    \\.zigui-arrow { padding: 0; min-width: 24px; min-height: 24px; }
    \\.zigui-day { padding: 2px 4px; }
;

pub fn install(display: *c.Display) void {
    const provider = c.gtk_css_provider_new();
    defer c.g_object_unref(provider);
    c.gtk_css_provider_load_from_data(provider, sheet, -1);
    c.gtk_style_context_add_provider_for_display(display, provider, priority);
}

pub fn loadPalette(provider: *c.CssProvider, palette: model.Palette) void {
    var buf: [900]u8 = undefined;
    const p = palette;
    const css = std.fmt.bufPrintZ(&buf,
        \\@define-color theme_bg_color #{x:0>2}{x:0>2}{x:0>2};
        \\@define-color theme_fg_color #{x:0>2}{x:0>2}{x:0>2};
        \\@define-color theme_selected_bg_color #{x:0>2}{x:0>2}{x:0>2};
        \\window {{ background-color: @theme_bg_color; color: @theme_fg_color; }}
        \\check:checked, radio:checked, switch:checked, scale highlight, progressbar progress,
        \\row:selected, button.suggested-action {{ background-color: @theme_selected_bg_color; background-image: none; }}
    , .{
        p.window.r, p.window.g, p.window.b,
        p.text.r,   p.text.g,   p.text.b,
        p.accent.r, p.accent.g, p.accent.b,
    }) catch return;
    c.gtk_css_provider_load_from_data(provider, css.ptr, -1);
}
