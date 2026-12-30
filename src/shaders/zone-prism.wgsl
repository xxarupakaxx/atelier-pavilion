// ZONE 00: PRISM ARUPAKA — Standalone Lightweight Multi-Layer Additive RGB Optical Sculpture
// Decomposes the owner's pixel-art Alpaca icon into 9 distinct 3D depth layers:
//   - 8 PURE-PRIMARY translucent light planes (pure Red, pure Green, or pure Blue)
//   - 1 Obsidian Shadow / Occluder block layer for the jet-black eyes
// Optimized for instant mobile WebGPU startup:
//   - Standalone fragment shader (~370 lines vs 3,201-line monolithic uber-shader)
//   - Compile-time `const` LUT arrays (zero per-thread private stack spill on mobile Metal GPUs)
//   - Analytical plane intersection + early layer-bounds culling + hoisted cone directions

struct PrismParams {
  time_aspect_align_alpha: vec4f, // x = time, y = aspect, z = prismAlign, w = blendAlpha
  yaw_pitch_quality_unused: vec4f, // x = prismYaw, y = prismPitch, z = quality (0 mobile..1 desktop)
  pulse0: vec4f,                   // xy = uv origin, z = radius, w = force
}

@group(0) @binding(0) var<uniform> u: PrismParams;

// Symmetric 33x39 Alpaca Icon pixel masks (17-bit half-row: bit d = |col - 16| == d)
const ALPACA_PINK: array<u32, 39> = array<u32, 39>(
  0x00000u, 0x00001u, 0x00003u, 0x00001u, 0x00000u, 0x00001u, 0x00007u, 0x0000fu,
  0x0019fu, 0x003ffu, 0x00fffu, 0x01fffu, 0x01fffu, 0x03fffu, 0x07fffu, 0x07fffu,
  0x0ffffu, 0x0ffffu, 0x0fc3fu, 0x1f81fu, 0x1f00fu, 0x1e007u, 0x1e007u, 0x1e007u,
  0x1e007u, 0x1f00fu, 0x0f81fu, 0x0fc3fu, 0x07fffu, 0x07fffu, 0x07fffu, 0x03fffu,
  0x01fffu, 0x01fffu, 0x00fffu, 0x003ffu, 0x001ffu, 0x0003fu, 0x00007u
);

const ALPACA_YELLOW: array<u32, 39> = array<u32, 39>(
  0x00060u, 0x00070u, 0x00078u, 0x0007eu, 0x0007fu, 0x0007eu, 0x00078u, 0x00070u,
  0x00060u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u,
  0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u,
  0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u,
  0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u
);

const ALPACA_BLACK: array<u32, 39> = array<u32, 39>(
  0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u,
  0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u,
  0x00000u, 0x00000u, 0x003c0u, 0x007e0u, 0x00f30u, 0x01e18u, 0x01e18u, 0x01e18u,
  0x01f38u, 0x00ff0u, 0x007e0u, 0x003c0u, 0x00000u, 0x00000u, 0x00000u, 0x00000u,
  0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u
);

const ALPACA_WHITE: array<u32, 39> = array<u32, 39>(
  0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u,
  0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u,
  0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x000c0u, 0x001e0u, 0x001e0u, 0x001e0u,
  0x000c0u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u,
  0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u
);

// Layer depth positions along Z (spanning 3.30m of 3D optical depth)
const LAYER_Z: array<f32, 9> = array<f32, 9>(
  -1.72, // L0: Pure GREEN — Lime background field + subtle face green
  -1.30, // L1: Pure RED   — Pink face red + lime background warm red
  -0.88, // L2: Pure BLUE  — Pink face blue (R+B = Pink!) + subtle bg blue
  -0.46, // L3: Pure RED   — Yellow ribbon red
  -0.06, // L4: Pure GREEN — Yellow ribbon green (R+G = Yellow!)
   0.32, // L5: OBSIDIAN   — Jet-black eye shadow occluder blocks
   0.74, // L6: Pure RED   — Eye highlight red
   1.16, // L7: Pure GREEN — Eye highlight green
   1.58  // L8: Pure BLUE  — Eye highlight blue (R+G+B = Pure White!) + ribbon micro blue
);

// Precomputed 1.0 / (iconHalf * (dRef - LAYER_Z[k]) / dRef) with dRef = 4.25, iconHalf = 1.18
const LAYER_INV_HALF: array<f32, 9> = array<f32, 9>(
  0.60330579,
  0.64878726,
  0.70166678,
  0.76395131,
  0.83570079,
  0.91632746,
  1.02612154,
  1.16575772,
  1.34901564
);

fn prism_sample_class(p: vec2f) -> u32 {
  if (abs(p.x) > 1.0 || abs(p.y) > 1.0) {
    return 0u;
  }
  let gx = i32(floor((p.x * 0.5 + 0.5) * 51.0));
  let gy = i32(floor((0.5 - p.y * 0.5) * 51.0));

  let col = gx - 9;
  let row = gy - 6;
  if (col < 0 || col >= 33 || row < 0 || row >= 39) {
    return 1u;
  }

  let d = u32(abs(col - 16));
  let bit = 1u << d;
  let rIdx = u32(row);

  if ((ALPACA_WHITE[rIdx] & bit) != 0u) { return 5u; }
  if ((ALPACA_BLACK[rIdx] & bit) != 0u) { return 4u; }
  if ((ALPACA_YELLOW[rIdx] & bit) != 0u) { return 3u; }
  if ((ALPACA_PINK[rIdx] & bit) != 0u) { return 2u; }
  return 1u;
}

fn prism_eval_layer(layerIdx: i32, p: vec2f, align: f32, time: f32) -> vec4f {
  let cls = prism_sample_class(p);
  if (cls == 0u) {
    return vec4f(0.0);
  }

  let gridUv = fract((p * 0.5 + vec2f(0.5)) * 51.0) - vec2f(0.5);
  let cellEdge = smoothstep(0.49, 0.37, max(abs(gridUv.x), abs(gridUv.y)));
  let voxelRelief = mix(0.84 + 0.22 * cellEdge, 1.0, smoothstep(0.75, 0.99, align));

  let maxAbs = max(abs(p.x), abs(p.y));
  let frameDist = abs(maxAbs - 0.992);
  let invAlignFrame = 1.0 - smoothstep(0.82, 0.985, align);
  let frameLine = smoothstep(0.014, 0.002, frameDist) * invAlignFrame;
  let cornerTick = smoothstep(0.025, 0.004, frameDist) * step(0.84, min(abs(p.x), abs(p.y))) * (1.0 - smoothstep(0.86, 0.99, align));

  let shimmer = 1.0 + sin(time * 2.1 + f32(layerIdx) * 0.95 + p.x * 2.5) * 0.06 * (1.0 - align);
  let scatterBoost = mix(1.24, 1.0, smoothstep(0.60, 0.98, align));
  let alignBoost = 1.0 + smoothstep(0.92, 1.0, align) * 0.08;

  var emit = vec3f(0.0);
  var alpha = 0.0;

  if (layerIdx == 0) {
    var g = 0.0;
    if (cls == 1u) { g = 0.765; }
    else if (cls == 2u) { g = 0.220; }
    emit = vec3f(0.0, g, 0.0) * voxelRelief * shimmer * alignBoost;
    emit += vec3f(0.0, 0.58, 0.14) * (frameLine * 0.42 + cornerTick * 0.85);
  } else if (layerIdx == 1) {
    var r = 0.0;
    if (cls == 2u) { r = 0.615; }
    else if (cls == 1u) { r = 0.415; }
    let rVis = select(r, r * mix(0.24, 1.0, smoothstep(0.22, 0.94, align)), cls == 1u);
    emit = vec3f(rVis, 0.0, 0.0) * voxelRelief * shimmer * scatterBoost * alignBoost;
    emit += vec3f(0.88, 0.08, 0.08) * (frameLine * 0.48 + cornerTick * 0.95);
  } else if (layerIdx == 2) {
    var b = 0.0;
    if (cls == 2u) { b = 0.490; }
    else if (cls == 1u) { b = 0.140; }
    let bVis = select(b, b * mix(0.18, 1.0, smoothstep(0.25, 0.94, align)), cls == 1u);
    emit = vec3f(0.0, 0.0, bVis) * voxelRelief * shimmer * scatterBoost * alignBoost;
    emit += vec3f(0.10, 0.32, 1.00) * (frameLine * 0.52 + cornerTick * 0.95);
  } else if (layerIdx == 3) {
    if (cls == 3u) {
      emit = vec3f(0.955, 0.0, 0.0) * voxelRelief * shimmer * scatterBoost * alignBoost;
    }
    emit += vec3f(0.95, 0.12, 0.08) * (frameLine * 0.30 + cornerTick * 0.72);
  } else if (layerIdx == 4) {
    if (cls == 3u) {
      emit = vec3f(0.0, 0.890, 0.0) * voxelRelief * shimmer * scatterBoost * alignBoost;
    }
    emit += vec3f(0.08, 0.92, 0.18) * (frameLine * 0.30 + cornerTick * 0.72);
  } else if (layerIdx == 5) {
    if (cls == 4u || cls == 5u) {
      alpha = 0.992;
      let edgeRim = (1.0 - cellEdge) * (1.0 - smoothstep(0.75, 0.98, align));
      emit = vec3f(0.012, 0.014, 0.020) + vec3f(0.10, 0.13, 0.18) * edgeRim;
    }
    emit += vec3f(0.32, 0.36, 0.44) * (frameLine * 0.20 + cornerTick * 0.55);
  } else if (layerIdx == 6) {
    if (cls == 5u) {
      emit = vec3f(1.04, 0.0, 0.0) * voxelRelief * scatterBoost * alignBoost;
    }
    emit += vec3f(0.95, 0.10, 0.08) * (frameLine * 0.22 + cornerTick * 0.60);
  } else if (layerIdx == 7) {
    if (cls == 5u) {
      emit = vec3f(0.0, 1.04, 0.0) * voxelRelief * scatterBoost * alignBoost;
    }
    emit += vec3f(0.08, 0.95, 0.18) * (frameLine * 0.22 + cornerTick * 0.60);
  } else {
    var b = 0.0;
    if (cls == 5u) { b = 1.04; }
    else if (cls == 3u) { b = 0.115 * smoothstep(0.55, 0.96, align); }
    emit = vec3f(0.0, 0.0, b) * voxelRelief * scatterBoost * alignBoost;
    emit += vec3f(0.10, 0.35, 1.00) * (frameLine * 0.24 + cornerTick * 0.62);
  }

  return vec4f(emit, alpha);
}

fn trace_prism_stack(ro: vec3f, rd: vec3f, align: f32, time: f32, isRefl: bool) -> vec3f {
  var acc = vec3f(0.0);
  if (abs(rd.z) < 0.004) {
    return acc;
  }

  let invRdZ = 1.0 / rd.z;
  let forwardRay = rd.z < 0.0;
  let thickness = select(0.042 * (1.0 - smoothstep(0.72, 0.98, align)), 0.0, isRefl);
  let hasThick = thickness > 0.002;
  let boundLim = select(1.005, 1.08, hasThick);

  for (var stepIdx = 0; stepIdx < 9; stepIdx = stepIdx + 1) {
    let k = select(8 - stepIdx, stepIdx, forwardRay);
    let zk = LAYER_Z[k];

    let tHit = (zk - ro.z) * invRdZ;
    if (tHit <= 0.08 || tHit > 18.0) {
      continue;
    }

    let invHalf = LAYER_INV_HALF[k];
    let hpXY = ro.xy + rd.xy * tHit;
    let pLocal = hpXY * invHalf;

    // Fast analytical plane bounds skip before evaluating 51x51 pixel grid
    if (abs(pLocal.x) > boundLim || abs(pLocal.y) > boundLim) {
      continue;
    }

    var layerSample = prism_eval_layer(k, pLocal, align, time);
    if (hasThick) {
      let tBack = (zk - thickness - ro.z) * invRdZ;
      if (tBack > 0.08) {
        let pBack = (ro.xy + rd.xy * tBack) * invHalf;
        if (abs(pBack.x) <= 1.0 && abs(pBack.y) <= 1.0) {
          let backSample = prism_eval_layer(k, pBack, align, time);
          layerSample = vec4f(
            max(layerSample.rgb, backSample.rgb * 0.52) + backSample.rgb * 0.14 * (1.0 - align),
            max(layerSample.a, backSample.a * 0.92)
          );
        }
      }
    }

    acc = acc * (1.0 - layerSample.a) + layerSample.rgb;
  }

  return acc;
}

fn eval_rgb_beams(ro: vec3f, rd: vec3f, align: f32, time: f32) -> vec3f {
  let emitR = vec3f(-3.4, 2.5, -1.6);
  let emitG = vec3f( 0.0, 3.6, -1.2);
  let emitB = vec3f( 3.4, 2.5,  1.6);
  let dR = normalize(vec3f(0.0, 0.0, -0.75) - emitR);
  let dG = normalize(vec3f(0.0, 0.0, -0.25) - emitG);
  let dB = normalize(vec3f(0.0, 0.0,  0.55) - emitB);

  var beamAcc = vec3f(0.0);
  for (var i = 0; i < 8; i = i + 1) {
    let t = 1.6 + f32(i) * 0.68;
    let p = ro + rd * t;

    let vR = p - emitR;
    let projR = dot(vR, dR);
    if (projR > 0.2 && projR < 6.5) {
      let perpR = length(vR - dR * projR);
      let coneR = 0.24 + projR * 0.22;
      let uR = perpR / coneR;
      let densR = exp(-uR * uR * 1.8) * exp(-projR * 0.22);
      beamAcc += vec3f(0.95, 0.08, 0.06) * densR;
    }

    let vG = p - emitG;
    let projG = dot(vG, dG);
    if (projG > 0.2 && projG < 6.5) {
      let perpG = length(vG - dG * projG);
      let coneG = 0.24 + projG * 0.22;
      let uG = perpG / coneG;
      let densG = exp(-uG * uG * 1.8) * exp(-projG * 0.22);
      beamAcc += vec3f(0.06, 0.92, 0.14) * densG;
    }

    let vB = p - emitB;
    let projB = dot(vB, dB);
    if (projB > 0.2 && projB < 6.5) {
      let perpB = length(vB - dB * projB);
      let coneB = 0.24 + projB * 0.22;
      let uB = perpB / coneB;
      let densB = exp(-uB * uB * 1.8) * exp(-projB * 0.22);
      beamAcc += vec3f(0.08, 0.24, 1.00) * densB;
    }
  }

  let pulse = 0.90 + 0.10 * sin(time * 1.6);
  return beamAcc * 0.032 * pulse * mix(1.0, 0.35, smoothstep(0.75, 1.0, align));
}

@fragment
fn fs_main(@location(0) uv: vec2f) -> @location(0) vec4f {
  let time = u.time_aspect_align_alpha.x;
  let aspect = max(0.32, u.time_aspect_align_alpha.y);
  let prismAlign = u.time_aspect_align_alpha.z;
  let blendAlpha = u.time_aspect_align_alpha.w;
  let prismYaw = u.yaw_pitch_quality_unused.x;
  let prismPitch = u.yaw_pitch_quality_unused.y;
  let pulse0 = u.pulse0;

  let dRef = 4.25;
  let cy = cos(prismYaw);
  let sy = sin(prismYaw);
  let cp = cos(prismPitch);
  let sp = sin(prismPitch);

  let ro = vec3f(sy * cp * dRef, sp * dRef, cy * cp * dRef);
  let fwd = normalize(-ro);
  let right = normalize(cross(fwd, vec3f(0.0, 1.0, 0.0)));
  let up = cross(right, fwd);

  let ndc = vec2f(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0);
  let tanHalfFov = max(0.44, 0.60 / aspect);
  let fovScale = tanHalfFov / 0.44;
  let rd = normalize(fwd + right * (ndc.x * aspect * tanHalfFov) + up * (ndc.y * tanHalfFov));

  let rad = length(ndc * vec2f(aspect, 1.0)) * fovScale;
  var col = mix(vec3f(0.018, 0.022, 0.036), vec3f(0.005, 0.007, 0.014), clamp(rad * 0.65, 0.0, 1.0));

  let ringTarget = 0.56 + (1.0 - prismAlign) * 0.16;
  let ringDist = abs(rad - ringTarget);
  let ringGlow = exp(-ringDist * ringDist * 1800.0) * (0.08 + smoothstep(0.85, 1.0, prismAlign) * 0.24);
  col += mix(vec3f(0.28, 0.58, 0.92), vec3f(0.68, 0.96, 0.54), prismAlign) * ringGlow;

  // Analytical obsidian studio floor at y = -1.68 with real RGB mirror reflection
  if (rd.y < -0.004) {
    let tFloor = (-1.68 - ro.y) / rd.y;
    if (tFloor > 0.2 && tFloor < 28.0) {
      let fp = ro + rd * tFloor;
      let fDist = length(fp.xz);
      let floorFade = exp(-fDist * 0.18);

      let ringEtch = exp(-pow(fract(fDist * 0.62) - 0.5, 2.0) * 900.0) * 0.045;
      let axisEtch = exp(-pow(min(abs(fp.x), abs(fp.z)) * 28.0, 2.0)) * 0.055;
      var floorCol = vec3f(0.010, 0.013, 0.022) + vec3f(0.18, 0.24, 0.34) * (ringEtch + axisEtch) * floorFade;

      if (floorFade > 0.025 && fDist < 12.0) {
        let reflRo = fp + vec3f(0.0, 0.01, 0.0);
        let reflRd = normalize(vec3f(rd.x, abs(rd.y), rd.z));
        let reflStack = trace_prism_stack(reflRo, reflRd, prismAlign, time, true);
        let fresnel = 0.22 + 0.52 * pow(1.0 - clamp(-rd.y, 0.0, 1.0), 2.8);
        floorCol += reflStack * fresnel * 0.42 * floorFade;
      }

      col = mix(col, floorCol, clamp(floorFade * 0.95, 0.0, 1.0));
    }
  }

  col += eval_rgb_beams(ro, rd, prismAlign, time);

  let sculpture = trace_prism_stack(ro, rd, prismAlign, time, false);

  let lockFactor = smoothstep(0.90, 1.0, prismAlign);
  if (lockFactor > 0.01) {
    let iconGlow = exp(-rad * rad * 2.8) * lockFactor * 0.14;
    col += vec3f(0.45, 0.85, 0.38) * iconGlow;
  }

  let tCenter = (0.0 - ro.z) / select(rd.z, -0.001, abs(rd.z) < 0.001);
  var inAlignedSquare = 0.0;
  if (tCenter > 0.0 && lockFactor > 0.01) {
    let cp0 = (ro + rd * tCenter).xy / 1.18;
    if (abs(cp0.x) <= 1.0 && abs(cp0.y) <= 1.0) {
      inAlignedSquare = lockFactor;
    }
  }
  col = col * (1.0 - inAlignedSquare * 0.96) + sculpture;

  if (pulse0.w > 0.001) {
    let dVec = (uv - pulse0.xy) * vec2f(aspect, 1.0) * fovScale;
    let d = length(dVec);
    let rR = exp(-pow((d - pulse0.z * 1.04) * 58.0, 2.0));
    let rG = exp(-pow((d - pulse0.z * 1.00) * 58.0, 2.0));
    let rB = exp(-pow((d - pulse0.z * 0.96) * 58.0, 2.0));
    col += vec3f(rR, rG, rB) * pulse0.w * 0.58;
  }

  return vec4f(max(col, vec3f(0.0)), blendAlpha);
}
