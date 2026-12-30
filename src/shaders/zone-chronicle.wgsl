// ZONE 05: CHRONICLE — 3-Pattern Theatrical WGSL Experience (Ultra-Lightweight Analytical Engine)
//   Mode 0: 360° MONITOR THEATER — 12 columns x 3 tiers of curved holographic monitors surrounding the viewer
//           with top-to-bottom cascading cinema telemetry, click-to-focus zoom, and obsidian floor reflection
//   Mode 1: RAIL COASTER         — Front-row 3D curved twin-rail rollercoaster with dynamic banking, climbs/drops,
//           speed rings, and monumental glowing career arches (2020 -> 2022 -> 2024 -> NOW LAYERX -> WEBGPU x AI)
//   Mode 2: CYLINDER DIVE        — Fusion experience: spiraling vertical dive down a 360° holographic monitor shaft,
//           piercing glowing era-boundary warp rings with hover-to-read & hold-to-dive acceleration

struct ChronicleParams {
  time_aspect_mode_alpha: vec4f,          // x = time, y = aspect, z = mode (0/1/2), w = blendAlpha
  camYaw_pitch_fov_quality: vec4f,        // x = camYaw, y = camPitch, z = fov, w = quality (0 mobile..1 desktop)
  focusCol_tier_blend_boost: vec4f,       // x = focusedCol (-1 none), y = focusedTier (0..2), z = focusBlend (0..1), w = boost (0..1)
  coasterS_diveY_archFlash_unused: vec4f, // x = coasterS, y = diveDepth, z = archPassFlash (0..1), w = scrollAccum
  pulse0: vec4f,                          // xy = uv origin, z = radius, w = force
}

@group(0) @binding(0) var atlasTex: texture_2d<f32>;
@group(0) @binding(1) var samp: sampler;
@group(0) @binding(2) var<uniform> u: ChronicleParams;

const PI: f32 = 3.14159265;
const TAU: f32 = 6.28318530;

const ERA_ACCENT: array<vec3f, 5> = array<vec3f, 5>(
  vec3f(0.14, 0.86, 1.00), // 2020 TOKYO TECH / traP
  vec3f(0.22, 0.72, 1.00), // 2022 ISUCON 12
  vec3f(1.00, 0.64, 0.14), // 2024 DeNA
  vec3f(0.16, 0.94, 0.78), // NOW LAYERX
  vec3f(0.66, 0.94, 0.24)  // LAB WEBGPU x AI
);

fn sample_strip(stripIdx: i32, localU: f32, scrollV: f32) -> vec3f {
  let uMin = f32(stripIdx) * 0.25 + 0.002;
  let uSpan = 0.246;
  let au = uMin + clamp(localU, 0.0, 1.0) * uSpan;
  let av = fract(scrollV) * 0.746 + 0.002;
  let s = textureSampleLevel(atlasTex, samp, vec2f(au, av), 0.0).rgb;
  return s * s; // fast sRGB -> linear
}

fn sample_banner(bannerIdx: i32, localU: f32, localV: f32) -> vec3f {
  let idx = ((bannerIdx % 6) + 6) % 6;
  let col = idx % 2;
  let row = idx / 2;
  let au = f32(col) * 0.5 + 0.003 + clamp(localU, 0.0, 1.0) * 0.494;
  let av = 0.75 + f32(row) * (0.25 / 3.0) + 0.002 + clamp(localV, 0.0, 1.0) * ((0.25 / 3.0) - 0.004);
  let s = textureSampleLevel(atlasTex, samp, vec2f(au, av), 0.0).rgb;
  return s * s;
}

// ============================================================================
// PATTERN 1: 360° MONITOR THEATER (Analytical Ray-Cylinder + Obsidian Floor)
// ============================================================================

fn eval_theater_cylinder_hit(
  hitP: vec3f,
  time: f32,
  scrollAccum: f32,
  focusCol: i32,
  focusTier: i32,
  focusBlend: f32,
  isFocusLayer: bool
) -> vec4f {
  // Angle around cylinder: angle 0 = -Z (straight ahead), increasing clockwise to +X
  let rawAng = atan2(hitP.x, -hitP.z);
  let ang = select(rawAng, rawAng + TAU, rawAng < 0.0);
  let colF = ang / (TAU / 12.0);
  let colIdx = i32(floor(colF)) % 12;
  let colU = fract(colF);

  // 3 vertical tiers of curved cinema monitors:
  // Tier 0: y in [0.18, 1.46]  (lower)
  // Tier 1: y in [1.58, 3.04]  (eye-level hero)
  // Tier 2: y in [3.16, 4.44]  (upper mezzanine)
  var tierIdx = -1;
  var tierV = 0.0;
  if (hitP.y >= 0.18 && hitP.y <= 1.46) {
    tierIdx = 0;
    tierV = (1.46 - hitP.y) / 1.28;
  } else if (hitP.y >= 1.58 && hitP.y <= 3.04) {
    tierIdx = 1;
    tierV = (3.04 - hitP.y) / 1.46;
  } else if (hitP.y >= 3.16 && hitP.y <= 4.44) {
    tierIdx = 2;
    tierV = (4.44 - hitP.y) / 1.28;
  }

  let isFocusedCell = (colIdx == focusCol && tierIdx == focusTier && focusBlend > 0.02);

  if (isFocusLayer) {
    // Only render the focused panel on the zoomed-in inner holographic layer!
    if (!isFocusedCell || tierIdx < 0) {
      return vec4f(0.0);
    }
  } else if (isFocusedCell && focusBlend > 0.45) {
    // Dim the recessed slot behind the pulled-forward monitor
    return vec4f(0.008, 0.016, 0.032, 0.35);
  }

  // Structural dark metallic mullions & horizontal mezzanine beams between screens
  if (tierIdx < 0 || colU < 0.036 || colU > 0.964) {
    if (isFocusLayer) {
      return vec4f(0.0);
    }
    let ribGlow = exp(-pow(abs(colU - 0.5) - 0.48, 2.0) * 1800.0) * 0.25;
    let bandGlow = exp(-pow(abs(hitP.y - 1.52), 2.0) * 1400.0)
      + exp(-pow(abs(hitP.y - 3.10), 2.0) * 1400.0)
      + exp(-pow(abs(hitP.y - 4.54), 2.0) * 900.0);
    let wallCol = vec3f(0.010, 0.016, 0.028)
      + vec3f(0.08, 0.52, 0.72) * (ribGlow + bandGlow * 0.42);
    return vec4f(wallCol, 1.0);
  }

  let screenU = (colU - 0.036) / 0.928;
  let screenV = clamp(tierV, 0.0, 1.0);

  // Outer bezel frame around each curved glass monitor
  let edgeDist = min(min(screenU, 1.0 - screenU), min(screenV, 1.0 - screenV));
  let bezelLine = smoothstep(0.024, 0.006, edgeDist);
  let innerMask = smoothstep(0.008, 0.022, edgeDist);

  // Assign distinct strip, column scroll velocity & phase so 360° theater feels rich and alive
  let stripIdx = (colIdx + tierIdx) % 4;
  let colSeed = fract(f32(colIdx) * 0.371 + f32(tierIdx) * 0.217);
  let baseSpeed = 0.052 + colSeed * 0.048;
  let effTime = select(time * baseSpeed, scrollAccum * baseSpeed, isFocusedCell);
  // Top-to-bottom waterfall cascade (subtracting time moves canvas rows downward!)
  let stripSpan = 0.34;
  let scrollV = screenV * stripSpan + colSeed * 0.92 + f32(tierIdx) * 0.333 - effTime;

  let texCol = sample_strip(stripIdx, screenU, scrollV);

  // Subtle curved OLED scanlines & glass specular highlight
  let scan = 0.90 + 0.10 * sin(hitP.y * 235.0 + time * 2.5);
  let glassSpec = exp(-pow((screenU - 0.28 + sin(time * 0.35 + f32(colIdx)) * 0.12) * 3.4, 2.0))
    * 0.045 * (1.0 - screenV * 0.4);
  let screenVig = 0.80 + 0.20 * smoothstep(0.0, 0.20, edgeDist);

  let accent = ERA_ACCENT[(colIdx + tierIdx) % 5];
  var screenCol = (texCol * 1.65 + vec3f(0.012, 0.028, 0.052) + accent * glassSpec) * scan * screenVig;

  // Dim unfocused panels subtly when a panel is focused to create cinema spotlight contrast
  let focusDim = select(1.0 - focusBlend * 0.46, 1.0 + focusBlend * 0.28, isFocusedCell);
  screenCol *= focusDim;

  let frameCol = mix(vec3f(0.06, 0.18, 0.28), accent * 1.35, select(0.28, 0.95, isFocusedCell));
  var finalCol = mix(frameCol, screenCol, innerMask);
  finalCol += accent * bezelLine * select(0.32, 1.10, isFocusedCell);

  // Holographic corner brackets when focused
  if (isFocusedCell) {
    let cornerX = step(0.86, abs(screenU - 0.5) * 2.0);
    let cornerY = step(0.84, abs(screenV - 0.5) * 2.0);
    let cornerTick = cornerX * cornerY * smoothstep(0.045, 0.012, edgeDist);
    finalCol += vec3f(0.85, 0.98, 1.0) * cornerTick * 1.25 * focusBlend;
  }

  return vec4f(finalCol, 1.0);
}

fn trace_theater_ray(
  ro: vec3f,
  rd: vec3f,
  time: f32,
  scrollAccum: f32,
  focusCol: i32,
  focusTier: i32,
  focusBlend: f32
) -> vec3f {
  let cylR = 4.60;
  let a = rd.x * rd.x + rd.z * rd.z;
  let b = ro.x * rd.x + ro.z * rd.z;

  // 1. Check zoomed-in focused holographic screen (radius slides smoothly 4.60m -> 3.35m)
  if (focusCol >= 0 && focusBlend > 0.02 && a > 1e-5) {
    let rFoc = mix(cylR, 3.32, focusBlend);
    let cF = ro.x * ro.x + ro.z * ro.z - rFoc * rFoc;
    let discF = b * b - a * cF;
    if (discF > 0.0) {
      let tF = (-b + sqrt(discF)) / a;
      if (tF > 0.1) {
        let pF = ro + rd * tF;
        if (pF.y > 0.12 && pF.y < 4.55) {
          let hitF = eval_theater_cylinder_hit(pF, time, scrollAccum, focusCol, focusTier, focusBlend, true);
          if (hitF.a > 0.5) {
            return hitF.rgb;
          }
        }
      }
    }
  }

  // 2. Main 360° curved monitor cylinder
  var tCyl = 1e6;
  if (a > 1e-5) {
    let c = ro.x * ro.x + ro.z * ro.z - cylR * cylR;
    let disc = b * b - a * c;
    if (disc > 0.0) {
      tCyl = (-b + sqrt(disc)) / a;
    }
  }

  // Ceiling dome plane at y = 4.72
  var tCeil = 1e6;
  if (rd.y > 0.002) {
    tCeil = (4.72 - ro.y) / rd.y;
  }

  if (tCeil < tCyl) {
    let cp = ro + rd * tCeil;
    let cr = length(cp.xz);
    let ring1 = exp(-pow((cr - 2.45) * 7.5, 2.0));
    let ring2 = exp(-pow((cr - 3.95) * 6.0, 2.0));
    let ang = atan2(cp.x, cp.z);
    let spoke = smoothstep(0.96, 0.995, abs(cos(ang * 6.0))) * smoothstep(4.5, 1.4, cr);
    var ceilCol = vec3f(0.008, 0.014, 0.026);
    ceilCol += vec3f(0.14, 0.84, 1.05) * (ring1 * 0.85 + spoke * 0.22);
    ceilCol += vec3f(1.00, 0.64, 0.18) * ring2 * 0.55;
    ceilCol += vec3f(0.04, 0.16, 0.28) * exp(-cr * cr * 0.18);
    return ceilCol;
  }

  let hitP = ro + rd * tCyl;
  if (hitP.y > 4.65) {
    return vec3f(0.010, 0.018, 0.032);
  }
  let res = eval_theater_cylinder_hit(hitP, time, scrollAccum, focusCol, focusTier, focusBlend, false);
  return res.rgb;
}

fn render_theater(
  ndc: vec2f,
  aspect: f32,
  time: f32,
  camYaw: f32,
  camPitch: f32,
  fov: f32,
  focusCol: i32,
  focusTier: i32,
  focusBlend: f32,
  scrollAccum: f32
) -> vec3f {
  let ro = vec3f(0.0, 1.62, 0.0);
  let cy = cos(camYaw);
  let sy = sin(camYaw);
  let cp = cos(camPitch);
  let sp = sin(camPitch);
  let fwd = normalize(vec3f(sy * cp, sp, -cy * cp));
  let right = normalize(vec3f(cy, 0.0, sy));
  let up = cross(right, fwd);

  let tanHalf = tan(fov * 0.5);
  let rd = normalize(fwd + right * (ndc.x * aspect * tanHalf) + up * (ndc.y * tanHalf));

  // Analytical obsidian floor intersection (y = 0.0) with crisp 360° monitor mirror reflection!
  if (rd.y < -0.001) {
    let tFloor = (0.0 - ro.y) / rd.y;
    let fp = ro + rd * tFloor;
    let fr = length(fp.xz);
    if (fr < 4.62) {
      let reflRd = normalize(vec3f(rd.x, -rd.y, rd.z));
      let reflCol = trace_theater_ray(fp + vec3f(0.0, 0.01, 0.0), reflRd, time, scrollAccum, focusCol, focusTier, focusBlend);

      // Sleek obsidian floor rings & radial azimuth guides
      let ringA = exp(-pow((fr - 1.85) * 18.0, 2.0));
      let ringB = exp(-pow((fr - 3.65) * 14.0, 2.0));
      let ringEdge = exp(-pow((fr - 4.52) * 16.0, 2.0));
      let ang = atan2(fp.x, -fp.z);
      let radial = smoothstep(0.985, 0.998, abs(cos(ang * 6.0))) * smoothstep(0.8, 4.4, fr);
      let tile = smoothstep(0.485, 0.498, max(abs(fract(fp.x * 0.6) - 0.5), abs(fract(fp.z * 0.6) - 0.5)));

      var floorBase = vec3f(0.007, 0.011, 0.020) * (1.0 - tile * 0.35);
      floorBase += vec3f(0.12, 0.78, 1.00) * (ringA * 0.55 + ringEdge * 0.85 + radial * 0.16);
      floorBase += vec3f(1.00, 0.62, 0.18) * ringB * 0.35;

      let fresnel = 0.28 + 0.58 * pow(1.0 - clamp(-rd.y, 0.0, 1.0), 2.2);
      return floorBase + reflCol * fresnel * 0.76;
    }
  }

  return trace_theater_ray(ro, rd, time, scrollAccum, focusCol, focusTier, focusBlend);
}

// ============================================================================
// PATTERN 2: RAIL COASTER (First-Person Curved Twin-Rail + Career Arches)
// ============================================================================

fn coaster_pos(s: f32) -> vec3f {
  let x = 11.5 * sin(s * 0.044) + 4.8 * sin(s * 0.098 + 0.9);
  let y = 7.4 + 4.8 * sin(s * 0.068) + 2.1 * cos(s * 0.136 - 0.6);
  return vec3f(x, y, s);
}

fn coaster_bank(s: f32) -> f32 {
  // Approximate lateral second derivative for exhilarating roller-coaster banking
  let dx2 = -11.5 * 0.044 * 0.044 * sin(s * 0.044) - 4.8 * 0.098 * 0.098 * sin(s * 0.098 + 0.9);
  return clamp(-dx2 * 9.5, -0.64, 0.64);
}

fn coaster_frame(s: f32) -> mat3x3f {
  let p0 = coaster_pos(s - 0.35);
  let p1 = coaster_pos(s + 0.35);
  let fwd = normalize(p1 - p0);
  let bank = coaster_bank(s);
  let worldUp = normalize(vec3f(sin(bank), cos(bank), 0.0));
  let right = normalize(cross(fwd, worldUp));
  let up = cross(right, fwd);
  return mat3x3f(right, up, fwd);
}

fn rot2_c(p: vec2f, a: f32) -> vec2f {
  let c = cos(a);
  let s = sin(a);
  return vec2f(c * p.x - s * p.y, s * p.x + c * p.y);
}

// Returns vec2f(dist, matId): 1 = twin rails, 2 = cross-ties, 3 = spine beam, 4 = speed ring
fn map_coaster_track(p: vec3f) -> vec2f {
  let center = coaster_pos(p.z);
  let bank = coaster_bank(p.z);
  let q = rot2_c(p.xy - center.xy, bank);

  // Twin luminous cylindrical rails at x = +/- 0.78
  let dRail = length(vec2f(abs(q.x) - 0.78, q.y)) - 0.068;
  var res = vec2f(dRail, 1.0);

  // Central structural spine rail beneath
  let dSpine = length(vec2f(q.x, q.y + 0.34)) - 0.105;
  if (dSpine < res.x) {
    res = vec2f(dSpine, 3.0);
  }

  // Repeating cross-ties (枕木) every 1.45m along track
  let zTie = fract(p.z / 1.45 + 0.5) * 1.45 - 0.725;
  let tieQ = abs(vec3f(q.x, q.y + 0.15, zTie)) - vec3f(0.84, 0.048, 0.085);
  let dTie = length(max(tieQ, vec3f(0.0))) + min(max(tieQ.x, max(tieQ.y, tieQ.z)), 0.0);
  if (dTie < res.x) {
    res = vec2f(dTie, 2.0);
  }

  // Repeating neon holographic speed rings every 8.0m
  let zRing = fract(p.z / 8.0 + 0.5) * 8.0 - 4.0;
  let rTube = abs(length(vec2f(q.x, q.y - 0.78)) - 2.35);
  let dRing = length(vec2f(rTube, zRing)) - 0.055;
  if (dRing < res.x) {
    res = vec2f(dRing, 4.0);
  }

  return res;
}

fn render_coaster(
  ndc: vec2f,
  aspect: f32,
  time: f32,
  coasterS: f32,
  lookYaw: f32,
  lookPitch: f32,
  fov: f32,
  boost: f32,
  archFlash: f32,
  quality: f32
) -> vec3f {
  let frm = coaster_frame(coasterS);
  let cRight = frm[0];
  let cUp = frm[1];
  let cFwd = frm[2];

  // Front-row rider camera perched cleanly above the twin rails!
  let ro = coaster_pos(coasterS) + cUp * 0.96;

  // Apply gentle user look-around relative to coaster forward direction
  let cy = cos(lookYaw);
  let sy = sin(lookYaw);
  let cp = cos(lookPitch);
  let sp = sin(lookPitch);
  let fwd = normalize(cFwd * (cy * cp) + cRight * (sy * cp) + cUp * sp);
  let right = normalize(cross(fwd, cUp));
  let up = cross(right, fwd);

  let tanHalf = tan(fov * 0.5);
  let rd = normalize(fwd + right * (ndc.x * aspect * tanHalf) + up * (ndc.y * tanHalf));

  // 1. Nocturnal skyline sky + lower cyber-horizon grid floor (for vertigo on climbs & drops!)
  let skyT = clamp(rd.y * 0.85 + 0.35, 0.0, 1.0);
  var col = mix(vec3f(0.015, 0.032, 0.072), vec3f(0.004, 0.008, 0.022), skyT);

  // Distant atmospheric stars / city lights
  let starGrid = fract(vec2f(atan2(rd.x, rd.z) * 18.0, rd.y * 34.0)) - vec2f(0.5);
  let star = smoothstep(0.09, 0.01, length(starGrid)) * smoothstep(0.05, 0.45, rd.y);
  col += vec3f(0.55, 0.82, 1.0) * star * 0.42;

  // Lower infinite architectural grid plane at y = -2.8
  var maxTraceT = 66.0;
  if (rd.y < -0.008) {
    let tGround = (-2.8 - ro.y) / rd.y;
    if (tGround > 0.5 && tGround < 140.0) {
      let gp = ro + rd * tGround;
      let gx = smoothstep(0.46, 0.495, abs(fract(gp.x * 0.22) - 0.5));
      let gz = smoothstep(0.46, 0.495, abs(fract(gp.z * 0.22) - 0.5));
      let gridLine = max(gx, gz);
      let gFade = exp(-tGround * 0.024);
      let groundCol = vec3f(0.006, 0.014, 0.032) + vec3f(0.08, 0.56, 0.84) * gridLine * 0.45 * gFade;
      col = mix(col, groundCol, clamp(gFade * 1.4, 0.0, 1.0));
      maxTraceT = min(maxTraceT, tGround);
    }
  }

  // 2. Fast raymarch of the curved 3D twin-rail track, cross-ties, spine & speed rings
  let maxSteps = select(32, 46, quality > 0.5);
  var t = 0.55;
  var trackHitT = maxTraceT;
  var trackMat = 0.0;
  var trackGlow = vec3f(0.0);

  for (var i = 0; i < 46; i = i + 1) {
    if (i >= maxSteps || t > maxTraceT) {
      break;
    }
    let p = ro + rd * t;
    let dm = map_coaster_track(p);
    // Volumetric neon halo around twin rails & speed rings
    if (dm.y < 1.5 || dm.y > 3.5) {
      let gAccent = select(vec3f(0.14, 0.88, 1.10), vec3f(1.00, 0.66, 0.20), dm.y > 3.5);
      trackGlow += gAccent * (0.0085 / (0.048 + dm.x * dm.x * 30.0)) * exp(-t * 0.044);
    }
    if (dm.x < 0.010 + t * 0.0009) {
      trackHitT = t;
      trackMat = dm.y;
      break;
    }
    t += max(0.035, dm.x * 0.62);
  }

  if (trackMat > 0.5) {
    let hp = ro + rd * trackHitT;
    let fog = exp(-trackHitT * 0.028);
    let pulseWave = 0.75 + 0.25 * sin(hp.z * 0.7 - time * (6.0 + boost * 10.0));
    var tCol = vec3f(0.08, 0.14, 0.24);
    if (trackMat < 1.5) {
      // Glowing twin rails (crisp white-cyan hot core!)
      tCol = mix(vec3f(0.16, 0.92, 1.15), vec3f(1.0, 0.96, 0.90), 0.45 * pulseWave) * (1.25 + boost * 0.55);
    } else if (trackMat < 2.5) {
      // Illuminated cross-ties
      tCol = vec3f(0.14, 0.42, 0.66) * (0.85 + boost * 0.5) + vec3f(0.85, 0.55, 0.18) * 0.22;
    } else if (trackMat < 3.5) {
      // Dark metallic spine
      tCol = vec3f(0.05, 0.10, 0.18);
    } else {
      // Glowing speed ring
      let ringIdx = i32(floor((hp.z + 4.0) / 8.0));
      let rAcc = ERA_ACCENT[((ringIdx % 5) + 5) % 5];
      tCol = rAcc * (1.45 + boost * 0.65);
    }
    col = mix(col, tCol, fog);
  }
  col += trackGlow * (0.42 + boost * 0.35);

  // 3. Analytical Ray-Plane Monumental Career Milestone Arches (every 26m along track!)
  let archSpacing = 26.0;
  let firstIdx = i32(floor((coasterS + 1.2) / archSpacing)) + 1;
  // Render back-to-front (k = 2, 1, 0) so nearer arches cleanly occlude farther ones
  for (var rev = 2; rev >= 0; rev = rev - 1) {
    let aIdx = firstIdx + rev;
    let sArch = f32(aIdx) * archSpacing;
    let aPos = coaster_pos(sArch);
    let aFrm = coaster_frame(sArch);
    let aRight = aFrm[0];
    let aUp = aFrm[1];
    let aFwd = aFrm[2];

    let denom = dot(rd, aFwd);
    if (abs(denom) > 0.001) {
      let tA = dot(aPos - ro, aFwd) / denom;
      if (tA > 0.35 && tA < 84.0) {
        let hitA = ro + rd * tA;
        let rel = hitA - aPos;
        let lx = dot(rel, aRight);
        let ly = dot(rel, aUp);

        let eraIdx = ((aIdx % 5) + 5) % 5;
        let accent = ERA_ACCENT[eraIdx];
        let aFog = exp(-tA * 0.017) * smoothstep(0.35, 1.8, tA);

        // Side glowing monolith pylons (|lx| in [2.75, 3.45], ly in [-1.2, 4.15])
        let inPylon = abs(lx) >= 2.72 && abs(lx) <= 3.42 && ly >= -1.2 && ly <= 4.20;
        // Massive overhead curved-tech signboard header (|lx| <= 3.65, ly in [2.35, 4.15])
        let inSign = abs(lx) <= 3.65 && ly >= 2.35 && ly <= 4.15;

        // Inner energy gateway aura framing the coaster opening
        let gateDist = abs(max(abs(lx) - 2.68, abs(ly - 1.10) - 1.32));
        let gateGlow = exp(-gateDist * gateDist * 14.0) * step(abs(lx), 4.2) * step(ly, 4.5) * step(-1.2, ly);
        col += accent * gateGlow * 0.55 * aFog;

        if (inSign && tA < trackHitT + 0.8) {
          let su = (lx + 3.65) / 7.30;
          let sv = (4.15 - ly) / 1.80;
          let bTex = sample_banner(eraIdx, su, sv);
          let edgeD = min(min(su, 1.0 - su), min(sv, 1.0 - sv));
          let rim = smoothstep(0.055, 0.01, edgeD);
          let signCol = bTex * 2.15 + accent * (0.14 + rim * 1.15);
          col = mix(col, signCol, aFog * 0.96);
        } else if (inPylon && tA < trackHitT + 0.8) {
          let stripEdge = exp(-pow(abs(abs(lx) - 2.78) * 18.0, 2.0));
          let chevron = smoothstep(0.55, 0.92, sin(ly * 9.0 - time * 5.0));
          let pylonCol = vec3f(0.025, 0.045, 0.085) + accent * (stripEdge * 1.35 + chevron * 0.25);
          col = mix(col, pylonCol, aFog * 0.94);
        }
      }
    }
  }

  // 4. Crisp peripheral radial speed streaks & arch pass-through shockwave (keeps center track & arch ultra-clear!)
  let rScr = length(ndc * vec2f(aspect, 1.0));
  let angScr = atan2(ndc.y, ndc.x * aspect);
  let speedRays = pow(max(0.0, sin(angScr * 34.0 + floor(time * 22.0) * 1.7)), 26.0)
    * smoothstep(0.58, 1.32, rScr);
  col += vec3f(0.28, 0.88, 1.15) * speedRays * (0.05 + boost * 0.30 + archFlash * 0.28);

  if (archFlash > 0.01) {
    let shockRing = exp(-pow((rScr - (1.0 - archFlash) * 1.35) * 11.0, 2.0));
    col += vec3f(0.65, 0.96, 1.20) * shockRing * archFlash * 0.68;
  }

  return col;
}

// ============================================================================
// PATTERN 3: CYLINDER DIVE (Fusion: 360° Monitor Cylinder Vertical Coaster!)
// ============================================================================

fn render_cylinder_dive(
  ndc: vec2f,
  aspect: f32,
  time: f32,
  diveDepth: f32,
  camYaw: f32,
  camPitch: f32,
  fov: f32,
  boost: f32
) -> vec3f {
  // Spiraling descent inside a towering 360° holographic monitor shaft (radius = 5.1m)
  let spiralAng = diveDepth * 0.045;
  let spiralR = 0.62;
  let ro = vec3f(cos(spiralAng) * spiralR, -diveDepth, sin(spiralAng) * spiralR);

  // Default pitch looks gently downward (-0.28 rad) into the abyss + user 360° free look!
  let effPitch = clamp(camPitch - 0.24 - boost * 0.22, -1.28, 0.92);
  let cy = cos(camYaw + spiralAng * 0.35);
  let sy = sin(camYaw + spiralAng * 0.35);
  let cp = cos(effPitch);
  let sp = sin(effPitch);

  let fwd = normalize(vec3f(sy * cp, sp, -cy * cp));
  let right = normalize(vec3f(cy, 0.0, sy));
  let up = cross(right, fwd);

  let tanHalf = tan(fov * 0.5);
  let rd = normalize(fwd + right * (ndc.x * aspect * tanHalf) + up * (ndc.y * tanHalf));

  // Background abyssal core (deep glowing vortex below / luminous oculus sky above)
  var col = mix(vec3f(0.005, 0.012, 0.028), vec3f(0.018, 0.055, 0.115), clamp(-rd.y, 0.0, 1.0));
  let coreVortex = exp(-pow(1.0 - max(abs(rd.y), 0.0), 1.4) * 14.0);
  col += select(vec3f(0.18, 0.68, 0.96), vec3f(0.12, 0.92, 0.86), rd.y < 0.0) * coreVortex * (0.65 + boost * 0.55);

  // 1. Analytical Ray-Cylinder Hit on the 360° Vertical Monitor Shaft (R = 5.15m)
  let cylR = 5.15;
  let a = rd.x * rd.x + rd.z * rd.z;
  let b = ro.x * rd.x + ro.z * rd.z;
  let c = ro.x * ro.x + ro.z * ro.z - cylR * cylR;
  let disc = b * b - a * c;

  var tCyl = 1e6;
  if (a > 1e-5 && disc > 0.0) {
    tCyl = (-b + sqrt(disc)) / a;
    let hp = ro + rd * tCyl;
    let rawAng = atan2(hp.x, -hp.z);
    let ang = select(rawAng, rawAng + TAU, rawAng < 0.0);

    // Every 16m of vertical drop = 1 distinct Career Era Band (2020 -> 2022 -> 2024 -> NOW LAYERX -> LAB)
    let eraSpan = 16.0;
    let depthVal = -hp.y;
    let eraBandIdx = i32(floor(depthVal / eraSpan));
    let eraIdx = ((eraBandIdx % 5) + 5) % 5;
    let eraLocalY = fract(depthVal / eraSpan); // 0 at top of era band, 1 at bottom
    let accent = ERA_ACCENT[eraIdx];

    let fog = exp(-tCyl * 0.032);

    // Top 14% of each Era Band = Glowing 360° Panoramic Era Title Ribbon (repeated 3x around cylinder)
    if (eraLocalY < 0.145) {
      let banU = fract(ang / (TAU / 3.0));
      let banV = eraLocalY / 0.145;
      let bTex = sample_banner(eraIdx, banU, banV);
      let rim = smoothstep(0.08, 0.01, min(banV, 1.0 - banV));
      let ribbonCol = bTex * 2.10 + accent * (0.18 + rim * 1.15);
      col = mix(col, ribbonCol, fog);
    } else {
      // Remaining 85.5% of each Era Band = 12 curved holographic monitor columns stacked in 3 tiers!
      let colF = ang / (TAU / 12.0);
      let colIdx = i32(floor(colF)) % 12;
      let colU = fract(colF);

      let subY = (eraLocalY - 0.145) / 0.855;
      let tierF = subY * 3.0;
      let tierIdx = i32(floor(tierF));
      let tierV = fract(tierF);

      if (colU < 0.04 || colU > 0.96 || tierV < 0.045 || tierV > 0.955) {
        // Dark metallic frame + 4 glowing vertical rollercoaster guide rails at cols 0, 3, 6, 9
        let isRailCol = (colIdx % 3 == 0) && (colU < 0.04 || colU > 0.96);
        let frameCol = vec3f(0.010, 0.018, 0.034)
          + select(accent * 0.14, vec3f(0.32, 0.96, 1.18) * (1.1 + boost * 0.8), isRailCol);
        col = mix(col, frameCol, fog);
      } else {
        let su = (colU - 0.04) / 0.92;
        let sv = (tierV - 0.045) / 0.91;
        let stripIdx = (colIdx + eraIdx) % 4;
        let seed = fract(f32(colIdx) * 0.31 + f32(tierIdx) * 0.27);
        // Waterfall flows top-to-bottom AND accelerates slightly as you dive!
        let scrollV = sv * 0.34 + seed * 0.85 - time * (0.055 + seed * 0.04);
        let texCol = sample_strip(stripIdx, su, scrollV);
        let scan = 0.90 + 0.10 * sin(hp.y * 120.0);
        let edgeD = min(min(su, 1.0 - su), min(sv, 1.0 - sv));
        let bezel = smoothstep(0.025, 0.004, edgeD);
        let monCol = (texCol * 1.55 + vec3f(0.012, 0.024, 0.044)) * scan + accent * bezel * 0.48;
        col = mix(col, monCol, fog);
      }
    }
  }

  // 2. Analytical Horizontal Era Warp Rings (every 16m along depth) + 4 Vertical Guide Rail Beams
  if (abs(rd.y) > 0.015) {
    let eraSpan = 16.0;
    let baseBand = floor(diveDepth / eraSpan);
    // Check 4 nearby warp rings in direction of ray (below if looking down, above if looking up)
    let dirStep = select(1.0, -1.0, rd.y > 0.0);
    for (var k = 0; k < 4; k = k + 1) {
      let ringBand = baseBand + select(f32(k + 1), -f32(k), rd.y > 0.0);
      let yRing = -ringBand * eraSpan;
      let tR = (yRing - ro.y) / rd.y;
      if (tR > 0.35 && tR < min(tCyl, 56.0)) {
        let rp = ro + rd * tR;
        let rr = length(rp.xz);
        if (rr < cylR + 0.15) {
          let rIdx = ((i32(ringBand) % 5) + 5) % 5;
          let rAcc = ERA_ACCENT[rIdx];
          let rFog = exp(-tR * 0.036) * smoothstep(0.35, 1.6, tR);
          // Outer structural halo ring + inner neon pulse ring + tick marks
          let outerRing = exp(-pow((rr - 4.45) * 5.2, 2.0));
          let innerRing = exp(-pow((rr - 3.05) * 6.5, 2.0));
          let rAng = atan2(rp.x, rp.z);
          let ticks = smoothstep(0.92, 0.99, abs(cos(rAng * 12.0))) * smoothstep(3.0, 4.5, rr) * smoothstep(5.1, 4.5, rr);
          let energy = (outerRing * 1.15 + innerRing * (0.45 + boost * 0.65) + ticks * 0.55) * rFog;
          col += rAcc * energy;
        }
      }
    }
  }

  // 3. Delicate peripheral dive speed lines when accelerating vertically (keeps 360° monitors crystal clear!)
  let rScr = length(ndc * vec2f(aspect, 1.0));
  let angScr = atan2(ndc.y, ndc.x * aspect);
  let diveRays = pow(max(0.0, sin(angScr * 38.0 + time * 9.5)), 28.0) * smoothstep(0.58, 1.32, rScr);
  col += vec3f(0.24, 0.90, 1.15) * diveRays * (0.02 + boost * 0.28);

  return col;
}

@fragment
fn fs_main(@location(0) uv: vec2f) -> @location(0) vec4f {
  let time = u.time_aspect_mode_alpha.x;
  let aspect = max(0.32, u.time_aspect_mode_alpha.y);
  let mode = i32(round(u.time_aspect_mode_alpha.z));
  let blendAlpha = u.time_aspect_mode_alpha.w;

  let camYaw = u.camYaw_pitch_fov_quality.x;
  let camPitch = u.camYaw_pitch_fov_quality.y;
  let fov = u.camYaw_pitch_fov_quality.z;
  let quality = u.camYaw_pitch_fov_quality.w;

  let focusCol = i32(round(u.focusCol_tier_blend_boost.x));
  let focusTier = i32(round(u.focusCol_tier_blend_boost.y));
  let focusBlend = clamp(u.focusCol_tier_blend_boost.z, 0.0, 1.0);
  let boost = clamp(u.focusCol_tier_blend_boost.w, 0.0, 1.0);

  let coasterS = u.coasterS_diveY_archFlash_unused.x;
  let diveDepth = u.coasterS_diveY_archFlash_unused.y;
  let archFlash = clamp(u.coasterS_diveY_archFlash_unused.z, 0.0, 1.0);
  let scrollAccum = u.coasterS_diveY_archFlash_unused.w;

  let ndc = vec2f(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0);

  var col = vec3f(0.0);
  if (mode == 0) {
    col = render_theater(ndc, aspect, time, camYaw, camPitch, fov, focusCol, focusTier, focusBlend, scrollAccum);
  } else if (mode == 1) {
    col = render_coaster(ndc, aspect, time, coasterS, camYaw, camPitch, fov, boost, archFlash, quality);
  } else {
    col = render_cylinder_dive(ndc, aspect, time, diveDepth, camYaw, camPitch, fov, boost);
  }

  // Subtle radial pulse ripple feedback on interactions
  if (u.pulse0.w > 0.01) {
    let pAspect = vec2f((uv.x - u.pulse0.x) * aspect, uv.y - u.pulse0.y);
    let dP = abs(length(pAspect) - u.pulse0.z);
    let pRing = exp(-dP * dP * 380.0) * u.pulse0.w;
    col += vec3f(0.32, 0.94, 1.15) * pRing * 0.45;
  }

  return vec4f(max(col, vec3f(0.0)), blendAlpha);
}
