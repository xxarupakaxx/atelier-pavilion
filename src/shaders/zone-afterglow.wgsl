import { fbmSimplex2d, simplex2d } from "@vgpu/wgsl-std/noise/simplex";
import { hash2 } from "@vgpu/wgsl-std/hash";

// ZONE 03: AFTERGLOW — Standalone Immersive Twilight Theater
// Panoramic HDR twilight horizon, volumetric crepuscular god-rays, backlit cloud deck,
// pinpoint twilight stars, liquid ocean Fresnel reflection, and click optical shockwaves.

struct AfterglowParams {
  time_aspect_quality_alpha: vec4f, // x = time, y = aspect, z = quality, w = blendAlpha
  pointer: vec4f,
  pulse0: vec4f,
  pulse1: vec4f,
}

@group(0) @binding(0) var<uniform> u: AfterglowParams;

fn ag_domain_warp(p: vec2f, t: f32) -> f32 {
  let q = vec2f(
    fbmSimplex2d(p + vec2f(t * 0.055, -t * 0.028), 3, 2.02, 0.52),
    fbmSimplex2d(p + vec2f(-t * 0.045 + 5.2, t * 0.036 + 1.3), 3, 2.02, 0.52)
  );
  return fbmSimplex2d(p + q * 1.12 + vec2f(t * 0.022, 0.0), 4, 2.05, 0.52);
}

fn ag_stars(uv: vec2f, aspect: f32, time: f32, scale: f32, threshold: f32) -> f32 {
  let p = vec2f(uv.x * aspect, uv.y) * scale;
  let cell = floor(p);
  let local = fract(p) - vec2f(0.5);
  let rnd = hash2(cell + vec2f(41.7, 13.9));
  let present = step(threshold, rnd.x);
  let jitter = (hash2(cell + vec2f(9.2, 77.4)) - vec2f(0.5)) * 0.62;
  let d = length(local - jitter);
  let radius = 0.052 + rnd.y * 0.072;
  let dotVal = smoothstep(radius, radius * 0.12, d);
  let twinkle = 0.48 + 0.52 * sin(time * (2.1 + rnd.y * 2.8) + rnd.x * 62.0);
  return dotVal * present * twinkle;
}

fn ag_eval_pulse(uv: vec2f, aspect: f32, pulse: vec4f) -> vec3f {
  if (pulse.w <= 0.001) {
    return vec3f(0.0);
  }
  let delta = (uv - pulse.xy) * vec2f(aspect, 1.0);
  let dist = length(delta) + 0.0002;
  let dir = delta / dist;
  let band = dist - pulse.z;

  let env1 = exp(-band * band * 420.0);
  let env2 = exp(-(band + 0.055) * (band + 0.055) * 580.0);
  let crest = sin(band * 52.0) * env1 + 0.45 * sin((band + 0.055) * 64.0) * env2;

  let disp = dir * crest * pulse.w * 0.036;
  let glow = (env1 * 0.78 + env2 * 0.36) * pulse.w;
  return vec3f(disp.x, disp.y, glow);
}

@fragment
fn fs_main(@location(0) uv_in: vec2f) -> @location(0) vec4f {
  let time = u.time_aspect_quality_alpha.x;
  let aspect = max(0.32, u.time_aspect_quality_alpha.y);
  let blendAlpha = u.time_aspect_quality_alpha.w;
  let ptr = u.pointer.xy;

  let sw0 = ag_eval_pulse(uv_in, aspect, u.pulse0);
  let sw1 = ag_eval_pulse(uv_in, aspect, u.pulse1);
  let swDisp = vec2f((sw0.x + sw1.x) / aspect, sw0.y + sw1.y);
  let swGlow = sw0.z + sw1.z;
  let uv = clamp(uv_in + swDisp * 0.72, vec2f(0.001), vec2f(0.999));

  let cDeep = vec3f(0.06, 0.08, 0.19);
  let cAccent = vec3f(0.92, 0.27, 0.24);
  let cCore = vec3f(1.22, 0.74, 0.32);

  let horizonY = 0.56 + (ptr.y - 0.5) * 0.025;
  let sunPos = vec2f(0.64 + (ptr.x - 0.5) * 0.09, horizonY - 0.045);
  let sunAspect = vec2f(sunPos.x * aspect, sunPos.y);

  let isWater = uv.y > horizonY;
  var sampleUv = uv;
  var waterDepth = 0.0;
  var rippleN = vec2f(0.0);

  if (isWater) {
    waterDepth = (uv.y - horizonY) / max(1.0 - horizonY, 0.001);
    let perspZ = 1.0 / (waterDepth + 0.034);
    let waveCoord = vec2f((uv.x - 0.5) * aspect * perspZ * 0.44, perspZ * 0.78 - time * 0.52);
    let r1 = simplex2d(waveCoord * 2.2 + vec2f(time * 0.13, 0.0));
    let r2 = simplex2d(waveCoord * 5.6 - vec2f(time * 0.24, time * 0.16));
    let r3 = simplex2d(waveCoord * 12.0 + vec2f(0.0, time * 0.42));

    let ptrDelta = (uv - ptr) * vec2f(aspect, 1.0);
    let ptrDist = length(ptrDelta);
    let ptrWake = sin(ptrDist * 38.0 - time * 5.4) * exp(-ptrDist * 5.2) * 0.55;

    let nVal = (r1 * 0.54 + r2 * 0.30 + r3 * 0.16) * (0.44 + waterDepth * 0.90) + ptrWake + swGlow * 0.35;
    rippleN = vec2f(nVal, r2 * 0.52 + ptrWake * 0.42) * 0.023;

    let mirroredY = horizonY - (uv.y - horizonY) * 0.94;
    sampleUv = vec2f(
      uv.x + rippleN.x * (0.65 + waterDepth * 1.75),
      clamp(mirroredY + rippleN.y * 0.55, 0.0, horizonY)
    );
  }

  let skyT = clamp(sampleUv.y / max(horizonY, 0.001), 0.0, 1.0);
  let sAspect = vec2f(sampleUv.x * aspect, sampleUv.y);
  let dSun = length(sAspect - sunAspect);

  var sky = mix(cDeep * 0.18, cDeep * 0.88, smoothstep(0.0, 0.58, skyT));
  sky = mix(sky, cAccent * 0.50, pow(skyT, 2.8) * (0.38 + 0.62 * exp(-dSun * 1.15)));
  sky = sky + cCore * pow(skyT, 7.2) * (0.42 + 0.88 * exp(-dSun * 1.85));

  let sunCorona = exp(-dSun * 4.4) * 0.52 + exp(-dSun * 13.0) * 1.18;
  let sunDisc = smoothstep(0.062, 0.018, dSun) * 2.85;
  sky = sky + cCore * (sunCorona + sunDisc);
  sky = sky + cAccent * exp(-dSun * 2.3) * 0.28;

  // Skip 10-octave domain-warped clouds outside the visible cloud elevation band
  let cloudY = (horizonY - sampleUv.y) / max(horizonY, 0.001);
  if (cloudY > 0.02 && cloudY < 0.95) {
    let cloudBand = smoothstep(0.02, 0.20, cloudY) * smoothstep(0.95, 0.22, cloudY);
    let cloudCoord = vec2f(
      (sampleUv.x - 0.5) * aspect / (cloudY + 0.28) * 0.66 + time * 0.016,
      1.0 / (cloudY + 0.28) * 0.36
    );
    let cloudDensity = ag_domain_warp(cloudCoord * 0.72, time * 0.28);
    let cloudSoft = smoothstep(-0.22, 0.48, cloudDensity);
    let cloudMask = cloudSoft * cloudBand;

    let sunBacklight = exp(-dSun * 3.1);
    let cloudShadow = mix(cDeep * 0.15, cAccent * 0.14, pow(skyT, 2.0));
    let cloudLit = mix(cAccent * 0.70, cCore * 1.75, sunBacklight);
    let rim = smoothstep(0.10, 0.58, cloudSoft) * (0.22 + 0.78 * sunBacklight);
    sky = mix(sky, mix(cloudShadow, cloudLit, rim), cloudMask * 0.72);
  }

  let toSun = sAspect - sunAspect;
  let rayAngle = atan2(toSun.y, toSun.x);
  let ray1 = simplex2d(vec2f(rayAngle * 5.2, time * 0.07));
  let ray2 = simplex2d(vec2f(rayAngle * 12.5 + 3.7, -time * 0.04));
  let shafts = pow(smoothstep(-0.04, 0.78, ray1 * 0.68 + ray2 * 0.32), 1.85);
  let rayFade = exp(-dSun * 1.75) * smoothstep(0.03, 0.15, dSun);
  sky = sky + mix(cAccent, cCore, 0.72) * shafts * rayFade * 0.46;

  if (sampleUv.y > horizonY - 0.056) {
    let ridgeNoise = fbmSimplex2d(vec2f(sampleUv.x * 4.2 + 1.4, 0.2), 3, 2.1, 0.5);
    let ridgeHeight = (0.014 + max(0.0, ridgeNoise) * 0.038) * smoothstep(0.84, 0.08, abs(sampleUv.x - 0.20));
    let ridgeMask = smoothstep(horizonY - ridgeHeight - 0.003, horizonY - ridgeHeight + 0.003, sampleUv.y);
    let ridgeCol = mix(cDeep * 0.06, cAccent * 0.08, exp(-dSun * 2.8));
    sky = mix(sky, ridgeCol, ridgeMask * 0.92);
  }

  var outCol = sky;

  if (!isWater) {
    let starVis = smoothstep(0.42, 0.04, skyT);
    if (starVis > 0.005) {
      let starSpark = ag_stars(uv, aspect, time, 62.0, 0.964);
      outCol = outCol + vec3f(0.95, 0.92, 1.0) * starSpark * starVis * 1.1;
    }
  } else {
    let fresnel = mix(0.80, 0.19, pow(waterDepth, 0.58));
    let abyss = cDeep * vec3f(0.06, 0.08, 0.15);
    var water = mix(abyss, sky * 0.76, fresnel);

    let xFromSun = abs((uv.x - sunPos.x) * aspect + rippleN.x * 3.1);
    let pathWidth = 0.02 + waterDepth * 0.14;
    let sunPath = exp(-(xFromSun * xFromSun) / (pathWidth * pathWidth));
    let sparkle = pow(smoothstep(0.28, 0.86, sin(rippleN.x * 260.0 + time * 2.8) * 0.5 + 0.5), 1.9);
    water = water + cCore * sunPath * (0.36 + sparkle * 2.15) * (1.0 - waterDepth * 0.42);

    let crestShade = smoothstep(-0.015, 0.02, rippleN.x) * 0.15;
    water = water * (0.86 + crestShade);

    let seam = exp(-waterDepth * 44.0);
    water = water + mix(cAccent, cCore, 0.78) * seam * 0.45;
    outCol = water;
  }

  if (swGlow > 0.001) {
    let spectral = vec3f(1.05, 0.68, 0.34) * sw0.z + vec3f(0.38, 0.82, 1.12) * sw1.z;
    outCol = outCol + spectral * 0.58;
  }

  let dPtr = length((uv_in - ptr) * vec2f(aspect, 1.0));
  outCol = outCol + mix(cAccent, cCore, 0.65) * exp(-dPtr * 9.5) * 0.07;

  return vec4f(max(outCol, vec3f(0.0)), blendAlpha);
}
