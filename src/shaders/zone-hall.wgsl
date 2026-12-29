import { fbmSimplex2d } from "@vgpu/wgsl-std/noise/simplex";

// MAIN HALL: Futuristic Digital Art Museum & Atelier Atrium
// Pure WGSL 3D SDF raymarching:
// - Sunlit white alabaster vaulted gallery with sculpted ribs & skylight oculus
// - Animated water-glass skylight caustics across arches and terrazzo floor
// - Real-time planar floor reflections of the architecture and all 4 live portals
// - 4 recessed exhibition portals with animated live previews & hover highlights

fn hall_rot2(a: f32) -> mat2x2f {
  let c = cos(a);
  let s = sin(a);
  return mat2x2f(c, -s, s, c);
}

fn hall_rot_y(p: vec3f, a: f32) -> vec3f {
  let c = cos(a);
  let s = sin(a);
  return vec3f(c * p.x + s * p.z, p.y, -s * p.x + c * p.z);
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
  var q = p * 1.45;
  var acc = 0.0;
  var amp = 0.52;
  for (var i = 0; i < 3; i = i + 1) {
    let fi = f32(i);
    let t = time * (0.28 + fi * 0.09);
    let w = vec2f(
      sin(q.y * 1.7 + t + fi * 1.2),
      cos(q.x * 1.6 - t * 0.8 + fi * 2.1)
    );
    q = hall_rot2(0.58 + fi * 0.22) * (q + w * 0.36);
    let ridge = 1.0 - abs(sin(q.x + cos(q.y * 1.1 + t * 0.45)));
    acc += pow(clamp(ridge, 0.0, 1.0), 4.0) * amp;
    q *= 1.38;
    amp *= 0.56;
  }
  return clamp(acc, 0.0, 1.4);
}

// Shared portal centers & yaws (must match src/state/pavilion-store.ts!)
fn portal_center(idx: i32) -> vec3f {
  if (idx == 0) { return vec3f(-3.12, 1.56, -2.02); }
  if (idx == 1) { return vec3f(-1.06, 1.56, -3.12); }
  if (idx == 2) { return vec3f( 1.06, 1.56, -3.12); }
  return vec3f( 3.12, 1.56, -2.02);
}

fn portal_yaw(idx: i32) -> f32 {
  if (idx == 0) { return  0.42; }
  if (idx == 1) { return  0.12; }
  if (idx == 2) { return -0.12; }
  return -0.42;
}

// Miniature live animated preview inside each exhibition portal screen
// luv in [-1, 1] x [-1, 1] (x right, y up)
fn eval_portal_preview(idx: i32, luv: vec2f, time: f32, hovered: f32) -> vec3f {
  let u = luv * 0.5 + vec2f(0.5); // 0..1, y=1 top
  var col = vec3f(0.02);

  if (idx == 0) {
    // ZONE 01: DIVE TO BLUE — Deep ocean turquoise rays + gliding sea turtle silhouette
    let depthCol = mix(vec3f(0.015, 0.08, 0.22), vec3f(0.06, 0.46, 0.68), smoothstep(0.0, 1.0, u.y));
    col = depthCol;

    // Volumetric cyan-white sunlight shafts from above
    let rayX = luv.x + (1.0 - u.y) * 0.28;
    let rays = pow(max(0.0, sin(rayX * 7.5 + time * 0.65) * 0.5 + 0.5), 3.0)
      * pow(max(0.0, sin(rayX * 13.0 - time * 0.42 + 1.4) * 0.5 + 0.5), 2.0);
    col += vec3f(0.24, 0.88, 1.02) * rays * smoothstep(0.05, 0.95, u.y) * 0.72;

    // Shimmering water surface glow at top
    let surfGlow = exp(-pow((1.0 - u.y) * 4.2, 2.0));
    col += vec3f(0.45, 0.96, 1.08) * surfGlow * 0.65;

    // Graceful animated sea turtle silhouette gliding across the portal
    let tp = luv - vec2f(sin(time * 0.55) * 0.16, 0.04 + cos(time * 0.72) * 0.08);
    let tr = hall_rot2(-0.28) * tp;
    // Carapace oval
    let shellD = length(tr / vec2f(0.24, 0.16)) - 1.0;
    // Head
    let headD = length((tr - vec2f(0.27, 0.02)) / vec2f(0.085, 0.06)) - 1.0;
    // Swept flapping front wings
    let flap = sin(time * 2.4) * 0.07;
    let wingUp = length((hall_rot2(0.48 + flap) * (tr - vec2f(0.05, 0.20 + flap * 0.5))) / vec2f(0.075, 0.22)) - 1.0;
    let wingDn = length((hall_rot2(-0.52 - flap) * (tr - vec2f(0.04, -0.20 - flap * 0.5))) / vec2f(0.075, 0.21)) - 1.0;
    let rearUp = length((tr - vec2f(-0.23, 0.09)) / vec2f(0.08, 0.04)) - 1.0;
    let rearDn = length((tr - vec2f(-0.23, -0.09)) / vec2f(0.08, 0.04)) - 1.0;
    let turtleD = min(min(shellD, headD), min(min(wingUp, wingDn), min(rearUp, rearDn)));
    let turtleMask = smoothstep(0.05, -0.04, turtleD);
    let causticShell = hall_caustic(tr * 4.5, time * 1.4);
    let turtleCol = mix(vec3f(0.05, 0.24, 0.34), vec3f(0.32, 0.86, 0.84), clamp(causticShell * 0.55 + 0.25, 0.0, 1.0));
    col = mix(col, turtleCol, turtleMask * 0.92);

    // Organic floating bioluminescent plankton specks (hashed, zero regular grid)
    let pCell = floor(luv * 5.0 + vec2f(0.0, -time * 0.18));
    let pLoc = fract(luv * 5.0 + vec2f(0.0, -time * 0.18)) - vec2f(0.5);
    let pHash = fract(sin(dot(pCell, vec2f(127.1, 311.7))) * 43758.5453);
    let pOff = vec2f(fract(pHash * 13.7) - 0.5, fract(pHash * 29.3) - 0.5) * 0.62;
    let speck = exp(-dot(pLoc - pOff, pLoc - pOff) * 160.0) * step(0.45, pHash) * 0.65;
    col += vec3f(0.50, 0.98, 1.05) * speck;
  } else if (idx == 1) {
    // ZONE 02: 32K SURGE — Crystal glass barrier over obsidian cyan-gold vortex + light prism
    let r = length(luv);
    let ang = atan2(luv.y, luv.x);
    col = mix(vec3f(0.014, 0.024, 0.058), vec3f(0.003, 0.007, 0.016), clamp(r, 0.0, 1.0));

    // Swirling particle rings
    let swirl = sin(ang * 6.0 + r * 12.0 - time * 2.6) * 0.5 + 0.5;
    let ring = exp(-pow((r - 0.44 + sin(time * 1.4) * 0.04) * 6.5, 2.0));
    col += mix(vec3f(0.10, 0.84, 1.05), vec3f(1.05, 0.68, 0.20), swirl) * ring * 0.95;

    // Rotating crystalline octahedral light core
    let rp = hall_rot2(time * 1.1) * luv;
    let rp2 = hall_rot2(-time * 0.8) * luv;
    let octD = (abs(rp.x) + abs(rp.y)) * 0.7071;
    let octD2 = (abs(rp2.x) + abs(rp2.y)) * 0.7071;
    let facet = exp(-pow((octD - 0.22) * 34.0, 2.0)) + exp(-pow((octD2 - 0.30) * 38.0, 2.0)) * 0.55;
    let core = exp(-octD * octD * 62.0);
    col += vec3f(0.30, 0.92, 1.08) * facet * 1.15 + vec3f(1.0, 0.96, 0.92) * core * 1.25;

    // Delicate diagonal museum glass specular reflection & hairline fracture hint (no regular grid)
    let diagRefl1 = exp(-pow((luv.x - luv.y * 0.62 - 0.18) * 5.2, 2.0)) * 0.16;
    let diagRefl2 = exp(-pow((luv.x - luv.y * 0.62 + 0.38) * 9.5, 2.0)) * 0.09;
    let crackHint = exp(-pow((luv.x * 0.8 + luv.y * 0.55 - 0.06) * 48.0, 2.0)) * (0.18 + hovered * 0.45);
    col += vec3f(0.75, 0.92, 1.05) * (diagRefl1 + diagRefl2 + crackHint);
  } else if (idx == 2) {
    // ZONE 03: AFTERGLOW — Panoramic twilight horizon + solar reflection over ocean
    let horizon = 0.42;
    if (u.y >= horizon) {
      let skyT = (u.y - horizon) / (1.0 - horizon);
      let dSun = length(vec2f(u.x - 0.58, u.y - (horizon + 0.09)));
      col = mix(vec3f(0.86, 0.34, 0.24), vec3f(0.06, 0.09, 0.22), pow(skyT, 0.72));
      col += vec3f(1.30, 0.78, 0.34) * (exp(-dSun * 7.5) * 0.95 + smoothstep(0.11, 0.03, dSun) * 1.45);
    } else {
      let wd = (horizon - u.y) / horizon;
      let wave = sin(wd * 42.0 - time * 2.6 + luv.x * 6.0) * 0.03;
      let xSun = abs(u.x - 0.58 + wave);
      let path = exp(-(xSun * xSun) / (0.012 + wd * 0.04));
      col = mix(vec3f(0.42, 0.20, 0.20), vec3f(0.04, 0.06, 0.14), pow(wd, 0.6));
      col += vec3f(1.25, 0.74, 0.32) * path * (0.65 + 0.35 * sin(wd * 65.0 - time * 4.0));
    }
  } else {
    // ZONE 04: LIGHT ROOM — Warm 2550K Scandinavian architectural interior + Before/After split
    let isBefore = u.x < 0.46;
    let roomBg = select(
      mix(vec3f(0.14, 0.09, 0.06), vec3f(0.52, 0.28, 0.14), smoothstep(0.0, 0.9, u.y)),
      mix(vec3f(0.44, 0.43, 0.40), vec3f(0.70, 0.72, 0.75), smoothstep(0.0, 0.9, u.y)),
      isBefore
    );
    col = roomBg;
    // Glowing 2550K floor lamp on right
    let dLamp = length(u - vec2f(0.78, 0.60));
    col += select(vec3f(1.38, 0.76, 0.32), vec3f(0.12, 0.12, 0.12), isBefore) * exp(-dLamp * 5.2) * 0.95;
    // Sofa silhouette
    let sofaMask = smoothstep(0.02, -0.02, max(abs(u.x - 0.48) - 0.32, abs(u.y - 0.28) - 0.12));
    let sofaCol = select(vec3f(0.58, 0.36, 0.22), vec3f(0.62, 0.60, 0.56), isBefore);
    col = mix(col, sofaCol, sofaMask);
    // Crisp split-screen comparison line
    let split = smoothstep(0.014, 0.003, abs(u.x - 0.46));
    col = mix(col, vec3f(1.05, 1.02, 0.96), split * 0.9);
  }

  // Subtle recessed portal vignette + hover radiance boost
  let edgeVig = smoothstep(1.06, 0.72, max(abs(luv.x), abs(luv.y)));
  col *= (0.78 + 0.26 * edgeVig) * (1.0 + hovered * 0.28);
  return col;
}

// Scene SDF for MAIN HALL architecture
// Returns vec2f(distance, matId):
// matId 1.0 = alabaster architectural wall/arch
// matId 2.0 = dark architectural portal frame (obsidian bronze/charcoal)
// matId 3.0 = portal plinth / architectural accent trim
// matId 10.0..13.0 = live portal screens 0..3
fn map_hall(p: vec3f) -> vec2f {
  var res = vec2f(1e5, 0.0);

  // 1. Curved semi-cylindrical gallery back/side enclosure wall (radius 5.4m centered at z = 1.45)
  let wallCenter = vec2f(0.0, 1.45);
  let rWall = length(p.xz - wallCenter);
  var dWall = 5.45 - rWall;
  // Soft vertical architectural fluting along the curved gallery wall
  let wallAng = atan2(p.x, p.z - 1.45);
  dWall -= sin(wallAng * 44.0) * 0.014 * smoothstep(0.3, 1.2, p.y);

  // 2. Sculpted vaulted ceiling with elliptical skylight oculus overhead!
  let ceilY = 4.65 - 0.075 * p.x * p.x - 0.045 * (p.z + 0.4) * (p.z + 0.4);
  let dCeilShell = ceilY - p.y;
  // Carve dramatic oval skylight opening directly above the central hall floor
  let oculusR = length(vec2f(p.x / 2.35, (p.z - 0.55) / 1.95)) - 1.0;
  let dCeil = max(dCeilShell, -oculusR * 1.4);

  // 3. Sweeping futuristic concrete-alabaster atrium ribs spanning across the gallery
  let ribZ = abs(fract((p.z + 0.8) * 0.42) - 0.5) / 0.42;
  let ribArchR = length(vec2f(p.x * 0.78, (p.y - 0.25) * 1.08));
  let dRibs = max(abs(ribArchR - 4.32) - 0.14, ribZ - 0.16);
  // Keep ribs clean of the skylight center
  let dRibsClipped = max(dRibs, -(p.y - 0.05));

  // 4. Sculpted architectural floor plinth ring around gallery perimeter
  let dBaseboard = max(abs(rWall - 5.38) - 0.10, p.y - 0.14);

  let dArch = min(min(dWall, dCeil), min(dRibsClipped, dBaseboard));
  res = vec2f(dArch, 1.0);

  // 5. Four monumental freestanding / recessed exhibition portal monoliths
  for (var i = 0; i < 4; i = i + 1) {
    let pc = portal_center(i);
    let py = portal_yaw(i);
    let lp = hall_rot_y(p - pc, py);

    // Sculpted white alabaster monolith pier housing the portal
    let outerBox = hall_sd_round_box(lp, vec3f(0.92, 1.48, 0.22), 0.05);
    // Deep recessed aperture carved into the front face of the monolith
    let recess = hall_sd_box(lp - vec3f(0.0, -0.02, 0.12), vec3f(0.75, 1.24, 0.18));
    let monolith = max(outerBox, -recess);
    if (monolith < res.x) {
      res = vec2f(monolith, 1.0);
    }

    // Crisp charcoal-sumi architectural inner bevel frame (high contrast!)
    let frameOuter = hall_sd_box(lp - vec3f(0.0, -0.02, 0.05), vec3f(0.78, 1.27, 0.12));
    let frameInner = hall_sd_box(lp - vec3f(0.0, -0.02, 0.08), vec3f(0.72, 1.21, 0.18));
    let frameD = max(frameOuter, -frameInner);
    if (frameD < res.x) {
      res = vec2f(frameD, 2.0);
    }

    // Live exhibition screen plane seated inside the dark bevel recess
    let screenD = hall_sd_box(lp - vec3f(0.0, -0.02, 0.01), vec3f(0.72, 1.21, 0.03));
    if (screenD < res.x) {
      res = vec2f(screenD, 10.0 + f32(i));
    }

    // Subtle low architectural gallery bench/plinth step at portal foot
    let stepD = hall_sd_round_box(lp - vec3f(0.0, -1.50, 0.26), vec3f(0.94, 0.06, 0.26), 0.02);
    if (stepD < res.x) {
      res = vec2f(stepD, 3.0);
    }
  }

  return res;
}

fn calc_hall_normal(p: vec3f) -> vec3f {
  let e = 0.0035;
  let k1 = vec3f(1.0, -1.0, -1.0);
  let k2 = vec3f(-1.0, -1.0, 1.0);
  let k3 = vec3f(-1.0, 1.0, -1.0);
  let k4 = vec3f(1.0, 1.0, 1.0);
  return normalize(
    k1 * map_hall(p + k1 * e).x +
    k2 * map_hall(p + k2 * e).x +
    k3 * map_hall(p + k3 * e).x +
    k4 * map_hall(p + k4 * e).x
  );
}

fn calc_hall_ao(p: vec3f, n: vec3f) -> f32 {
  var occ = 0.0;
  var w = 1.0;
  for (var i = 1; i <= 4; i = i + 1) {
    let dist = 0.14 * f32(i);
    let d = min(map_hall(p + n * dist).x, p.y + n.y * dist);
    occ += (dist - d) * w;
    w *= 0.54;
  }
  return clamp(1.0 - occ * 0.72, 0.34, 1.0);
}

// Trace a single ray through the hall architecture (used for primary ray & floor reflection!)
fn trace_hall_ray(
  ro: vec3f,
  rd: vec3f,
  time: f32,
  hoverIdx: i32,
  maxSteps: i32
) -> vec4f {
  var t = 0.04;
  var hitMat = -1.0;
  var hitPos = ro;

  for (var i = 0; i < 72; i = i + 1) {
    if (i >= maxSteps) {
      break;
    }
    let p = ro + rd * t;
    let dm = map_hall(p);
    if (dm.x < 0.004) {
      hitMat = dm.y;
      hitPos = p;
      break;
    }
    t += dm.x * 0.92;
    if (t > 16.5) {
      break;
    }
  }

  // Skylight daylight zenith if ray escapes through the overhead oculus
  if (hitMat < 0.0) {
    let skyGrad = mix(vec3f(0.76, 0.84, 0.94), vec3f(0.95, 0.97, 1.0), clamp(rd.y * 1.1, 0.0, 1.0));
    return vec4f(skyGrad, 16.5);
  }

  // Live Portal Screen hit (matId 10..13)
  if (hitMat >= 9.5) {
    let idx = i32(hitMat - 10.0 + 0.5);
    let pc = portal_center(idx);
    let py = portal_yaw(idx);
    let lp = hall_rot_y(hitPos - pc, py);
    let luv = vec2f(lp.x / 0.72, (lp.y + 0.02) / 1.21);
    let isHovered = select(0.0, 1.0, idx == hoverIdx);
    let preview = eval_portal_preview(idx, luv, time, isHovered);
    return vec4f(preview, t);
  }

  let n = calc_hall_normal(hitPos);
  let ao = calc_hall_ao(hitPos, n);
  let sunDir = normalize(vec3f(-0.34, 0.88, 0.34));
  let ndotl = max(dot(n, sunDir), 0.0);
  let hemi = n.y * 0.5 + 0.5;

  // Skylight oculus caustic wash projected across interior alabaster walls
  let caustic = hall_caustic(hitPos.xz * 0.42 + hitPos.xy * 0.18, time);
  let sunPatch = smoothstep(-2.4, 2.2, hitPos.x * 0.6 + hitPos.y * 0.5 - hitPos.z * 0.35);

  if (hitMat > 1.5 && hitMat < 2.5) {
    // High-contrast charcoal/obsidian portal frame
    let baseFrame = vec3f(0.032, 0.038, 0.052);
    let spec = pow(max(dot(reflect(rd, n), sunDir), 0.0), 28.0) * 0.18;
    var frameCol = baseFrame * (0.65 + 0.65 * ndotl) * ao + vec3f(0.26, 0.30, 0.36) * spec;

    // Subtle luminous hover rim on hovered portal frame
    if (hoverIdx >= 0) {
      let hc = portal_center(hoverIdx);
      let dHover = length(hitPos - hc);
      if (dHover < 1.65) {
        let accent = select(
          select(vec3f(0.95, 0.62, 0.30), vec3f(0.96, 0.58, 0.28), hoverIdx == 3),
          select(vec3f(0.18, 0.86, 0.98), vec3f(0.28, 0.82, 1.0), hoverIdx == 1),
          hoverIdx <= 1
        );
        frameCol += accent * 0.32;
      }
    }
    return vec4f(frameCol, t);
  }

  // Sculpted Museum Alabaster / Architectural Travertine Concrete
  let grain = fbmSimplex2d(hitPos.xy * 2.2 + hitPos.zz * 1.4, 3, 2.0, 0.5) * 0.03;
  var albedo = select(
    vec3f(0.84, 0.83, 0.80) + vec3f(grain),
    vec3f(0.70, 0.71, 0.73) + vec3f(grain * 0.6),
    hitMat > 2.5
  );

  // Architectural daylight lighting: sculpted sky fill + warm sunlit skylight key + caustic shimmer
  let skyFill = mix(vec3f(0.42, 0.47, 0.56), vec3f(0.76, 0.81, 0.89), hemi);
  let sunKey = vec3f(1.02, 0.96, 0.86) * ndotl * 0.58;
  let causticLift = vec3f(0.115, 0.108, 0.090) * caustic * sunPatch * (0.35 + 0.65 * max(n.y, 0.15));

  var col = albedo * (skyFill * 0.60 + sunKey) * ao + causticLift;

  // Soft colored bounce light cast onto the white alabaster monoliths around each portal
  let pCol0 = vec3f(0.08, 0.55, 0.75) * exp(-length(hitPos - portal_center(0)) * 1.25) * 0.16;
  let pCol1 = vec3f(0.16, 0.58, 0.88) * exp(-length(hitPos - portal_center(1)) * 1.25) * 0.13;
  let pCol2 = vec3f(0.86, 0.42, 0.22) * exp(-length(hitPos - portal_center(2)) * 1.25) * 0.14;
  let pCol3 = vec3f(0.88, 0.52, 0.24) * exp(-length(hitPos - portal_center(3)) * 1.25) * 0.14;
  col += (pCol0 + pCol1 + pCol2 + pCol3);

  // Subtle architectural mist for depth
  let fog = 1.0 - exp(-t * 0.032);
  col = mix(col, vec3f(0.80, 0.82, 0.85), fog * 0.35);

  return vec4f(col, t);
}

export fn renderMainHall(
  uv: vec2f,
  aspect: f32,
  time: f32,
  camPos: vec3f,
  camYaw: f32,
  camPitch: f32,
  fov: f32,
  hoverIdx: i32
) -> vec3f {
  // Exact camera basis matching TypeScript projection math!
  let cy = cos(camYaw);
  let sy = sin(camYaw);
  let cp = cos(camPitch);
  let sp = sin(camPitch);

  // Forward at yaw=0, pitch=0 is (0, 0, -1)
  let fwd = normalize(vec3f(sy * cp, sp, -cy * cp));
  let right = normalize(vec3f(cy, 0.0, sy));
  let up = cross(right, fwd);

  let ndc = vec2f(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0);
  let tanHalfFov = tan(fov * 0.5);
  let rd = normalize(fwd + right * (ndc.x * aspect * tanHalfFov) + up * (ndc.y * tanHalfFov));

  // Intersect polished marble/terrazzo floor plane y = 0
  var floorT = 1e6;
  if (rd.y < -0.0005) {
    let tf = (0.0 - camPos.y) / rd.y;
    if (tf > 0.01 && tf < 18.0) {
      floorT = tf;
    }
  }

  let primary = trace_hall_ray(camPos, rd, time, hoverIdx, 68);
  var col = primary.rgb;

  // Floor hit closer than architecture? Shade polished terrazzo with real planar reflection!
  if (floorT < primary.w) {
    let fp = camPos + rd * floorT;
    let reflRd = normalize(vec3f(rd.x, abs(rd.y), rd.z));
    let refl = trace_hall_ray(fp + vec3f(0.0, 0.015, 0.0), reflRd, time, hoverIdx, 36);

    // Subtle terrazzo stone slab joints & soft micro-grain
    let tile = abs(fract(fp.xz * 0.72) - vec2f(0.5));
    let joint = smoothstep(0.488, 0.498, max(tile.x, tile.y));
    let stoneGrain = fbmSimplex2d(fp.xz * 3.4, 3, 2.0, 0.5) * 0.028;
    var floorBase = vec3f(0.75, 0.75, 0.74) + vec3f(stoneGrain);
    floorBase *= (1.0 - joint * 0.14);

    // Skylight caustic shimmer dancing across the gallery floor
    let floorCaustic = hall_caustic(fp.xz * 0.55, time);
    let oculusPool = exp(-dot(fp.xz - vec2f(0.0, 0.35), fp.xz - vec2f(0.0, 0.35)) * 0.14);
    floorBase += vec3f(0.11, 0.105, 0.095) * (oculusPool * 0.85 + floorCaustic * oculusPool * 0.75);

    // Contact AO near monolith piers & curved perimeter wall
    let wallDist = max(0.0, 5.45 - length(fp.xz - vec2f(0.0, 1.45)));
    let wallAo = mix(0.62, 1.0, smoothstep(0.0, 0.75, wallDist));
    let pierD = map_hall(fp + vec3f(0.0, 0.18, 0.0)).x;
    let pierAo = mix(0.48, 1.0, smoothstep(0.0, 0.65, pierD));
    let floorAo = wallAo * pierAo;

    // Fresnel specular reflection of portals & sunlit arches on polished floor
    let fresnel = 0.24 + 0.52 * pow(1.0 - clamp(-rd.y, 0.0, 1.0), 3.2);
    col = mix(floorBase * floorAo, refl.rgb * 0.92, fresnel);

    // Soft architectural depth fade
    let fFog = 1.0 - exp(-floorT * 0.028);
    col = mix(col, vec3f(0.78, 0.80, 0.84), fFog * 0.28);
  }

  // Subtle volumetric daylight shaft from overhead skylight oculus
  let shaftRay = exp(-pow((ndc.x * aspect + 0.12 - ndc.y * 0.32) * 1.45, 2.0)) * smoothstep(-0.25, 0.85, ndc.y);
  col += vec3f(0.055, 0.058, 0.064) * shaftRay;

  return max(col, vec3f(0.0));
}
