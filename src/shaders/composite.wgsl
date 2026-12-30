import { linearToSrgb3, tonemapAces } from "@vgpu/wgsl-std/color";
import { hash2 } from "@vgpu/wgsl-std/hash";

// Final HDR Film Composite for YOSHIKI ATELIER PAVILION v2 (Optimized)
// - Single-tap fast path for sceneTex when chromatic aberration is negligible (saves 66% scene reads)
// - Skips bloomTex read completely when bloomAmt < 0.004 (e.g. LIGHT ROOM)
// - Adaptive daylight / vivid-prism / ACES tone mapping, subtle vignette, and fine film grain

struct CompositeParams {
  time_aspect_bloom_chroma: vec4f,
  lightMode_speed_overdrive_grain: vec4f,
  prismColorMode_unused: vec4f, // x = prism faithful color mode (0..1)
  pulse0: vec4f,
  pulse1: vec4f,
}

@group(0) @binding(0) var sceneTex: texture_2d<f32>;
@group(0) @binding(1) var bloomTex: texture_2d<f32>;
@group(0) @binding(2) var samp: sampler;
@group(0) @binding(3) var<uniform> u: CompositeParams;

fn tonemapPavilionLight(c: vec3f) -> vec3f {
  let x = max(c, vec3f(0.0));
  return x / (vec3f(1.0) + x * 0.16);
}

fn tonemapPrismFaithful(c: vec3f) -> vec3f {
  let x = max(c, vec3f(0.0));
  let m = max(x.r, max(x.g, x.b));
  if (m <= 1.0) {
    return x;
  }
  let mapped = 1.0 + (m - 1.0) / (1.0 + (m - 1.0) * 1.45);
  return min(x * (mapped / m), vec3f(1.0));
}

@fragment
fn fs_main(@location(0) uv: vec2f) -> @location(0) vec4f {
  let time = u.time_aspect_bloom_chroma.x;
  let aspect = max(0.32, u.time_aspect_bloom_chroma.y);
  let bloomAmt = u.time_aspect_bloom_chroma.z;
  let chromaScale = u.time_aspect_bloom_chroma.w;

  let lightMode = clamp(u.lightMode_speed_overdrive_grain.x, 0.0, 1.0);
  let speed = u.lightMode_speed_overdrive_grain.y;
  let overdrive = u.lightMode_speed_overdrive_grain.z;
  let grainAmt = u.lightMode_speed_overdrive_grain.w;
  let prismColorMode = clamp(u.prismColorMode_unused.x, 0.0, 1.0);

  var disp = vec2f(0.0);
  var shockChroma = 0.0;
  let pAspect = vec2f((uv.x - 0.5) * aspect, uv.y - 0.5);

  if (chromaScale > 0.01) {
    for (var s = 0; s < 2; s = s + 1) {
      let pulse = select(u.pulse1, u.pulse0, s == 0);
      if (pulse.w > 0.001) {
        let origin = vec2f((pulse.x - 0.5) * aspect, pulse.y - 0.5);
        let dVec = pAspect - origin;
        let dist = length(dVec) + 0.0005;
        let dr = (dist - pulse.z) * 14.0;
        let ring = exp(-dr * dr);
        let dir = dVec / dist;
        disp += vec2f(dir.x / aspect, dir.y) * ring * 0.015 * pulse.w * chromaScale;
        shockChroma += ring * pulse.w * chromaScale;
      }
    }
  }

  let baseUv = clamp(uv + disp, vec2f(0.001), vec2f(0.999));

  let fromCenter = baseUv - vec2f(0.5);
  let radialDist = length(fromCenter) + 0.0001;
  let chroma = (0.0003 + radialDist * (0.0010 + speed * 0.0020 + overdrive * 0.0014)) * chromaScale * (1.0 - lightMode * 0.92)
    + shockChroma * 0.0058;

  // Fast 1-tap scene fetch when chromatic dispersion is negligible (PRISM, LIGHT ROOM, MAIN HALL)
  var sceneCol = vec3f(0.0);
  if (chroma < 0.00015) {
    sceneCol = textureSampleLevel(sceneTex, samp, baseUv, 0.0).rgb;
  } else {
    let radialDir = fromCenter / radialDist;
    let uvR = clamp(baseUv + radialDir * chroma, vec2f(0.001), vec2f(0.999));
    let uvB = clamp(baseUv - radialDir * chroma, vec2f(0.001), vec2f(0.999));
    let sceneR = textureSampleLevel(sceneTex, samp, uvR, 0.0).r;
    let sceneG = textureSampleLevel(sceneTex, samp, baseUv, 0.0).g;
    let sceneB = textureSampleLevel(sceneTex, samp, uvB, 0.0).b;
    sceneCol = vec3f(sceneR, sceneG, sceneB);
  }

  var hdr = sceneCol;
  if (bloomAmt > 0.004) {
    let bloomCol = textureSampleLevel(bloomTex, samp, baseUv, 0.0).rgb;
    hdr += bloomCol * bloomAmt;
  }

  let mappedDark = tonemapAces(hdr * 1.08);
  let mappedPrism = tonemapPrismFaithful(hdr);
  let mappedLight = tonemapPavilionLight(hdr);
  var col = mix(mix(mappedDark, mappedPrism, prismColorMode), mappedLight, lightMode);

  let vigDist = length(fromCenter * vec2f(1.06, 1.0));
  let vigDark = 1.0 - smoothstep(0.45, 0.98, vigDist) * 0.24;
  let vigLight = 1.0 - smoothstep(0.55, 0.99, vigDist) * 0.07;
  col *= mix(vigDark, vigLight, max(lightMode, prismColorMode * 0.65));

  col = linearToSrgb3(clamp(col, vec3f(0.0), vec3f(1.0)));

  let g = (hash2(uv * 1024.0 + vec2f(fract(time * 7.13) * 100.0, fract(time * 3.71) * 100.0)).x - 0.5) * grainAmt;
  col = clamp(col + vec3f(g), vec3f(0.0), vec3f(1.0));

  return vec4f(col, 1.0);
}
