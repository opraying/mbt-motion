///|
/// Value noise and fbm in WGSL, shared by the effects.
let noise_wgsl : String =
  #|fn fx_hash(p_in: vec2f) -> f32 {
  #|  var p = fract(p_in * vec2f(123.34, 456.21));
  #|  p += dot(p, p + 45.32);
  #|  return fract(p.x * p.y);
  #|}
  #|fn fx_noise(p: vec2f) -> f32 {
  #|  let i = floor(p);
  #|  let f = fract(p);
  #|  let w = f * f * (3.0 - 2.0 * f);
  #|  let a = fx_hash(i);
  #|  let b = fx_hash(i + vec2f(1.0, 0.0));
  #|  let c = fx_hash(i + vec2f(0.0, 1.0));
  #|  let d = fx_hash(i + vec2f(1.0, 1.0));
  #|  return mix(mix(a, b, w.x), mix(c, d, w.x), w.y);
  #|}
  #|fn fx_fbm(p_in: vec2f) -> f32 {
  #|  var p = p_in;
  #|  var s = 0.0;
  #|  var a = 0.5;
  #|  for (var i = 0; i < 5; i++) {
  #|    s += a * fx_noise(p);
  #|    p = p * 2.03 + vec2f(17.1, 9.2);
  #|    a *= 0.5;
  #|  }
  #|  return s;
  #|}
  #|

///|
/// A living orb of light: a soft disc whose rim wobbles with animated
/// noise, glowing past its edge. `intensity` (0..1) swells the rim, the
/// glow and the hot core; `speed` scales time; `scale` the noise.
pub fn noise_glow(
  color~ : Color = hex(0x0A84FF),
  intensity~ : Double = 0.5,
  speed~ : Double = 1.0,
  scale~ : Double = 2.5,
) -> Effect {
  let body =
    #|fn shade(uv: vec2f, u: Uniforms) -> vec4f {
    #|  let p = uv * 2.0 - 1.0;
    #|  let r = length(p);
    #|  let t = u.time * u.speed;
    #|  let dir = select(vec2f(1.0, 0.0), p / r, r > 0.0001);
    #|  let wobble = fx_fbm(dir * u.scale + vec2f(t * 0.7, -t * 0.5)) - 0.5;
    #|  let edge = 0.42 + 0.16 * u.intensity + 0.14 * wobble * (0.4 + u.intensity);
    #|  let body = smoothstep(edge, edge - 0.22, r);
    #|  var glow = exp(-max(r - edge, 0.0) * (9.0 - 5.0 * u.intensity));
    #|  glow *= smoothstep(1.0, 0.75, r);
    #|  let swirl = fx_fbm(p * u.scale * 1.3 + vec2f(t * 0.4, t * 0.3));
    #|  let hot = pow(smoothstep(edge, 0.0, r), 3.0) * (0.15 + 0.4 * u.intensity);
    #|  let col = u.color.rgb * (0.5 + 0.7 * swirl) + vec3f(hot);
    #|  let a = max(body * (0.7 + 0.3 * swirl), glow * (0.25 + 0.45 * u.intensity));
    #|  return vec4f(min(col, vec3f(1.0)), a * u.color.a);
    #|}
  {
    source: noise_wgsl + body,
    uniforms: [
      rgba("color", color),
      float("intensity", intensity),
      float("speed", speed),
      float("scale", scale),
    ],
  }
}

///|
/// Frosted glass: a rounded pane of `tint` with fine, slowly drifting
/// frost (`frost` 0..1), a soft top sheen and a bright rim
/// (`highlight` 0..1). Shaders do not see what is behind them, so the
/// "blur" is suggested by the frost texture, not sampled.
pub fn frost(
  tint~ : Color = Color::rgba(1.0, 1.0, 1.0, a=0.22),
  frost~ : Double = 0.5,
  highlight~ : Double = 0.6,
  radius~ : Double = 24.0,
) -> Effect {
  let body =
    #|fn shade(uv: vec2f, u: Uniforms) -> vec4f {
    #|  let px = uv * u.size;
    #|  let half_size = u.size * 0.5;
    #|  let rad = min(u.radius, min(half_size.x, half_size.y));
    #|  let q = abs(px - half_size) - (half_size - rad);
    #|  let d = length(max(q, vec2f(0.0))) + min(max(q.x, q.y), 0.0) - rad;
    #|  let inside = clamp(0.5 - d, 0.0, 1.0);
    #|  let grain = fx_fbm(px * 0.35 + vec2f(u.time * 0.05, 0.0)) - 0.5;
    #|  let fine = fx_hash(floor(px * 1.5)) - 0.5;
    #|  let sheen = smoothstep(0.65, 0.0, uv.y) * 0.18;
    #|  let rim = exp(-abs(d) * 0.9) * u.highlight;
    #|  let col = u.tint.rgb + (grain * 0.18 + fine * 0.06) * u.frost + sheen + rim * 0.5;
    #|  let a = u.tint.a + (grain * 0.12 + fine * 0.05) * u.frost + sheen + rim * 0.45;
    #|  return vec4f(clamp(col, vec3f(0.0), vec3f(1.0)), clamp(a, 0.0, 1.0) * inside);
    #|}
  {
    source: noise_wgsl + body,
    uniforms: [
      rgba("tint", tint),
      float("frost", frost),
      float("highlight", highlight),
      float("radius", radius),
    ],
  }
}

///|
/// A ring spreading from `center` (unit box point) as `progress` goes
/// 0 -> 1, fading out as it goes; `width` is the ring's softness.
pub fn ripple(
  color~ : Color = @core.white,
  center~ : (Double, Double) = (0.5, 0.5),
  width~ : Double = 0.06,
) -> Effect {
  {
    source: (
      #|fn shade(uv: vec2f, u: Uniforms) -> vec4f {
      #|  let m = max(u.size.x, u.size.y);
      #|  let d = (uv - u.center) * u.size / m;
      #|  let r = length(d);
      #|  let front = u.progress * 0.9;
      #|  let x = (r - front) / max(u.width, 0.001);
      #|  let ring = exp(-x * x);
      #|  let wake = smoothstep(front, 0.0, r) * 0.35;
      #|  let fade = (1.0 - u.progress) * step(0.0001, u.progress);
      #|  return vec4f(u.color.rgb, (ring + wake) * fade * u.color.a);
      #|}
    ),
    uniforms: [
      rgba("color", color),
      float2("center", center),
      float("progress", 0.0),
      float("width", width),
    ],
  }
}

///|
/// Four colours, one per corner, blended across the box with a slow
/// animated warp, like a mesh gradient.
pub fn gradient_mesh(
  top_left~ : Color = hex(0xFF375F),
  top_right~ : Color = hex(0xFF9F0A),
  bottom_left~ : Color = hex(0x5E5CE6),
  bottom_right~ : Color = hex(0x64D2FF),
  speed~ : Double = 0.3,
) -> Effect {
  let body =
    #|fn shade(uv: vec2f, u: Uniforms) -> vec4f {
    #|  let t = u.time * u.speed;
    #|  var w = uv + 0.18 * vec2f(
    #|    fx_noise(uv * 2.0 + vec2f(t, 0.0)) - 0.5,
    #|    fx_noise(uv * 2.0 + vec2f(0.0, t) + 7.0) - 0.5);
    #|  w = clamp(w, vec2f(0.0), vec2f(1.0));
    #|  let s = w * w * (3.0 - 2.0 * w);
    #|  let top = mix(u.top_left, u.top_right, s.x);
    #|  let bottom = mix(u.bottom_left, u.bottom_right, s.x);
    #|  return mix(top, bottom, s.y);
    #|}
  {
    source: noise_wgsl + body,
    uniforms: [
      rgba("top_left", top_left),
      rgba("top_right", top_right),
      rgba("bottom_left", bottom_left),
      rgba("bottom_right", bottom_right),
      float("speed", speed),
    ],
  }
}

///|
/// Film grain: per-point noise re-rolled `fps` times a second, light and
/// dark around `tint`, at `amount` opacity. Lay it over other nodes.
pub fn film_grain(
  amount~ : Double = 0.12,
  tint~ : Color = Color::rgba(0.5, 0.5, 0.5),
  fps~ : Double = 24.0,
) -> Effect {
  let body =
    #|fn shade(uv: vec2f, u: Uniforms) -> vec4f {
    #|  let frame = floor(u.time * u.fps);
    #|  let px = floor(uv * u.size * 2.0);
    #|  let n = fx_hash(px + vec2f(frame * 17.0, frame * 31.0));
    #|  let col = clamp(u.tint.rgb + (n - 0.5), vec3f(0.0), vec3f(1.0));
    #|  return vec4f(col, u.amount * u.tint.a);
    #|}
  {
    source: noise_wgsl + body,
    uniforms: [rgba("tint", tint), float("amount", amount), float("fps", fps)],
  }
}
