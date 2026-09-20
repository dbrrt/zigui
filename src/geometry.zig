pub const Size = struct {
    width: u32,
    height: u32,
};

pub const Point = struct {
    x: i32,
    y: i32,
};

pub const Rect = struct {
    origin: Point,
    size: Size,
};
