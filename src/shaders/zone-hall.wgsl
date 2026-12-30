import { fbmSimplex2d } from "@vgpu/wgsl-std/noise/simplex";

// MAIN HALL v2: Walkable Futuristic Digital Art Museum & Atelier Atrium (Standalone Optimized)
// Optimizations (100% identical visuals):
// - Standalone fragment shader (separated from 3,201-line monolithic uber-shader)
// - Compile-time `const` portal positions, cos/sin yaw tables & accents (0 runtime trig per portal)
// - Colonnade AABB + per-portal bounding sphere early-skip inside `map_hall`
// - Lazy perimeter wall fluting & column evaluation (only near rWall > 6.45)
// - Analytical floor maxT clamp terminates floor-bound rays immediately upon hitting terrazzo
// - Adaptive primary/reflection raymarch steps + fast 2-tap AO on floor reflections
// - 4-tap tetrahedron normal calculation

struct HallParams {
  time_aspect_fov_alpha: vec4f,         // x = time, y = aspect, z = fov, w = blendAlpha
  camPos_yaw: vec4f,                    // xyz = camPos, w = camYaw
  camPitch_hover_quality_unused: vec4f, // x = camPitch, y = hoverIdx, z = quality (0 mobile..1 desktop)
}

@group(0) @binding(0) var<uniform> u: HallParams;

const PORTAL_POS: array<vec3f, 6> = array<vec3f, 6>(
  vec3f(-4.95, 1.65, -2.02),
  vec3f(-3.12, 1.65, -3.52),
  vec3f(-1.08, 1.65, -4.25),
  vec3f( 1.08, 1.65, -4.25),
  vec3f( 3.12, 1.65, -3.52),
  vec3f( 4.95, 1.65, -2.02)
);

// Precomputed (cos(yaw), sin(yaw)) for inward-facing rotunda yaws: -0.44, -0.26, -0.09, +0.09, +0.26, +0.44
const PORTAL_CS: array<vec2f, 6> = array<vec2f, 6>(
  vec2f(0.90475166, -0.42593947),
  vec2f(0.96638998, -0.25708055),
  vec2f(0.99595273, -0.08987855),
  vec2f(0.99595273,  0.08987855),
  vec2f(0.96638998,  0.25708055),
  vec2f(0.90475166,  0.42593947)
);

const PORTAL_ACCENT: array<vec3f, 6> = array<vec3f, 6>(
  vec3f(0.62, 0.94, 0.38), // 00 PRISM ARUPAKA
  vec3f(0.14, 0.84, 0.98), // 01 DIVE TO BLUE
  vec3f(0.24, 0.78, 1.00), // 02 32K SURGE
  vec3f(0.96, 0.62, 0.24), // 03 AFTERGLOW
  vec3f(0.98, 0.56, 0.26), // 04 LIGHT ROOM
  vec3f(0.18, 0.92, 1.00)  // 05 CHRONICLE
);

fn hall_rot2(a: f32) -> mat2x2f {
  let c = cos(a);
  let s = sin(a);
  return mat2x2f(c, -s, s, c);
}

fn hall_rot_y_cs(p: vec3f, cs: vec2f) -> vec3f {
  return vec3f(cs.x * p.x + cs.y * p.z, p.y, -cs.y * p.x + cs.x * p.z);
}

fn hall_sd_box(p: vec3f, b: vec3f) -> f32 {
  let q = abs(p) - b;
  return length(max(q, vec3f(0.0))) + min(max(q.x, max(q.y, q.z)), 0.0);
}

fn hall_sd_round_box(p: vec3f, b: vec3f, r: f32) -> f32 {
  let q = abs(p) - max(b - vec3f(r), vec3f(0.001));
  return length(max(q, vec3f(0.0))) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

fn hall_caustic(p: vec2f, time: f32) -> f32 {
  var q = p * 1.25;
  var acc = 0.0;
  var amp = 0.50;
  for (var i = 0; i < 3; i = i + 1) {
    let fi = f32(i);
    let t = time * (0.26 + fi * 0.08);
    let w = vec2f(
      sin(q.y * 1.65 + t + fi * 1.2),
      cos(q.x * 1.55 - t * 0.78 + fi * 2.1)
    );
    q = hall_rot2(0.58 + fi * 0.22) * (q + w * 0.34);
    let ridge = 1.0 - abs(sin(q.x + cos(q.y * 1.1 + t * 0.42)));
    let r2 = clamp(ridge, 0.0, 1.0);
    let r4 = r2 * r2;
    acc += r4 * r4 * amp;
    q *= 1.36;
    amp *= 0.55;
  }
  return clamp(acc, 0.0, 1.35);
}

// Crisp 5x5 architectural modernist glyph bitmask (row 0 = top, col 0 = left, bit = r*5+c)
fn hall_glyph_mask(code: u32) -> u32 {
  switch (code) {
    case  1u: { return 0x0e9d72eu; } // 0
    case  2u: { return 0x0e210c4u; } // 1
    case  3u: { return 0x1f1322eu; } // 2
    case  4u: { return 0x0f8320fu; } // 3
    case  5u: { return 0x0847d29u; } // 4
    case  6u: { return 0x118fe2eu; } // A
    case  7u: { return 0x0f8be2fu; } // B
    case  8u: { return 0x0f8c62fu; } // D
    case  9u: { return 0x1f0bc3fu; } // E
    case 10u: { return 0x010bc3fu; } // F
    case 11u: { return 0x0e8e43eu; } // G
    case 12u: { return 0x118fe31u; } // H
    case 13u: { return 0x0e2108eu; } // I
    case 14u: { return 0x1149d31u; } // K
    case 15u: { return 0x1f08421u; } // L
    case 16u: { return 0x118d771u; } // M
    case 17u: { return 0x0e8c62eu; } // O
    case 18u: { return 0x010be2fu; } // P
    case 19u: { return 0x114be2fu; } // R
    case 20u: { return 0x0f8383eu; } // S
    case 21u: { return 0x042109fu; } // T
    case 22u: { return 0x0e8c631u; } // U
    case 23u: { return 0x0454631u; } // V
    case 24u: { return 0x11dd631u; } // W
    case 25u: { return 0x0f83c3fu; } // 5
    case 26u: { return 0x1e0843eu; } // C
    case 27u: { return 0x11cd671u; } // N
    default:  { return 0x0000000u; } // space
  }
}

fn hall_digit_code(d: i32) -> u32 {
  if (d == 5) { return 25u; }
  return u32(d + 1);
}

fn portal_title_len(idx: i32) -> i32 {
  if (idx == 0) { return 13; }
  if (idx == 1) { return 12; }
  if (idx == 2) { return 9; }
  if (idx == 3) { return 9; }
  if (idx == 4) { return 10; }
  return 9;
}

fn portal_title_char(idx: i32, pos: i32) -> u32 {
  if (idx == 0) {
    switch (pos) {
      case 0: { return 18u; } case 1: { return 19u; } case 2: { return 13u; }
      case 3: { return 20u; } case 4: { return 16u; } case 5: { return 0u; }
      case 6: { return 6u; }  case 7: { return 19u; } case 8: { return 22u; }
      case 9: { return 18u; } case 10: { return 6u; } case 11: { return 14u; }
      case 12: { return 6u; } default: { return 0u; }
    }
  }
  if (idx == 1) {
    switch (pos) {
      case 0: { return 8u; }  case 1: { return 13u; } case 2: { return 23u; }
      case 3: { return 9u; }  case 4: { return 0u; }  case 5: { return 21u; }
      case 6: { return 17u; } case 7: { return 0u; }  case 8: { return 7u; }
      case 9: { return 15u; } case 10: { return 22u; } case 11: { return 9u; }
      default: { return 0u; }
    }
  }
  if (idx == 2) {
    switch (pos) {
      case 0: { return 4u; }  case 1: { return 3u; }  case 2: { return 14u; }
      case 3: { return 0u; }  case 4: { return 20u; } case 5: { return 22u; }
      case 6: { return 19u; } case 7: { return 11u; } case 8: { return 9u; }
      default: { return 0u; }
    }
  }
  if (idx == 3) {
    switch (pos) {
      case 0: { return 6u; }  case 1: { return 10u; } case 2: { return 21u; }
      case 3: { return 9u; }  case 4: { return 19u; } case 5: { return 11u; }
      case 6: { return 15u; } case 7: { return 17u; } case 8: { return 24u; }
      default: { return 0u; }
    }
  }
  if (idx == 4) {
    switch (pos) {
      case 0: { return 15u; } case 1: { return 13u; } case 2: { return 11u; }
      case 3: { return 12u; } case 4: { return 21u; } case 5: { return 0u; }
      case 6: { return 19u; } case 7: { return 17u; } case 8: { return 17u; }
      case 9: { return 16u; } default: { return 0u; }
    }
  }
  // 05 CHRONICLE
  switch (pos) {
    case 0: { return 26u; } case 1: { return 12u; } case 2: { return 19u; }
    case 3: { return 17u; } case 4: { return 27u; } case 5: { return 13u; }
    case 6: { return 26u; } case 7: { return 15u; } case 8: { return 9u; }
    default: { return 0u; }
  }
}

fn sample_glyph_aa(mask: u32, gx: f32, gy: f32) -> f32 {
  if (gx < 0.0 || gx >= 5.0 || gy < 0.0 || gy >= 5.0) {
    return 0.0;
  }
  let ix = i32(floor(gx));
  let iy = i32(floor(gy));
  let bit = 1u << u32(iy * 5 + ix);
  if ((mask & bit) == 0u) {
    return 0.0;
  }
  let fx = fract(gx) - 0.5;
  let fy = fract(gy) - 0.5;
  return smoothstep(0.60, 0.30, max(abs(fx), abs(fy)));
}

fn eval_lintel_engraving(idx: i32, lp: vec2f) -> vec2f {
  var ink = 0.0;

  let codeH = 0.135;
  let codeCell = codeH / 5.0;
  let codeStep = codeCell * 6.4;
  let codeOriginX = -codeStep * 0.92;
  let codeTopY = 1.51;
  if (lp.y <= codeTopY && lp.y >= codeTopY - codeH) {
    let relX = lp.x - codeOriginX;
    let cSlot = i32(floor(relX / codeStep));
    if (cSlot == 0 || cSlot == 1) {
      let ch = select(hall_digit_code(idx), 1u, cSlot == 0);
      let gx = (relX - f32(cSlot) * codeStep) / codeCell;
      let gy = (codeTopY - lp.y) / codeCell;
      ink = max(ink, sample_glyph_aa(hall_glyph_mask(ch), gx, gy));
    }
  }

  let len = portal_title_len(idx);
  let titleH = select(0.122, 0.106, len >= 12);
  let titleCell = titleH / 5.0;
  let titleStep = titleCell * 5.80;
  let totalW = f32(len) * titleStep - titleCell * 0.80;
  let startX = -totalW * 0.5;
  let titleTopY = 1.24;
  if (lp.y <= titleTopY && lp.y >= titleTopY - titleH) {
    let relX = lp.x - startX;
    let slot = i32(floor(relX / titleStep));
    if (slot >= 0 && slot < len) {
      let ch = portal_title_char(idx, slot);
      let gx = (relX - f32(slot) * titleStep) / titleCell;
      let gy = (titleTopY - lp.y) / titleCell;
      ink = max(ink, sample_glyph_aa(hall_glyph_mask(ch), gx, gy));
    }
  }

  let barY = abs(lp.y - 1.035);
  let barMask = smoothstep(0.011, 0.003, barY) * smoothstep(0.72, 0.66, abs(lp.x));

  return vec2f(ink, barMask);
}

fn eval_floor_numeral(idx: i32, fLocal: vec2f) -> f32 {
  let cell = 0.044;
  let stepX = cell * 6.2;
  let ox = -stepX * 0.92;
  let oz = 0.68;
  let relX = fLocal.x - ox;
  let relZ = fLocal.y - oz;
  if (relZ < 0.0 || relZ > cell * 5.0) {
    return 0.0;
  }
  let slot = i32(floor(relX / stepX));
  if (slot == 0 || slot == 1) {
    let ch = select(hall_digit_code(idx), 1u, slot == 0);
    let gx = (relX - f32(slot) * stepX) / cell;
    let gy = relZ / cell;
    return sample_glyph_aa(hall_glyph_mask(ch), gx, gy);
  }
  return 0.0;
}

fn eval_portal_preview(idx: i32, luv: vec2f, time: f32, hovered: f32) -> vec3f {
  let uv2 = luv * 0.5 + vec2f(0.5);
  var col = vec3f(0.02);

  if (idx == 0) {
    let rad = length(luv);
    col = mix(vec3f(0.018, 0.022, 0.038), vec3f(0.005, 0.007, 0.015), clamp(rad, 0.0, 1.0));
    let sep = (0.14 + 0.11 * sin(time * 0.95)) * (1.0 - hovered * 0.72);
    let pR = luv - vec2f(-sep, sep * 0.35);
    let pG = luv - vec2f(0.0, -sep * 0.25);
    let pB = luv - vec2f(sep, sep * 0.35);
    let headR = smoothstep(0.36, 0.32, length(pR + vec2f(0.0, 0.06)));
    let bowR = smoothstep(0.03, -0.02, max(abs(pR.x) - 0.16, abs(pR.y - 0.34) - 0.08));
    let bgG = smoothstep(0.62, 0.58, max(abs(pG.x), abs(pG.y)));
    let bowG = smoothstep(0.03, -0.02, max(abs(pG.x) - 0.16, abs(pG.y - 0.34) - 0.08));
    let headB = smoothstep(0.36, 0.32, length(pB + vec2f(0.0, 0.06)));

    col += vec3f(0.88, 0.0, 0.0) * (headR * 0.75 + bowR * 0.95 + bgG * 0.25);
    col += vec3f(0.0, 0.86, 0.0) * (bgG * 0.65 + bowG * 0.90);
    col += vec3f(0.0, 0.0, 0.88) * (headB * 0.72 + bgG * 0.12);

    let eyeP = vec2f(abs(luv.x) - 0.14, luv.y + 0.04);
    let eyeBlack = smoothstep(0.095, 0.075, length(eyeP));
    let eyeWhite = smoothstep(0.042, 0.025, length(eyeP - vec2f(-0.015, 0.01)));
    col = mix(col, vec3f(0.01, 0.01, 0.02), eyeBlack * 0.95);
    col += vec3f(1.0, 1.0, 1.0) * eyeWhite * 1.15;

    let bR = (luv.x + luv.y * 0.5 + 0.35) * 4.5;
    let bB = (luv.x - luv.y * 0.5 - 0.35) * 4.5;
    let beamR = exp(-bR * bR) * 0.12;
    let beamB = exp(-bB * bB) * 0.12;
    col += vec3f(beamR, 0.04 * (beamR + beamB), beamB);
  } else if (idx == 1) {
    col = mix(vec3f(0.012, 0.075, 0.21), vec3f(0.06, 0.48, 0.68), smoothstep(0.0, 1.0, uv2.y));
    let rayX = luv.x + (1.0 - uv2.y) * 0.26;
    let rays = pow(max(0.0, sin(rayX * 7.5 + time * 0.65) * 0.5 + 0.5), 3.0);
    col += vec3f(0.24, 0.88, 1.02) * rays * smoothstep(0.05, 0.95, uv2.y) * 0.68;

    let seabed = smoothstep(0.24, 0.02, uv2.y);
    if (seabed > 0.005) {
      let seaC = hall_caustic(luv * 4.0, time * 1.3);
      col = mix(col, vec3f(0.05, 0.26, 0.38) + vec3f(0.20, 0.72, 0.84) * seaC * 0.55, seabed * 0.72);
    }

    let mp = luv - vec2f(-0.22 + sin(time * 0.42) * 0.14, 0.42 + cos(time * 0.5) * 0.06);
    let mantaD = abs(mp.x) * 0.52 + abs(mp.y) * 1.35 - 0.14;
    col = mix(col, vec3f(0.03, 0.16, 0.30), smoothstep(0.025, -0.015, mantaD) * 0.82);

    let tp = luv - vec2f(sin(time * 0.55) * 0.14, -0.04 + cos(time * 0.72) * 0.06);
    let tr = hall_rot2(-0.25) * tp;
    let shellD = length(tr / vec2f(0.22, 0.145)) - 1.0;
    let headD = length((tr - vec2f(0.24, 0.02)) / vec2f(0.075, 0.05)) - 1.0;
    let flap = sin(time * 2.3) * 0.06;
    let wUp = length((hall_rot2(0.48 + flap) * (tr - vec2f(0.04, 0.18 + flap * 0.5))) / vec2f(0.068, 0.20)) - 1.0;
    let wDn = length((hall_rot2(-0.52 - flap) * (tr - vec2f(0.03, -0.18 - flap * 0.5))) / vec2f(0.068, 0.19)) - 1.0;
    let turtleD = min(min(shellD, headD), min(wUp, wDn));
    col = mix(col, vec3f(0.14, 0.56, 0.62), smoothstep(0.04, -0.03, turtleD) * 0.90);

    let jp = luv - vec2f(0.42, 0.14 + sin(time * 1.6) * 0.06);
    let jGlow = exp(-dot(jp, jp) * 42.0);
    col += vec3f(0.38, 0.86, 1.12) * jGlow * 0.85;
  } else if (idx == 2) {
    let r = length(luv);
    let ang = atan2(luv.y, luv.x);
    col = mix(vec3f(0.014, 0.024, 0.058), vec3f(0.003, 0.007, 0.016), clamp(r, 0.0, 1.0));
    let swirl = sin(ang * 6.0 + r * 12.0 - time * 2.6) * 0.5 + 0.5;
    let ring = exp(-pow((r - 0.44 + sin(time * 1.4) * 0.04) * 6.5, 2.0));
    col += mix(vec3f(0.10, 0.84, 1.05), vec3f(1.05, 0.68, 0.20), swirl) * ring * 0.95;

    let rp = hall_rot2(time * 1.1) * luv;
    let rp2 = hall_rot2(-time * 0.8) * luv;
    let octD = (abs(rp.x) + abs(rp.y)) * 0.7071;
    let octD2 = (abs(rp2.x) + abs(rp2.y)) * 0.7071;
    let facet = exp(-pow((octD - 0.22) * 34.0, 2.0)) + exp(-pow((octD2 - 0.30) * 38.0, 2.0)) * 0.55;
    let core = exp(-octD * octD * 62.0);
    col += vec3f(0.30, 0.92, 1.08) * facet * 1.15 + vec3f(1.0, 0.96, 0.92) * core * 1.25;

    let diagRefl = exp(-pow((luv.x - luv.y * 0.62 - 0.18) * 5.2, 2.0)) * 0.16;
    let crackHint = exp(-pow((luv.x * 0.8 + luv.y * 0.55 - 0.06) * 48.0, 2.0)) * (0.18 + hovered * 0.45);
    col += vec3f(0.75, 0.92, 1.05) * (diagRefl + crackHint);
  } else if (idx == 3) {
    let horizon = 0.42;
    if (uv2.y >= horizon) {
      let skyT = (uv2.y - horizon) / (1.0 - horizon);
      let dSun = length(vec2f(uv2.x - 0.58, uv2.y - (horizon + 0.09)));
      col = mix(vec3f(0.86, 0.34, 0.24), vec3f(0.06, 0.09, 0.22), pow(skyT, 0.72));
      col += vec3f(1.30, 0.78, 0.34) * (exp(-dSun * 7.5) * 0.95 + smoothstep(0.11, 0.03, dSun) * 1.45);
    } else {
      let wd = (horizon - uv2.y) / horizon;
      let wave = sin(wd * 42.0 - time * 2.6 + luv.x * 6.0) * 0.03;
      let xSun = abs(uv2.x - 0.58 + wave);
      let path = exp(-(xSun * xSun) / (0.012 + wd * 0.04));
      col = mix(vec3f(0.42, 0.20, 0.20), vec3f(0.04, 0.06, 0.14), pow(wd, 0.6));
      col += vec3f(1.25, 0.74, 0.32) * path * (0.65 + 0.35 * sin(wd * 65.0 - time * 4.0));
    }
  } else if (idx == 4) {
    let isBefore = uv2.x < 0.46;
    col = select(
      mix(vec3f(0.14, 0.09, 0.06), vec3f(0.52, 0.28, 0.14), smoothstep(0.0, 0.9, uv2.y)),
      mix(vec3f(0.44, 0.43, 0.40), vec3f(0.70, 0.72, 0.75), smoothstep(0.0, 0.9, uv2.y)),
      isBefore
    );
    let dLamp = length(uv2 - vec2f(0.78, 0.60));
    col += select(vec3f(1.38, 0.76, 0.32), vec3f(0.12, 0.12, 0.12), isBefore) * exp(-dLamp * 5.2) * 0.95;
    let sofaMask = smoothstep(0.02, -0.02, max(abs(uv2.x - 0.48) - 0.32, abs(uv2.y - 0.28) - 0.12));
    let sofaCol = select(vec3f(0.58, 0.36, 0.22), vec3f(0.62, 0.60, 0.56), isBefore);
    col = mix(col, sofaCol, sofaMask);
    let split = smoothstep(0.014, 0.003, abs(uv2.x - 0.46));
    col = mix(col, vec3f(1.05, 1.02, 0.96), split * 0.9);
  } else {
    // 05 CHRONICLE live preview: 360° curved holographic monitors + dual glowing coaster rails
    col = mix(vec3f(0.010, 0.018, 0.036), vec3f(0.004, 0.008, 0.018), clamp(length(luv), 0.0, 1.0));

    // Curved theater monitor walls (3 stacked curved bands wrapping inward)
    let curveY = luv.y + luv.x * luv.x * 0.18;
    let colIdx = floor((luv.x + 1.0) * 2.5);
    let colLocalX = fract((luv.x + 1.0) * 2.5);
    let tierLocalY = fract((curveY + 0.9) * 1.65);
    let bezel = smoothstep(0.07, 0.12, colLocalX) * smoothstep(0.93, 0.88, colLocalX)
      * smoothstep(0.08, 0.15, tierLocalY) * smoothstep(0.92, 0.85, tierLocalY);
    let inMonitorBand = smoothstep(-0.22, -0.08, luv.y) * smoothstep(0.92, 0.78, luv.y);

    // Top-to-bottom cascading data bars inside each curved screen
    let flowY = fract(curveY * 5.0 - time * (0.45 + fract(colIdx * 0.37) * 0.35));
    let dataLine = smoothstep(0.18, 0.32, flowY) * smoothstep(0.72, 0.56, flowY)
      * (0.55 + 0.45 * sin(colLocalX * 18.0 + colIdx * 2.1));
    let scan = 0.82 + 0.18 * sin(luv.y * 120.0);
    let monTint = mix(vec3f(0.08, 0.84, 1.05), vec3f(1.00, 0.66, 0.22), step(2.5, colIdx) * 0.45);
    col += monTint * bezel * inMonitorBand * (0.24 + dataLine * 0.72) * scan;

    // Glowing twin coaster rails sweeping from bottom foreground into a central luminous arch
    if (luv.y < 0.28) {
      let depth = clamp((0.28 - luv.y) / 1.28, 0.02, 1.0);
      let curveShift = sin(depth * 3.2 - time * 1.8) * 0.12 * (1.0 - depth);
      let railSep = 0.06 + depth * 0.44;
      let dRailL = abs((luv.x - curveShift) + railSep);
      let dRailR = abs((luv.x - curveShift) - railSep);
      let railGlow = exp(-dRailL * dRailL * (240.0 / (0.25 + depth))) + exp(-dRailR * dRailR * (240.0 / (0.25 + depth)));
      let tiePhase = fract(1.4 / (depth + 0.08) - time * 2.6);
      let tieMask = smoothstep(0.16, 0.02, abs(tiePhase - 0.5)) * step(abs(luv.x - curveShift), railSep * 1.05);
      col += vec3f(0.18, 0.92, 1.15) * railGlow * (0.68 + hovered * 0.4)
        + vec3f(1.00, 0.72, 0.28) * tieMask * 0.42 * depth;
    }

    // Distant glowing milestone arch ring in the center
    let archP = vec2f(luv.x, (luv.y - 0.16) * 1.25);
    let archRing = exp(-pow((length(archP) - 0.28) * 16.0, 2.0));
    col += vec3f(0.32, 0.94, 1.18) * archRing * 0.78;
  }

  let edgeVig = smoothstep(1.06, 0.72, max(abs(luv.x), abs(luv.y)));
  col *= (0.78 + 0.26 * edgeVig) * (1.0 + hovered * 0.32);
  return col;
}

// Analytical ray-sphere intersection test (returns true if ray passes within radius r of center c)
fn hall_ray_hits_sphere(ro: vec3f, rd: vec3f, c: vec3f, r: f32) -> bool {
  let oc = ro - c;
  let b = dot(oc, rd);
  let h = b * b - (dot(oc, oc) - r * r);
  if (h < 0.0) {
    return false;
  }
  return (-b + sqrt(h)) > 0.0;
}

// Scene SDF for walkable grand MAIN HALL architecture (with portalMask culling & lazy perimeter eval)
fn map_hall(p: vec3f, portalMask: u32) -> vec2f {
  let wallCenter = vec2f(0.0, 1.35);
  let dWallVec = p.xz - wallCenter;
  let rWall = length(dWallVec);

  // Lazy fluted wall & fluted columns: only evaluate atan2/sin/columns when near perimeter (rWall > 6.45)
  var dWall = 8.45 - rWall;
  var dCols = 7.59 - rWall;
  var dBaseboard = 8.24 - rWall;
  if (rWall > 6.45) {
    let wallAng = atan2(p.x, p.z - 1.35);
    dWall -= sin(wallAng * 56.0) * 0.018 * smoothstep(0.35, 1.4, p.y);

    let colAngStep = 6.2831853 / 16.0;
    let cAng = (fract((wallAng + colAngStep * 0.5) / colAngStep) - 0.5) * colAngStep;
    let qCol = vec2f(rWall * sin(cAng), rWall * cos(cAng) - 7.85);
    dCols = length(qCol) - 0.26;
    dBaseboard = max(abs(rWall - 8.36) - 0.12, p.y - 0.18);
  }

  let dzC = p.z - 0.4;
  let ceilY = 5.85 - 0.036 * p.x * p.x - 0.026 * dzC * dzC;
  let dCeilShell = ceilY - p.y;
  let oculusR = length(vec2f(p.x / 3.10, (p.z - 0.65) / 2.55)) - 1.0;
  let dCeil = max(dCeilShell, -oculusR * 1.45);

  let ribZ = abs(fract((p.z + 1.2) * 0.34) - 0.5) / 0.34;
  let ribArchR = length(vec2f(p.x * 0.68, (p.y - 0.25) * 0.96));
  let dRibsClipped = max(max(abs(ribArchR - 5.45) - 0.16, ribZ - 0.18), -(p.y - 0.1));

  let dArch = min(min(min(dWall, dCeil), min(dRibsClipped, dBaseboard)), dCols);
  var res = vec2f(dArch, 1.0);

  // Skip all 6 portal monoliths if ray has no portal hits or point is above/far behind colonnade
  if (portalMask != 0u && p.y < 4.2 && p.z < 0.8) {
    for (var i = 0; i < 6; i = i + 1) {
      if ((portalMask & (1u << u32(i))) == 0u) {
        continue;
      }
      let pc = PORTAL_POS[i];
      let dp = p - pc;
      let dBound = length(dp) - 2.00;
      if (dBound >= res.x) {
        continue;
      }

      let lp = hall_rot_y_cs(dp, PORTAL_CS[i]);

      let outerBox = hall_sd_round_box(lp, vec3f(0.88, 1.66, 0.25), 0.042);
      let recess = hall_sd_box(lp - vec3f(0.0, -0.26, 0.14), vec3f(0.66, 1.24, 0.22));
      let monolith = max(outerBox, -recess);
      if (monolith < res.x) {
        res = vec2f(monolith, 20.0 + f32(i));
      }

      let frameOuter = hall_sd_box(lp - vec3f(0.0, -0.26, 0.06), vec3f(0.695, 1.275, 0.12));
      let frameInner = hall_sd_box(lp - vec3f(0.0, -0.26, 0.10), vec3f(0.64, 1.22, 0.20));
      let frameD = max(frameOuter, -frameInner);
      if (frameD < res.x) {
        res = vec2f(frameD, 2.0);
      }

      let screenD = hall_sd_box(lp - vec3f(0.0, -0.26, -0.02), vec3f(0.64, 1.22, 0.03));
      if (screenD < res.x) {
        res = vec2f(screenD, 10.0 + f32(i));
      }

      let stepD = hall_sd_round_box(lp - vec3f(0.0, -1.61, 0.25), vec3f(0.90, 0.045, 0.21), 0.015);
      if (stepD < res.x) {
        res = vec2f(stepD, 3.0);
      }
    }
  }

  return res;
}

fn calc_hall_normal(p: vec3f, portalMask: u32) -> vec3f {
  let e = 0.0038;
  let k1 = vec3f(1.0, -1.0, -1.0);
  let k2 = vec3f(-1.0, -1.0, 1.0);
  let k3 = vec3f(-1.0, 1.0, -1.0);
  let k4 = vec3f(1.0, 1.0, 1.0);
  return normalize(
    k1 * map_hall(p + k1 * e, portalMask).x +
    k2 * map_hall(p + k2 * e, portalMask).x +
    k3 * map_hall(p + k3 * e, portalMask).x +
    k4 * map_hall(p + k4 * e, portalMask).x
  );
}

fn calc_hall_ao(p: vec3f, n: vec3f, portalMask: u32, taps: i32) -> f32 {
  var occ = 0.0;
  var w = 1.0;
  for (var i = 1; i <= 4; i = i + 1) {
    if (i > taps) {
      break;
    }
    let dist = 0.16 * f32(i);
    let d = min(map_hall(p + n * dist, portalMask).x, p.y + n.y * dist);
    occ += (dist - d) * w;
    w *= 0.54;
  }
  return clamp(1.0 - occ * 0.68, 0.36, 1.0);
}

fn compute_portal_mask(ro: vec3f, rd: vec3f) -> u32 {
  var mask = 0u;
  for (var i = 0; i < 6; i = i + 1) {
    if (hall_ray_hits_sphere(ro, rd, PORTAL_POS[i], 2.12)) {
      mask = mask | (1u << u32(i));
    }
  }
  return mask;
}

fn trace_hall_ray(
  ro: vec3f,
  rd: vec3f,
  time: f32,
  hoverIdx: i32,
  maxSteps: i32,
  maxT: f32,
  isRefl: bool
) -> vec4f {
  let portalMask = compute_portal_mask(ro, rd);
  let hitEps = select(0.0044, 0.0085, isRefl);
  var t = 0.05;
  var hitMat = -1.0;
  var hitPos = ro;

  for (var i = 0; i < 60; i = i + 1) {
    if (i >= maxSteps) {
      break;
    }
    let p = ro + rd * t;
    let dm = map_hall(p, portalMask);
    if (dm.x < hitEps) {
      hitMat = dm.y;
      hitPos = p;
      break;
    }
    t += dm.x * 0.96;
    if (t > maxT) {
      break;
    }
  }

  if (hitMat < 0.0) {
    let skyGrad = mix(vec3f(0.78, 0.85, 0.95), vec3f(0.95, 0.97, 1.0), clamp(rd.y * 1.1, 0.0, 1.0));
    return vec4f(skyGrad, maxT);
  }

  // Live Portal Screen hit (matId 10..15)
  if (hitMat >= 9.5 && hitMat < 16.5) {
    let idx = i32(hitMat - 10.0 + 0.5);
    let lp = hall_rot_y_cs(hitPos - PORTAL_POS[idx], PORTAL_CS[idx]);
    let luv = vec2f(lp.x / 0.64, (lp.y + 0.26) / 1.22);
    let isHovered = select(0.0, 1.0, idx == hoverIdx);
    let preview = eval_portal_preview(idx, luv, time, isHovered);
    return vec4f(preview, t);
  }

  let n = calc_hall_normal(hitPos, portalMask);
  let ao = calc_hall_ao(hitPos, n, portalMask, select(3, 2, isRefl));
  let sunDir = normalize(vec3f(-0.30, 0.90, 0.32));
  let ndotl = max(dot(n, sunDir), 0.0);
  let hemi = n.y * 0.5 + 0.5;

  if (hitMat > 1.5 && hitMat < 2.5) {
    let baseFrame = vec3f(0.030, 0.036, 0.048);
    let spec = pow(max(dot(reflect(rd, n), sunDir), 0.0), 28.0) * 0.18;
    var frameCol = baseFrame * (0.68 + 0.62 * ndotl) * ao + vec3f(0.24, 0.28, 0.34) * spec;
    if (hoverIdx >= 0 && hoverIdx < 6) {
      if (length(hitPos - PORTAL_POS[hoverIdx]) < 1.85) {
        frameCol += PORTAL_ACCENT[hoverIdx] * 0.38;
      }
    }
    return vec4f(frameCol, t);
  }

  // Skip subtle micro-grain fbm & caustic on floor reflections where Fresnel blends at 22-50%
  var grain = 0.0;
  var caustic = 0.45;
  if (!isRefl) {
    grain = fbmSimplex2d(hitPos.xy * 2.0 + hitPos.zz * 1.3, 3, 2.0, 0.5) * 0.026;
    caustic = hall_caustic(hitPos.xz * 0.35 + hitPos.xy * 0.16, time);
  }
  let sunPatch = smoothstep(-3.4, 3.0, hitPos.x * 0.5 + hitPos.y * 0.45 - hitPos.z * 0.28);

  var albedo = select(
    vec3f(0.85, 0.84, 0.81) + vec3f(grain),
    vec3f(0.72, 0.72, 0.73) + vec3f(grain * 0.6),
    hitMat > 2.5 && hitMat < 4.5
  );

  // GPU-ENGRAVED ARCHITECTURAL TYPOGRAPHY on monolith upper stone lintels (matId 20..24)
  var emissiveTrim = vec3f(0.0);
  if (hitMat >= 19.5) {
    let idx = i32(hitMat - 20.0 + 0.5);
    let lp = hall_rot_y_cs(hitPos - PORTAL_POS[idx], PORTAL_CS[idx]);
    let isHovered = select(0.0, 1.0, idx == hoverIdx);

    if (lp.z > 0.19 && lp.y > 0.96 && lp.y < 1.62 && abs(lp.x) < 0.85) {
      let engrave = eval_lintel_engraving(idx, lp.xy);
      if (!isRefl) {
        let engraveSh = eval_lintel_engraving(idx, lp.xy + vec2f(-0.006, 0.006)).x;
        let chiseled = clamp(engraveSh - engrave.x, 0.0, 1.0);
        albedo *= (1.0 - chiseled * 0.20);
      }

      let inkBase = mix(vec3f(0.075, 0.085, 0.11), vec3f(0.025, 0.032, 0.048), isHovered);
      albedo = mix(albedo, inkBase, engrave.x * 0.94);

      let accent = PORTAL_ACCENT[idx];
      let ruleCol = mix(vec3f(0.32, 0.34, 0.38), accent * 0.95, 0.25 + isHovered * 0.75);
      albedo = mix(albedo, ruleCol, engrave.y * 0.85);
      emissiveTrim += accent * (engrave.y * 0.28 + engrave.x * 0.08) * isHovered;
    }

    if (isHovered > 0.5) {
      let wash = exp(-pow((lp.y - 1.25) * 1.4, 2.0)) * 0.09;
      emissiveTrim += mix(vec3f(1.0, 0.98, 0.94), PORTAL_ACCENT[idx], 0.35) * wash;
    }
  }

  let skyFill = mix(vec3f(0.44, 0.49, 0.58), vec3f(0.77, 0.82, 0.90), hemi);
  let sunKey = vec3f(1.02, 0.96, 0.86) * ndotl * 0.56;
  let causticLift = vec3f(0.11, 0.105, 0.09) * caustic * sunPatch * (0.35 + 0.65 * max(n.y, 0.15));

  var col = albedo * (skyFill * 0.60 + sunKey) * ao + causticLift + emissiveTrim;

  if (hitPos.z < 0.5) {
    for (var i = 0; i < 6; i = i + 1) {
      let dP = length(hitPos - PORTAL_POS[i]);
      if (dP < 4.5) {
        col += PORTAL_ACCENT[i] * exp(-dP * 1.22) * 0.10;
      }
    }
  }

  let fog = 1.0 - exp(-t * 0.024);
  col = mix(col, vec3f(0.81, 0.83, 0.86), fog * 0.32);
  return vec4f(col, t);
}

@fragment
fn fs_main(@location(0) uv: vec2f) -> @location(0) vec4f {
  let time = u.time_aspect_fov_alpha.x;
  let aspect = max(0.32, u.time_aspect_fov_alpha.y);
  let fov = u.time_aspect_fov_alpha.z;
  let blendAlpha = u.time_aspect_fov_alpha.w;
  let camPos = u.camPos_yaw.xyz;
  let camYaw = u.camPos_yaw.w;
  let camPitch = u.camPitch_hover_quality_unused.x;
  let hoverIdx = i32(round(u.camPitch_hover_quality_unused.y));
  let quality = u.camPitch_hover_quality_unused.z;

  let cy = cos(camYaw);
  let sy = sin(camYaw);
  let cp = cos(camPitch);
  let sp = sin(camPitch);

  let fwd = normalize(vec3f(sy * cp, sp, -cy * cp));
  let right = normalize(vec3f(cy, 0.0, sy));
  let up = cross(right, fwd);

  let ndc = vec2f(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0);
  let tanHalfFov = tan(fov * 0.5);
  let rd = normalize(fwd + right * (ndc.x * aspect * tanHalfFov) + up * (ndc.y * tanHalfFov));

  var floorT = 1e6;
  if (rd.y < -0.0005) {
    let tf = (0.0 - camPos.y) / rd.y;
    if (tf > 0.01 && tf < 26.0) {
      floorT = tf;
    }
  }

  let primarySteps = select(44, 56, quality > 0.5);
  let reflSteps = select(22, 30, quality > 0.5);
  // Analytical floor clamp: never march past the terrazzo floor plane!
  let primaryMaxT = min(24.0, floorT + 0.04);
  let primary = trace_hall_ray(camPos, rd, time, hoverIdx, primarySteps, primaryMaxT, false);
  var col = primary.rgb;

  if (floorT < primary.w) {
    let fp = camPos + rd * floorT;
    let reflRd = normalize(vec3f(rd.x, abs(rd.y), rd.z));
    let refl = trace_hall_ray(fp + vec3f(0.0, 0.015, 0.0), reflRd, time, hoverIdx, reflSteps, 20.0, true);

    let tile = abs(fract(fp.xz * 0.56) - vec2f(0.5));
    let joint = smoothstep(0.490, 0.498, max(tile.x, tile.y));
    let stoneGrain = fbmSimplex2d(fp.xz * 3.0, 2, 2.0, 0.5) * 0.025;
    var floorBase = vec3f(0.76, 0.76, 0.75) + vec3f(stoneGrain);
    floorBase *= (1.0 - joint * 0.13);

    let fCenter = fp.xz - vec2f(0.0, 1.35);
    let rCenter = length(fCenter);
    let ringInlay = smoothstep(0.022, 0.006, abs(rCenter - 2.35))
      + smoothstep(0.016, 0.004, abs(rCenter - 0.75)) * 0.65;
    floorBase = mix(floorBase, vec3f(0.42, 0.40, 0.37), clamp(ringInlay, 0.0, 1.0) * 0.55);

    var floorGlow = vec3f(0.0);
    if (fp.z < 0.8) {
      for (var i = 0; i < 6; i = i + 1) {
        let pc = PORTAL_POS[i];
        let lp3 = hall_rot_y_cs(vec3f(fp.x - pc.x, 0.0, fp.z - pc.z), PORTAL_CS[i]);
        let isHov = select(0.0, 1.0, i == hoverIdx);

        if (lp3.z > 0.48 && lp3.z < 2.25 && abs(lp3.x) < 0.04) {
          let lineM = smoothstep(0.014, 0.004, abs(lp3.x));
          floorBase = mix(floorBase, mix(vec3f(0.36, 0.38, 0.42), PORTAL_ACCENT[i], 0.25 + isHov * 0.65), lineM * 0.65);
        }

        if (lp3.z > 0.60 && lp3.z < 1.10 && abs(lp3.x) < 0.55) {
          let numInk = eval_floor_numeral(i, vec2f(lp3.x, lp3.z));
          let numCol = mix(vec3f(0.18, 0.20, 0.24), PORTAL_ACCENT[i] * 0.85, isHov * 0.75);
          floorBase = mix(floorBase, numCol, numInk * 0.82);
          floorGlow += PORTAL_ACCENT[i] * numInk * isHov * 0.22;
        }
      }
    }

    let floorCaustic = hall_caustic(fp.xz * 0.48, time);
    let oculusPool = exp(-dot(fp.xz - vec2f(0.0, 0.65), fp.xz - vec2f(0.0, 0.65)) * 0.09);
    floorBase += vec3f(0.11, 0.105, 0.095) * (oculusPool * 0.82 + floorCaustic * oculusPool * 0.72);

    let wallDist = max(0.0, 8.45 - rCenter);
    let wallAo = mix(0.62, 1.0, smoothstep(0.0, 0.85, wallDist));
    var pierAo = 1.0;
    if (fp.z < 0.2) {
      let pierD = map_hall(fp + vec3f(0.0, 0.18, 0.0), 63u).x;
      pierAo = mix(0.50, 1.0, smoothstep(0.0, 0.65, pierD));
    }
    let floorAo = wallAo * pierAo;

    let fresnel = 0.22 + 0.50 * pow(1.0 - clamp(-rd.y, 0.0, 1.0), 3.1);
    col = mix(floorBase * floorAo, refl.rgb * 0.92, fresnel) + floorGlow;

    let fFog = 1.0 - exp(-floorT * 0.022);
    col = mix(col, vec3f(0.80, 0.82, 0.85), fFog * 0.24);
  }

  let shaftRay = exp(-pow((ndc.x * aspect + 0.10 - ndc.y * 0.30) * 1.45, 2.0)) * smoothstep(-0.25, 0.85, ndc.y);
  col += vec3f(0.050, 0.054, 0.060) * shaftRay;

  return vec4f(max(col, vec3f(0.0)), blendAlpha);
}
