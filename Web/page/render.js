// Draws a game's frames with WebGL 2. The shaders are the Mac games' Metal shaders, translated. Those that differ from
// game to game (the backdrop, the final picture and the strength of the glow) are in the game's own look.js.
import * as look from './look.js?v=BUILD';

const FULL = `#version 300 es
out vec2 uv;                          // from the top left, as in Metal
void main() {
  vec2 p = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2);
  gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0);
  uv = vec2(p.x, 1.0 - p.y);
}`;
const HEAD = `#version 300 es
precision highp float;
precision highp int;
in vec2 uv;
out vec4 colour;
// A picture drawn earlier: WebGL keeps those bottom row first.
vec4 drawn(sampler2D t, vec2 p) { return texture(t, vec2(p.x, 1.0 - p.y)); }
float hash21(vec2 p) {
  p = fract(p * vec2(123.34, 456.21));
  p += dot(p, p + 45.32);
  return fract(p.x * p.y);
}
// Metal's smoothstep, which also works with its edges reversed. WebGL's need not.
float mstep(float from, float to, float x) {
  float e = clamp((x - from) / (to - from), 0.0, 1.0);
  return e * e * (3.0 - 2.0 * e);
}
`;
// Nearly every game's backdrop is given the same numbers (TerrainUniforms in the Mac game). A look.js whose game has others says
// how many, and gives them its own names.
const NUMBERS = look.numbers ?? 23;
const BACKDROP = HEAD + `
uniform vec4 u[${NUMBERS}];
uniform sampler2D field;              // the shape of the ground, in the games that have one
uniform sampler2D art;                // the artwork, for a backdrop with a picture in it
#define cam u[0]
#define params u[1]
#define level u[2]
#define rockA u[3]
#define rockB u[4]
#define rockC u[5]
#define edge u[6]
#define skyTop u[7]
#define skyBottom u[8]
#define cave u[9]
#define planet u[10]
#define lightPos(i) u[11 + (i)]
#define lightCol(i) u[17 + (i)]
float vnoise(vec2 p) {
  vec2 i = floor(p), f = fract(p);
  float a = hash21(i), b = hash21(i + vec2(1, 0)), c = hash21(i + vec2(0, 1)), d = hash21(i + vec2(1, 1));
  vec2 w = f * f * (3.0 - 2.0 * f);
  return mix(mix(a, b, w.x), mix(c, d, w.x), w.y);
}
float fbm(vec2 p) {
  float v = 0.0, a = 0.5;
  for (int i = 0; i < 5; i++) { v += a * vnoise(p); p = p * 2.03 + vec2(17.1, 9.7); a *= 0.5; }
  return v;
}
` + look.backdrop;
// Where a corner of a sprite goes. A game that also slants or stretches them has its own in look.js, as place.
const PLACE = look.place ?? `
vec2 place(vec2 corner) {
  vec2 local = (corner - 0.5) * posSize.zw;
  float c = cos(extra.x), s = sin(extra.x);
  return vec2(local.x * c - local.y * s, local.x * s + local.y * c) + posSize.xy;
}`;
const SPRITE_V = `#version 300 es
layout(location = 0) in vec4 posSize;
layout(location = 1) in vec4 box;
layout(location = 2) in vec4 tint;
layout(location = 3) in vec4 extra;
uniform vec4 xform;
out vec2 uv;
out vec4 col;
${PLACE}
void main() {
  vec2 corner = vec2(gl_VertexID & 1, gl_VertexID >> 1), p = place(corner);
  gl_Position = vec4((p - xform.xy) * xform.zw, 0.0, 1.0);
  uv = vec2(mix(box.x, box.z, corner.x), mix(box.w, box.y, corner.y));
  col = tint;
}`;
const SPRITE_F = `#version 300 es
precision highp float;
in vec2 uv;
in vec4 col;
uniform sampler2D art;
out vec4 colour;
void main() { colour = texture(art, uv) * col; }`;
// In a game whose artwork is lit, look.js has the lighting (lit), which draws the world. It is given the backdrop's numbers, and for
// each sprite its place in the world and more: which way round it is, its own glow, its shine and whether it is lit.
const LIT_V = SPRITE_V.replace('out vec4 col;', 'out vec4 col;\nout vec2 at;\nflat out vec4 more;')
  .replace('col = tint;', 'col = tint;\n  at = p;\n  more = vec4(posSize.z < 0.0 ? -1.0 : 1.0, extra.yzw);');
const LIT_F = `#version 300 es
precision highp float;
precision highp int;
in vec2 uv;
in vec4 col;
in vec2 at;
flat in vec4 more;
uniform vec4 u[${NUMBERS}];
uniform sampler2D art;
uniform sampler2D normals;
out vec4 colour;
` + look.lit;
const PREFILTER = HEAD + (look.prefilter ?? `
uniform sampler2D src;
uniform vec4 p;
void main() {
  vec2 t = p.zw;
  vec3 c = drawn(src, uv + t * vec2(-0.5, -0.5)).rgb + drawn(src, uv + t * vec2(0.5, -0.5)).rgb
         + drawn(src, uv + t * vec2(-0.5, 0.5)).rgb + drawn(src, uv + t * vec2(0.5, 0.5)).rgb;
  c *= 0.25;
  float br = max(c.r, max(c.g, c.b)), knee = p.y;
  float soft = clamp(br - p.x + knee, 0.0, 2.0 * knee);
  soft = soft * soft / (4.0 * knee + 1e-4);
  colour = vec4(min(c * max(soft, br - p.x) / max(br, 1e-4), vec3(60.0)), 1.0);
}`);
const DOWN = HEAD + (look.down ?? `
uniform sampler2D src;
uniform vec4 p;
void main() {
  vec2 t = p.zw;
  vec3 c = drawn(src, uv + t * vec2(-1, -1)).rgb + drawn(src, uv + t * vec2(1, -1)).rgb
         + drawn(src, uv + t * vec2(-1, 1)).rgb + drawn(src, uv + t * vec2(1, 1)).rgb;
  colour = vec4(c * 0.125 + drawn(src, uv).rgb * 0.5, 1.0);
}`);
const UP = HEAD + (look.up ?? `
uniform sampler2D src;
uniform vec4 p;
void main() {
  vec2 t = p.zw * p.x;
  vec3 c = drawn(src, uv).rgb * 4.0;
  c += (drawn(src, uv + t * vec2(-1, 0)).rgb + drawn(src, uv + t * vec2(1, 0)).rgb
      + drawn(src, uv + t * vec2(0, -1)).rgb + drawn(src, uv + t * vec2(0, 1)).rgb) * 2.0;
  c += drawn(src, uv + t * vec2(-1, -1)).rgb + drawn(src, uv + t * vec2(1, -1)).rgb
     + drawn(src, uv + t * vec2(-1, 1)).rgb + drawn(src, uv + t * vec2(1, 1)).rgb;
  colour = vec4(c / 16.0 * p.y, 1.0);
}`);
// A screen of pixels the game has drawn itself, 4:3 whatever the shape of the picture.
const SCREEN = HEAD + `
uniform sampler2D pixels;
uniform vec4 p;                       // the picture's shape, and the screen's
void main() {
  vec2 size = p.x > p.y ? vec2(p.y / p.x, 1.0) : vec2(1.0, p.x / p.y), at = (uv - 0.5) / size + 0.5;
  bool on = all(greaterThanEqual(at, vec2(0.0))) && all(lessThanEqual(at, vec2(1.0)));
  colour = vec4(on ? texture(pixels, at).rgb : vec3(0.0), 1.0);
}`;
// A Gaussian blur along one direction, for the picture behind a title page.
const BLUR = HEAD + `
uniform sampler2D src;
uniform vec4 p;                       // direction, and the blur's size in pixels
void main() {
  ivec2 at = ivec2(gl_FragCoord.xy), last = textureSize(src, 0) - 1, along = ivec2(p.xy);
  int reach = int(ceil(p.z * 3.0));
  vec4 sum = vec4(0.0);
  float total = 0.0;
  for (int i = -reach; i <= reach; i++) {
    float k = exp(-0.5 * float(i * i) / (p.z * p.z));
    sum += texelFetch(src, clamp(at + along * i, ivec2(0), last), 0) * k;
    total += k;
  }
  colour = sum / total;
}`;
const COMPOSITE = HEAD + `
uniform sampler2D scene;
uniform sampler2D bloom;
uniform vec4 a;                       // mode, bloom strength, time, fade
uniform vec4 flash;
uniform vec4 playField;               // these two only in the games that have them
uniform vec4 twist;
vec3 aces(vec3 x) { return clamp((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14), 0.0, 1.0); }
` + look.composite;
// The Mac's screen texture turns light values into sRGB by itself; here it is done in a last step.
const PRESENT = HEAD + `
uniform sampler2D done;
void main() {
  vec3 c = texelFetch(done, ivec2(gl_FragCoord.xy), 0).rgb;
  colour = vec4(mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(0.0031308, c)), 1.0);
}`;

export function makeRenderer(canvas, art) {
  const gl = canvas.getContext('webgl2', { alpha: false, antialias: false, depth: false, powerPreference: 'high-performance' });
  if (!gl) throw new Error('This browser has no WebGL 2.');
  if (!gl.getExtension('EXT_color_buffer_float') && !gl.getExtension('EXT_color_buffer_half_float'))
    throw new Error('This graphics card cannot draw the game (no half-float pictures).');
  const aniso = gl.getExtension('EXT_texture_filter_anisotropic');

  function program(vs, fs) {
    const p = gl.createProgram();
    for (const [type, text] of [[gl.VERTEX_SHADER, vs], [gl.FRAGMENT_SHADER, fs]]) {
      const s = gl.createShader(type);
      gl.shaderSource(s, text);
      gl.compileShader(s);
      if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(s) || 'shader failed');
      gl.attachShader(p, s);
    }
    gl.linkProgram(p);
    if (!gl.getProgramParameter(p, gl.LINK_STATUS)) throw new Error(gl.getProgramInfoLog(p) || 'link failed');
    const at = {};
    return { use: () => gl.useProgram(p), at: n => at[n] ??= gl.getUniformLocation(p, n) };
  }
  const backdrop = program(FULL, BACKDROP), sprite = program(SPRITE_V, SPRITE_F), prefilter = program(FULL, PREFILTER),
    down = program(FULL, DOWN), up = program(FULL, UP), blur = program(FULL, BLUR), screen = program(FULL, SCREEN), composite = program(FULL, COMPOSITE), present = program(FULL, PRESENT),
    lit = look.lit ? program(LIT_V, LIT_F) : sprite;

  function sampler(min, mag, sharp) {
    const s = gl.createSampler();
    gl.samplerParameteri(s, gl.TEXTURE_MIN_FILTER, min);
    gl.samplerParameteri(s, gl.TEXTURE_MAG_FILTER, mag);
    gl.samplerParameteri(s, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
    gl.samplerParameteri(s, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
    if (sharp && aniso) gl.samplerParameterf(s, aniso.TEXTURE_MAX_ANISOTROPY_EXT, 4);
    return s;
  }
  const linear = sampler(gl.LINEAR, gl.LINEAR);
  const nearest = sampler(gl.NEAREST, gl.NEAREST),
    mip = look.plain ? linear : sampler(gl.LINEAR_MIPMAP_LINEAR, gl.LINEAR, !look.softened), around = sampler(gl.LINEAR, gl.LINEAR);
  gl.samplerParameteri(around, gl.TEXTURE_WRAP_S, gl.REPEAT);

  const artTex = gl.createTexture();
  gl.bindTexture(gl.TEXTURE_2D, artTex);
  gl.texImage2D(gl.TEXTURE_2D, 0, gl.SRGB8_ALPHA8, art.width, art.height, 0, gl.RGBA, gl.UNSIGNED_BYTE, art.pixels);
  gl.generateMipmap(gl.TEXTURE_2D);
  let normalTex = null;
  if (art.normals) {
    normalTex = gl.createTexture();
    gl.bindTexture(gl.TEXTURE_2D, normalTex);
    gl.pixelStorei(gl.UNPACK_ALIGNMENT, 1);
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGB8, art.width, art.height, 0, gl.RGB, gl.UNSIGNED_BYTE, art.normals);
    gl.pixelStorei(gl.UNPACK_ALIGNMENT, 4);
    gl.generateMipmap(gl.TEXTURE_2D);
  }

  let fieldTex = null;
  function setField(pixels, w, h) {
    fieldTex ??= gl.createTexture();
    gl.activeTexture(gl.TEXTURE0);
    gl.bindTexture(gl.TEXTURE_2D, fieldTex);
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA16F, w, h, 0, gl.RGBA, gl.FLOAT, pixels);
  }

  let screenTex = null;
  function setScreen(pixels, w, h) {
    screenTex ??= gl.createTexture();
    gl.activeTexture(gl.TEXTURE0);
    gl.bindTexture(gl.TEXTURE_2D, screenTex);
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.SRGB8_ALPHA8, w, h, 0, gl.RGBA, gl.UNSIGNED_BYTE, pixels);
  }

  const empty = gl.createVertexArray(), quads = gl.createVertexArray(), buffer = gl.createBuffer();
  const STRIDE = 64, MAX = 24000;
  gl.bindVertexArray(quads);
  gl.bindBuffer(gl.ARRAY_BUFFER, buffer);
  gl.bufferData(gl.ARRAY_BUFFER, STRIDE * MAX, gl.DYNAMIC_DRAW);
  for (let i = 0; i < 4; i++) { gl.enableVertexAttribArray(i); gl.vertexAttribDivisor(i, 1); }

  let targets = null, final = null, spare = null;
  function target(w, h, format) {
    const tex = gl.createTexture(), fbo = gl.createFramebuffer();
    gl.bindTexture(gl.TEXTURE_2D, tex);
    gl.texStorage2D(gl.TEXTURE_2D, 1, format, w, h);
    gl.bindFramebuffer(gl.FRAMEBUFFER, fbo);
    gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, tex, 0);
    if (gl.checkFramebufferStatus(gl.FRAMEBUFFER) !== gl.FRAMEBUFFER_COMPLETE) throw new Error('picture buffer refused');
    return { tex, fbo, w, h };
  }
  const drop = t => { gl.deleteTexture(t.tex); gl.deleteFramebuffer(t.fbo); };
  function ensure(w, h, W, H) {
    if (!targets || targets.scene.w !== w || targets.scene.h !== h) {
      if (targets) [targets.scene, ...targets.bloom].forEach(drop);
      const bloom = [];
      let bw = w >> 1, bh = h >> 1;
      for (let i = 0; i < (look.bloom.levels ?? 6); i++) {
        bloom.push(target(Math.max(1, bw), Math.max(1, bh), gl.RGBA16F));
        bw = Math.max(1, bw >> 1);
        bh = Math.max(1, bh >> 1);
      }
      targets = { scene: target(w, h, gl.RGBA16F), bloom };
    }
    if (!final || final.w !== W || final.h !== H) {
      if (final) drop(final);
      final = target(W, H, gl.SRGB8_ALPHA8);
    }
  }
  function picture(unit, tex, s) {
    gl.activeTexture(gl.TEXTURE0 + unit);
    gl.bindTexture(gl.TEXTURE_2D, tex);
    gl.bindSampler(unit, s);
  }
  function whole() { gl.bindVertexArray(empty); gl.drawArrays(gl.TRIANGLES, 0, 3); }
  function sprites(first, count, xform, s, numbers) {
    if (!count) return;
    const p = numbers ? lit : sprite;
    p.use();
    gl.uniform4fv(p.at('xform'), xform);
    if (p !== sprite) {
      gl.uniform4fv(p.at('u'), numbers);
      gl.uniform1i(p.at('normals'), 1);
      picture(1, normalTex, s);
    }
    picture(0, artTex, s);
    gl.bindVertexArray(quads);
    gl.bindBuffer(gl.ARRAY_BUFFER, buffer);
    for (let i = 0; i < 4; i++) gl.vertexAttribPointer(i, 4, gl.FLOAT, false, STRIDE, first * STRIDE + i * 16);
    gl.enable(gl.BLEND);
    gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA);
    gl.drawArraysInstanced(gl.TRIANGLE_STRIP, 0, 4, count);
    gl.disable(gl.BLEND);
  }

  /// memory: the game's memory; each list is [address, count]; at: where the uniforms are.
  function draw(memory, lists, at) {
    const u = new Float32Array(memory, at, 36 + NUMBERS * 4);
    const W = canvas.width, H = canvas.height;
    let [px, py, pw, ph] = u.subarray(12, 16);
    if (!(pw > 0)) { px = py = 0; pw = W; ph = H; }
    ensure(pw, ph, W, H);
    gl.bindBuffer(gl.ARRAY_BUFFER, buffer);
    let n = 0;
    const first = lists.map(([address, count]) => {
      const start = n;
      if (count) gl.bufferSubData(gl.ARRAY_BUFFER, n * STRIDE, new Uint8Array(memory, address, count * STRIDE));
      n += count;
      return start;
    });

    const { scene, bloom } = targets, mode = Math.round(u[16]);
    gl.bindFramebuffer(gl.FRAMEBUFFER, scene.fbo);
    gl.viewport(0, 0, pw, ph);
    gl.clearColor(0, 0, 0, 1);
    gl.clear(gl.COLOR_BUFFER_BIT);
    if (u[34]) {
      screen.use();
      picture(0, screenTex, nearest);
      gl.uniform4f(screen.at('p'), pw / ph, 4 / 3, 0, 0);
      whole();
    } else {
      if (u[32]) {
        backdrop.use();
        gl.uniform4fv(backdrop.at('u'), u.subarray(36));
        if (fieldTex) picture(0, fieldTex, around);
        if (backdrop.at('art')) {     // null if the shader doesn't use it
          gl.uniform1i(backdrop.at('art'), 1);
          picture(1, artTex, linear);
        }
        whole();
      }
      if (u[26] > 0) {                // only inside the play field
        const [l, t, r, b] = u.subarray(24, 28), x = Math.floor(l * pw), y = Math.floor(t * ph);
        const w = Math.min(pw - x, Math.ceil((r - l) * pw)), h = Math.min(ph - y, Math.ceil((b - t) * ph));
        gl.enable(gl.SCISSOR_TEST);
        gl.scissor(x, ph - y - h, w, h);
      }
      sprites(first[0], lists[0][1], u.subarray(0, 4), mode === 0 || look.smooth ? mip : nearest, look.lit && u.subarray(36));
      gl.disable(gl.SCISSOR_TEST);
    }
    if (look.onTop) glow();           // the lettering goes on the finished picture, after the glow
    if (u[33] > 0) {
      gl.viewport(0, 0, pw, ph);
      if (spare?.w !== pw || spare.h !== ph) { if (spare) drop(spare); spare = target(pw, ph, gl.RGBA16F); }
      for (const [to, from, x, y] of [[spare, scene, 1, 0], [scene, spare, 0, 1]]) {
        gl.bindFramebuffer(gl.FRAMEBUFFER, to.fbo);
        blur.use();
        picture(0, from.tex, nearest);
        gl.uniform4f(blur.at('p'), x, y, u[33] * pw / 1024, 0);
        whole();
      }
    }
    if (!look.onTop) {
      sprites(first[1], lists[1][1], u.subarray(4, 8), mode !== 0 && look.sharp ? nearest : mip);
      glow();
    }

    function pass(to, from, p, a, b) {
      gl.bindFramebuffer(gl.FRAMEBUFFER, to.fbo);
      gl.viewport(0, 0, to.w, to.h);
      p.use();
      picture(0, from.tex, linear);
      gl.uniform4f(p.at('p'), a, b, 1 / from.w, 1 / from.h);
      whole();
    }
    function glow() {
      if (!(u[17] > 0)) return;       // the BBC picture has none, so skip the work
      pass(bloom[0], scene, prefilter, look.bloom.threshold, look.bloom.knee);
      for (let i = 1; i < bloom.length; i++) pass(bloom[i], bloom[i - 1], down, 0, 0);
      if (!look.bloom.widest) gl.enable(gl.BLEND);       // most games add the sizes of glow together; some keep only the widest
      gl.blendFunc(gl.ONE, gl.ONE);
      for (let i = bloom.length - 2; i >= 0; i--) pass(bloom[i], bloom[i + 1], up, 1, look.bloom.gain);
      gl.disable(gl.BLEND);
    }

    gl.bindFramebuffer(gl.FRAMEBUFFER, final.fbo);
    gl.viewport(0, 0, W, H);
    gl.clear(gl.COLOR_BUFFER_BIT);
    gl.viewport(px, H - py - ph, pw, ph);
    composite.use();
    picture(0, scene.tex, linear);
    picture(1, bloom[0].tex, linear);
    gl.uniform1i(composite.at('scene'), 0);
    gl.uniform1i(composite.at('bloom'), 1);
    gl.uniform4fv(composite.at('a'), u.subarray(16, 20));
    gl.uniform4fv(composite.at('flash'), u.subarray(20, 24));
    gl.uniform4fv(composite.at('playField'), u.subarray(24, 28));
    gl.uniform4fv(composite.at('twist'), u.subarray(28, 32));
    whole();
    if (look.onTop) {
      sprites(first[1], lists[1][1], u.subarray(4, 8), mip);
      sprites(first[3], lists[3][1], u.subarray(4, 8), mode === 0 ? mip : nearest);
    }
    gl.viewport(0, 0, W, H);
    sprites(first[2], lists[2][1], u.subarray(8, 12), mip);

    gl.bindFramebuffer(gl.FRAMEBUFFER, null);
    present.use();
    picture(0, final.tex, nearest);
    whole();
  }
  return { gl, draw, setField, setScreen };
}
