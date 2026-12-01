const std = @import("std");
const c = @import("c");
const gl = @import("gl.zig");
const main = @import("main.zig");
const Io = std.Io;

pub fn png(io: Io, gpa: std.mem.Allocator, file: []const u8, w: usize, h: usize, rgba: []const u8) !void {
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(gpa);
    try out.appendSlice(gpa, "\x89PNG\r\n\x1a\n");
    var ihdr: [13]u8 = undefined;
    std.mem.writeInt(u32, ihdr[0..4], @intCast(w), .big);
    std.mem.writeInt(u32, ihdr[4..8], @intCast(h), .big);
    ihdr[8] = 8;
    ihdr[9] = 6;
    ihdr[10] = 0;
    ihdr[11] = 0;
    ihdr[12] = 0;
    try chunk(gpa, &out, "IHDR", &ihdr);
    var raw: std.ArrayList(u8) = .empty;
    defer raw.deinit(gpa);
    const row = w * 4;
    for (0..h) |y| {
        try raw.append(gpa, 0);
        const src = rgba[(h - 1 - y) * row ..][0..row];
        const start = raw.items.len;
        try raw.appendSlice(gpa, src);
        var i: usize = start + 3;
        while (i < raw.items.len) : (i += 4) raw.items[i] = 255;
    }
    var z: std.ArrayList(u8) = .empty;
    defer z.deinit(gpa);
    try z.appendSlice(gpa, &.{ 0x78, 0x01 });
    var pos: usize = 0;
    while (true) {
        const n = @min(raw.items.len - pos, 65535);
        const last = pos + n == raw.items.len;
        try z.append(gpa, @intFromBool(last));
        var hdr: [4]u8 = undefined;
        std.mem.writeInt(u16, hdr[0..2], @intCast(n), .little);
        std.mem.writeInt(u16, hdr[2..4], ~@as(u16, @intCast(n)), .little);
        try z.appendSlice(gpa, &hdr);
        try z.appendSlice(gpa, raw.items[pos..][0..n]);
        pos += n;
        if (last) break;
    }
    var adler: [4]u8 = undefined;
    std.mem.writeInt(u32, &adler, std.hash.Adler32.hash(raw.items), .big);
    try z.appendSlice(gpa, &adler);
    try chunk(gpa, &out, "IDAT", z.items);
    try chunk(gpa, &out, "IEND", "");
    try Io.Dir.cwd().writeFile(io, .{ .sub_path = file, .data = out.items });
}

fn chunk(gpa: std.mem.Allocator, out: *std.ArrayList(u8), kind: *const [4]u8, data: []const u8) !void {
    var len: [4]u8 = undefined;
    std.mem.writeInt(u32, &len, @intCast(data.len), .big);
    try out.appendSlice(gpa, &len);
    try out.appendSlice(gpa, kind);
    try out.appendSlice(gpa, data);
    var crc = std.hash.Crc32.init();
    crc.update(kind);
    crc.update(data);
    var sum: [4]u8 = undefined;
    std.mem.writeInt(u32, &sum, crc.final(), .big);
    try out.appendSlice(gpa, &sum);
}

pub const Driver = struct {
    app: *main.App,
    out: *Io.Writer,
    environ: *std.process.Environ.Map,
    failures: usize = 0,

    fn say(self: *Driver, comptime fmt: []const u8, args: anytype) void {
        self.out.print(fmt ++ "\n", args) catch {};
        self.out.flush() catch {};
    }

    fn expand(self: *Driver, word: []const u8, buf: []u8) []const u8 {
        var w: Io.Writer = .fixed(buf);
        var i: usize = 0;
        while (i < word.len) {
            if (word[i] == '$') {
                var j = i + 1;
                const braced = j < word.len and word[j] == '{';
                if (braced) j += 1;
                const start = j;
                while (j < word.len and (std.ascii.isAlphanumeric(word[j]) or word[j] == '_')) j += 1;
                w.writeAll(self.environ.get(word[start..j]) orelse "") catch {};
                if (braced and j < word.len) j += 1;
                i = j;
                continue;
            }
            w.writeByte(word[i]) catch {};
            i += 1;
        }
        return w.buffered();
    }

    fn push(self: *Driver, ev: *c.SDL_Event) void {
        _ = self;
        _ = c.SDL_PushEvent(ev);
    }

    fn mouse(self: *Driver, kind: u32, x: f32, y: f32, clicks: u8) void {
        var ev: c.SDL_Event = std.mem.zeroes(c.SDL_Event);
        ev.type = kind;
        const id = c.SDL_GetWindowID(self.app.window);
        if (kind == c.SDL_EVENT_MOUSE_MOTION) {
            ev.motion.windowID = id;
            ev.motion.x = x;
            ev.motion.y = y;
        } else {
            ev.button.windowID = id;
            ev.button.button = c.SDL_BUTTON_LEFT;
            ev.button.down = kind == c.SDL_EVENT_MOUSE_BUTTON_DOWN;
            ev.button.clicks = clicks;
            ev.button.x = x;
            ev.button.y = y;
        }
        self.push(&ev);
        self.app.pump(0);
    }

    fn key(self: *Driver, spec: []const u8) void {
        var mods: u16 = 0;
        var name = spec;
        while (std.mem.findScalar(u8, name, '+')) |i| {
            if (i == 0) break;
            const m = name[0..i];
            if (std.ascii.eqlIgnoreCase(m, "cmd")) mods |= c.SDL_KMOD_GUI;
            if (std.ascii.eqlIgnoreCase(m, "ctrl")) mods |= c.SDL_KMOD_CTRL;
            if (std.ascii.eqlIgnoreCase(m, "shift")) mods |= c.SDL_KMOD_SHIFT;
            name = name[i + 1 ..];
        }
        if (std.ascii.eqlIgnoreCase(name, "esc")) name = "Escape";
        var buf: [64]u8 = undefined;
        const z = std.mem.printSentinel(&buf, "{s}", .{name}, 0) catch return;
        const k = c.SDL_GetKeyFromName(z.ptr);
        if (k == c.SDLK_UNKNOWN) return self.fail("unknown key {s}", .{name});
        var ev: c.SDL_Event = std.mem.zeroes(c.SDL_Event);
        ev.type = c.SDL_EVENT_KEY_DOWN;
        ev.key.windowID = c.SDL_GetWindowID(self.app.window);
        ev.key.key = k;
        ev.key.mod = mods;
        ev.key.down = true;
        self.push(&ev);
        ev.type = c.SDL_EVENT_KEY_UP;
        ev.key.down = false;
        self.push(&ev);
        self.app.pump(0);
    }

    fn fail(self: *Driver, comptime fmt: []const u8, args: anytype) void {
        self.failures += 1;
        self.say("FAIL " ++ fmt, args);
    }

    fn wait(self: *Driver, ms: u64) void {
        const end = c.SDL_GetTicks() + ms;
        while (!self.app.quit) {
            const t = c.SDL_GetTicks();
            if (t >= end) break;
            self.app.pump(@intCast(end - t));
        }
    }

    fn check(self: *Driver, cond: []const u8, buf: []u8) ?bool {
        const ops = "<>=~";
        const at = std.mem.findAny(u8, cond, ops) orelse return null;
        const k = cond[0..at];
        const op = cond[at];
        const want = cond[at + 1 ..];
        const got = self.app.stateValue(k, buf) orelse return null;
        const g = std.fmt.parseFloat(f64, got) catch return op == '=' and std.mem.eql(u8, got, want);
        const w = std.fmt.parseFloat(f64, want) catch return op == '=' and std.mem.eql(u8, got, want);
        if (op == '=') return g == w;
        return switch (op) {
            '<' => g < w,
            '>' => g > w,
            else => @abs(g - w) <= @max(0.02 * @abs(w), 0.01),
        };
    }

    fn expect(self: *Driver, conds: []const []const u8, timeout: u64) void {
        const end = c.SDL_GetTicks() + timeout;
        var buf: [512]u8 = undefined;
        while (true) {
            var all = true;
            var bad: []const u8 = "";
            for (conds) |cond| {
                const ok = self.check(cond, &buf) orelse {
                    self.fail("bad condition {s}", .{cond});
                    return;
                };
                if (!ok) {
                    all = false;
                    bad = cond;
                    break;
                }
            }
            if (all) {
                self.say("ok {s}", .{conds[0]});
                return;
            }
            const t = c.SDL_GetTicks();
            if (t >= end or self.app.quit) {
                const k = bad[0 .. std.mem.findAny(u8, bad, "<>=~") orelse bad.len];
                self.fail("{s} (got {s}={s})", .{ bad, k, self.app.stateValue(k, &buf) orelse "?" });
                return;
            }
            self.app.pump(@intCast(@min(end - t, 20)));
        }
    }

    fn shot(self: *Driver, file: []const u8) void {
        const app = self.app;
        app.dirty = true;
        app.pump(0);
        var w: c_int = 0;
        var h: c_int = 0;
        _ = c.SDL_GetWindowSizeInPixels(app.window, &w, &h);
        const px = app.gpa.alloc(u8, @intCast(w * h * 4)) catch return;
        defer app.gpa.free(px);
        gl.f.BindFramebuffer(c.GL_READ_FRAMEBUFFER, app.r.target);
        gl.f.PixelStorei(c.GL_PACK_ALIGNMENT, 1);
        gl.f.ReadPixels(0, 0, w, h, c.GL_RGBA, c.GL_UNSIGNED_BYTE, px.ptr);
        if (std.fs.path.dirname(file)) |d| Io.Dir.cwd().createDirPath(app.io, d) catch {};
        png(app.io, app.gpa, file, @intCast(w), @intCast(h), px) catch |e| return self.fail("shot {s}: {s}", .{ file, @errorName(e) });
        self.say("shot {s} {d}x{d}", .{ file, w, h });
    }

    fn line(self: *Driver, text: []const u8) void {
        const trimmed = std.mem.trim(u8, text, " \t\r");
        if (trimmed.len == 0 or trimmed[0] == '#') return;
        var words: [16][]const u8 = undefined;
        var bufs: [16][1024]u8 = undefined;
        var n: usize = 0;
        var it = std.mem.tokenizeAny(u8, trimmed, " \t");
        while (it.next()) |w| {
            if (n == words.len) break;
            words[n] = self.expand(w, &bufs[n]);
            n += 1;
        }
        var expanded: [16][]const u8 = undefined;
        var xy: [16][32]u8 = undefined;
        var m: usize = 0;
        for (words[0..n], 0..) |w, i| {
            if (i > 0 and w.len > 1 and w[0] == '@' and m + 2 <= expanded.len) {
                const pt = self.app.point(w[1..]) orelse return self.fail("no target {s}", .{w});
                expanded[m] = std.mem.print(&xy[m], "{d}", .{pt[0]}) catch return;
                expanded[m + 1] = std.mem.print(&xy[m + 1], "{d}", .{pt[1]}) catch return;
                m += 2;
            } else if (m < expanded.len) {
                expanded[m] = w;
                m += 1;
            }
        }
        @memcpy(words[0..m], expanded[0..m]);
        n = m;
        const cmd = words[0];
        const args = words[1..n];
        const num = struct {
            fn f(s: []const u8) f32 {
                return std.fmt.parseFloat(f32, s) catch 0;
            }
        }.f;
        if (std.mem.eql(u8, cmd, "open") and n == 2) {
            self.app.open(args[0]);
        } else if (std.mem.eql(u8, cmd, "drop") and n == 2) {
            var ev: c.SDL_Event = std.mem.zeroes(c.SDL_Event);
            ev.type = c.SDL_EVENT_DROP_FILE;
            ev.drop.windowID = c.SDL_GetWindowID(self.app.window);
            ev.drop.data = c.SDL_strdup((std.mem.printSentinel(&bufs[15], "{s}", .{args[0]}, 0) catch return).ptr);
            self.push(&ev);
            self.app.pump(0);
        } else if (std.mem.eql(u8, cmd, "wait") and n == 2) {
            self.wait(@intFromFloat(num(args[0])));
        } else if (std.mem.eql(u8, cmd, "move") and n == 3) {
            self.mouse(c.SDL_EVENT_MOUSE_MOTION, num(args[0]), num(args[1]), 0);
        } else if (std.mem.eql(u8, cmd, "down") and n == 3) {
            self.mouse(c.SDL_EVENT_MOUSE_BUTTON_DOWN, num(args[0]), num(args[1]), 1);
        } else if (std.mem.eql(u8, cmd, "up") and n == 3) {
            self.mouse(c.SDL_EVENT_MOUSE_BUTTON_UP, num(args[0]), num(args[1]), 1);
        } else if (std.mem.eql(u8, cmd, "click") and n == 3) {
            self.mouse(c.SDL_EVENT_MOUSE_MOTION, num(args[0]), num(args[1]), 0);
            self.mouse(c.SDL_EVENT_MOUSE_BUTTON_DOWN, num(args[0]), num(args[1]), 1);
            self.mouse(c.SDL_EVENT_MOUSE_BUTTON_UP, num(args[0]), num(args[1]), 1);
        } else if (std.mem.eql(u8, cmd, "dbl") and n == 3) {
            self.mouse(c.SDL_EVENT_MOUSE_BUTTON_DOWN, num(args[0]), num(args[1]), 1);
            self.mouse(c.SDL_EVENT_MOUSE_BUTTON_UP, num(args[0]), num(args[1]), 1);
            self.mouse(c.SDL_EVENT_MOUSE_BUTTON_DOWN, num(args[0]), num(args[1]), 2);
            self.mouse(c.SDL_EVENT_MOUSE_BUTTON_UP, num(args[0]), num(args[1]), 2);
        } else if (std.mem.eql(u8, cmd, "drag") and n == 5) {
            const x0 = num(args[0]);
            const y0 = num(args[1]);
            const x1 = num(args[2]);
            const y1 = num(args[3]);
            self.mouse(c.SDL_EVENT_MOUSE_MOTION, x0, y0, 0);
            self.mouse(c.SDL_EVENT_MOUSE_BUTTON_DOWN, x0, y0, 1);
            for (1..9) |i| {
                const k: f32 = @as(f32, @floatFromInt(i)) / 8;
                self.mouse(c.SDL_EVENT_MOUSE_MOTION, x0 + (x1 - x0) * k, y0 + (y1 - y0) * k, 0);
            }
            self.mouse(c.SDL_EVENT_MOUSE_BUTTON_UP, x1, y1, 1);
        } else if (std.mem.eql(u8, cmd, "leave") and n == 1) {
            var ev: c.SDL_Event = std.mem.zeroes(c.SDL_Event);
            ev.type = c.SDL_EVENT_WINDOW_MOUSE_LEAVE;
            ev.window.windowID = c.SDL_GetWindowID(self.app.window);
            self.push(&ev);
            self.app.pump(0);
        } else if (std.mem.eql(u8, cmd, "key") and n == 2) {
            self.key(args[0]);
        } else if (std.mem.eql(u8, cmd, "resize") and n == 3) {
            _ = c.SDL_SetWindowSize(self.app.window, @intFromFloat(num(args[0])), @intFromFloat(num(args[1])));
            _ = c.SDL_SyncWindow(self.app.window);
            self.app.pump(0);
        } else if (std.mem.eql(u8, cmd, "shot") and n == 2) {
            self.shot(args[0]);
        } else if (std.mem.eql(u8, cmd, "state") and n == 1) {
            var buf: [2048]u8 = undefined;
            self.say("state {s}", .{self.app.stateLine(&buf)});
        } else if (std.mem.eql(u8, cmd, "expect") and n >= 2) {
            self.expect(args, 0);
        } else if (std.mem.eql(u8, cmd, "waitfor") and n >= 3) {
            self.expect(args[0 .. args.len - 1], @intFromFloat(num(args[args.len - 1])));
        } else if (std.mem.eql(u8, cmd, "mark") and n == 1) {
            self.app.mark();
        } else if (std.mem.eql(u8, cmd, "nowplaying") and n == 1) {
            var buf: [512]u8 = undefined;
            self.say("nowplaying {s}", .{self.app.nowPlaying(&buf)});
        } else if (std.mem.eql(u8, cmd, "cache") and n == 2) {
            self.app.useCache(args[0]);
        } else if (std.mem.eql(u8, cmd, "quit") and n == 1) {
            self.app.quit = true;
        } else {
            self.fail("unknown command: {s}", .{trimmed});
        }
    }

    pub fn run(self: *Driver, script: []const u8) void {
        var lines = std.mem.splitScalar(u8, script, '\n');
        var no: usize = 0;
        while (lines.next()) |l| {
            no += 1;
            if (self.app.quit) {
                const rest = std.mem.trim(u8, l, " \t\r");
                if (rest.len > 0 and rest[0] != '#' and !std.mem.eql(u8, rest, "quit")) self.fail("app quit before line {d}: {s}", .{ no, rest });
                break;
            }
            self.line(l);
        }
        self.say("{s} {d} failure(s)", .{ if (self.failures == 0) "done" else "FAILED", self.failures });
    }
};
