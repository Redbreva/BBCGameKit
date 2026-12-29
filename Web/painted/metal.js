// Draws with WebGL what a painted game's Metal wrote down (Sources/Painted/Metal/Metal.swift), and hands the pictures to render.js.
// The game's shaders.js has its shaders, by the names they have on the Mac:
//   vertex: { name: { code, stride, fields: [[size, type, where in the vertex], ...] } }     field i goes to location i
//   fragment: { name: code }                                                               '' is for drawing only depth
//     instanced: true if each vertex there is for the whole of one thing drawn, and not for one of its corners
//   common: what goes at the start of every one
//   depth: 'nearest is 1', for a game whose depth runs that way, which loses its fineness on the way through WebGL's -1 to 1. Where the
//     browser can keep to Metal's 0 to 1, METAL_DEPTH is defined, and the shaders are to leave depth as it is.
// Numbers given to a shader as buffer n are its uniform block Bn, and texture n is its sampler Tn.

export function makeScenes(shaders) {
  const canvas = document.createElement('canvas');
  const gl = canvas.getContext('webgl2', { antialias: false, depth: false, powerPreference: 'high-performance' });
  if (!gl) return null;
  const clamp = () => gl.getExtension('EXT_polygon_offset_clamp'), range = () => shaders.depth ? gl.getExtension('EXT_clip_control') : null;
  const start = range() ? '#define METAL_DEPTH\n' : '';
  let buffers, textures, programs, frames, numbers, vertices, present, samplers, fresh, lost = false;
  function reset() {
    buffers = new Map(); textures = new Map(); programs = new Map(); frames = new Map();
    numbers = gl.createBuffer();
    vertices = gl.createVertexArray();
    present = null;
    fresh = gl.createBuffer();
    samplers = [gl.NEAREST, gl.LINEAR].map(filter => {
      const s = gl.createSampler();
      for (const [k, v] of [[gl.TEXTURE_MIN_FILTER, filter], [gl.TEXTURE_MAG_FILTER, filter], [gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE]]) gl.samplerParameteri(s, k, v);
      return s;
    });
    clamp();
    const r = range();
    r?.clipControlEXT(r.LOWER_LEFT_EXT, r.ZERO_TO_ONE_EXT);
  }
  reset();
  // The browser may take the graphics back, after sleep for example. All this can be made again.
  canvas.addEventListener('webglcontextlost', e => { e.preventDefault(); lost = true; });
  canvas.addEventListener('webglcontextrestored', () => { lost = false; reset(); });

  function program(vertex, fragment) {
    const p = gl.createProgram(), parts = [[gl.VERTEX_SHADER, vertex], [gl.FRAGMENT_SHADER, fragment]].map(([kind, code]) => {
      const s = gl.createShader(kind);
      gl.shaderSource(s, '#version 300 es\nprecision highp float;\nprecision highp int;\nprecision highp sampler2DShadow;\n' + start + code);
      gl.compileShader(s);
      gl.attachShader(p, s);
      return s;
    });
    gl.linkProgram(p);
    if (!gl.getProgramParameter(p, gl.LINK_STATUS) && !gl.isContextLost()) throw new Error('shader: ' + parts.map(s => gl.getShaderInfoLog(s)).join(' ') + gl.getProgramInfoLog(p));
    gl.useProgram(p);
    for (let i = 0; i < 8; i++) {
      const b = gl.getUniformBlockIndex(p, 'B' + i);
      if (b !== gl.INVALID_INDEX) gl.uniformBlockBinding(p, b, i);
      const t = gl.getUniformLocation(p, 'T' + i);
      if (t) gl.uniform1i(t, i);
    }
    return p;
  }

  // ---- The game's own things, made here the first time they are used
  const FORMATS = [[gl.RGBA8], [gl.SRGB8_ALPHA8], [gl.DEPTH_COMPONENT32F]], DEPTH = 2;
  function buffer(memory, target, [id, at, count], least = 0) {
    let b = buffers.get(id);
    if (!b) {
      buffers.set(id, b = gl.createBuffer());
      gl.bindBuffer(target, b);
      const bytes = new Uint8Array(Math.max(count, least));
      bytes.set(new Uint8Array(memory, at, count));
      gl.bufferData(target, bytes, gl.STATIC_DRAW);
    } else gl.bindBuffer(target, b);
    return b;
  }
  // A picture's colours are multiplied by how solid each dot is, as Core Graphics gives them to Metal.
  function pour(picture) {
    gl.pixelStorei(gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL, true);
    gl.texSubImage2D(gl.TEXTURE_2D, 0, 0, 0, gl.RGBA, gl.UNSIGNED_BYTE, picture);
    gl.pixelStorei(gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL, false);
  }
  function texture([id, format, w, h, samples, picture, levels], pictures) {
    if (!id) return null;
    let t = textures.get(id);
    if (t) return t;
    t = { id, format, w, h, samples, drawn: samples > 1 ? gl.createRenderbuffer() : gl.createTexture() };
    if (samples > 1) {
      gl.bindRenderbuffer(gl.RENDERBUFFER, t.drawn);
      gl.renderbufferStorageMultisample(gl.RENDERBUFFER, samples, FORMATS[format][0], w, h);
    } else {
      gl.activeTexture(gl.TEXTURE15);
      gl.bindTexture(gl.TEXTURE_2D, t.drawn);
      gl.texStorage2D(gl.TEXTURE_2D, levels, FORMATS[format][0], w, h);
      if (picture) {
        pour(pictures.get(picture));
        if (levels > 1) gl.generateMipmap(gl.TEXTURE_2D);
        const finer = levels > 1 && gl.getExtension('EXT_texture_filter_anisotropic');
        if (finer) gl.texParameterf(gl.TEXTURE_2D, finer.TEXTURE_MAX_ANISOTROPY_EXT, Math.min(8, gl.getParameter(finer.MAX_TEXTURE_MAX_ANISOTROPY_EXT)));
      }
      const smooth = format === DEPTH || picture ? gl.LINEAR : gl.NEAREST;
      for (const [k, v] of [[gl.TEXTURE_MIN_FILTER, levels > 1 ? gl.LINEAR_MIPMAP_LINEAR : smooth], [gl.TEXTURE_MAG_FILTER, smooth], [gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE]]) gl.texParameteri(gl.TEXTURE_2D, k, v);
      if (format === DEPTH) {        // for shadows: how much of what is asked about is no further than what is there
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_COMPARE_MODE, gl.COMPARE_REF_TO_TEXTURE);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_COMPARE_FUNC, gl.LEQUAL);
      }
    }
    textures.set(id, t);
    return t;
  }
  function frame(colour, depth) {
    const key = (colour?.id ?? 0) + ' ' + (depth?.id ?? 0);
    let f = frames.get(key);
    if (f) { gl.bindFramebuffer(gl.FRAMEBUFFER, f); return f; }
    frames.set(key, f = gl.createFramebuffer());
    gl.bindFramebuffer(gl.FRAMEBUFFER, f);
    for (const [t, place] of [[colour, gl.COLOR_ATTACHMENT0], [depth, gl.DEPTH_ATTACHMENT]]) {
      if (!t) continue;
      if (t.samples > 1) gl.framebufferRenderbuffer(gl.FRAMEBUFFER, place, gl.RENDERBUFFER, t.drawn);
      else gl.framebufferTexture2D(gl.FRAMEBUFFER, place, gl.TEXTURE_2D, t.drawn, 0);
    }
    if (!colour) { gl.drawBuffers([gl.NONE]); gl.readBuffer(gl.NONE); }
    return f;
  }
  function forget(id) {
    gl.deleteBuffer(buffers.get(id) ?? null);
    buffers.delete(id);
    programs.delete(id);
    const t = textures.get(id);
    if (!t) return;
    for (const [key, f] of frames) if (key.split(' ').includes(String(id))) { gl.deleteFramebuffer(f); frames.delete(key); }
    if (t.samples > 1) gl.deleteRenderbuffer(t.drawn); else gl.deleteTexture(t.drawn);
    textures.delete(id);
  }

  // A finished picture goes on the WebGL canvas and is copied from there to a sheet.
  function show(t, sheet) {
    present ??= program('void main() { gl_Position = vec4(gl_VertexID == 1 ? 3. : -1., gl_VertexID == 2 ? 3. : -1., 0., 1.); }',
      `uniform sampler2D T0; uniform bool coded; out vec4 o;
       void main() { o = texelFetch(T0, ivec2(gl_FragCoord.xy), 0);
         if (coded) o.rgb = mix(1.055 * pow(o.rgb, vec3(1. / 2.4)) - .055, o.rgb * 12.92, vec3(lessThanEqual(o.rgb, vec3(.0031308)))); }`);
    // It only grows, as a game may show pictures of two sizes in each frame. This one goes in its bottom left corner, where WebGL counts from.
    if (canvas.width < t.w) canvas.width = t.w;
    if (canvas.height < t.h) canvas.height = t.h;
    gl.bindFramebuffer(gl.FRAMEBUFFER, null);
    gl.viewport(0, 0, t.w, t.h);
    gl.disable(gl.DEPTH_TEST);
    gl.disable(gl.BLEND);
    gl.disable(gl.SCISSOR_TEST);
    gl.bindVertexArray(null);
    gl.useProgram(present);
    gl.activeTexture(gl.TEXTURE0);
    gl.bindTexture(gl.TEXTURE_2D, t.drawn);
    gl.uniform1i(gl.getUniformLocation(present, 'coded'), t.format === 1);
    gl.drawArrays(gl.TRIANGLES, 0, 3);
    const s = sheet(t.w, t.h), g = s.getContext('2d');
    g.reset();
    g.drawImage(canvas, 0, canvas.height - t.h, t.w, t.h, 0, 0, t.w, t.h);
    return s;
  }

  // whole and v are the same list, as whole numbers and as fractions. pictures are the page's own, and finished(id, picture) is told of each made.
  function draw(memory, whole, v, sheet, pictures, finished) {
    const args = { 1: 28, 3: 2, 4: 3, 5: 3, 6: 4, 7: 4, 8: 8, 9: 2, 10: 6, 11: 0, 12: 8, 13: 2, 14: 9, 15: 1, 16: 4, 17: 4, 18: 4 };
    const at = n => whole.subarray(n, n + 7);
    let i = 3, now = null, shader = null, vertexBuffer = null, freshAt = 0;
    if (lost || gl.isContextLost()) {        // nothing can be drawn, but the game must have its pictures
      while (i < whole.length) {
        const op = whole[i++];
        if (op === 12) { const s = sheet(whole[i + 3], whole[i + 4]); s.getContext('2d').reset(); finished(whole[i], s); }
        i += op === 2 ? 2 + whole[i + 1] : args[op];
      }
      return;
    }
    gl.bindBuffer(gl.UNIFORM_BUFFER, numbers);
    gl.bufferData(gl.UNIFORM_BUFFER, new Uint8Array(memory, whole[1], whole[2]), gl.STREAM_DRAW);
    const fields = base => {
      const { stride, fields = [] } = shader.about;
      if (fields.length && vertexBuffer) gl.bindBuffer(gl.ARRAY_BUFFER, vertexBuffer);
      fields.forEach(([size, type, offset], n) => gl.vertexAttribPointer(n, size, gl[type], false, stride, base * stride + offset));
    };
    while (i < whole.length) {
      const op = whole[i++], a = i;
      i += op === 2 ? 2 + whole[a + 1] : args[op];
      switch (op) {
        case 1: {
          now = { colour: texture(at(a)), resolve: texture(at(a + 7)), depth: texture(at(a + 14)) };
          now.frame = frame(now.colour, now.depth);
          const { w, h } = now.colour ?? now.depth;
          gl.viewport(0, 0, w, h);
          gl.enable(gl.DEPTH_TEST);
          gl.disable(gl.POLYGON_OFFSET_FILL);
          gl.disable(gl.BLEND);
          gl.disable(gl.SCISSOR_TEST);
          gl.depthMask(true);
          gl.clearDepth(v[a + 23]);
          gl.clearColor(...v.subarray(a + 24, a + 28));
          gl.clear((whole[a + 21] ? gl.COLOR_BUFFER_BIT : 0) | (whole[a + 22] ? gl.DEPTH_BUFFER_BIT : 0));
          gl.bindVertexArray(vertices);
          break;
        }
        case 2: {
          shader = programs.get(whole[a]);
          if (!shader) {
            const [vertex, fragment, ...blend] = String.fromCharCode(...whole.subarray(a + 2, i)).split(' '), about = shaders.vertex[vertex];
            shader = { about, blend: blend.map(Number), program: program(shaders.common + about.code, shaders.common + shaders.fragment[fragment]) };
            programs.set(whole[a], shader);
          }
          gl.useProgram(shader.program);
          if (shader.blend.length) { gl.enable(gl.BLEND); gl.blendFuncSeparate(...shader.blend); } else gl.disable(gl.BLEND);
          for (let n = 0; n < 8; n++) if (n < (shader.about.fields?.length ?? 0)) { gl.enableVertexAttribArray(n); gl.vertexAttribDivisor(n, shader.about.instanced ? 1 : 0); } else gl.disableVertexAttribArray(n);
          break;
        }
        case 3: gl.depthFunc(gl.NEVER + whole[a]); gl.depthMask(whole[a + 1] !== 0); break;
        case 4: {
          gl.enable(gl.POLYGON_OFFSET_FILL);
          const most = clamp();
          if (most) most.polygonOffsetClampEXT(v[a + 1], v[a], v[a + 2]); else gl.polygonOffset(v[a + 1], v[a]);
          break;
        }
        case 5: gl.bindBufferRange(gl.UNIFORM_BUFFER, whole[a], numbers, whole[a + 1], whole[a + 2]); break;
        case 6: vertexBuffer = buffer(memory, gl.ARRAY_BUFFER, whole.subarray(a, a + 3)); break;
        case 7: gl.bindBufferBase(gl.UNIFORM_BUFFER, whole[a], buffer(memory, gl.UNIFORM_BUFFER, whole.subarray(a + 1, a + 4), 16384)); break;
        case 8: { const t = texture(at(a + 1), pictures); gl.activeTexture(gl.TEXTURE0 + whole[a]); gl.bindTexture(gl.TEXTURE_2D, t.drawn); break; }
        case 9: fields(0); gl.drawArrays(gl.TRIANGLES, whole[a], whole[a + 1]); break;
        case 10:
          fields(whole[a + 5]);
          buffer(memory, gl.ELEMENT_ARRAY_BUFFER, whole.subarray(a, a + 3));
          gl.drawElements(gl.TRIANGLES, whole[a + 3], gl.UNSIGNED_INT, whole[a + 4]);
          break;
        case 11:
          if (now.resolve) {
            const { w, h } = now.colour;
            frame(now.resolve, null);
            gl.bindFramebuffer(gl.DRAW_FRAMEBUFFER, frames.get(now.resolve.id + ' 0'));
            gl.bindFramebuffer(gl.READ_FRAMEBUFFER, now.frame);
            gl.blitFramebuffer(0, 0, w, h, 0, 0, w, h, gl.COLOR_BUFFER_BIT, gl.NEAREST);
          }
          break;
        case 13: gl.bindSampler(whole[a], samplers[whole[a + 1] - 1] ?? null); break;
        case 14: {        // filled again: from the game's memory, or with a picture, which one just made here has already
          const had = textures.has(whole[a]), t = texture(at(a), pictures), count = whole[a + 8];
          gl.activeTexture(gl.TEXTURE15);
          gl.bindTexture(gl.TEXTURE_2D, t.drawn);
          if (count) gl.texSubImage2D(gl.TEXTURE_2D, 0, 0, 0, t.w, t.h, gl.RGBA, gl.UNSIGNED_BYTE, new Uint8Array(memory, whole[a + 7], count));
          else if (had) pour(pictures.get(whole[a + 5]));
          break;
        }
        case 15: freshAt = whole[a]; break;
        case 16: {        // only what is to be drawn is copied
          const [start, corners, things, first] = whole.subarray(a, i), { stride } = shader.about;
          gl.bindBuffer(gl.ARRAY_BUFFER, fresh);
          gl.bufferData(gl.ARRAY_BUFFER, new Uint8Array(memory, freshAt + first * stride, things * stride), gl.STREAM_DRAW);
          vertexBuffer = null;
          fields(0);
          gl.drawArraysInstanced(gl.TRIANGLES, start, corners, things);
          break;
        }
        case 17: case 18: {        // WebGL counts them from the bottom
          const [x, y, w, h] = whole.subarray(a, i), up = (now.colour ?? now.depth).h - y - h;
          if (op === 17) gl.viewport(x, up, w, h); else { gl.enable(gl.SCISSOR_TEST); gl.scissor(x, up, w, h); }
          break;
        }
        case 12: finished(whole[a], show(texture(at(a + 1)), sheet)); break;
        default: throw new Error('no Metal command ' + op);
      }
    }
  }
  return { draw, forget, gl };
}
