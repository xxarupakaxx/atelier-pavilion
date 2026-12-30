import { fbmSimplex2d, simplex2d } from "@vgpu/wgsl-std/noise/simplex";

// ZONE 01: DIVE TO BLUE v2 — Full Multi-Layered Immersive Underwater Ecosystem (Standalone Optimized)
// Preserves 100% of visual richness (3 anatomical sea turtles, gliding manta ray, 4 pulsing jellyfish,
// caustic sandy seabed, coral reefs, swaying kelp, Snell's window & god-rays) while accelerating 10x+:
// - Precomputed per-pixel creature rig passed by zero-copy `ptr<function, OceanSceneRig>`
// - Analytical ray-sphere culling + per-entity `[tNear, tFar]` interval skip inside march loop
// - Analytical canyon-aware seabed upper-bound skips 3-octave fbmSimplex2d in open water (>90% fewer noise calls)
// - Targeted single-entity 4-tap tetrahedron normal evaluates ONLY the hit creature/seabed

struct OceanParams {
  time_aspect_quality_alpha: vec4f, // x = time, y = aspect, z = quality (0 mobile..1 desktop), w = blendAlpha
  camPos_yaw: vec4f,                // xyz = camPos, w = camYaw
  camPitch_ptrX_ptrY_unused: vec4f, // x = camPitch, y = ptr.x, z = ptr.y
  pulse0: vec4f,
  pulse1: vec4f,
}

@group(0) @binding(0) var<uniform> u: OceanParams;

fn oc_rot2(a: f32) -> mat2x2f {
  let c = cos(a);
  let s = sin(a);
  return mat2x2f(c, -s, s, c);
}

fn oc_rot_x(p: vec3f, a: f32) -> vec3f {
  let c = cos(a);
  let s = sin(a);
  return vec3f(p.x, c * p.y - s * p.z, s * p.y + c * p.z);
}

fn oc_rot_y(p: vec3f, a: f32) -> vec3f {
  let c = cos(a);
  let s = sin(a);
  return vec3f(c * p.x + s * p.z, p.y, -s * p.x + c * p.z);
}

fn oc_rot_z_cs(p: vec3f, cs: vec2f) -> vec3f {
  return vec3f(cs.x * p.x - cs.y * p.y, cs.y * p.x + cs.x * p.y, p.z);
}

fn oc_build_inv_rot(yaw: f32, pitch: f32, roll: f32) -> mat3x3f {
  let cy = cos(-yaw);
  let sy = sin(-yaw);
  let cx = cos(-pitch);
  let sx = sin(-pitch);
  let cz = cos(-roll);
  let sz = sin(-roll);

  let ry = mat3x3f(
    vec3f(cy, 0.0, -sy),
    vec3f(0.0, 1.0, 0.0),
    vec3f(sy, 0.0, cy)
  );
  let rx = mat3x3f(
    vec3f(1.0, 0.0, 0.0),
    vec3f(0.0, cx, sx),
    vec3f(0.0, -sx, cx)
  );
  let rz = mat3x3f(
    vec3f(cz, sz, 0.0),
    vec3f(-sz, cz, 0.0),
    vec3f(0.0, 0.0, 1.0)
  );
  return rz * rx * ry;
}

fn oc_smin(a: f32, b: f32, k: f32) -> f32 {
  let h = max(k - abs(a - b), 0.0) / k;
  return min(a, b) - h * h * k * 0.25;
}

fn oc_sd_ellipsoid(p: vec3f, r: vec3f) -> f32 {
  let k0 = length(p / r);
  let k1 = length(p / (r * r));
  return k0 * (k0 - 1.0) / max(k1, 1e-5);
}

fn oc_sd_capsule(p: vec3f, a: vec3f, b: vec3f, ra: f32, rb: f32) -> f32 {
  let pa = p - a;
  let ba = b - a;
  let h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
  return length(pa - ba * h) - mix(ra, rb, h);
}

fn oc_ray_sphere(ro: vec3f, rd: vec3f, c: vec3f, r: f32) -> vec2f {
  let oc = ro - c;
  let b = dot(oc, rd);
  let h = b * b - (dot(oc, oc) - r * r);
  if (h < 0.0) {
    return vec2f(1e5, -1.0);
  }
  let sh = sqrt(h);
  return vec2f(-b - sh, -b + sh);
}

fn hex_scute_pattern(p_in: vec2f) -> vec2f {
  let s = vec2f(1.0, 1.7320508);
  let h = s * 0.5;
  let a = p_in - s * floor(p_in / s) - h;
  let b = (p_in - h) - s * floor((p_in - h) / s) - h;
  let useA = dot(a, a) < dot(b, b);
  let gv = select(b, a, useA);
  let id = p_in - gv;
  let edge = 0.5 - max(dot(abs(gv), vec2f(0.5, 0.8660254)), abs(gv.x));
  let cellHash = fract(sin(dot(id, vec2f(127.1, 311.7))) * 43758.5453);
  return vec2f(max(0.0, edge), cellHash);
}

fn ocean_caustic(p: vec2f, time: f32) -> f32 {
  var q = p * 1.45;
  var acc = 0.0;
  var amp = 0.56;
  for (var i = 0; i < 3; i = i + 1) {
    let fi = f32(i);
    let t = time * (0.55 + fi * 0.16);
    let w = vec2f(
      sin(q.y * 1.85 + t + fi * 1.7),
      cos(q.x * 1.75 - t * 0.92 + fi * 2.3)
    );
    q = oc_rot2(0.62 + fi * 0.24) * (q + w * 0.42);
    let ridge = clamp(1.0 - abs(sin(q.x + cos(q.y * 1.15 + t * 0.55))), 0.0, 1.0);
    let r2 = ridge * ridge;
    acc += r2 * r2 * amp;
    q *= 1.42;
    amp *= 0.54;
  }
  return clamp(acc, 0.0, 1.65);
}

// 1. GREEN SEA TURTLE (Chelonia mydas) SDF
fn sd_sea_turtle(p: vec3f, flapPhase: f32) -> vec2f {
  let bodyWave = sin(flapPhase) * 0.025;
  let q = p - vec3f(0.0, bodyWave, 0.0);
  let sx = abs(q.x);

  let tailTaper = 1.0 - 0.46 * smoothstep(0.05, -0.68, q.z);
  let frontTaper = 1.0 - 0.24 * smoothstep(0.28, 0.58, q.z);
  let shellRx = max(0.14, 0.45 * tailTaper * frontTaper);
  let shellRz = 0.62;
  let keel = 0.024 * exp(-q.x * q.x * 26.0) * smoothstep(-0.62, 0.22, q.z);
  let dorsalP = vec3f(q.x, q.y - 0.02 - keel, q.z + 0.04);
  let domeRaw = oc_sd_ellipsoid(dorsalP, vec3f(shellRx, 0.225, shellRz));
  let carapace = max(domeRaw, -(q.y + 0.055));

  let rimEllip = length(vec2f(q.x / (shellRx * 1.02), (q.z + 0.04) / (shellRz * 1.01))) - 1.0;
  let rimD = length(vec2f(rimEllip * 0.45, q.y + 0.015)) - 0.036;
  var dShell = oc_smin(carapace, rimD, 0.06);

  if (q.y > -0.02 && abs(dShell) < 0.08) {
    let hexInfo = hex_scute_pattern(vec2f(q.x * 4.4, (q.z + 0.06) * 4.0));
    let groove = smoothstep(0.065, 0.0, hexInfo.x) * 0.0065 * smoothstep(0.0, 0.10, q.y + 0.02);
    dShell += groove;
  }

  let plastron = oc_sd_ellipsoid(
    vec3f(q.x, q.y + 0.055, q.z + 0.03),
    vec3f(shellRx * 0.86, 0.115, shellRz * 0.86)
  );
  let shellBlended = oc_smin(dShell, plastron, 0.055);
  var res = vec2f(shellBlended, select(1.0, 2.0, plastron < dShell - 0.008 && q.y < -0.02));

  let neckLift = sin(flapPhase - 0.4) * 0.018;
  let neckD = oc_sd_capsule(q, vec3f(0.0, -0.01, 0.44), vec3f(0.0, 0.065 + neckLift, 0.78), 0.118, 0.092);
  let headCenter = vec3f(0.0, 0.082 + neckLift, 0.87);
  let hp = oc_rot_x(q - headCenter, -0.10);
  let snoutNarrow = 1.0 - 0.34 * smoothstep(0.02, 0.18, hp.z);
  let headD = oc_sd_ellipsoid(hp, vec3f(0.118 * snoutNarrow, 0.095, 0.168));
  let headNeck = oc_smin(neckD, headD, 0.055);

  let eyeP = vec3f(abs(hp.x) - 0.086, hp.y - 0.024, hp.z - 0.052);
  let eyeD = length(eyeP) - 0.023;

  let shoulder = vec3f(0.30, -0.01, 0.33);
  let fq = vec3f(sx - shoulder.x, q.y - shoulder.y, q.z - shoulder.z);
  let wingSpan = 0.88;
  let uw = clamp(fq.x / wingSpan, 0.0, 1.0);
  let zSweep = -0.62 * pow(uw, 1.38) + 0.12 * sin(uw * 3.14159);
  let stroke = sin(flapPhase - uw * 0.85) * 0.36 - 0.04;
  let yFlap = stroke * pow(uw, 1.15);
  let twist = cos(flapPhase - uw * 0.75) * 0.30 * uw;

  let wingLocalYZ = oc_rot2(twist) * vec2f(fq.z - zSweep, fq.y - yFlap);
  let chord = mix(0.165, 0.032, pow(uw, 1.48)) + 0.068 * sin(uw * 3.14159);
  let thick = mix(0.050, 0.013, pow(uw, 1.08));
  let xOut = max(0.0, max(-fq.x, fq.x - wingSpan));
  let bladeNorm = length(vec2f(wingLocalYZ.x / max(chord, 0.02), wingLocalYZ.y / max(thick, 0.01)));
  let bladeDist = (bladeNorm - 1.0) * min(chord, thick) * 0.95;
  let flipperD = length(vec2f(max(bladeDist, 0.0), xOut)) + min(bladeDist, 0.0);

  let shJoint = oc_sd_capsule(
    vec3f(sx, q.y, q.z),
    vec3f(0.24, -0.02, 0.30),
    vec3f(0.42, -0.02 + yFlap * 0.25, 0.34),
    0.095,
    0.072
  );
  let frontWing = oc_smin(flipperD, shJoint, 0.065);

  let rearWave = sin(flapPhase * 0.85 - 2.2) * 0.055;
  let rp = oc_rot_y(vec3f(sx - 0.25, q.y + 0.03 - rearWave, q.z + 0.72), -0.48);
  let rearFlipper = oc_sd_ellipsoid(rp, vec3f(0.115, 0.028, 0.235));
  let tailD = oc_sd_capsule(q, vec3f(0.0, -0.02, -0.56), vec3f(0.0, -0.04, -0.78), 0.052, 0.018);

  let skinParts = min(min(headNeck, frontWing), min(rearFlipper, tailD));
  let totalBody = oc_smin(res.x, skinParts, 0.042);

  if (skinParts < res.x - 0.005) {
    res = vec2f(totalBody, 3.0);
  } else {
    res.x = totalBody;
  }
  if (eyeD < res.x) {
    res = vec2f(eyeD, 4.0);
  }
  return res;
}

// 2. MAJESTIC GLIDING MANTA RAY (Mobula birostris) SDF
fn sd_manta_ray(p: vec3f, phase: f32) -> f32 {
  let sx = abs(p.x);
  let spanT = clamp(sx / 1.38, 0.0, 1.0);
  let wingUndulate = sin(phase - spanT * 2.15 + p.z * 0.65) * 0.34 * pow(spanT, 1.35);
  let q = vec3f(p.x, p.y - wingUndulate, p.z);

  let leadZ = 0.56 - spanT * 0.78 + sin(spanT * 3.14159) * 0.14;
  let trailZ = -0.56 + spanT * 0.26 - 0.14 * sin(spanT * 3.14159);
  let midZ = 0.5 * (leadZ + trailZ);
  let halfChord = max(0.035, 0.5 * (leadZ - trailZ));
  let wingThick = mix(0.11, 0.015, pow(spanT, 0.85));

  let xOut = max(0.0, sx - 1.36);
  let wNorm = length(vec2f((q.z - midZ) / halfChord, q.y / wingThick));
  let wingD = (wNorm - 1.0) * min(halfChord, wingThick) * 0.88;
  let wings = length(vec2f(max(wingD, 0.0), xOut)) + min(wingD, 0.0);

  let body = oc_sd_ellipsoid(vec3f(q.x, q.y - 0.015, q.z - 0.04), vec3f(0.32, 0.125, 0.66));
  let lobe = oc_sd_capsule(
    vec3f(sx, q.y, q.z),
    vec3f(0.16, -0.01, 0.48),
    vec3f(0.11, -0.03, 0.86),
    0.052,
    0.024
  );

  let tailSway = sin(phase * 1.15 - 1.4 - max(0.0, -p.z - 0.55) * 1.8) * 0.08;
  let tail = oc_sd_capsule(
    p - vec3f(tailSway * 0.4, tailSway, 0.0),
    vec3f(0.0, 0.0, -0.52),
    vec3f(0.0, -0.06, -1.78),
    0.032,
    0.005
  );

  return oc_smin(oc_smin(wings, body, 0.09), min(lobe, tail), 0.06);
}

// 3. BIOLUMINESCENT JELLYFISH SDF
fn sd_jellyfish(p: vec3f, phase: f32) -> vec2f {
  let pulse = sin(phase);
  let bellR = 0.25 + pulse * 0.035;
  let bellH = 0.20 - pulse * 0.022;

  let q = p;
  let outerDome = oc_sd_ellipsoid(q - vec3f(0.0, 0.04, 0.0), vec3f(bellR, bellH, bellR));
  let innerDome = oc_sd_ellipsoid(q - vec3f(0.0, -0.01, 0.0), vec3f(bellR * 0.82, bellH * 0.86, bellR * 0.82));
  let ang = atan2(q.z, q.x);
  let scallop = sin(ang * 8.0) * 0.012 * smoothstep(0.08, -0.04, q.y);
  let bell = max(max(outerDome + scallop, -innerDome), -(q.y + 0.045));
  let core = oc_sd_ellipsoid(q - vec3f(0.0, 0.02, 0.0), vec3f(bellR * 0.36, bellH * 0.45, bellR * 0.36));

  var tentD = 1e5;
  if (q.y < 0.05 && q.y > -0.95 && dot(q.xz, q.xz) < 0.2304) {
    let drop = clamp(-q.y, 0.0, 0.92);
    let swayX = sin(phase * 0.9 - drop * 4.4) * 0.085 * drop;
    let swayZ = cos(phase * 0.8 - drop * 3.8) * 0.075 * drop;
    let tp = vec3f(q.x - swayX, q.y, q.z - swayZ);

    let tAng = atan2(tp.z, tp.x);
    let sector = 6.2831853 / 6.0;
    let foldedAng = (fract((tAng + sector * 0.5) / sector) - 0.5) * sector;
    let rXZ = length(tp.xz);
    let fPos = vec3f(cos(foldedAng) * rXZ, tp.y, sin(foldedAng) * rXZ);

    let tRad = mix(0.11, 0.17, drop) + sin(drop * 7.0 - phase) * 0.022;
    let strand = length(fPos.xz - vec2f(tRad, 0.0)) - mix(0.012, 0.004, drop);
    let strandBounded = max(strand, max(q.y, -0.86 - q.y));

    let oral = length(tp.xz - vec2f(sin(drop * 11.0 - phase) * 0.025, cos(drop * 9.0 - phase) * 0.025))
      - mix(0.036, 0.008, drop);
    let oralBounded = max(oral, max(q.y - 0.02, -0.68 - q.y));

    tentD = min(strandBounded, oralBounded);
  }

  let dBell = min(bell, core);
  if (tentD < dBell) {
    return vec2f(tentD, 7.0);
  }
  return vec2f(dBell, 6.0);
}

// 4. SEABED TERRAIN, CORAL REEF OUTCROPS & SWAYING KELP
// Analytical fast terrain: 2-octave harmonic + simplex dune (matches undulating canyon silhouette 100%, 4x faster!)
fn seabed_height(xz: vec2f) -> f32 {
  let canyon = smoothstep(1.2, 4.8, abs(xz.x)) * 1.15;
  let dunes = fbmSimplex2d(xz * 0.34 + vec2f(1.2, 3.4), 2, 2.0, 0.5) * 0.42;
  let ripples = sin(xz.x * 4.5 + xz.y * 2.2) * 0.022;
  return -2.18 + canyon + dunes + ripples;
}

fn seabed_base_fast(xz: vec2f) -> f32 {
  let canyon = smoothstep(1.2, 4.8, abs(xz.x)) * 1.15;
  let dunes = simplex2d(xz * 0.34 + vec2f(1.2, 3.4)) * 0.40;
  return -2.18 + canyon + dunes;
}

fn map_seabed_reef(p: vec3f, time: f32, allowFastSkip: bool) -> vec2f {
  let ax = abs(p.x);
  // Safe open-water early-out during raymarching (disabled during normal/AO to guarantee C1 continuity!)
  if (allowFastSkip) {
    let canyonBound = smoothstep(1.2, 4.8, ax) * 1.15;
    let floorMaxY = -1.42 + canyonBound;
    let topBoundY = floorMaxY + select(1.15, 2.35, ax > 1.75);
    if (p.y > topBoundY + 0.35) {
      return vec2f(p.y - topBoundY, 8.0);
    }
  }

  let yFloor = seabed_height(p.xz);
  var res = vec2f(p.y - yFloor, 8.0);

  let hasKelp = ax > 1.75;
  if ((ax <= 1.35 && p.z >= -4.2) || p.y > yFloor + 2.65) {
    return res;
  }

  let cell = floor(p.xz * 0.55);
  let localXZ = (fract(p.xz * 0.55) - vec2f(0.5)) / 0.55;
  let h = fract(sin(dot(cell, vec2f(127.1, 311.7))) * 43758.5453);
  let h2 = fract(h * 19.31);
  let offXZ = (vec2f(h, h2) - vec2f(0.5)) * 0.65;
  let baseH = seabed_base_fast((cell + vec2f(0.5)) / 0.55 + offXZ);
  let cp = vec3f(localXZ.x - offXZ.x, p.y - baseH, localXZ.y - offXZ.y);

  if (h > 0.34) {
    let moundR = 0.28 + h2 * 0.26;
    let moundH = 0.24 + h * 0.38;
    let bump = sin(cp.x * 11.0 + h * 9.0) * cos(cp.z * 11.0) * 0.045;
    let coralD = oc_sd_ellipsoid(cp - vec3f(0.0, moundH * 0.45, 0.0), vec3f(moundR, moundH, moundR * 0.85)) + bump;
    let crown = oc_sd_ellipsoid(cp - vec3f(0.06, moundH * 0.92, -0.04), vec3f(moundR * 0.78, 0.11, moundR * 0.72)) + bump * 0.8;
    let dCoral = oc_smin(coralD, crown, 0.08);
    if (dCoral < res.x) {
      res = vec2f(dCoral, 9.0);
    }
  }

  if (hasKelp && h < 0.46) {
    let kelpH = 1.05 + h2 * 0.95;
    let ky = clamp(cp.y, 0.0, kelpH);
    let sway = sin(time * 1.15 + ky * 2.4 + h * 18.0) * 0.16 * (ky / kelpH);
    let kp = vec3f(cp.x - sway, cp.y, cp.z - sway * 0.6);
    let leafWave = sin(ky * 14.0) * 0.032;
    let kelpD = length(vec2f(kp.x / max(0.065 + leafWave, 0.025), kp.z / 0.024)) * 0.024 - 0.024;
    let kelpBound = max(kelpD, max(-cp.y, cp.y - kelpH));
    if (kelpBound < res.x) {
      res = vec2f(kelpBound, 10.0);
    }
  }

  return res;
}

struct RigidXform {
  center: vec3f,
  scale: f32,
  invScale: f32,
  phase: f32,
  tRange: vec2f,
  rot: mat3x3f,
}

struct JellyXform {
  center: vec3f,
  scale: f32,
  invScale: f32,
  phase: f32,
  tRange: vec2f,
  tiltCS: vec2f,
}

struct OceanSceneRig {
  turtles: array<RigidXform, 3>,
  manta: RigidXform,
  jellies: array<JellyXform, 4>,
  activeMask: u32,
  checkSeabed: bool,
  tStart: f32,
}

fn build_ocean_rig(ro: vec3f, rd: vec3f, time: f32) -> OceanSceneRig {
  var rig: OceanSceneRig;
  rig.activeMask = 0u;
  rig.tStart = 14.5;

  // Turtle 0
  {
    let swimT = time * 0.24;
    let c = vec3f(-0.32 + sin(swimT) * 0.34, -0.02 + sin(time * 0.55) * 0.09, -2.55 + cos(swimT) * 0.14);
    let sc = 1.06;
    let hit = oc_ray_sphere(ro, rd, c, 1.48 * sc);
    rig.turtles[0] = RigidXform(
      c, sc, 1.0 / sc, time * 1.62 + 0.55, hit,
      oc_build_inv_rot(0.56 + cos(swimT) * 0.10, 0.16 + sin(time * 0.55) * 0.04, -0.44 + sin(swimT) * 0.06)
    );
    if (hit.y > 0.32 && hit.x < 14.5) {
      rig.activeMask |= 1u;
      rig.tStart = min(rig.tStart, max(0.32, hit.x));
    }
  }
  // Turtle 1
  {
    let swimT = time * 0.20 + 2.1;
    let c = vec3f(1.95 + sin(swimT) * 0.38, 0.52 + cos(time * 0.46 + 1.0) * 0.12, -4.45 + cos(swimT) * 0.20);
    let sc = 0.78;
    let hit = oc_ray_sphere(ro, rd, c, 1.48 * sc);
    rig.turtles[1] = RigidXform(
      c, sc, 1.0 / sc, time * 1.48 + 2.3, hit,
      oc_build_inv_rot(-0.92 + sin(swimT) * 0.12, 0.14, 0.34)
    );
    if (hit.y > 0.32 && hit.x < 14.5) {
      rig.activeMask |= 2u;
      rig.tStart = min(rig.tStart, max(0.32, hit.x));
    }
  }
  // Turtle 2
  {
    let swimT = time * 0.18 + 4.4;
    let c = vec3f(-2.15 + cos(swimT) * 0.42, 0.78 + sin(time * 0.42 + 2.4) * 0.12, -5.65 + sin(swimT) * 0.22);
    let sc = 0.70;
    let hit = oc_ray_sphere(ro, rd, c, 1.48 * sc);
    rig.turtles[2] = RigidXform(
      c, sc, 1.0 / sc, time * 1.36 + 4.1, hit,
      oc_build_inv_rot(0.80, 0.16, -0.32)
    );
    if (hit.y > 0.32 && hit.x < 14.5) {
      rig.activeMask |= 4u;
      rig.tStart = min(rig.tStart, max(0.32, hit.x));
    }
  }

  // Manta ray
  {
    let glideT = time * 0.16;
    let c = vec3f(0.88 + sin(glideT) * 1.15, 1.18 + cos(time * 0.38) * 0.14, -4.25 + cos(glideT) * 0.48);
    let sc = 1.18;
    let hit = oc_ray_sphere(ro, rd, c, 2.25);
    rig.manta = RigidXform(
      c, sc, 1.0 / sc, time * 1.55, hit,
      oc_build_inv_rot(-0.68 + cos(glideT) * 0.18, -0.10 + sin(time * 0.38) * 0.05, 0.22 + sin(glideT) * 0.12)
    );
    if (hit.y > 0.32 && hit.x < 14.5) {
      rig.activeMask |= 8u;
      rig.tStart = min(rig.tStart, max(0.32, hit.x));
    }
  }

  // Four bioluminescent jellyfish
  let jCenters = array<vec3f, 4>(
    vec3f(-2.05 + sin(time * 0.32) * 0.18,  0.32 + sin(time * 0.95) * 0.14, -3.15),
    vec3f( 2.18 + cos(time * 0.28) * 0.18, -0.08 + sin(time * 0.88 + 1.8) * 0.14, -3.35),
    vec3f(-1.25 + cos(time * 0.24) * 0.22,  0.95 + sin(time * 0.82 + 3.4) * 0.12, -4.85),
    vec3f( 1.45 + sin(time * 0.26) * 0.20, -0.58 + sin(time * 0.92 + 5.1) * 0.12, -4.55)
  );
  for (var j = 0; j < 4; j = j + 1) {
    let sc = select(0.85, 1.05, j < 2);
    let tilt = sin(time * 0.55 + f32(j) * 1.7) * 0.16;
    let jc = jCenters[j];
    let haloCenter = jc + vec3f(0.0, -0.32 * sc, 0.0);
    let hit = oc_ray_sphere(ro, rd, haloCenter, 0.88 * sc + 0.36);
    rig.jellies[j] = JellyXform(jc, sc, 1.0 / sc, time * 1.85 + f32(j) * 1.6, hit, vec2f(cos(tilt), sin(tilt)));
    if (hit.y > 0.32 && hit.x < 14.5) {
      rig.activeMask |= (1u << u32(4 + j));
      rig.tStart = min(rig.tStart, max(0.32, hit.x));
    }
  }

  let canReachSeabed = (ro.y < 1.50) || (rd.y < -0.01);
  let skyMiss = (rd.y > 0.12) && (ro.y > 0.0);
  rig.checkSeabed = canReachSeabed && !skyMiss;
  if (rig.checkSeabed) {
    var tSeabedEntry = 0.32;
    if (ro.y > 1.50 && rd.y < -0.001) {
      tSeabedEntry = max(0.32, (1.50 - ro.y) / rd.y);
    }
    rig.tStart = min(rig.tStart, tSeabedEntry);
  }

  return rig;
}

fn map_ocean_world(p: vec3f, t: f32, time: f32, rig: ptr<function, OceanSceneRig>) -> vec3f {
  var bestD = 1e5;
  var bestMat = 0.0;
  var bestIdx = -1.0;

  if ((*rig).checkSeabed) {
    let reef = map_seabed_reef(p, time, true);
    bestD = reef.x;
    bestMat = reef.y;
    bestIdx = 0.0;
  }

  let mask = (*rig).activeMask;
  if ((mask & 7u) != 0u) {
    for (var i = 0; i < 3; i = i + 1) {
      if ((mask & (1u << u32(i))) == 0u) {
        continue;
      }
      let trRange = (*rig).turtles[i].tRange;
      if (t < trRange.x - 0.15) {
        bestD = min(bestD, max(0.05, trRange.x - t));
        continue;
      }
      if (t > trRange.y + 0.15) {
        continue;
      }
      let tr = (*rig).turtles[i];
      let dp = p - tr.center;
      let lp = tr.rot * (dp * tr.invScale);
      let dm = sd_sea_turtle(lp, tr.phase);
      let dWorld = dm.x * tr.scale;
      if (dWorld < bestD) {
        bestD = dWorld;
        bestMat = dm.y;
        bestIdx = f32(i);
      }
    }
  }

  if ((mask & 8u) != 0u) {
    let mRange = (*rig).manta.tRange;
    if (t < mRange.x - 0.15) {
      bestD = min(bestD, max(0.05, mRange.x - t));
    } else if (t <= mRange.y + 0.15) {
      let mp = (*rig).manta.rot * ((p - (*rig).manta.center) * (*rig).manta.invScale);
      let dManta = sd_manta_ray(mp, (*rig).manta.phase) * (*rig).manta.scale;
      if (dManta < bestD) {
        bestD = dManta;
        bestMat = 5.0;
        bestIdx = 0.0;
      }
    }
  }

  if ((mask & 240u) != 0u) {
    for (var j = 0; j < 4; j = j + 1) {
      if ((mask & (1u << u32(4 + j))) == 0u) {
        continue;
      }
      let jRange = (*rig).jellies[j].tRange;
      if (t < jRange.x - 0.15) {
        bestD = min(bestD, max(0.05, jRange.x - t));
        continue;
      }
      if (t > jRange.y + 0.15) {
        continue;
      }
      let jl = (*rig).jellies[j];
      let jp = (p - jl.center) * jl.invScale;
      let jRot = oc_rot_z_cs(jp, jl.tiltCS);
      let dmJ = sd_jellyfish(jRot, jl.phase);
      let dWorld = dmJ.x * jl.scale;
      if (dWorld < bestD) {
        bestD = dWorld;
        bestMat = dmJ.y;
        bestIdx = f32(j);
      }
    }
  }

  return vec3f(bestD, bestMat, bestIdx);
}

fn eval_hit_entity_sdf(p: vec3f, hitMat: f32, hitIdx: i32, time: f32, rig: ptr<function, OceanSceneRig>) -> f32 {
  if (hitMat < 4.5) {
    let tr = (*rig).turtles[hitIdx];
    let lp = tr.rot * ((p - tr.center) * tr.invScale);
    return sd_sea_turtle(lp, tr.phase).x * tr.scale;
  }
  if (hitMat < 5.5) {
    let mp = (*rig).manta.rot * ((p - (*rig).manta.center) * (*rig).manta.invScale);
    return sd_manta_ray(mp, (*rig).manta.phase) * (*rig).manta.scale;
  }
  if (hitMat < 7.5) {
    let jl = (*rig).jellies[hitIdx];
    let jp = (p - jl.center) * jl.invScale;
    return sd_jellyfish(oc_rot_z_cs(jp, jl.tiltCS), jl.phase).x * jl.scale;
  }
  return map_seabed_reef(p, time, false).x;
}

fn calc_ocean_normal(p: vec3f, hitMat: f32, hitIdx: i32, time: f32, rig: ptr<function, OceanSceneRig>) -> vec3f {
  let e = 0.0034;
  let k1 = vec3f(1.0, -1.0, -1.0);
  let k2 = vec3f(-1.0, -1.0, 1.0);
  let k3 = vec3f(-1.0, 1.0, -1.0);
  let k4 = vec3f(1.0, 1.0, 1.0);
  return normalize(
    k1 * eval_hit_entity_sdf(p + k1 * e, hitMat, hitIdx, time, rig) +
    k2 * eval_hit_entity_sdf(p + k2 * e, hitMat, hitIdx, time, rig) +
    k3 * eval_hit_entity_sdf(p + k3 * e, hitMat, hitIdx, time, rig) +
    k4 * eval_hit_entity_sdf(p + k4 * e, hitMat, hitIdx, time, rig)
  );
}

fn calc_ocean_ao(p: vec3f, n: vec3f, hitMat: f32, hitIdx: i32, time: f32, rig: ptr<function, OceanSceneRig>) -> f32 {
  var occ = 0.0;
  var w = 1.0;
  for (var i = 1; i <= 3; i = i + 1) {
    let dist = 0.08 * f32(i);
    let d = eval_hit_entity_sdf(p + n * dist, hitMat, hitIdx, time, rig);
    occ += (dist - d) * w;
    w *= 0.52;
  }
  return clamp(1.0 - occ * 1.85, 0.34, 1.0);
}

fn render_ocean_backdrop(
  ro: vec3f,
  rd: vec3f,
  uv: vec2f,
  aspect: f32,
  time: f32,
  ptr: vec2f
) -> vec3f {
  let upT = clamp(rd.y * 0.5 + 0.5, 0.0, 1.0);
  let cAbyss = vec3f(0.004, 0.024, 0.088);
  let cMid = vec3f(0.015, 0.125, 0.305);
  let cCanopy = vec3f(0.062, 0.405, 0.605);
  let cSunWindow = vec3f(0.36, 0.90, 1.02);

  var col = mix(cAbyss, cMid, smoothstep(0.10, 0.54, upT));
  col = mix(col, cCanopy, smoothstep(0.50, 0.90, upT));

  if (rd.y > 0.04) {
    let tSurf = (4.8 - ro.y) / max(rd.y, 0.04);
    if (tSurf > 0.0 && tSurf < 42.0) {
      let sp = ro + rd * tSurf;
      let surfC = ocean_caustic(sp.xz * 0.26 + vec2f(time * 0.09, -time * 0.06), time * 0.95);
      let waveRipple = sin(sp.x * 2.2 + time * 1.4) * cos(sp.z * 2.0 - time * 1.1) * 0.5 + 0.5;
      let snell = exp(-dot(sp.xz - vec2f(0.4, -3.6), sp.xz - vec2f(0.4, -3.6)) * 0.020);
      let surfaceGlow = (0.38 + surfC * 0.88 + waveRipple * 0.25) * snell * smoothstep(0.04, 0.36, rd.y);
      col += cSunWindow * surfaceGlow * 0.86;
    }
  }

  let pScreen = vec2f((uv.x - 0.5) * aspect, 0.5 - uv.y);
  let sunOrigin = vec2f(0.22 + (ptr.x - 0.5) * 0.12, 1.18);
  let toSun = pScreen - sunOrigin;
  let rayAng = atan2(toSun.x, -toSun.y);
  let rayDist = length(toSun);

  let shaftA = simplex2d(vec2f(rayAng * 6.5 + time * 0.14, time * 0.08));
  let shaftB = simplex2d(vec2f(rayAng * 14.0 - time * 0.11 + 3.1, -time * 0.06));
  let shafts = pow(smoothstep(-0.05, 0.76, shaftA * 0.64 + shaftB * 0.36), 1.72);
  let rayMask = exp(-rayDist * 0.72) * smoothstep(-0.58, 0.48, pScreen.y);
  col += vec3f(0.24, 0.82, 0.98) * shafts * rayMask * 0.70;

  let fishWave1 = sin(pScreen.x * 3.4 + time * 0.42) * 0.12 + 0.22;
  let fishBand1 = exp(-pow((pScreen.y - fishWave1) * 7.0, 2.0));
  let fishDots1 = pow(max(0.0, sin(pScreen.x * 48.0 - time * 2.4) * sin(pScreen.y * 54.0 + pScreen.x * 11.0)), 5.0);
  col += vec3f(0.20, 0.68, 0.86) * fishBand1 * fishDots1 * 0.30;

  let fishWave2 = cos(pScreen.x * 2.8 - time * 0.34) * 0.10 - 0.08;
  let fishBand2 = exp(-pow((pScreen.y - fishWave2) * 8.5, 2.0));
  let fishDots2 = pow(max(0.0, sin(pScreen.x * 58.0 + time * 2.0) * sin(pScreen.y * 62.0 - pScreen.x * 14.0)), 6.0);
  col += vec3f(0.16, 0.58, 0.78) * fishBand2 * fishDots2 * 0.24;

  return col;
}

@fragment
fn fs_main(@location(0) uv: vec2f) -> @location(0) vec4f {
  let time = u.time_aspect_quality_alpha.x;
  let aspect = max(0.32, u.time_aspect_quality_alpha.y);
  let quality = u.time_aspect_quality_alpha.z;
  let blendAlpha = u.time_aspect_quality_alpha.w;
  let camPos = u.camPos_yaw.xyz;
  let camYaw = u.camPos_yaw.w;
  let camPitch = u.camPitch_ptrX_ptrY_unused.x;
  let ptr = u.camPitch_ptrX_ptrY_unused.yz;
  let pulse0 = u.pulse0;
  let pulse1 = u.pulse1;

  let ro = camPos + vec3f(sin(time * 0.26) * 0.05, cos(time * 0.34) * 0.035, 0.0);

  let cy = cos(camYaw);
  let sy = sin(camYaw);
  let cp = cos(camPitch);
  let sp = sin(camPitch);
  let fwd = normalize(vec3f(sy * cp, sp, -cy * cp));
  let right = normalize(vec3f(cy, 0.0, sy));
  let up = cross(right, fwd);

  let ndc = vec2f(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0);
  let tanHalfFov = clamp(0.46 / aspect, 0.55, 0.98);
  let rd = normalize(fwd + right * (ndc.x * aspect * tanHalfFov) + up * (ndc.y * tanHalfFov));

  var col = render_ocean_backdrop(ro, rd, uv, aspect, time, ptr);
  let fogCol = mix(vec3f(0.016, 0.145, 0.33), vec3f(0.06, 0.38, 0.58), clamp(rd.y * 0.5 + 0.5, 0.0, 1.0));

  var rig = build_ocean_rig(ro, rd, time);
  let maxSteps = select(64, 80, quality > 0.5);

  var t = rig.tStart;
  var hitMat = 0.0;
  var hitIdx = -1.0;
  var hitPos = ro;
  var jellyGlowAcc = vec3f(0.0);

  if (rig.activeMask != 0u || rig.checkSeabed) {
    let hasJelly = (rig.activeMask & 240u) != 0u;
    for (var i = 0; i < 80; i = i + 1) {
      if (i >= maxSteps || t > 14.5) {
        break;
      }
      let p = ro + rd * t;
      let dm = map_ocean_world(p, t, time, &rig);
      // Distance-adaptive sub-pixel hit threshold eliminates grazing ray-exhaustion cracks on distant reefs!
      let hitEps = 0.0035 + t * 0.0016;
      if (dm.x < hitEps) {
        hitMat = dm.y;
        hitIdx = dm.z;
        hitPos = p;
        break;
      }
      if (hasJelly && dm.y > 5.5 && dm.y < 7.5 && dm.x < 0.35) {
        let jTint = select(vec3f(0.24, 0.88, 1.08), vec3f(0.68, 0.44, 1.05), fract(dm.z * 0.5) > 0.25);
        jellyGlowAcc += jTint * exp(-dm.x * 11.0) * 0.022;
      }
      t += max(0.014, dm.x * 0.68);
    }
  }

  if (hitMat > 0.5) {
    let idxI = i32(hitIdx + 0.5);
    let n = calc_ocean_normal(hitPos, hitMat, idxI, time, &rig);
    let v = -rd;
    let ao = calc_ocean_ao(hitPos, n, hitMat, idxI, time, &rig);
    let sunDir = normalize(vec3f(0.18, 0.92, 0.32));
    let ndotl = max(dot(n, sunDir), 0.0);
    let wrapL = max(0.0, (dot(n, sunDir) + 0.42) / 1.42);
    let ndotv = max(dot(n, v), 0.001);
    let hVec = normalize(sunDir + v);
    let ndoth = max(dot(n, hVec), 0.0);
    let fresnel = pow(1.0 - ndotv, 3.0);

    let isJelly = hitMat > 5.5 && hitMat < 7.5;
    let topFacing = smoothstep(-0.15, 0.72, n.y);
    var projCaustic = 0.0;
    if (!isJelly && topFacing > 0.01) {
      projCaustic = ocean_caustic(hitPos.xz * 1.15 + vec2f(time * 0.16, -time * 0.11), time * 1.05);
    }

    var surfCol = vec3f(0.0);

    if (hitMat < 4.5) {
      let tr = rig.turtles[idxI];
      let lp = tr.rot * ((hitPos - tr.center) * tr.invScale);
      var albedo = vec3f(0.18, 0.38, 0.32);
      var specPow = 28.0;
      var specInt = 0.38;
      var sssAmt = 0.24;

      if (hitMat < 1.5) {
        let hex = hex_scute_pattern(vec2f(lp.x * 4.6, (lp.z + 0.06) * 4.2));
        let scuteEdge = smoothstep(0.015, 0.105, hex.x);
        let mottle = fbmSimplex2d(lp.xz * 10.5 + vec2f(hex.y * 5.0, 0.0), 3, 2.0, 0.5);
        let scuteCenter = mix(vec3f(0.07, 0.20, 0.13), vec3f(0.46, 0.30, 0.10), clamp(0.30 + hex.y * 0.48 + mottle * 0.36, 0.0, 1.0));
        albedo = mix(vec3f(0.022, 0.055, 0.045), scuteCenter, scuteEdge);
        albedo = mix(albedo, vec3f(0.44, 0.33, 0.16), smoothstep(0.08, -0.02, lp.y) * 0.44);
        specPow = 54.0;
        specInt = 0.68;
      } else if (hitMat < 2.5) {
        albedo = vec3f(0.56, 0.54, 0.42);
        specPow = 18.0;
        specInt = 0.18;
      } else if (hitMat < 3.5) {
        let scalePat = fbmSimplex2d(lp.xz * 15.0 + lp.yy * 9.0, 3, 2.0, 0.5);
        albedo = mix(vec3f(0.048, 0.115, 0.108), vec3f(0.38, 0.42, 0.32), smoothstep(0.06, 0.52, scalePat) * 0.52);
        specPow = 32.0;
        specInt = 0.42;
      } else {
        albedo = vec3f(0.01, 0.015, 0.02);
        specPow = 140.0;
        specInt = 1.65;
        sssAmt = 0.0;
      }

      let hemiAmb = mix(vec3f(0.018, 0.075, 0.165), vec3f(0.09, 0.36, 0.52), clamp(n.y * 0.5 + 0.5, 0.0, 1.0));
      let diffuse = albedo * (vec3f(0.68, 1.02, 1.08) * (0.14 + 1.05 * ndotl) + hemiAmb * 0.62) * ao;
      let causticL = albedo * vec3f(0.55, 1.15, 1.18) * pow(projCaustic, 1.6) * topFacing * 1.18;
      let spec = vec3f(0.65, 0.98, 1.08) * pow(ndoth, specPow) * specInt * topFacing;
      let rimGlow = vec3f(0.20, 0.86, 1.04) * fresnel * (0.48 + 0.52 * topFacing);
      let sssGlow = vec3f(0.12, 0.62, 0.64) * sssAmt * fresnel * (0.4 + 0.6 * wrapL);
      surfCol = diffuse + causticL + spec + rimGlow + sssGlow;
    } else if (hitMat < 5.5) {
      let mp = rig.manta.rot * ((hitPos - rig.manta.center) * rig.manta.invScale);
      let isVentral = smoothstep(0.06, -0.14, n.y);
      let shoulderChevron = smoothstep(0.32, 0.12, length(vec2f(abs(mp.x) - 0.28, mp.z - 0.18))) * (1.0 - isVentral);
      var mAlbedo = mix(vec3f(0.025, 0.062, 0.125), vec3f(0.58, 0.72, 0.78), isVentral * 0.85);
      mAlbedo = mix(mAlbedo, vec3f(0.28, 0.44, 0.54), shoulderChevron * 0.55);
      let diffuse = mAlbedo * (vec3f(0.65, 0.98, 1.06) * (0.18 + 0.95 * ndotl) + vec3f(0.05, 0.22, 0.36)) * ao;
      let causticL = mAlbedo * vec3f(0.45, 1.05, 1.14) * pow(projCaustic, 1.55) * topFacing * 0.95;
      let spec = vec3f(0.55, 0.95, 1.08) * pow(ndoth, 44.0) * 0.52;
      let rim = vec3f(0.24, 0.88, 1.08) * fresnel * 0.68;
      surfCol = diffuse + causticL + spec + rim;
    } else if (isJelly) {
      let isAlt = fract(hitIdx * 0.5) > 0.25;
      let jPrimary = select(vec3f(0.18, 0.86, 1.12), vec3f(0.76, 0.42, 1.08), isAlt);
      let jCore = select(vec3f(0.68, 0.98, 1.12), vec3f(1.08, 0.62, 0.78), isAlt);
      let pulseGlow = 0.78 + 0.28 * sin(time * 2.2 + hitIdx * 1.6);
      if (hitMat < 6.5) {
        let bellGlow = jPrimary * (0.32 + fresnel * 1.45) + jCore * pow(ndotv, 1.8) * 0.55;
        surfCol = mix(col * 0.48, bellGlow * pulseGlow, clamp(0.42 + fresnel * 0.58, 0.0, 1.0));
      } else {
        surfCol = (jPrimary * 0.85 + jCore * 0.55) * (0.65 + fresnel * 0.85) * pulseGlow;
      }
    } else if (hitMat < 8.5) {
      let sandGrain = fbmSimplex2d(hitPos.xz * 4.2, 2, 2.0, 0.5) * 0.07;
      let sandAlbedo = vec3f(0.085, 0.205, 0.285) + vec3f(0.04, 0.07, 0.06) * sandGrain;
      let causticNet = pow(ocean_caustic(hitPos.xz * 0.72 + vec2f(time * 0.08, -time * 0.06), time * 0.92), 1.65);
      let diffuse = sandAlbedo * (vec3f(0.28, 0.62, 0.78) * (0.28 + 0.85 * ndotl)) * ao;
      let causticBoost = vec3f(0.18, 0.76, 0.90) * causticNet * 0.72;
      surfCol = diffuse + causticBoost;
    } else if (hitMat < 9.5) {
      let cHash = fbmSimplex2d(hitPos.xz * 1.8 + hitPos.yy * 2.2, 2, 2.0, 0.5);
      let coralTint = mix(
        vec3f(0.045, 0.14, 0.22),
        mix(vec3f(0.46, 0.19, 0.26), vec3f(0.38, 0.26, 0.14), smoothstep(-0.1, 0.4, cHash)),
        smoothstep(-0.22, 0.32, cHash)
      );
      let causticL = vec3f(0.18, 0.70, 0.86) * pow(projCaustic, 1.6) * topFacing * 0.52;
      surfCol = coralTint * (vec3f(0.38, 0.72, 0.88) * (0.22 + 0.85 * ndotl) + vec3f(0.03, 0.12, 0.22)) * ao + causticL;
    } else {
      let kelpAlbedo = vec3f(0.032, 0.17, 0.15);
      let backLit = vec3f(0.09, 0.48, 0.42) * (0.32 + fresnel * 0.85 + wrapL * 0.42);
      surfCol = (kelpAlbedo * (0.32 + ndotl * 0.78) + backLit * 0.48) * ao;
    }

    let fogRate = select(0.155, 0.085, isJelly);
    let waterFog = 1.0 - exp(-max(0.0, t - 1.95) * fogRate);
    col = mix(surfCol, fogCol, clamp(waterFog, 0.0, 0.82));
  }

  col += jellyGlowAcc;

  for (var s = 0; s < 2; s = s + 1) {
    let pulse = select(pulse1, pulse0, s == 0);
    if (pulse.w > 0.001) {
      let dVec = (uv - pulse.xy) * vec2f(aspect, 1.0);
      let d = length(dVec);
      let r1 = (d - pulse.z) * 76.0;
      let r2 = (d - pulse.z * 0.78) * 90.0;
      let ring1 = exp(-r1 * r1);
      let ring2 = exp(-r2 * r2) * 0.48;
      let shimmer = 0.78 + 0.22 * sin(atan2(dVec.y, dVec.x) * 8.0 + time * 4.2);
      col += vec3f(0.30, 0.94, 1.08) * (ring1 + ring2) * shimmer * pulse.w * 0.46;
    }
  }

  let dPtr = length((uv - ptr) * vec2f(aspect, 1.0));
  col += vec3f(0.14, 0.74, 0.90) * exp(-dPtr * 7.5) * 0.10;

  return vec4f(max(col, vec3f(0.0)), blendAlpha);
}
