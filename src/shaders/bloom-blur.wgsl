// Separable 9-tap HDR Bloom + Subtle Anamorphic Horizontal Streak
// Mode 0 (horizontal): threshold extraction + horizontal blur
// Mode 1 (vertical): vertical blur pass

struct BloomParams {
  texel_dir: vec4f,
  threshold_knee_anamorphic_mode: vec4f,
}

@group(0) @binding(0) var srcTex: texture_2d<f32>;
@group(0) @binding(1) var samp: sampler;
@group(0) @binding(2) var<uniform> u: BloomParams;

fn extractBright(col: vec3f, threshold: f32, knee: f32) -> vec3f {
  let lum = max(col.r, max(col.g, col.b));
  let soft = clamp(lum - threshold + knee, 0.0, 2.0 * knee);
  let softContrib = (soft * soft) / max(4.0 * knee, 0.0001);
  let contrib = max(softContrib, lum - threshold) / max(lum, 0.0001);
  return col * max(contrib, 0.0);
}

@fragment
fn fs_main(@location(0) uv: vec2f) -> @location(0) vec4f {
  let texel = u.texel_dir.xy;
  let dir = u.texel_dir.zw;
  let threshold = u.threshold_knee_anamorphic_mode.x;
  let knee = u.threshold_knee_anamorphic_mode.y;
  let anamorphic = u.threshold_knee_anamorphic_mode.z;
  let isVertical = u.threshold_knee_anamorphic_mode.w > 0.5;

  let stepVec = texel * dir * select(1.45 + anamorphic * 1.15, 1.45, isVertical);

  var acc = vec3f(0.0);
  let weights = array<f32, 5>(0.227027, 0.1945946, 0.1216216, 0.054054, 0.016216);

  var c0 = textureSampleLevel(srcTex, samp, uv, 0.0).rgb;
  if (!isVertical) {
    c0 = extractBright(c0, threshold, knee);
  }
  acc += c0 * weights[0];

  for (var i = 1; i < 5; i = i + 1) {
    let off = stepVec * f32(i);
    var cp = textureSampleLevel(srcTex, samp, clamp(uv + off, vec2f(0.001), vec2f(0.999)), 0.0).rgb;
    var cm = textureSampleLevel(srcTex, samp, clamp(uv - off, vec2f(0.001), vec2f(0.999)), 0.0).rgb;
    if (!isVertical) {
      cp = extractBright(cp, threshold, knee);
      cm = extractBright(cm, threshold, knee);
    }
    acc += (cp + cm) * weights[i];
  }

  return vec4f(acc, 1.0);
}
