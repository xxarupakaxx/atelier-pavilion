import { renderMainHall } from "./zone-hall.wgsl";
import { renderOceanZone } from "./zone-ocean.wgsl";
import { renderAfterglowZone } from "./zone-afterglow.wgsl";
import { renderLightRoomZone } from "./zone-lightroom.wgsl";

// Master World Shader for YOSHIKI ATELIER PAVILION
// Unifies 5 seamless real-time WebGPU spaces + Voronoi 3D Glass Shatter entry into 32K SURGE:
// - zoneWeights0: x = MAIN HALL, y = ZONE 01 DIVE TO BLUE, z = ZONE 02 32K SURGE, w = ZONE 03 AFTERGLOW
// - zoneWeights1: x = ZONE 04 LIGHT ROOM, y = shatter (0..1), z = hoverPortalIdx (-1..3), w = overdrive (0..1)

struct WorldParams {
  time_aspect_fov_speed: vec4f,
  camPos_yaw: vec4f,      // xyz = hall camera pos, w = camYaw
  camPitch_roomMood_splitX_unused: vec4f,
  zoneWeights0: vec4f,    // x = hall, y = ocean, z = surge, w = afterglow
  zoneWeights1: vec4f,    // x = lightroom, y = shatter, z = hoverIdx, w = overdrive
  pointer: vec4f,         // xy = uv (0..1), zw = uv velocity
  pulse0: vec4f,          // xy = uv origin, z = radius, w = force
  pulse1: vec4f,
  target0: vec4f,         // xy = uv pos, z = hp (0..1, 0 inactive), w = hitFlash
  target1: vec4f,
  target2: vec4f,
  target3: vec4f,
  target4: vec4f,
  target5: vec4f,
}

@group(0) @binding(0) var<uniform> u: WorldParams;

fn pw_rot2(a: f32) -> mat2x2f {
  let c = cos(a);
  let s = sin(a);
  return mat2x2f(c, -s, s, c);
}

fn pw_hash22(p_in: vec2f) -> vec2f {
  var p3 = fract(vec3f(p_in.xyx) * vec3f(0.1031, 0.1030, 0.0973));
  p3 += dot(p3, p3.yzx + 33.33);
  return fract((p3.xx + p3.yz) * p3.zy);
}

fn pw_hash21(p_in: vec2f) -> f32 {
  var p3 = fract(vec3f(p_in.xyx) * 0.1031);
  p3 += dot(p3, p3.yzx + 33.33);
  return fract((p3.x + p3.y) * p3.z);
}

// Voronoi cell info: returns vec4f(cellId.x, cellId.y, edgeDist, cellSeed)
fn pw_voronoi(p: vec2f) -> vec4f {
  let n = floor(p);
  let f = fract(p);

  var md1 = 8.0;
  var md2 = 8.0;
  var bestId = vec2f(0.0);
  var bestVec = vec2f(0.0);

  for (var j = -1; j <= 1; j = j + 1) {
    for (var i = -1; i <= 1; i = i + 1) {
      let g = vec2f(f32(i), f32(j));
      let cell = n + g;
      let rnd = pw_hash22(cell);
      let o = 0.14 + rnd * 0.72;
      let r = g + o - f;
      let d = dot(r, r);
      if (d < md1) {
        md2 = md1;
        md1 = d;
        bestId = cell;
        bestVec = r;
      } else if (d < md2) {
        md2 = d;
      }
    }
  }

  var edgeD = 8.0;
  for (var j = -1; j <= 1; j = j + 1) {
    for (var i = -1; i <= 1; i = i + 1) {
      let g = vec2f(f32(i), f32(j));
      let cell = n + g;
      if (abs(cell.x - bestId.x) < 0.5 && abs(cell.y - bestId.y) < 0.5) {
        continue;
      }
      let rnd = pw_hash22(cell);
      let o = 0.14 + rnd * 0.72;
      let r = g + o - f;
      let mid = 0.5 * (bestVec + r);
      let dir = normalize(r - bestVec + vec2f(0.00001));
      edgeD = min(edgeD, dot(mid, dir));
    }
  }

  return vec4f(bestId.x, bestId.y, max(0.0, edgeD), pw_hash21(bestId));
}

// Pure geometric crystalline light core for ZONE 02 (32K SURGE)
fn eval_crystal_core(p: vec2f, node: vec4f, aspect: f32, time: f32, overdrive: f32) -> vec3f {
  if (node.z <= 0.001) {
    return vec3f(0.0);
  }
  let tPos = vec2f((node.x - 0.5) * aspect, node.y - 0.5);
  let dVec = p - tPos;
  let dist = length(dVec) + 0.0001;
  let hp = node.z;
  let hitFlash = node.w;

  let rp = pw_rot2(time * 1.15 + node.x * 7.0) * dVec;
  let rp2 = pw_rot2(-time * 0.85 + node.y * 5.0) * dVec;
  let octD = (abs(rp.x) + abs(rp.y)) * 0.7071;
  let octD2 = (abs(rp2.x) + abs(rp2.y)) * 0.7071;
  let baseR = 0.038 + (1.0 - hp) * 0.009 + sin(time * 4.5 + node.x * 11.0) * 0.0025;

  let facetEdge1 = exp(-pow((octD - baseR) * 220.0, 2.0));
  let facetEdge2 = exp(-pow((octD2 - baseR * 1.34) * 250.0, 2.0)) * 0.65;
  let innerCore = exp(-octD * octD * 3100.0);
  let aura = exp(-dist * 26.0) * 0.24;

  let cPrism = mix(
    vec3f(0.22, 0.88, 1.0),
    vec3f(1.0, 0.72, 0.26),
    clamp(overdrive * 0.75 + (1.0 - hp) * 0.55, 0.0, 1.0)
  );
  let cSpec = vec3f(0.96, 0.99, 1.0);

  let col = mix(cPrism, cSpec, clamp(innerCore * 0.68 + hitFlash * 0.85, 0.0, 1.0));
  return col * (innerCore * 1.38 + facetEdge1 * 1.22 + facetEdge2 * 0.76 + aura) * (1.0 + hitFlash * 0.85);
}

// ZONE 02: 32K SURGE (Deep obsidian GPU Compute particle arena with pure geometric light cores)
fn render_surge_zone(uv: vec2f, aspect: f32, time: f32, overdrive: f32) -> vec3f {
  let rawP = vec2f((uv.x - 0.5) * aspect, uv.y - 0.5);
  let ptrP = vec2f((u.pointer.x - 0.5) * aspect, u.pointer.y - 0.5);
  let r = length(rawP);
  let ang = atan2(rawP.y, rawP.x);

  var col = mix(vec3f(0.009, 0.014, 0.028), vec3f(0.002, 0.004, 0.009), clamp(r * 1.18, 0.0, 1.0));

  let polarRings = exp(-pow(fract(r * 4.2 - time * (0.06 + overdrive * 0.14)) - 0.5, 2.0) * 1900.0);
  let polarRays = exp(-pow(fract((ang / 6.2831853 + 0.5) * 12.0) - 0.5, 2.0) * 2300.0);
  let gridCol = mix(vec3f(0.06, 0.44, 0.76), vec3f(0.96, 0.60, 0.18), overdrive);
  col += gridCol * (polarRings * 0.11 + polarRays * 0.045) * smoothstep(0.06, 0.28, r);

  col += eval_crystal_core(rawP, u.target0, aspect, time, overdrive);
  col += eval_crystal_core(rawP, u.target1, aspect, time, overdrive);
  col += eval_crystal_core(rawP, u.target2, aspect, time, overdrive);
  col += eval_crystal_core(rawP, u.target3, aspect, time, overdrive);
  col += eval_crystal_core(rawP, u.target4, aspect, time, overdrive);
  col += eval_crystal_core(rawP, u.target5, aspect, time, overdrive);

  let dShip = length(rawP - ptrP);
  let shipCore = exp(-dShip * dShip * 4400.0);
  let shipRing = exp(-pow((dShip - (0.023 + overdrive * 0.007)) * 170.0, 2.0));
  let shipHalo = exp(-dShip * 22.0) * (0.20 + overdrive * 0.24);
  let shipCol = mix(vec3f(0.22, 0.90, 1.0), vec3f(1.0, 0.78, 0.30), overdrive);
  col += vec3f(1.0) * shipCore * 1.25 + shipCol * (shipRing * 1.15 + shipHalo);

  for (var s = 0; s < 2; s = s + 1) {
    let pulse = select(u.pulse1, u.pulse0, s == 0);
    if (pulse.w > 0.001) {
      let pOrigin = vec2f((pulse.x - 0.5) * aspect, pulse.y - 0.5);
      let dP = length(rawP - pOrigin);
      let ringDist = abs(dP - pulse.z);
      let ringGlow = exp(-ringDist * ringDist * 3800.0) * 1.05 + exp(-ringDist * 56.0) * 0.16;
      let pCol = mix(vec3f(0.18, 0.90, 1.0), vec3f(1.0, 0.70, 0.24), overdrive * 0.75 + f32(s) * 0.25);
      col += pCol * ringGlow * pulse.w;
    }
  }

  return col;
}

// Procedural sculpted alabaster glass panel surface broken during ZONE 02 Voronoi shatter
// Uses crisp architectural light ribs + obsidian portal glass frame so shards read clearly with zero whiteout!
fn sample_shatter_glass_wall(uv: vec2f, aspect: f32, time: f32) -> vec3f {
  let p = vec2f((uv.x - 0.5) * aspect, uv.y - 0.5);
  let diag = clamp(1.0 - dot(p + vec2f(0.24, 0.22), vec2f(0.55, 0.62)), 0.0, 1.2);
  // Refined frosted architectural glass alabaster tone (never over-bright!)
  var wall = mix(vec3f(0.54, 0.57, 0.62), vec3f(0.76, 0.77, 0.78), clamp(diag * 0.85, 0.0, 1.0));
  // Subtle architectural vertical glass mullion / bevel lines
  let rib = smoothstep(0.015, 0.0, abs(fract((p.x + 0.5) * 3.0) - 0.5));
  wall -= vec3f(0.09, 0.10, 0.12) * rib;
  // Center portal dark architectural frame silhouette breaking apart
  let frameQ = abs(p) - vec2f(0.36, 0.34);
  let frameBox = max(frameQ.x, frameQ.y);
  let inAperture = smoothstep(0.01, -0.01, frameBox);
  let darkRim = smoothstep(0.045, 0.0, abs(frameBox));
  // Inside the breaking glass portal aperture: translucent tinted blue-obsidian glass with diagonal optical reflection
  let diagGloss = exp(-pow((p.x - p.y * 0.65 - 0.08) * 6.5, 2.0)) * 0.18;
  let glassTint = mix(vec3f(0.06, 0.15, 0.25), vec3f(0.16, 0.34, 0.48), 0.5 + 0.5 * sin(p.x * 6.0 - p.y * 5.0 + time * 1.4)) + vec3f(diagGloss);
  wall = mix(wall, glassTint, inAperture * 0.80);
  wall = mix(wall, vec3f(0.025, 0.036, 0.056), darkRim * 0.88);
  return wall;
}

@fragment
fn fs_main(@location(0) uv: vec2f) -> @location(0) vec4f {
  let time = u.time_aspect_fov_speed.x;
  let aspect = max(0.5, u.time_aspect_fov_speed.y);
  let fov = u.time_aspect_fov_speed.z;
  let speed = u.time_aspect_fov_speed.w;

  let camPos = u.camPos_yaw.xyz;
  let camYaw = u.camPos_yaw.w;
  let camPitch = u.camPitch_roomMood_splitX_unused.x;
  let roomMood = u.camPitch_roomMood_splitX_unused.y;
  let splitX = u.camPitch_roomMood_splitX_unused.z;

  let wHall = u.zoneWeights0.x;
  let wOcean = u.zoneWeights0.y;
  let wSurge = u.zoneWeights0.z;
  let wAfterglow = u.zoneWeights0.w;

  let wLightRoom = u.zoneWeights1.x;
  let shatter = clamp(u.zoneWeights1.y, 0.0, 1.0);
  let hoverIdx = i32(round(u.zoneWeights1.z));
  let overdrive = u.zoneWeights1.w;

  let ptr = u.pointer.xy;

  // SPECIAL PATH: Voronoi 3D Glass Shatter Entry into ZONE 02 (32K SURGE)!
  if (shatter > 0.002 && shatter < 0.995) {
    // Deep obsidian Surge arena + radial warp filaments directly behind the shattering glass
    var behind = render_surge_zone(uv, aspect, time, overdrive);
    let rawP = vec2f((uv.x - 0.5) * aspect, uv.y - 0.5);
    let r = length(rawP) + 0.001;
    let ang = atan2(rawP.y, rawP.x);
    let tunnelZ = 0.45 / (r + 0.09);
    let zFlow = tunnelZ - time * (2.2 + speed * 3.2);
    let rings = pow(max(0.0, sin(zFlow * 3.0)), 22.0);
    let spokes = pow(max(0.0, sin(ang * 10.0 + sin(zFlow * 0.3) * 0.5)), 28.0);
    let horizonM = smoothstep(0.06, 0.48, r) * (1.0 - shatter * 0.65);
    behind += vec3f(0.08, 0.60, 0.98) * rings * 0.24 * horizonM;
    behind += vec3f(0.96, 0.64, 0.28) * spokes * 0.16 * horizonM;

    let vorScale = vec2f(aspect * 5.2, 5.2);
    let pGrid = uv * vorScale;
    let baseCell = floor(pGrid);

    var hitShard = false;
    var bestShardT = -1.0;
    var bestLocalUv = uv;
    var bestEdgeD = 1.0;
    var bestSeed = 0.0;

    for (var jy = -2; jy <= 2; jy = jy + 1) {
      for (var ix = -2; ix <= 2; ix = ix + 1) {
        let cellId = baseCell + vec2f(f32(ix), f32(jy));
        let rnd = pw_hash22(cellId);
        let seedPos = cellId + 0.14 + rnd * 0.72;
        let cellUv = seedPos / vorScale;

        let fromCenter = cellUv - vec2f(0.5);
        let distC = length(fromCenter * vec2f(aspect, 1.0));
        let radialDir = normalize(fromCenter + vec2f(0.0001, -0.0001));

        let delay = clamp(distC * 0.24 + rnd.x * 0.12, 0.0, 0.36);
        let shardT = clamp((shatter - delay) / (1.0 - delay + 0.001), 0.0, 1.0);

        if (shardT > 0.90) {
          continue;
        }

        let burst = shardT * shardT;
        let spin = (rnd.y - 0.5) * 4.2 * burst;
        let travel = radialDir * (burst * (2.5 + rnd.x * 1.7)) * vorScale * 0.45;
        let dropY = vec2f(0.0, burst * 0.42 * (rnd.x - 0.22));
        let movedCenter = seedPos + travel + dropY;
        let scale = 0.90 + burst * (1.28 + rnd.y * 0.82);

        let localGrid = seedPos + pw_rot2(-spin) * ((pGrid - movedCenter) / scale);
        let check = pw_voronoi(localGrid);

        if (abs(check.x - cellId.x) < 0.5 && abs(check.y - cellId.y) < 0.5) {
          if (shardT > bestShardT) {
            hitShard = true;
            bestShardT = shardT;
            bestLocalUv = localGrid / vorScale;
            bestEdgeD = check.z;
            bestSeed = check.w;
          }
        }
      }
    }

    if (!hitShard) {
      return vec4f(behind, 1.0);
    }

    let shardAlpha = smoothstep(0.92, 0.68, bestShardT);
    var shardCol = sample_shatter_glass_wall(bestLocalUv, aspect, time);

    // 3D sculptural crystal facet tilt shading (zero whiteout!)
    let tiltAngle = sin(bestSeed * 19.3 + bestShardT * 5.2);
    let tiltLight = 0.68 + 0.24 * tiltAngle;
    let coolTint = mix(vec3f(0.84, 0.90, 0.98), vec3f(1.00, 0.98, 0.95), tiltAngle * 0.5 + 0.5);
    shardCol = shardCol * tiltLight * coolTint;

    // Crisp dark beveled glass edge thickness
    let outerLip = smoothstep(0.052, 0.003, bestEdgeD);
    let innerBevel = smoothstep(0.092, 0.024, bestEdgeD) * (1.0 - outerLip);
    let glassThicknessCol = vec3f(0.022, 0.036, 0.060);
    shardCol = mix(shardCol, glassThicknessCol, outerLip * 0.90);

    // Delicate internal refraction prism line inside dark bevel
    let prismLine = smoothstep(0.036, 0.012, bestEdgeD) * smoothstep(0.001, 0.010, bestEdgeD);
    let prismCol = mix(vec3f(0.22, 0.84, 1.0), vec3f(1.0, 0.74, 0.34), bestSeed);
    shardCol += prismCol * prismLine * 0.76;
    shardCol -= vec3f(0.10, 0.11, 0.13) * innerBevel * 0.50;

    shardCol = mix(shardCol, shardCol * 0.76 + behind * 0.36, bestShardT * 0.44);
    return vec4f(mix(behind, shardCol, shardAlpha), 1.0);
  }

  // STANDARD MULTI-SPACE RENDERING (evaluates only active spaces with weight > 0.002)
  var col = vec3f(0.0);
  var wSum = 0.0;

  if (wHall > 0.002) {
    col += renderMainHall(uv, aspect, time, camPos, camYaw, camPitch, fov, hoverIdx) * wHall;
    wSum += wHall;
  }
  if (wOcean > 0.002) {
    col += renderOceanZone(uv, aspect, time, ptr, u.pulse0, u.pulse1) * wOcean;
    wSum += wOcean;
  }
  if (wSurge > 0.002) {
    col += render_surge_zone(uv, aspect, time, overdrive) * wSurge;
    wSum += wSurge;
  }
  if (wAfterglow > 0.002) {
    col += renderAfterglowZone(uv, aspect, time, ptr, u.pulse0, u.pulse1) * wAfterglow;
    wSum += wAfterglow;
  }
  if (wLightRoom > 0.002) {
    col += renderLightRoomZone(uv, aspect, time, ptr, roomMood, splitX) * wLightRoom;
    wSum += wLightRoom;
  }

  return vec4f(col / max(wSum, 0.001), 1.0);
}
