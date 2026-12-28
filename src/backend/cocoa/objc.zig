//! The Objective-C runtime, and AppKit types that cross it by value. A module
//! of its own ("objc" in build.zig), so that the native tests can use it.

const std = @import("std");
const builtin = @import("builtin");

/// An object that exists. A nullable one is `Id`.
pub const Obj = *anyopaque;
pub const Id = ?*anyopaque;
pub const Sel = ?*anyopaque;
pub const Class = ?*anyopaque;
const Ivar = ?*anyopaque;

pub const Point = extern struct { x: f64 = 0, y: f64 = 0 };
pub const Size = extern struct { w: f64 = 0, h: f64 = 0 };
pub const Rect = extern struct { x: f64 = 0, y: f64 = 0, w: f64 = 0, h: f64 = 0 };
pub const Range = extern struct { at: u64, len: u64 };

extern fn objc_getClass(name: [*:0]const u8) Class;
extern fn sel_registerName(name: [*:0]const u8) Sel;
extern fn objc_msgSend() void;
/// Returns structs over 16 bytes, on x86_64 only.
extern fn objc_msgSend_stret() void;
extern fn objc_msgSendSuper() void;
extern fn objc_allocateClassPair(superclass: Class, name: [*:0]const u8, extra_bytes: usize) Class;
extern fn objc_registerClassPair(class: Class) void;
extern fn class_addMethod(class: Class, name: Sel, imp: *const anyopaque, types: [*:0]const u8) i8;
extern fn class_addIvar(class: Class, name: [*:0]const u8, size: usize, alignment: u8, types: [*:0]const u8) i8;
extern fn class_getInstanceVariable(class: Class, name: [*:0]const u8) Ivar;
extern fn object_getIvar(object: Id, ivar: Ivar) Id;
extern fn object_setIvar(object: Id, ivar: Ivar, value: Id) void;

pub fn class(name: [*:0]const u8) Obj {
    return objc_getClass(name) orelse std.debug.panic("AppKit has no class {s}", .{name});
}

pub fn sel(name: [*:0]const u8) Sel {
    return sel_registerName(name);
}

/// The C type an argument is passed as. Literals become NSInteger or CGFloat.
fn Arg(comptime T: type) type {
    return switch (@typeInfo(T)) {
        .comptime_int => i64,
        .comptime_float => f64,
        .bool => i8,
        .null => Id,
        .optional, .pointer => Id,
        else => T,
    };
}

fn arg(value: anytype) Arg(@TypeOf(value)) {
    return switch (@typeInfo(@TypeOf(value))) {
        .bool => @intFromBool(value),
        .pointer => @ptrCast(@constCast(value)),
        .optional => if (value) |some| @ptrCast(@constCast(some)) else null,
        else => value,
    };
}

/// `[target selector]`. `args` is a tuple; `R` must be the exact return type,
/// except that `bool` stands for BOOL.
pub fn send(comptime R: type, target: Id, selector: [*:0]const u8, args: anytype) R {
    const C = if (R == bool) i8 else R;
    const large = @sizeOf(C) > 16 and builtin.cpu.arch == .x86_64;
    const entry = if (large) &objc_msgSend_stret else &objc_msgSend;
    const result = call(C, entry, target, sel(selector), args);
    return if (R == bool) result != 0 else result;
}

/// `[super selector]` in a method of a class made with `subclass`.
pub fn super(comptime R: type, target: Obj, superclass: [*:0]const u8, selector: [*:0]const u8, args: anytype) R {
    const Super = extern struct { receiver: Obj, class: Class };
    const C = if (R == bool) i8 else R;
    comptime std.debug.assert(@sizeOf(C) <= 16);
    const to: Super = .{ .receiver = target, .class = class(superclass) };
    const result = call(C, &objc_msgSendSuper, @constCast(&to), sel(selector), args);
    return if (R == bool) result != 0 else result;
}

fn call(comptime C: type, entry: *const fn () callconv(.c) void, target: Id, selector: Sel, args: anytype) C {
    const A = @TypeOf(args);
    const a = args;
    switch (args.len) {
        0 => return @as(*const fn (Id, Sel) callconv(.c) C, @ptrCast(entry))(target, selector),
        1 => return @as(*const fn (Id, Sel, At(A, 0)) callconv(.c) C, @ptrCast(entry))(target, selector, arg(a[0])),
        2 => return @as(*const fn (Id, Sel, At(A, 0), At(A, 1)) callconv(.c) C, @ptrCast(entry))(target, selector, arg(a[0]), arg(a[1])),
        3 => return @as(*const fn (Id, Sel, At(A, 0), At(A, 1), At(A, 2)) callconv(.c) C, @ptrCast(entry))(target, selector, arg(a[0]), arg(a[1]), arg(a[2])),
        4 => return @as(*const fn (Id, Sel, At(A, 0), At(A, 1), At(A, 2), At(A, 3)) callconv(.c) C, @ptrCast(entry))(target, selector, arg(a[0]), arg(a[1]), arg(a[2]), arg(a[3])),
        5 => return @as(*const fn (Id, Sel, At(A, 0), At(A, 1), At(A, 2), At(A, 3), At(A, 4)) callconv(.c) C, @ptrCast(entry))(target, selector, arg(a[0]), arg(a[1]), arg(a[2]), arg(a[3]), arg(a[4])),
        6 => return @as(*const fn (Id, Sel, At(A, 0), At(A, 1), At(A, 2), At(A, 3), At(A, 4), At(A, 5)) callconv(.c) C, @ptrCast(entry))(target, selector, arg(a[0]), arg(a[1]), arg(a[2]), arg(a[3]), arg(a[4]), arg(a[5])),
        7 => return @as(*const fn (Id, Sel, At(A, 0), At(A, 1), At(A, 2), At(A, 3), At(A, 4), At(A, 5), At(A, 6)) callconv(.c) C, @ptrCast(entry))(target, selector, arg(a[0]), arg(a[1]), arg(a[2]), arg(a[3]), arg(a[4]), arg(a[5]), arg(a[6])),
        9 => return @as(*const fn (Id, Sel, At(A, 0), At(A, 1), At(A, 2), At(A, 3), At(A, 4), At(A, 5), At(A, 6), At(A, 7), At(A, 8)) callconv(.c) C, @ptrCast(entry))(target, selector, arg(a[0]), arg(a[1]), arg(a[2]), arg(a[3]), arg(a[4]), arg(a[5]), arg(a[6]), arg(a[7]), arg(a[8])),
        10 => return @as(*const fn (Id, Sel, At(A, 0), At(A, 1), At(A, 2), At(A, 3), At(A, 4), At(A, 5), At(A, 6), At(A, 7), At(A, 8), At(A, 9)) callconv(.c) C, @ptrCast(entry))(target, selector, arg(a[0]), arg(a[1]), arg(a[2]), arg(a[3]), arg(a[4]), arg(a[5]), arg(a[6]), arg(a[7]), arg(a[8]), arg(a[9])),
        else => @compileError("add this argument count"),
    }
}

fn At(comptime Tuple: type, comptime index: usize) type {
    return Arg(@typeInfo(Tuple).@"struct".fields[index].type);
}

pub fn responds(target: Id, selector: [*:0]const u8) bool {
    return send(bool, target, "respondsToSelector:", .{sel(selector)});
}

pub fn isKind(target: Id, class_name: [*:0]const u8) bool {
    return target != null and send(bool, target, "isKindOfClass:", .{class(class_name)});
}

/// `[[[class alloc] init] autorelease]`: whoever adds it somewhere keeps it.
pub fn make(class_name: [*:0]const u8) Obj {
    const object = send(Id, send(Id, class(class_name), "alloc", .{}), "init", .{});
    return send(Id, object, "autorelease", .{}).?;
}

pub fn retain(object: Obj) void {
    _ = send(Id, object, "retain", .{});
}

pub fn release(object: Id) void {
    send(void, object, "release", .{});
}

/// An autoreleased NSString.
pub fn string(text: []const u8) Obj {
    const utf8 = 4;
    const made = send(Id, send(Id, class("NSString"), "alloc", .{}), "initWithBytes:length:encoding:", .{ text.ptr, @as(u64, text.len), @as(u64, utf8) });
    // Null for text that is not UTF-8.
    return send(Id, made orelse return string("?"), "autorelease", .{}).?;
}

/// The text of an NSString, valid until the pool around the caller drains.
pub fn slice(text: Id) [:0]const u8 {
    const bytes = send(?[*:0]const u8, text, "UTF8String", .{}) orelse return "";
    return std.mem.span(bytes);
}

const context_name = "zigui";
pub const Method = struct { [*:0]const u8, *const anyopaque, [*:0]const u8 };

/// Defines a class whose instances carry a context pointer. Classes outlive
/// an `App`, so a second one finds them already there.
pub fn subclass(superclass: [*:0]const u8, name: [*:0]const u8, methods: []const Method) void {
    if (objc_getClass(name) != null) return;
    const made = objc_allocateClassPair(class(superclass), name, 0) orelse @panic("objc_allocateClassPair failed");
    _ = class_addIvar(made, context_name, @sizeOf(usize), std.math.log2_int(usize, @alignOf(usize)), "^v");
    for (methods) |method| _ = class_addMethod(made, sel(method[0]), method[1], method[2]);
    objc_registerClassPair(made);
}

pub fn setContext(object: Obj, class_name: [*:0]const u8, context: ?*anyopaque) void {
    object_setIvar(object, class_getInstanceVariable(class(class_name), context_name), context);
}

pub fn getContext(comptime T: type, object: Obj, class_name: [*:0]const u8) ?*T {
    const raw = object_getIvar(object, class_getInstanceVariable(class(class_name), context_name));
    return @ptrCast(@alignCast(raw orelse return null));
}
