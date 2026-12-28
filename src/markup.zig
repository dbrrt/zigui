//! Converts the HTML subset `TextBrowser` accepts into the markup native text
//! engines read (Pango on GTK4).

const std = @import("std");

const Tag = struct { html: []const u8, open: []const u8, close: []const u8, block: bool = false };

const tags = [_]Tag{
    .{ .html = "b", .open = "<b>", .close = "</b>" },
    .{ .html = "strong", .open = "<b>", .close = "</b>" },
    .{ .html = "i", .open = "<i>", .close = "</i>" },
    .{ .html = "em", .open = "<i>", .close = "</i>" },
    .{ .html = "u", .open = "<u>", .close = "</u>" },
    .{ .html = "s", .open = "<s>", .close = "</s>" },
    .{ .html = "code", .open = "<tt>", .close = "</tt>" },
    .{ .html = "h1", .open = "<span size=\"xx-large\" weight=\"bold\">", .close = "</span>", .block = true },
    .{ .html = "h2", .open = "<span size=\"x-large\" weight=\"bold\">", .close = "</span>", .block = true },
    .{ .html = "h3", .open = "<span size=\"large\" weight=\"bold\">", .close = "</span>", .block = true },
    .{ .html = "p", .open = "", .close = "", .block = true },
    .{ .html = "div", .open = "", .close = "", .block = true },
    .{ .html = "li", .open = "• ", .close = "", .block = true },
};
const link: Tag = .{ .html = "a", .open = "", .close = "</a>" };

/// The result is always well formed: unknown tags are dropped, unclosed tags
/// are closed, stray closing tags are ignored, and loose `&`, `<` and `>` are
/// escaped. The caller owns the returned string.
pub fn fromHtml(allocator: std.mem.Allocator, html: []const u8) ![:0]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);
    var open: std.ArrayList(*const Tag) = .empty;
    defer open.deinit(allocator);

    var i: usize = 0;
    while (i < html.len) {
        switch (html[i]) {
            '<' => {
                const end = std.mem.indexOfScalarPos(u8, html, i, '>');
                const next = if (i + 1 < html.len) html[i + 1] else ' ';
                if (end == null or !(std.ascii.isAlphabetic(next) or next == '/' or next == '!')) {
                    try out.appendSlice(allocator, "&lt;");
                    i += 1;
                    continue;
                }
                try convertTag(allocator, &out, &open, html[i + 1 .. end.?]);
                i = end.? + 1;
            },
            '>' => {
                try out.appendSlice(allocator, "&gt;");
                i += 1;
            },
            '&' => {
                const len = entityLength(html[i..]);
                if (len == 0) {
                    try out.appendSlice(allocator, "&amp;");
                    i += 1;
                } else if (std.mem.eql(u8, html[i..][0..len], "&nbsp;")) {
                    try out.appendSlice(allocator, "\u{a0}");
                    i += len;
                } else {
                    try out.appendSlice(allocator, html[i..][0..len]);
                    i += len;
                }
            },
            else => |c| {
                try out.append(allocator, c);
                i += 1;
            },
        }
    }
    while (open.pop()) |tag| try out.appendSlice(allocator, tag.close);
    while (out.items.len > 0 and out.items[out.items.len - 1] == '\n') _ = out.pop();
    return out.toOwnedSliceSentinel(allocator, 0);
}

fn convertTag(allocator: std.mem.Allocator, out: *std.ArrayList(u8), open: *std.ArrayList(*const Tag), body: []const u8) !void {
    const closing = body.len > 0 and body[0] == '/';
    const rest = if (closing) body[1..] else body;
    var name_len: usize = 0;
    while (name_len < rest.len and std.ascii.isAlphanumeric(rest[name_len])) name_len += 1;
    const name = rest[0..name_len];

    if (std.ascii.eqlIgnoreCase(name, "br")) return out.append(allocator, '\n');
    const tag: *const Tag = if (std.ascii.eqlIgnoreCase(name, "a")) &link else for (&tags) |*t| {
        if (std.ascii.eqlIgnoreCase(name, t.html)) break t;
    } else return;

    if (!closing) {
        if (tag.block and out.items.len > 0 and out.items[out.items.len - 1] != '\n') try out.append(allocator, '\n');
        if (tag == &link) {
            const href = attribute(rest[name_len..], "href") orelse return;
            try out.appendSlice(allocator, "<a href=\"");
            for (href, 0..) |c, i| switch (c) {
                '"' => try out.appendSlice(allocator, "&quot;"),
                '<' => try out.appendSlice(allocator, "&lt;"),
                '&' => try out.appendSlice(allocator, if (entityLength(href[i..]) > 0) "&" else "&amp;"),
                else => try out.append(allocator, c),
            };
            try out.appendSlice(allocator, "\">");
        } else {
            try out.appendSlice(allocator, tag.open);
        }
        return open.append(allocator, tag);
    }

    var at = open.items.len;
    while (at > 0) : (at -= 1) {
        if (open.items[at - 1] == tag) break;
    } else return;
    while (open.items.len >= at) {
        const inner = open.pop().?;
        try out.appendSlice(allocator, inner.close);
        if (inner.block) try out.append(allocator, '\n');
    }
}

fn attribute(text: []const u8, name: []const u8) ?[]const u8 {
    const at = std.ascii.indexOfIgnoreCase(text, name) orelse return null;
    var rest = std.mem.trimStart(u8, text[at + name.len ..], " ");
    if (rest.len == 0 or rest[0] != '=') return null;
    rest = std.mem.trimStart(u8, rest[1..], " ");
    if (rest.len == 0) return null;
    if (rest[0] == '"' or rest[0] == '\'') {
        const end = std.mem.indexOfScalarPos(u8, rest, 1, rest[0]) orelse return null;
        return rest[1..end];
    }
    return rest[0 .. std.mem.indexOfScalar(u8, rest, ' ') orelse rest.len];
}

/// Length of the entity at the start of `text`, or 0 if the `&` is loose.
fn entityLength(text: []const u8) usize {
    for ([_][]const u8{ "&amp;", "&lt;", "&gt;", "&quot;", "&apos;", "&nbsp;" }) |entity| {
        if (std.mem.startsWith(u8, text, entity)) return entity.len;
    }
    return 0;
}

fn expectMarkup(expected: []const u8, html: []const u8) !void {
    const got = try fromHtml(std.testing.allocator, html);
    defer std.testing.allocator.free(got);
    try std.testing.expectEqualStrings(expected, got);
}

test "html subset becomes balanced markup" {
    try expectMarkup("<b>bold</b> <i>it</i>", "<strong>bold</strong> <em>it</em>");
    try expectMarkup("one\ntwo", "<p>one</p><p>two</p>");
    try expectMarkup("a\nb", "a<br/>b");
    try expectMarkup("<a href=\"https://x.y/?a=1&amp;b=2\">x</a>", "<a class='c' href='https://x.y/?a=1&b=2'>x</a>");
}

test "broken html cannot break the markup" {
    try expectMarkup("<b>open</b>", "<b>open");
    try expectMarkup("stray", "stray</b>");
    try expectMarkup("<b><i>x</i></b>y", "<b><i>x</b>y");
    try expectMarkup("1 &lt; 2 &amp;&amp; 3 &gt; 2 &amp; &lt;", "1 < 2 && 3 > 2 & &lt;");
    try expectMarkup("text", "<blink>text</blink>");
    try expectMarkup("no target", "<a>no target</a>");
}
