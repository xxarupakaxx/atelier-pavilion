import { fbmSimplex2d, simplex2d } from "@vgpu/wgsl-std/noise/simplex";

// ZONE 01: DIVE TO BLUE (Wonderia-inspired Seamless LED Immersive Deep-Ocean Tunnel)
// Pure WGSL 3D SDF Raymarched Sea Turtles (Chelonia mydas) — 3 graceful turtles swimming in
// sunlit volumetric god-rays with animated wing-like front flippers, hexagonal scute carapace,
// projected underwater caustics, and interactive click caustic ripples.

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

fn oc_rot_z(p: vec3f, a: f32) -> vec3f {
  let c = cos(a);
  let s = sin(a);
  return vec3f(c * p.x - s * p.y, s * p.x + c * p.y, p.z);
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

fn oc_union_mat(a: vec2f, b: vec2f) -> vec2f {
  if (a.x < b.x) {
    return a;
  }
  return b;
}

// 2D Hexagonal grid distance for authentic green sea turtle carapace scute plates
// Returns vec2f(edgeDist, cellHash)
fn hex_scute_pattern(p_in: vec2f) -> vec2f {
  let s = vec2f(1.0, 1.7320508);
  let h = s * 0.5;
  let a = p_in - s * floor(p_in / s) - h;
  let b = (p_in - h) - s * floor((p_in - h) / s) - h;
  let useA = dot(a, a) < dot(b, b);
  let gv = select(b, a, useA);
  let id = p_in - gv;
  let edge = 0.5 - max(dot(abs(gv), normalize(s)), abs(gv.x));
  let cellHash = fract(sin(dot(id, vec2f(127.1, 311.7))) * 43758.5453);
  return vec2f(max(0.0, edge), cellHash);
}

// Shimmering refracted underwater caustic light web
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
    let ridge = 1.0 - abs(sin(q.x + cos(q.y * 1.15 + t * 0.55)));
    acc += pow(clamp(ridge, 0.0, 1.0), 4.2) * amp;
    q *= 1.42;
    amp *= 0.54;
  }
  return clamp(acc, 0.0, 1.55);
}

// Detailed anatomical 3D SDF of a Green Sea Turtle (Chelonia mydas)
// Local space: +Z = forward (head), +Y = dorsal carapace, X = left/right wing span
// Returns vec2f(sdf, matId):
//   1.0 = domed hexagonal-scute carapace
//   2.0 = warm ivory plastron (underbelly)
//   3.0 = mottled sea-turtle head & wing-flipper skin
//   4.0 = glossy dark eye
fn sd_sea_turtle(p: vec3f, flapPhase: f32) -> vec2f {
  // Subtle natural swimming body pitch undulation
  let bodyWave = sin(flapPhase) * 0.025;
  let q = p - vec3f(0.0, bodyWave, 0.0);
  let sx = abs(q.x);

  // 1. HEART / TEARDROP CARAPACE (domed upper shell + flared marginal rim + subtle keel)
  // Width tapers organically toward the tail (-Z) and rounds softly at shoulders (+Z)
  let tailTaper = 1.0 - 0.46 * smoothstep(0.05, -0.68, q.z);
  let frontTaper = 1.0 - 0.24 * smoothstep(0.28, 0.58, q.z);
  let shellRx = max(0.14, 0.45 * tailTaper * frontTaper);
  let shellRz = 0.62;
  let keel = 0.024 * exp(-q.x * q.x * 26.0) * smoothstep(-0.62, 0.22, q.z);
  let dorsalP = vec3f(q.x, q.y - 0.02 - keel, q.z + 0.04);
  let domeRaw = oc_sd_ellipsoid(dorsalP, vec3f(shellRx, 0.225, shellRz));
  // Flatten lower half of upper dome cleanly along marginal rim
  let carapace = max(domeRaw, -(q.y + 0.055));

  // Flared beveled marginal rim ring around the carapace edge
  let rimEllip = length(vec2f(q.x / (shellRx * 1.02), (q.z + 0.04) / (shellRz * 1.01))) - 1.0;
  let rimD = length(vec2f(rimEllip * 0.45, q.y + 0.015)) - 0.036;
  var dShell = oc_smin(carapace, rimD, 0.06);

  // Delicate embossed hexagonal scute plate grooves on dorsal shell
  if (q.y > -0.02 && abs(dShell) < 0.08) {
    let hexInfo = hex_scute_pattern(vec2f(q.x * 4.4, (q.z + 0.06) * 4.0));
    let groove = smoothstep(0.065, 0.0, hexInfo.x) * 0.0065 * smoothstep(0.0, 0.10, q.y + 0.02);
    dShell += groove;
  }

  // 2. PLASTRON (flatter cream-ivory ventral shell)
  let plastron = oc_sd_ellipsoid(
    vec3f(q.x, q.y + 0.055, q.z + 0.03),
    vec3f(shellRx * 0.86, 0.115, shellRz * 0.86)
  );
  let shellBlended = oc_smin(dShell, plastron, 0.055);
  var res = vec2f(shellBlended, select(1.0, 2.0, plastron < dShell - 0.008 && q.y < -0.02));

  // 3. HEAD & NECK extending gracefully forward (+Z)
  let neckLift = sin(flapPhase - 0.4) * 0.018;
  let neckD = oc_sd_capsule(
    q,
    vec3f(0.0, -0.01, 0.44),
    vec3f(0.0, 0.065 + neckLift, 0.78),
    0.118,
    0.092
  );
  let headCenter = vec3f(0.0, 0.082 + neckLift, 0.87);
  let hp = oc_rot_x(q - headCenter, -0.10);
  // Gently tapered sea-turtle snout/beak
  let snoutNarrow = 1.0 - 0.34 * smoothstep(0.02, 0.18, hp.z);
  let headD = oc_sd_ellipsoid(hp, vec3f(0.118 * snoutNarrow, 0.095, 0.168));
  let headNeck = oc_smin(neckD, headD, 0.055);

  // Glossy dark eyes set on sides of head
  let eyeP = vec3f(abs(hp.x) - 0.086, hp.y - 0.024, hp.z - 0.052);
  let eyeD = length(eyeP) - 0.023;

  // 4. LONG SWEEPING WING-LIKE FRONT FLIPPERS (signature graceful sea turtle hydrofoil!)
  let shoulder = vec3f(0.30, -0.01, 0.33);
  let fq = vec3f(sx - shoulder.x, q.y - shoulder.y, q.z - shoulder.z);
  let wingSpan = 0.88;
  let u = clamp(fq.x / wingSpan, 0.0, 1.0);

  // Swept-back hydrofoil centerline arc (slight forward curve near shoulder, sweeping back to tip)
  let zSweep = -0.62 * pow(u, 1.38) + 0.12 * sin(u * 3.14159);
  // Smooth organic travelling-wave wingbeat (underwater bird flight!)
  let stroke = sin(flapPhase - u * 0.85) * 0.36 - 0.04;
  let yFlap = stroke * pow(u, 1.15);
  // Hydrodynamic feathering twist along the wing
  let twist = cos(flapPhase - u * 0.75) * 0.30 * u;

  let wingLocalYZ = oc_rot2(twist) * vec2f(fq.z - zSweep, fq.y - yFlap);
  // Broad wing blade mid-span tapering cleanly to an elegant pointed tip
  let chord = mix(0.165, 0.032, pow(u, 1.48)) + 0.068 * sin(u * 3.14159);
  let thick = mix(0.050, 0.013, pow(u, 1.08));

  // Clamp along span x in [0, wingSpan]
  let xOut = max(0.0, max(-fq.x, fq.x - wingSpan));
  let bladeNorm = length(vec2f(wingLocalYZ.x / max(chord, 0.02), wingLocalYZ.y / max(thick, 0.01)));
  let bladeDist = (bladeNorm - 1.0) * min(chord, thick) * 0.95;
  let flipperD = length(vec2f(max(bladeDist, 0.0), xOut)) + min(bladeDist, 0.0);

  // Smooth shoulder joint blend
  let shJoint = oc_sd_capsule(
    vec3f(sx, q.y, q.z),
    vec3f(0.24, -0.02, 0.30),
    vec3f(0.42, -0.02 + yFlap * 0.25, 0.34),
    0.095,
    0.072
  );
  let frontWing = oc_smin(flipperD, shJoint, 0.065);

  // 5. TRAILING REAR FLIPPERS (paddle rudders) & SHORT TAIL
  let rearWave = sin(flapPhase * 0.85 - 2.2) * 0.055;
  let rp = oc_rot_y(
    vec3f(sx - 0.25, q.y + 0.03 - rearWave, q.z + 0.72),
    -0.48
  );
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

// Transform world point into turtle #i's local frame (i = 0 hero, 1 mid-right, 2 upper-left)
struct TurtlePose {
  localP: vec3f,
  scale: f32,
  phase: f32,
  worldCenter: vec3f,
}

fn eval_turtle_pose(idx: i32, worldP: vec3f, time: f32, ptr: vec2f) -> TurtlePose {
  var center = vec3f(0.0);
  var yaw = 0.0;
  var pitch = 0.0;
  var roll = 0.0;
  var scale = 1.0;
  var phase = 0.0;

  if (idx == 0) {
    // HERO SEA TURTLE: Large, proud, 3/4 dorsal-side diagonal glide showing domed hexagonal shell + BOTH sweeping wings!
    let swimT = time * 0.24;
    center = vec3f(
      -0.06 + sin(swimT) * 0.36 + (ptr.x - 0.5) * 0.14,
      0.04 + sin(time * 0.55) * 0.10 + (0.5 - ptr.y) * 0.08,
      -2.32 + cos(swimT) * 0.14
    );
    yaw = 0.54 + cos(swimT) * 0.12;
    pitch = 0.18 + sin(time * 0.55) * 0.05;
    roll = -0.46 + sin(swimT) * 0.07;
    scale = 1.15;
    phase = time * 1.65 + 0.55;
  } else if (idx == 1) {
    // COMPANION TURTLE #2: Graceful mid-upper right gliding leftward
    let swimT = time * 0.20 + 2.1;
    center = vec3f(
      1.88 + sin(swimT) * 0.42,
      0.84 + cos(time * 0.46 + 1.0) * 0.12,
      -4.35 + cos(swimT) * 0.22
    );
    yaw = -0.92 + sin(swimT) * 0.12;
    pitch = 0.15;
    roll = 0.36;
    scale = 0.82;
    phase = time * 1.48 + 2.3;
  } else {
    // COMPANION TURTLE #3: Upper-left distant silhouette catching sunlit god-rays
    let swimT = time * 0.18 + 4.4;
    center = vec3f(
      -2.08 + cos(swimT) * 0.46,
      0.98 + sin(time * 0.42 + 2.4) * 0.14,
      -5.35 + sin(swimT) * 0.24
    );
    yaw = 0.82;
    pitch = 0.18;
    roll = -0.34;
    scale = 0.74;
    phase = time * 1.36 + 4.1;
  }

  var lp = (worldP - center) / scale;
  lp = oc_rot_z(oc_rot_x(oc_rot_y(lp, -yaw), -pitch), -roll);
  return TurtlePose(lp, scale, phase, center);
}

// Scene map evaluating all 3 sea turtles with fast bounding-sphere culling
// Returns vec3f(sdf, matId, turtleIdx)
fn map_turtles(p: vec3f, time: f32, ptr: vec2f) -> vec3f {
  var bestD = 1e5;
  var bestMat = 0.0;
  var bestIdx = -1.0;

  for (var i = 0; i < 3; i = i + 1) {
    let pose = eval_turtle_pose(i, p, time, ptr);
    let bSphere = length(pose.localP) * pose.scale - 1.48 * pose.scale;
    if (bSphere < bestD) {
      let dm = sd_sea_turtle(pose.localP, pose.phase);
      let dWorld = dm.x * pose.scale;
      if (dWorld < bestD) {
        bestD = dWorld;
        bestMat = dm.y;
        bestIdx = f32(i);
      }
    }
  }
  return vec3f(bestD, bestMat, bestIdx);
}

fn calc_turtle_normal(p: vec3f, time: f32, ptr: vec2f) -> vec3f {
  let e = 0.0028;
  let k1 = vec3f(1.0, -1.0, -1.0);
  let k2 = vec3f(-1.0, -1.0, 1.0);
  let k3 = vec3f(-1.0, 1.0, -1.0);
  let k4 = vec3f(1.0, 1.0, 1.0);
  return normalize(
    k1 * map_turtles(p + k1 * e, time, ptr).x +
    k2 * map_turtles(p + k2 * e, time, ptr).x +
    k3 * map_turtles(p + k3 * e, time, ptr).x +
    k4 * map_turtles(p + k4 * e, time, ptr).x
  );
}

fn calc_turtle_ao(p: vec3f, n: vec3f, time: f32, ptr: vec2f) -> f32 {
  var occ = 0.0;
  var w = 1.0;
  for (var i = 1; i <= 3; i = i + 1) {
    let dist = 0.06 * f32(i);
    let d = map_turtles(p + n * dist, time, ptr).x;
    occ += (dist - d) * w;
    w *= 0.52;
  }
  return clamp(1.0 - occ * 2.2, 0.35, 1.0);
}

// Evaluates immersive deep-ocean water volume, sunlit surface ripples, volumetric god-rays,
// and seamless curved LED aquarium floor caustics.
fn render_ocean_backdrop(
  ro: vec3f,
  rd: vec3f,
  uv: vec2f,
  aspect: f32,
  time: f32,
  ptr: vec2f
) -> vec3f {
  // Deep ocean abyssal sapphire-to-radiant-turquoise vertical water column gradient (high Wonderia depth!)
  let upT = clamp(rd.y * 0.5 + 0.5, 0.0, 1.0);
  let cAbyss = vec3f(0.004, 0.022, 0.082);
  let cMid = vec3f(0.014, 0.115, 0.285);
  let cCanopy = vec3f(0.055, 0.365, 0.560);
  let cSunWindow = vec3f(0.30, 0.86, 0.98);

  var col = mix(cAbyss, cMid, smoothstep(0.12, 0.56, upT));
  col = mix(col, cCanopy, smoothstep(0.52, 0.92, upT));

  // Snell's window bright undulating ocean surface overhead (when looking slightly up)
  if (rd.y > 0.06) {
    let tSurf = (4.6 - ro.y) / max(rd.y, 0.06);
    if (tSurf > 0.0 && tSurf < 36.0) {
      let sp = ro + rd * tSurf;
      let surfC = ocean_caustic(sp.xz * 0.28 + vec2f(time * 0.08, -time * 0.05), time * 0.9);
      let snell = exp(-dot(sp.xz - vec2f(0.4, -3.5), sp.xz - vec2f(0.4, -3.5)) * 0.024);
      let surfaceGlow = (0.35 + surfC * 0.82) * snell * smoothstep(0.06, 0.42, rd.y);
      col += cSunWindow * surfaceGlow * 0.78;
    }
  }

  // Seamless curved deep-sea immersion floor (evokes Wonderia floor-to-ceiling LED dome)
  if (rd.y < -0.05) {
    let tFloor = (-2.35 - ro.y) / min(rd.y, -0.05);
    if (tFloor > 0.0 && tFloor < 28.0) {
      let fp = ro + rd * tFloor;
      let floorC = ocean_caustic(fp.xz * 0.46 + vec2f(time * 0.06, time * 0.04), time);
      let floorFade = exp(-tFloor * 0.14) * smoothstep(-0.05, -0.28, rd.y);
      let floorTint = vec3f(0.02, 0.18, 0.30) + vec3f(0.16, 0.62, 0.74) * pow(floorC, 1.35) * 0.62;
      col = mix(col, floorTint, floorFade * 0.72);
    }
  }

  // Sweeping volumetric god-rays (curtains of sunlit turquoise light descending from surface)
  let pScreen = vec2f((uv.x - 0.5) * aspect, 0.5 - uv.y);
  let sunOrigin = vec2f(0.24 + (ptr.x - 0.5) * 0.14, 1.18);
  let toSun = pScreen - sunOrigin;
  let rayAng = atan2(toSun.x, -toSun.y);
  let rayDist = length(toSun);

  let shaftA = simplex2d(vec2f(rayAng * 6.5 + time * 0.14, time * 0.08));
  let shaftB = simplex2d(vec2f(rayAng * 14.0 - time * 0.11 + 3.1, -time * 0.06));
  let shafts = pow(smoothstep(-0.05, 0.76, shaftA * 0.64 + shaftB * 0.36), 1.75);
  let rayMask = exp(-rayDist * 0.78) * smoothstep(-0.55, 0.48, pScreen.y);
  col += vec3f(0.22, 0.78, 0.96) * shafts * rayMask * 0.66;

  // Soft underwater atmospheric caustic shimmer across mid-water column
  let midCaustic = ocean_caustic(pScreen * 1.15 + vec2f(0.0, time * 0.04), time * 0.65);
  col += vec3f(0.06, 0.32, 0.48) * midCaustic * smoothstep(-0.35, 0.45, pScreen.y) * 0.20;

  // Distant subtle shoaling silhouette arc in deep background for scale
  let fishWave = sin(pScreen.x * 3.8 + time * 0.45) * 0.14 + 0.18;
  let fishBand = exp(-pow((pScreen.y - fishWave) * 7.5, 2.0));
  let fishDots = pow(max(0.0, sin(pScreen.x * 46.0 - time * 2.2) * sin(pScreen.y * 52.0 + pScreen.x * 12.0)), 6.0);
  col += vec3f(0.14, 0.56, 0.74) * fishBand * fishDots * 0.22;

  return col;
}

export fn renderOceanZone(
  uv: vec2f,
  aspect: f32,
  time: f32,
  ptr: vec2f,
  pulse0: vec4f,
  pulse1: vec4f
) -> vec3f {
  // Subtle responsive underwater camera sway (viewer stands inside immersive deep-ocean tunnel)
  let camYaw = (ptr.x - 0.5) * 0.22;
  let camPitch = (0.5 - ptr.y) * 0.14 + 0.03;
  let ro = vec3f(sin(time * 0.22) * 0.08, 0.14 + cos(time * 0.31) * 0.04, 0.85);

  let cy = cos(camYaw);
  let sy = sin(camYaw);
  let cp = cos(camPitch);
  let sp = sin(camPitch);
  let fwd = normalize(vec3f(sy * cp, sp, -cy * cp));
  let right = normalize(vec3f(cy, 0.0, sy));
  let up = cross(right, fwd);

  let ndc = vec2f(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0);
  let tanHalfFov = 0.54;
  let rd = normalize(fwd + right * (ndc.x * aspect * tanHalfFov) + up * (ndc.y * tanHalfFov));

  // 1. Seamless deep-ocean LED tunnel backdrop + volumetric god-rays
  var col = render_ocean_backdrop(ro, rd, uv, aspect, time, ptr);

  // 2. Raymarch all 3 pure-WGSL SDF Sea Turtles
  var t = 0.45;
  var hitMat = 0.0;
  var hitIdx = -1.0;
  var hitPos = ro;

  for (var i = 0; i < 84; i = i + 1) {
    let p = ro + rd * t;
    let dm = map_turtles(p, time, ptr);
    if (dm.x < 0.0028) {
      hitMat = dm.y;
      hitIdx = dm.z;
      hitPos = p;
      break;
    }
    // Safe Lipschitz factor (0.64) keeps thin flapping wing flippers razor-clean
    t += max(0.012, dm.x * 0.64);
    if (t > 10.5) {
      break;
    }
  }

  if (hitMat > 0.5) {
    let n = calc_turtle_normal(hitPos, time, ptr);
    let v = -rd;
    let ao = calc_turtle_ao(hitPos, n, time, ptr);
    let pose = eval_turtle_pose(i32(hitIdx + 0.5), hitPos, time, ptr);
    let lp = pose.localP;

    let sunDir = normalize(vec3f(0.18, 0.92, 0.34));
    let ndotl = max(dot(n, sunDir), 0.0);
    let wrapL = max(0.0, (dot(n, sunDir) + 0.42) / 1.42);
    let ndotv = max(dot(n, v), 0.001);
    let hVec = normalize(sunDir + v);
    let ndoth = max(dot(n, hVec), 0.0);

    // Animated caustic ribbons projected from ocean surface directly onto the turtle!
    let projCaustic = ocean_caustic(hitPos.xz * 1.35 + vec2f(time * 0.18, -time * 0.12), time * 1.05);
    let topFacing = smoothstep(-0.15, 0.72, n.y);

    var albedo = vec3f(0.18, 0.38, 0.32);
    var specPow = 28.0;
    var specInt = 0.38;
    var sssAmt = 0.25;

    if (hitMat < 1.5) {
      // Domed Green Sea Turtle Carapace: rich deep olive-emerald & warm tortoiseshell-amber hexagonal scutes
      let hex = hex_scute_pattern(vec2f(lp.x * 4.6, (lp.z + 0.06) * 4.2));
      let scuteEdge = smoothstep(0.015, 0.105, hex.x);
      let mottle = fbmSimplex2d(lp.xz * 10.5 + vec2f(hex.y * 5.0, 0.0), 3, 2.0, 0.5);
      let scuteCenter = mix(
        vec3f(0.07, 0.20, 0.13),
        vec3f(0.46, 0.30, 0.10),
        clamp(0.30 + hex.y * 0.48 + mottle * 0.36, 0.0, 1.0)
      );
      let scuteRim = vec3f(0.022, 0.055, 0.045);
      albedo = mix(scuteRim, scuteCenter, scuteEdge);
      // Warm golden-ochre marginal trim along shell skirt
      let rimBand = smoothstep(0.08, -0.02, lp.y);
      albedo = mix(albedo, vec3f(0.44, 0.33, 0.16), rimBand * 0.44);
      specPow = 54.0;
      specInt = 0.68;
      sssAmt = 0.10;
    } else if (hitMat < 2.5) {
      // Warm creamy-sand plastron (underbelly)
      let plGrain = fbmSimplex2d(lp.xz * 6.0, 2, 2.0, 0.5) * 0.06;
      albedo = vec3f(0.56, 0.54, 0.42) + vec3f(plGrain);
      specPow = 18.0;
      specInt = 0.18;
      sssAmt = 0.16;
    } else if (hitMat < 3.5) {
      // Contrasting dark olive-slate skin with crisp pale-sand scale plates along flippers & head
      let scalePat = fbmSimplex2d(lp.xz * 15.0 + lp.yy * 9.0, 3, 2.0, 0.5);
      let scaleSpots = smoothstep(0.06, 0.52, scalePat);
      let darkScale = vec3f(0.048, 0.115, 0.108);
      let paleEdge = vec3f(0.38, 0.42, 0.32);
      albedo = mix(darkScale, paleEdge, scaleSpots * 0.52 + smoothstep(0.50, 0.98, abs(lp.x)) * 0.18);
      specPow = 32.0;
      specInt = 0.42;
      sssAmt = 0.30;
    } else {
      // Glossy dark expressive sea-turtle eye
      albedo = vec3f(0.01, 0.015, 0.02);
      specPow = 140.0;
      specInt = 1.65;
      sssAmt = 0.0;
    }

    // Sculpted 3D underwater sunlight + rich shadows + dancing overhead caustics!
    let keyCol = vec3f(0.68, 1.02, 1.08);
    let ambTop = vec3f(0.09, 0.36, 0.52);
    let ambBot = vec3f(0.018, 0.075, 0.165);
    let hemiAmb = mix(ambBot, ambTop, clamp(n.y * 0.5 + 0.5, 0.0, 1.0));

    let diffuse = albedo * (keyCol * (0.14 + 1.05 * ndotl) + hemiAmb * 0.62) * ao;
    let causticLight = albedo * vec3f(0.55, 1.15, 1.18) * pow(projCaustic, 1.65) * topFacing * 1.18;
    let spec = vec3f(0.65, 0.98, 1.08) * pow(ndoth, specPow) * specInt * (0.35 + 0.65 * projCaustic) * topFacing;

    // Crisp translucent cyan Fresnel rim separating turtle cleanly from deep sapphire water
    let fresnel = pow(1.0 - ndotv, 3.2);
    let rimGlow = vec3f(0.20, 0.86, 1.04) * fresnel * (0.48 + 0.52 * topFacing);
    let sssGlow = vec3f(0.12, 0.62, 0.64) * sssAmt * fresnel * (0.4 + 0.6 * wrapL);

    let turtleCol = diffuse + causticLight + spec + rimGlow + sssGlow;

    // Underwater depth scattering (Hero turtle #0 stays ultra-crisp & high-contrast; companions sit in blue depth)
    let waterFog = 1.0 - exp(-max(0.0, t - 2.35) * 0.22);
    let fogCol = mix(vec3f(0.018, 0.14, 0.32), vec3f(0.06, 0.36, 0.55), clamp(rd.y * 0.5 + 0.5, 0.0, 1.0));
    col = mix(turtleCol, fogCol, clamp(waterFog, 0.0, 0.72));
  }

  // Interactive click underwater caustic ripples (delicate translucent wave rings, never washing out the turtle!)
  for (var s = 0; s < 2; s = s + 1) {
    let pulse = select(pulse1, pulse0, s == 0);
    if (pulse.w > 0.001) {
      let dVec = (uv - pulse.xy) * vec2f(aspect, 1.0);
      let d = length(dVec);
      let ring1 = exp(-pow((d - pulse.z) * 78.0, 2.0));
      let ring2 = exp(-pow((d - pulse.z * 0.80) * 92.0, 2.0)) * 0.45;
      let shimmer = 0.78 + 0.22 * sin(atan2(dVec.y, dVec.x) * 8.0 + time * 4.2);
      col += vec3f(0.30, 0.94, 1.08) * (ring1 + ring2) * shimmer * pulse.w * 0.46;
    }
  }

  // Soft bioluminescent aura following the visitor's pointer
  let dPtr = length((uv - ptr) * vec2f(aspect, 1.0));
  col += vec3f(0.16, 0.76, 0.92) * exp(-dPtr * 7.5) * 0.12;

  return max(col, vec3f(0.0));
}
