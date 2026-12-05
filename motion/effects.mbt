///|
/// Value noise and fbm in Metal Shading Language, shared by the effects.
let noise_msl : String =
  #|float fx_hash(float2 p) {
  #|  p = fract(p * float2(123.34, 456.21));
  #|  p += dot(p, p + 45.32);
  #|  return fract(p.x * p.y);
  #|}
  #|float fx_noise(float2 p) {
  #|  float2 i = floor(p);
  #|  float2 f = fract(p);
  #|  float2 w = f * f * (3.0 - 2.0 * f);
  #|  float a = fx_hash(i);
  #|  float b = fx_hash(i + float2(1.0, 0.0));
  #|  float c = fx_hash(i + float2(0.0, 1.0));
  #|  float d = fx_hash(i + float2(1.0, 1.0));
  #|  return mix(mix(a, b, w.x), mix(c, d, w.x), w.y);
  #|}
  #|float fx_fbm(float2 p) {
  #|  float s = 0.0;
  #|  float a = 0.5;
  #|  for (int i = 0; i < 5; i++) {
  #|    s += a * fx_noise(p);
  #|    p = p * 2.03 + float2(17.1, 9.2);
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
    #|float4 shade(float2 uv, constant Uniforms& u) {
    #|  float2 p = uv * 2.0 - 1.0;
    #|  float r = length(p);
    #|  float t = u.time * u.speed;
    #|  float2 dir = r > 0.0001 ? p / r : float2(1.0, 0.0);
    #|  float wobble = fx_fbm(dir * u.scale + float2(t * 0.7, -t * 0.5)) - 0.5;
    #|  float edge = 0.42 + 0.16 * u.intensity + 0.14 * wobble * (0.4 + u.intensity);
    #|  float body = smoothstep(edge, edge - 0.22, r);
    #|  float glow = exp(-max(r - edge, 0.0) * (9.0 - 5.0 * u.intensity));
    #|  glow *= smoothstep(1.0, 0.75, r);
    #|  float swirl = fx_fbm(p * u.scale * 1.3 + float2(t * 0.4, t * 0.3));
    #|  float hot = pow(smoothstep(edge, 0.0, r), 3.0) * (0.15 + 0.4 * u.intensity);
    #|  float3 col = u.color.rgb * (0.5 + 0.7 * swirl) + float3(hot);
    #|  float a = max(body * (0.7 + 0.3 * swirl), glow * (0.25 + 0.45 * u.intensity));
    #|  return float4(min(col, float3(1.0)), a * u.color.a);
    #|}
  {
    source: noise_msl + body,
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
    #|float4 shade(float2 uv, constant Uniforms& u) {
    #|  float2 px = uv * u.size;
    #|  float2 half_size = u.size * 0.5;
    #|  float rad = min(u.radius, min(half_size.x, half_size.y));
    #|  float2 q = abs(px - half_size) - (half_size - rad);
    #|  float d = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - rad;
    #|  float inside = clamp(0.5 - d, 0.0, 1.0);
    #|  float grain = fx_fbm(px * 0.35 + float2(u.time * 0.05, 0.0)) - 0.5;
    #|  float fine = fx_hash(floor(px * 1.5)) - 0.5;
    #|  float sheen = smoothstep(0.65, 0.0, uv.y) * 0.18;
    #|  float rim = exp(-abs(d) * 0.9) * u.highlight;
    #|  float3 col = u.tint.rgb + (grain * 0.18 + fine * 0.06) * u.frost + sheen + rim * 0.5;
    #|  float a = u.tint.a + (grain * 0.12 + fine * 0.05) * u.frost + sheen + rim * 0.45;
    #|  return float4(clamp(col, 0.0, 1.0), clamp(a, 0.0, 1.0) * inside);
    #|}
  {
    source: noise_msl + body,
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
      #|float4 shade(float2 uv, constant Uniforms& u) {
      #|  float m = max(u.size.x, u.size.y);
      #|  float2 d = (uv - u.center) * u.size / m;
      #|  float r = length(d);
      #|  float front = u.progress * 0.9;
      #|  float x = (r - front) / max(u.width, 0.001);
      #|  float ring = exp(-x * x);
      #|  float wake = smoothstep(front, 0.0, r) * 0.35;
      #|  float fade = (1.0 - u.progress) * step(0.0001, u.progress);
      #|  return float4(u.color.rgb, (ring + wake) * fade * u.color.a);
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
    #|float4 shade(float2 uv, constant Uniforms& u) {
    #|  float t = u.time * u.speed;
    #|  float2 w = uv + 0.18 * float2(
    #|    fx_noise(uv * 2.0 + float2(t, 0.0)) - 0.5,
    #|    fx_noise(uv * 2.0 + float2(0.0, t) + 7.0) - 0.5);
    #|  w = clamp(w, 0.0, 1.0);
    #|  float2 s = w * w * (3.0 - 2.0 * w);
    #|  float4 top = mix(u.top_left, u.top_right, s.x);
    #|  float4 bottom = mix(u.bottom_left, u.bottom_right, s.x);
    #|  return mix(top, bottom, s.y);
    #|}
  {
    source: noise_msl + body,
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
    #|float4 shade(float2 uv, constant Uniforms& u) {
    #|  float frame = floor(u.time * u.fps);
    #|  float2 px = floor(uv * u.size * 2.0);
    #|  float n = fx_hash(px + float2(frame * 17.0, frame * 31.0));
    #|  float3 col = clamp(u.tint.rgb + (n - 0.5), 0.0, 1.0);
    #|  return float4(col, u.amount * u.tint.a);
    #|}
  {
    source: noise_msl + body,
    uniforms: [rgba("tint", tint), float("amount", amount), float("fps", fps)],
  }
}
