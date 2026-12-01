const c = @import("c");
const objc = @import("objc.zig");
const Id = objc.Id;

pub const top_inset: f32 = 28;

pub fn titlebarHeight(window: *c.SDL_Window) f32 {
    const win = nsWindow(window) orelse return top_inset;
    const frame = objc.rect(win, "frame");
    const content = objc.rect(win, "contentLayoutRect");
    const h: f32 = @floatCast(frame.h - content.h);
    return if (h > 10 and h < 80) h else top_inset;
}

pub fn trackMouse(window: *c.SDL_Window) void {
    const win = nsWindow(window) orelse return;
    const view = objc.send(Id, win, "contentView", .{}) orelse return;
    const options: u64 = 0x01 | 0x02 | 0x80 | 0x200;
    const area = objc.send(Id, objc.send(Id, objc.class("NSTrackingArea"), "alloc", .{}), "initWithRect:options:owner:userInfo:", .{ objc.Rect{ .x = 0, .y = 0, .w = 0, .h = 0 }, options, view, @as(Id, null) });
    objc.send(void, view, "addTrackingArea:", .{area});
}

const full_size_content: u64 = 1 << 15;

fn nsWindow(window: *c.SDL_Window) Id {
    return c.SDL_GetPointerProperty(c.SDL_GetWindowProperties(window), c.SDL_PROP_WINDOW_COCOA_WINDOW_POINTER, null);
}

fn titlebar(win: Id) Id {
    const close = objc.send(Id, win, "standardWindowButton:", .{@as(u64, 0)});
    if (close == null) return null;
    return objc.send(Id, close, "superview", .{});
}

pub fn setup(window: *c.SDL_Window) void {
    const win = nsWindow(window) orelse return;
    const mask = objc.send(u64, win, "styleMask", .{});
    if (mask & full_size_content == 0) objc.send(void, win, "setStyleMask:", .{mask | full_size_content});
    objc.send(void, win, "setTitlebarAppearsTransparent:", .{true});
    objc.send(void, win, "setTitleVisibility:", .{@as(i64, 0)});
    objc.send(void, win, "setMovableByWindowBackground:", .{false});
    if (titlebar(win)) |bar| objc.send(void, bar, "setAlphaValue:", .{if (shown) @as(f64, 1) else 0});
}

var shown = false;

pub fn showChrome(window: *c.SDL_Window, visible: bool) void {
    if (visible == shown) return;
    shown = visible;
    const win = nsWindow(window) orelse return;
    const bar = titlebar(win) orelse return;
    const pool = objc.pushPool();
    defer objc.popPool(pool);
    const animator = objc.send(Id, bar, "animator", .{});
    objc.send(void, animator, "setAlphaValue:", .{if (visible) @as(f64, 1) else 0});
}

pub fn activate() void {
    const app = objc.send(Id, objc.class("NSApplication"), "sharedApplication", .{});
    objc.send(void, app, "activateIgnoringOtherApps:", .{true});
}

pub fn startDrag(window: *c.SDL_Window) void {
    const win = nsWindow(window) orelse return;
    const app = objc.send(Id, objc.class("NSApplication"), "sharedApplication", .{});
    const ev = objc.send(Id, app, "currentEvent", .{}) orelse return;
    objc.send(void, win, "performWindowDragWithEvent:", .{ev});
}

pub fn reveal(path: [*:0]const u8) void {
    const pool = objc.pushPool();
    defer objc.popPool(pool);
    const url = objc.send(Id, objc.class("NSURL"), "fileURLWithPath:", .{objc.string(path)});
    const list = objc.send(Id, objc.class("NSArray"), "arrayWithObject:", .{url});
    const ws = objc.send(Id, objc.class("NSWorkspace"), "sharedWorkspace", .{});
    objc.send(void, ws, "activateFileViewerSelectingURLs:", .{list});
}
