// SPECIAL TRANSITION: Voronoi 3D Glass Shatter Entry into ZONE 02 (32K SURGE)
// Standalone pipeline (compiled lazily on demand; never bloats startup!)
// Optimized with per-shard bounding radius rejection before inner Voronoi evaluation (~5x faster)

struct ShatterParams {
  time_aspect_speed_shatter: vec4f, // x = time, y = aspect, z = speed, w = shatter (0..1)
  overdrive_alpha_unused: vec4f,    // x = overdrive, y = blendAlpha
  pointer: vec4f,
  pulse0: vec4f,
  pulse1: vec4f,
  target0: vec4f,
  target1: vec4f,
  target2: vec4f,
  target3: vec4f,
  target4: vec4f,
  target5: vec4f,
}

@group(0) @binding(0) var<uniform> u: ShatterParams;

fn sh_rot2(a: f32) -> mat2x2f {
  let c = cos(a);
  let s = sin(a);
  return mat2x2f(c, -s, s, c);
}

fn sh_hash22(p_in: vec2f) -> vec2f {
  var p3 = fract(vec3f(p_in.xyx) * vec3f(0.1031, 0.1030, 0.0973));
  p3 += dot(p3, p3.yzx + 33.33);
  return fract((p3.xx + p3.yz) * p3.zy);
}

fn sh_hash21(p_in: vec2f) -> f32 {
  var p3 = fract(vec3f(p_in.xyx) * 0.1031);
  p3 += dot(p3, p3.yzx + 33.33);
  return fract((p3.x + p3.y) * p3.z);
}

fn sh_voronoi(p: vec2f) -> vec4f {
  let n = floor(p);
  let f = fract(p);

  var md1 = 8.0;
  var bestId = vec2f(0.0);
  var bestVec = vec2f(0.0);

  for (var j = -1; j <= 1; j = j + 1) {
    for (var i = -1; i <= 1; i = i + 1) {
      let g = vec2f(f32(i), f32(j));
      let cell = n + g;
      let rnd = sh_hash22(cell);
      let r = g + (0.14 + rnd * 0.72) - f;
      let d = dot(r, r);
      if (d < md1) {
        md1 = d;
        bestId = cell;
        bestVec = r;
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
      let rnd = sh_hash22(cell);
      let r = g + (0.14 + rnd * 0.72) - f;
      let mid = 0.5 * (bestVec + r);
      let dir = normalize(r - bestVec + vec2f(0.00001));
      edgeD = min(edgeD, dot(mid, dir));
    }
  }

  return vec4f(bestId.x, bestId.y, max(0.0, edgeD), sh_hash21(bestId));
}

fn sh_eval_core(p: vec2f, node: vec4f, aspect: f32, time: f32, overdrive: f32) -> vec3f {
  if (node.z <= 0.001) {
    return vec3f(0.0);
  }
  let tPos = vec2f((node.x - 0.5) * aspect, node.y - 0.5);
  let dVec = p - tPos;
  let dist2 = dot(dVec, dVec);
  if (dist2 > 0.09) {
    return vec3f(0.0);
  }
  let dist = sqrt(dist2) + 0.0001;
  let hp = node.z;
  let hitFlash = node.w;
  let rp = sh_rot2(time * 1.15 + node.x * 7.0) * dVec;
  let octD = (abs(rp.x) + abs(rp.y)) * 0.7071;
  let baseR = 0.038 + (1.0 - hp) * 0.009 + sin(time * 4.5 + node.x * 11.0) * 0.0025;
  let f1 = (octD - baseR) * 220.0;
  let innerCore = exp(-octD * octD * 3100.0);
  let facetEdge1 = exp(-f1 * f1);
  let aura = exp(-dist * 26.0) * 0.24;
  let cPrism = mix(vec3f(0.22, 0.88, 1.0), vec3f(1.0, 0.72, 0.26), clamp(overdrive * 0.75 + (1.0 - hp) * 0.55, 0.0, 1.0));
  let col = mix(cPrism, vec3f(0.96, 0.99, 1.0), clamp(innerCore * 0.68 + hitFlash * 0.85, 0.0, 1.0));
  return col * (innerCore * 1.38 + facetEdge1 * 1.22 + aura) * (1.0 + hitFlash * 0.85);
}

fn sample_shatter_glass_wall(uv: vec2f, aspect: f32, time: f32) -> vec3f {
  let p = vec2f((uv.x - 0.5) * aspect, uv.y - 0.5);
  let diag = clamp(1.0 - dot(p + vec2f(0.24, 0.22), vec2f(0.55, 0.62)), 0.0, 1.2);
  var wall = mix(vec3f(0.54, 0.57, 0.62), vec3f(0.76, 0.77, 0.78), clamp(diag * 0.85, 0.0, 1.0));
  let rib = smoothstep(0.015, 0.0, abs(fract((p.x + 0.5) * 3.0) - 0.5));
  wall -= vec3f(0.09, 0.10, 0.12) * rib;
  let frameQ = abs(p) - vec2f(0.36, 0.34);
  let frameBox = max(frameQ.x, frameQ.y);
  let inAperture = smoothstep(0.01, -0.01, frameBox);
  let darkRim = smoothstep(0.045, 0.0, abs(frameBox));
  let diagGloss = exp(-pow((p.x - p.y * 0.65 - 0.08) * 6.5, 2.0)) * 0.18;
  let glassTint = mix(vec3f(0.06, 0.15, 0.25), vec3f(0.16, 0.34, 0.48), 0.5 + 0.5 * sin(p.x * 6.0 - p.y * 5.0 + time * 1.4)) + vec3f(diagGloss);
  wall = mix(wall, glassTint, inAperture * 0.80);
  wall = mix(wall, vec3f(0.025, 0.036, 0.056), darkRim * 0.88);
  return wall;
}

@fragment
fn fs_main(@location(0) uv: vec2f) -> @location(0) vec4f {
  let time = u.time_aspect_speed_shatter.x;
  let aspect = max(0.32, u.time_aspect_speed_shatter.y);
  let speed = u.time_aspect_speed_shatter.z;
  let shatter = clamp(u.time_aspect_speed_shatter.w, 0.0, 1.0);
  let overdrive = u.overdrive_alpha_unused.x;
  let blendAlpha = u.overdrive_alpha_unused.y;

  let rawP = vec2f((uv.x - 0.5) * aspect, uv.y - 0.5);
  let r = length(rawP) + 0.001;
  let ang = atan2(rawP.y, rawP.x);

  var behind = mix(vec3f(0.009, 0.014, 0.028), vec3f(0.002, 0.004, 0.009), clamp(r * 1.18, 0.0, 1.0));
  let tunnelZ = 0.45 / (r + 0.09);
  let zFlow = tunnelZ - time * (2.2 + speed * 3.2);
  let rings = pow(max(0.0, sin(zFlow * 3.0)), 22.0);
  let spokes = pow(max(0.0, sin(ang * 10.0 + sin(zFlow * 0.3) * 0.5)), 28.0);
  let horizonM = smoothstep(0.06, 0.48, r) * (1.0 - shatter * 0.65);
  behind += vec3f(0.08, 0.60, 0.98) * rings * 0.24 * horizonM;
  behind += vec3f(0.96, 0.64, 0.28) * spokes * 0.16 * horizonM;
  behind += sh_eval_core(rawP, u.target0, aspect, time, overdrive);
  behind += sh_eval_core(rawP, u.target1, aspect, time, overdrive);
  behind += sh_eval_core(rawP, u.target2, aspect, time, overdrive);
  behind += sh_eval_core(rawP, u.target3, aspect, time, overdrive);
  behind += sh_eval_core(rawP, u.target4, aspect, time, overdrive);
  behind += sh_eval_core(rawP, u.target5, aspect, time, overdrive);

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
      let rnd = sh_hash22(cellId);
      let seedPos = cellId + 0.14 + rnd * 0.72;
      let cellUv = seedPos / vorScale;

      let fromCenter = cellUv - vec2f(0.5);
      let distC = length(fromCenter * vec2f(aspect, 1.0));
      let radialDir = normalize(fromCenter + vec2f(0.0001, -0.0001));

      let delay = clamp(distC * 0.24 + rnd.x * 0.12, 0.0, 0.36);
      let shardT = clamp((shatter - delay) / (1.0 - delay + 0.001), 0.0, 1.0);
      if (shardT > 0.90 || shardT <= bestShardT) {
        continue;
      }

      let burst = shardT * shardT;
      let travel = radialDir * (burst * (2.5 + rnd.x * 1.7)) * vorScale * 0.45;
      let dropY = vec2f(0.0, burst * 0.42 * (rnd.x - 0.22));
      let movedCenter = seedPos + travel + dropY;
      let scale = 0.90 + burst * (1.28 + rnd.y * 0.82);

      // Bounding circle rejection: Voronoi cells have max radius ~1.42 in grid space
      let dMoved = pGrid - movedCenter;
      let maxR = 1.50 * scale;
      if (dot(dMoved, dMoved) > maxR * maxR) {
        continue;
      }

      let spin = (rnd.y - 0.5) * 4.2 * burst;
      let localGrid = seedPos + sh_rot2(-spin) * (dMoved / scale);
      let check = sh_voronoi(localGrid);

      if (abs(check.x - cellId.x) < 0.5 && abs(check.y - cellId.y) < 0.5) {
        hitShard = true;
        bestShardT = shardT;
        bestLocalUv = localGrid / vorScale;
        bestEdgeD = check.z;
        bestSeed = check.w;
      }
    }
  }

  if (!hitShard) {
    return vec4f(behind, blendAlpha);
  }

  let shardAlpha = smoothstep(0.92, 0.68, bestShardT);
  var shardCol = sample_shatter_glass_wall(bestLocalUv, aspect, time);

  let tiltAngle = sin(bestSeed * 19.3 + bestShardT * 5.2);
  let tiltLight = 0.68 + 0.24 * tiltAngle;
  let coolTint = mix(vec3f(0.84, 0.90, 0.98), vec3f(1.00, 0.98, 0.95), tiltAngle * 0.5 + 0.5);
  shardCol = shardCol * tiltLight * coolTint;

  let outerLip = smoothstep(0.052, 0.003, bestEdgeD);
  let innerBevel = smoothstep(0.092, 0.024, bestEdgeD) * (1.0 - outerLip);
  shardCol = mix(shardCol, vec3f(0.022, 0.036, 0.060), outerLip * 0.90);

  let prismLine = smoothstep(0.036, 0.012, bestEdgeD) * smoothstep(0.001, 0.010, bestEdgeD);
  let prismCol = mix(vec3f(0.22, 0.84, 1.0), vec3f(1.0, 0.74, 0.34), bestSeed);
  shardCol += prismCol * prismLine * 0.76;
  shardCol -= vec3f(0.10, 0.11, 0.13) * innerBevel * 0.50;

  shardCol = mix(shardCol, shardCol * 0.76 + behind * 0.36, bestShardT * 0.44);
  return vec4f(mix(behind, shardCol, shardAlpha), blendAlpha);
}
