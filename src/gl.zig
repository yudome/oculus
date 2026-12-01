const std = @import("std");
const c = @import("c");

fn Proc(comptime name: []const u8) type {
    const upper = comptime blk: {
        @setEvalBranchQuota(10000);
        var buf: [name.len]u8 = undefined;
        _ = std.ascii.upperString(&buf, name);
        break :blk buf;
    };
    const pfn = "PFNGL" ++ upper ++ "PROC";
    if (@hasDecl(c, pfn)) return @typeInfo(@field(c, pfn)).optional.child;
    return *const @TypeOf(@field(c, "gl" ++ name));
}

pub const Api = struct {
    Viewport: Proc("Viewport"),
    Clear: Proc("Clear"),
    ClearColor: Proc("ClearColor"),
    Enable: Proc("Enable"),
    Disable: Proc("Disable"),
    BlendFunc: Proc("BlendFunc"),
    GenTextures: Proc("GenTextures"),
    DeleteTextures: Proc("DeleteTextures"),
    BindTexture: Proc("BindTexture"),
    TexImage2D: Proc("TexImage2D"),
    TexSubImage2D: Proc("TexSubImage2D"),
    TexParameteri: Proc("TexParameteri"),
    PixelStorei: Proc("PixelStorei"),
    DrawArrays: Proc("DrawArrays"),
    ActiveTexture: Proc("ActiveTexture"),
    CreateShader: Proc("CreateShader"),
    ShaderSource: Proc("ShaderSource"),
    CompileShader: Proc("CompileShader"),
    GetShaderiv: Proc("GetShaderiv"),
    GetShaderInfoLog: Proc("GetShaderInfoLog"),
    CreateProgram: Proc("CreateProgram"),
    AttachShader: Proc("AttachShader"),
    LinkProgram: Proc("LinkProgram"),
    GetProgramiv: Proc("GetProgramiv"),
    GetProgramInfoLog: Proc("GetProgramInfoLog"),
    DeleteShader: Proc("DeleteShader"),
    UseProgram: Proc("UseProgram"),
    GetUniformLocation: Proc("GetUniformLocation"),
    Uniform1i: Proc("Uniform1i"),
    Uniform2f: Proc("Uniform2f"),
    GenVertexArrays: Proc("GenVertexArrays"),
    BindVertexArray: Proc("BindVertexArray"),
    GenBuffers: Proc("GenBuffers"),
    BindBuffer: Proc("BindBuffer"),
    BufferData: Proc("BufferData"),
    EnableVertexAttribArray: Proc("EnableVertexAttribArray"),
    VertexAttribPointer: Proc("VertexAttribPointer"),
    GenFramebuffers: Proc("GenFramebuffers"),
    DeleteFramebuffers: Proc("DeleteFramebuffers"),
    BindFramebuffer: Proc("BindFramebuffer"),
    FramebufferTexture2D: Proc("FramebufferTexture2D"),
    BlitFramebuffer: Proc("BlitFramebuffer"),
    ReadPixels: Proc("ReadPixels"),
};

pub var f: Api = undefined;

pub fn load() !void {
    inline for (@typeInfo(Api).@"struct".field_names) |name| {
        const ptr = c.SDL_GL_GetProcAddress("gl" ++ name) orelse {
            std.log.err("missing gl{s}", .{name});
            return error.GlMissing;
        };
        @field(f, name) = @ptrCast(ptr);
    }
}

pub fn procAddress(_: ?*anyopaque, name: [*c]const u8) callconv(.c) ?*anyopaque {
    return @ptrCast(@constCast(c.SDL_GL_GetProcAddress(name)));
}

fn compile(kind: c.GLenum, src: [*:0]const u8) !c.GLuint {
    const s = f.CreateShader(kind);
    const list = [_][*c]const u8{src};
    f.ShaderSource(s, 1, &list, null);
    f.CompileShader(s);
    var ok: c.GLint = 0;
    f.GetShaderiv(s, c.GL_COMPILE_STATUS, &ok);
    if (ok == 0) {
        var log: [2048]u8 = undefined;
        var len: c.GLsizei = 0;
        f.GetShaderInfoLog(s, log.len, &len, &log);
        std.log.err("shader: {s}", .{log[0..@intCast(len)]});
        return error.Shader;
    }
    return s;
}

pub fn program(vs: [*:0]const u8, fs: [*:0]const u8) !c.GLuint {
    const v = try compile(c.GL_VERTEX_SHADER, vs);
    const fr = try compile(c.GL_FRAGMENT_SHADER, fs);
    const p = f.CreateProgram();
    f.AttachShader(p, v);
    f.AttachShader(p, fr);
    f.LinkProgram(p);
    f.DeleteShader(v);
    f.DeleteShader(fr);
    var ok: c.GLint = 0;
    f.GetProgramiv(p, c.GL_LINK_STATUS, &ok);
    if (ok == 0) {
        var log: [2048]u8 = undefined;
        var len: c.GLsizei = 0;
        f.GetProgramInfoLog(p, log.len, &len, &log);
        std.log.err("link: {s}", .{log[0..@intCast(len)]});
        return error.Shader;
    }
    return p;
}

pub fn texture(w: i32, h: i32, internal: c.GLenum, format: c.GLenum, data: ?*const anyopaque) c.GLuint {
    var t: c.GLuint = 0;
    f.GenTextures(1, &t);
    f.BindTexture(c.GL_TEXTURE_2D, t);
    f.TexParameteri(c.GL_TEXTURE_2D, c.GL_TEXTURE_MIN_FILTER, c.GL_LINEAR);
    f.TexParameteri(c.GL_TEXTURE_2D, c.GL_TEXTURE_MAG_FILTER, c.GL_LINEAR);
    f.TexParameteri(c.GL_TEXTURE_2D, c.GL_TEXTURE_WRAP_S, c.GL_CLAMP_TO_EDGE);
    f.TexParameteri(c.GL_TEXTURE_2D, c.GL_TEXTURE_WRAP_T, c.GL_CLAMP_TO_EDGE);
    f.PixelStorei(c.GL_UNPACK_ALIGNMENT, 1);
    f.TexImage2D(c.GL_TEXTURE_2D, 0, @intCast(internal), w, h, 0, format, c.GL_UNSIGNED_BYTE, data);
    return t;
}

pub const Mode = enum(u8) { solid = 0, glyph = 1, image = 2, frost = 3 };

pub const Color = struct {
    r: f32,
    g: f32,
    b: f32,
    a: f32,

    pub fn rgba(r: f32, g: f32, b: f32, a: f32) Color {
        return .{ .r = r, .g = g, .b = b, .a = a };
    }

    pub fn white(a: f32) Color {
        return .{ .r = 1, .g = 1, .b = 1, .a = a };
    }

    pub fn black(a: f32) Color {
        return .{ .r = 0, .g = 0, .b = 0, .a = a };
    }

    pub fn fade(self: Color, k: f32) Color {
        return .{ .r = self.r, .g = self.g, .b = self.b, .a = self.a * k };
    }
};

pub const Rect = struct {
    x: f32,
    y: f32,
    w: f32,
    h: f32,

    pub fn contains(self: Rect, px: f32, py: f32) bool {
        return px >= self.x and px < self.x + self.w and py >= self.y and py < self.y + self.h;
    }

    pub fn inset(self: Rect, d: f32) Rect {
        return .{ .x = self.x + d, .y = self.y + d, .w = self.w - 2 * d, .h = self.h - 2 * d };
    }

    pub fn cx(self: Rect) f32 {
        return self.x + self.w / 2;
    }

    pub fn cy(self: Rect) f32 {
        return self.y + self.h / 2;
    }
};

const Vertex = extern struct {
    x: f32,
    y: f32,
    u: f32,
    v: f32,
    r: f32,
    g: f32,
    b: f32,
    a: f32,
    lx: f32,
    ly: f32,
    hw: f32,
    hh: f32,
    radius: f32,
    mode: f32,
};

const ui_vs =
    \\#version 330 core
    \\layout(location=0) in vec2 pos;
    \\layout(location=1) in vec2 uv;
    \\layout(location=2) in vec4 color;
    \\layout(location=3) in vec4 rect;
    \\layout(location=4) in vec2 extra;
    \\uniform vec2 view;
    \\out vec2 v_uv;
    \\out vec4 v_color;
    \\out vec4 v_rect;
    \\out vec2 v_extra;
    \\void main() {
    \\  v_uv = uv; v_color = color; v_rect = rect; v_extra = extra;
    \\  gl_Position = vec4(pos.x / view.x * 2.0 - 1.0, 1.0 - pos.y / view.y * 2.0, 0.0, 1.0);
    \\}
;

const ui_fs =
    \\#version 330 core
    \\in vec2 v_uv;
    \\in vec4 v_color;
    \\in vec4 v_rect;
    \\in vec2 v_extra;
    \\uniform sampler2D tex;
    \\uniform sampler2D blur;
    \\uniform vec2 fb;
    \\uniform vec2 blur_uv;
    \\out vec4 o;
    \\float sdf(vec2 p, vec2 b, float r) {
    \\  vec2 q = abs(p) - b + r;
    \\  return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
    \\}
    \\void main() {
    \\  int mode = int(v_extra.y + 0.5);
    \\  float d = sdf(v_rect.xy, v_rect.zw, v_extra.x);
    \\  float aa = max(fwidth(d), 1e-4);
    \\  float mask = clamp(0.5 - d / aa, 0.0, 1.0);
    \\  vec4 col = v_color;
    \\  if (mode == 1) {
    \\    col.a *= texture(tex, v_uv).r;
    \\    mask = 1.0;
    \\  } else if (mode == 2) {
    \\    vec4 t = texture(tex, v_uv);
    \\    col = vec4(t.rgb, 1.0) * v_color;
    \\  } else if (mode == 3) {
    \\    vec3 b = texture(blur, gl_FragCoord.xy / fb * blur_uv).rgb;
    \\    float l = dot(b, vec3(0.299, 0.587, 0.114));
    \\    b = mix(vec3(l), b, 1.25);
    \\    vec3 tint = mix(b, v_color.rgb, v_uv.x);
    \\    float edge = clamp(1.0 + d / aa, 0.0, 1.0);
    \\    tint = mix(tint, vec3(1.0), 0.14 * edge);
    \\    col = vec4(tint, v_color.a);
    \\  }
    \\  float a = col.a * mask;
    \\  o = vec4(col.rgb * a, a);
    \\}
;

const blur_vs =
    \\#version 330 core
    \\uniform vec2 scale;
    \\out vec2 v_uv;
    \\void main() {
    \\  vec2 p = vec2(float((gl_VertexID << 1) & 2), float(gl_VertexID & 2));
    \\  v_uv = p * scale;
    \\  gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0);
    \\}
;

const blur_fs =
    \\#version 330 core
    \\in vec2 v_uv;
    \\uniform sampler2D src;
    \\uniform vec2 dir;
    \\uniform vec2 scale;
    \\uniform vec2 texel;
    \\out vec4 o;
    \\vec3 at(vec2 uv) { return texture(src, clamp(uv, texel * 0.5, scale - texel * 0.5)).rgb; }
    \\void main() {
    \\  vec3 s = at(v_uv) * 0.2270270270;
    \\  s += at(v_uv + dir * 1.3846153846) * 0.3162162162;
    \\  s += at(v_uv - dir * 1.3846153846) * 0.3162162162;
    \\  s += at(v_uv + dir * 3.2307692308) * 0.0702702703;
    \\  s += at(v_uv - dir * 3.2307692308) * 0.0702702703;
    \\  o = vec4(s, 1.0);
    \\}
;

pub const Target = struct {
    fbo: c.GLuint = 0,
    tex: c.GLuint = 0,
    w: i32 = 0,
    h: i32 = 0,

    pub fn ensure(self: *Target, need_w: i32, need_h: i32) void {
        if (self.fbo != 0 and self.w >= need_w and self.h >= need_h) return;
        const w = std.mem.alignForward(i32, @max(need_w, self.w), 256);
        const h = std.mem.alignForward(i32, @max(need_h, self.h), 256);
        if (self.fbo != 0) {
            f.DeleteFramebuffers(1, &self.fbo);
            f.DeleteTextures(1, &self.tex);
        }
        self.w = w;
        self.h = h;
        self.tex = texture(w, h, c.GL_RGBA8, c.GL_RGBA, null);
        f.GenFramebuffers(1, &self.fbo);
        f.BindFramebuffer(c.GL_FRAMEBUFFER, self.fbo);
        f.FramebufferTexture2D(c.GL_FRAMEBUFFER, c.GL_COLOR_ATTACHMENT0, c.GL_TEXTURE_2D, self.tex, 0);
    }
};

pub const Renderer = struct {
    ui: c.GLuint,
    blur: c.GLuint,
    vao: c.GLuint,
    vbo: c.GLuint,
    u_view: c.GLint,
    u_fb: c.GLint,
    u_dir: c.GLint,
    u_scale: c.GLint,
    u_texel: c.GLint,
    u_blur_uv: c.GLint,
    blur_uv: [2]f32 = .{ 1, 1 },
    white: c.GLuint,
    verts: [4096]Vertex = undefined,
    count: usize = 0,
    tex: c.GLuint = 0,
    view_w: f32 = 1,
    view_h: f32 = 1,
    fb_w: i32 = 1,
    fb_h: i32 = 1,
    target: c.GLuint = 0,
    half: Target = .{},
    quarter: Target = .{},
    pong: Target = .{},

    pub fn init() !Renderer {
        var r: Renderer = .{
            .ui = try program(ui_vs, ui_fs),
            .blur = try program(blur_vs, blur_fs),
            .vao = 0,
            .vbo = 0,
            .u_view = 0,
            .u_fb = 0,
            .u_dir = 0,
            .u_scale = 0,
            .u_texel = 0,
            .u_blur_uv = 0,
            .white = 0,
        };
        r.u_view = f.GetUniformLocation(r.ui, "view");
        r.u_fb = f.GetUniformLocation(r.ui, "fb");
        r.u_dir = f.GetUniformLocation(r.blur, "dir");
        r.u_scale = f.GetUniformLocation(r.blur, "scale");
        r.u_texel = f.GetUniformLocation(r.blur, "texel");
        r.u_blur_uv = f.GetUniformLocation(r.ui, "blur_uv");
        f.UseProgram(r.ui);
        f.Uniform1i(f.GetUniformLocation(r.ui, "tex"), 0);
        f.Uniform1i(f.GetUniformLocation(r.ui, "blur"), 1);
        f.UseProgram(r.blur);
        f.Uniform1i(f.GetUniformLocation(r.blur, "src"), 0);
        f.GenVertexArrays(1, &r.vao);
        f.BindVertexArray(r.vao);
        f.GenBuffers(1, &r.vbo);
        f.BindBuffer(c.GL_ARRAY_BUFFER, r.vbo);
        const stride = @sizeOf(Vertex);
        const layout = [_][2]u32{ .{ 2, 0 }, .{ 2, 2 }, .{ 4, 4 }, .{ 4, 8 }, .{ 2, 12 } };
        for (layout, 0..) |l, i| {
            f.EnableVertexAttribArray(@intCast(i));
            f.VertexAttribPointer(@intCast(i), @intCast(l[0]), c.GL_FLOAT, c.GL_FALSE, stride, @ptrFromInt(l[1] * 4));
        }
        const px = [_]u8{ 255, 255, 255, 255 };
        r.white = texture(1, 1, c.GL_RGBA8, c.GL_RGBA, &px);
        return r;
    }

    pub fn begin(self: *Renderer, view_w: f32, view_h: f32, fb_w: i32, fb_h: i32) void {
        self.view_w = view_w;
        self.view_h = view_h;
        self.fb_w = fb_w;
        self.fb_h = fb_h;
        self.count = 0;
        self.tex = self.white;
    }

    pub fn captureBlur(self: *Renderer) void {
        const hw = @max(1, @divTrunc(self.fb_w, 2));
        const hh = @max(1, @divTrunc(self.fb_h, 2));
        const qw = @max(1, @divTrunc(self.fb_w, 6));
        const qh = @max(1, @divTrunc(self.fb_h, 6));
        self.half.ensure(hw, hh);
        self.quarter.ensure(qw, qh);
        self.pong.ensure(qw, qh);
        f.BindFramebuffer(c.GL_READ_FRAMEBUFFER, self.target);
        f.BindFramebuffer(c.GL_DRAW_FRAMEBUFFER, self.half.fbo);
        f.BlitFramebuffer(0, 0, self.fb_w, self.fb_h, 0, 0, hw, hh, c.GL_COLOR_BUFFER_BIT, c.GL_LINEAR);
        f.BindFramebuffer(c.GL_READ_FRAMEBUFFER, self.half.fbo);
        f.BindFramebuffer(c.GL_DRAW_FRAMEBUFFER, self.quarter.fbo);
        f.BlitFramebuffer(0, 0, hw, hh, 0, 0, qw, qh, c.GL_COLOR_BUFFER_BIT, c.GL_LINEAR);
        f.Disable(c.GL_BLEND);
        f.UseProgram(self.blur);
        f.BindVertexArray(self.vao);
        f.ActiveTexture(c.GL_TEXTURE0);
        f.Viewport(0, 0, qw, qh);
        const dx = 1.0 / @as(f32, @floatFromInt(self.quarter.w));
        const dy = 1.0 / @as(f32, @floatFromInt(self.quarter.h));
        self.blur_uv = .{ @as(f32, @floatFromInt(qw)) * dx, @as(f32, @floatFromInt(qh)) * dy };
        f.Uniform2f(self.u_scale, self.blur_uv[0], self.blur_uv[1]);
        f.Uniform2f(self.u_texel, dx, dy);
        for (0..3) |_| {
            f.BindFramebuffer(c.GL_FRAMEBUFFER, self.pong.fbo);
            f.BindTexture(c.GL_TEXTURE_2D, self.quarter.tex);
            f.Uniform2f(self.u_dir, dx, 0);
            f.DrawArrays(c.GL_TRIANGLES, 0, 3);
            f.BindFramebuffer(c.GL_FRAMEBUFFER, self.quarter.fbo);
            f.BindTexture(c.GL_TEXTURE_2D, self.pong.tex);
            f.Uniform2f(self.u_dir, 0, dy);
            f.DrawArrays(c.GL_TRIANGLES, 0, 3);
        }
        f.BindFramebuffer(c.GL_FRAMEBUFFER, self.target);
        f.Viewport(0, 0, self.fb_w, self.fb_h);
    }

    fn use(self: *Renderer, tex: c.GLuint) void {
        if (tex != self.tex) {
            self.flush();
            self.tex = tex;
        }
        if (self.count + 6 > self.verts.len) self.flush();
    }

    pub fn flush(self: *Renderer) void {
        if (self.count == 0) return;
        f.Enable(c.GL_BLEND);
        f.BlendFunc(c.GL_ONE, c.GL_ONE_MINUS_SRC_ALPHA);
        f.UseProgram(self.ui);
        f.Uniform2f(self.u_view, self.view_w, self.view_h);
        f.Uniform2f(self.u_fb, @floatFromInt(self.fb_w), @floatFromInt(self.fb_h));
        f.Uniform2f(self.u_blur_uv, self.blur_uv[0], self.blur_uv[1]);
        f.ActiveTexture(c.GL_TEXTURE1);
        f.BindTexture(c.GL_TEXTURE_2D, if (self.quarter.tex != 0) self.quarter.tex else self.white);
        f.ActiveTexture(c.GL_TEXTURE0);
        f.BindTexture(c.GL_TEXTURE_2D, self.tex);
        f.BindVertexArray(self.vao);
        f.BindBuffer(c.GL_ARRAY_BUFFER, self.vbo);
        f.BufferData(c.GL_ARRAY_BUFFER, @intCast(self.count * @sizeOf(Vertex)), &self.verts, c.GL_STREAM_DRAW);
        f.DrawArrays(c.GL_TRIANGLES, 0, @intCast(self.count));
        self.count = 0;
    }

    fn quad(self: *Renderer, tex: c.GLuint, r: Rect, uv: [4]f32, col: Color, radius: f32, mode: Mode) void {
        self.use(tex);
        const hw = r.w / 2;
        const hh = r.h / 2;
        const corners = [_][2]f32{ .{ 0, 0 }, .{ 1, 0 }, .{ 1, 1 }, .{ 0, 0 }, .{ 1, 1 }, .{ 0, 1 } };
        for (corners) |k| {
            self.verts[self.count] = .{
                .x = r.x + k[0] * r.w,
                .y = r.y + k[1] * r.h,
                .u = uv[0] + k[0] * (uv[2] - uv[0]),
                .v = uv[1] + k[1] * (uv[3] - uv[1]),
                .r = col.r,
                .g = col.g,
                .b = col.b,
                .a = col.a,
                .lx = (k[0] - 0.5) * r.w,
                .ly = (k[1] - 0.5) * r.h,
                .hw = hw,
                .hh = hh,
                .radius = @min(radius, @min(hw, hh)),
                .mode = @floatFromInt(@backingInt(mode)),
            };
            self.count += 1;
        }
    }

    pub fn rect(self: *Renderer, r: Rect, col: Color, radius: f32) void {
        if (col.a <= 0) return;
        self.quad(self.white, r, .{ 0, 0, 1, 1 }, col, radius, .solid);
    }

    pub fn frost(self: *Renderer, r: Rect, tint: Color, strength: f32, radius: f32) void {
        if (tint.a <= 0) return;
        self.quad(self.white, r, .{ strength, 0, strength, 0 }, tint, radius, .frost);
    }

    pub fn glyph(self: *Renderer, tex: c.GLuint, r: Rect, uv: [4]f32, col: Color) void {
        if (col.a <= 0) return;
        self.quad(tex, r, uv, col, 0, .glyph);
    }

    pub fn image(self: *Renderer, tex: c.GLuint, r: Rect, alpha: f32, radius: f32) void {
        if (alpha <= 0) return;
        self.quad(tex, r, .{ 0, 0, 1, 1 }, Color.white(alpha), radius, .image);
    }
};
