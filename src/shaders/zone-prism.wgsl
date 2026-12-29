// ZONE 00: PRISM ARUPAKA — Multi-Layer Additive RGB Optical Sculpture
// Decomposes the owner's pixel-art Alpaca icon into 9 distinct 3D depth layers:
//   - 8 PURE-PRIMARY translucent light planes (pure Red, pure Green, or pure Blue)
//   - 1 Obsidian Shadow / Occluder block layer for the jet-black eyes
// Perspective-scaled around target camera (0, 0, D_REF):
//   - At oblique angles: breathtaking 3D multi-layer abstract RGB light sculpture with volumetric beams
//   - At (yaw=0, pitch=0): all 9 layers align with sub-pixel mathematical precision via real additive
//     RGB light mixing (R+G = Yellow ribbon, R+B = Pink face, R+G+B = Pure White eye catchlights,
//     G+r = Lime field, Obsidian occluder = Black eyes) to form the exact Alpaca icon!

// Symmetric 33x39 Alpaca Icon pixel masks (17-bit half-row: bit d = |col - 16| == d)
// Derived directly from the owner's reference icon image.
var<private> ALPACA_PINK: array<u32, 39> = array<u32, 39>(
  0x00000u, 0x00001u, 0x00003u, 0x00001u, 0x00000u, 0x00001u, 0x00007u, 0x0000fu,
  0x0019fu, 0x003ffu, 0x00fffu, 0x01fffu, 0x01fffu, 0x03fffu, 0x07fffu, 0x07fffu,
  0x0ffffu, 0x0ffffu, 0x0fc3fu, 0x1f81fu, 0x1f00fu, 0x1e007u, 0x1e007u, 0x1e007u,
  0x1e007u, 0x1f00fu, 0x0f81fu, 0x0fc3fu, 0x07fffu, 0x07fffu, 0x07fffu, 0x03fffu,
  0x01fffu, 0x01fffu, 0x00fffu, 0x003ffu, 0x001ffu, 0x0003fu, 0x00007u
);

var<private> ALPACA_YELLOW: array<u32, 39> = array<u32, 39>(
  0x00060u, 0x00070u, 0x00078u, 0x0007eu, 0x0007fu, 0x0007eu, 0x00078u, 0x00070u,
  0x00060u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u,
  0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u,
  0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u,
  0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u
);

var<private> ALPACA_BLACK: array<u32, 39> = array<u32, 39>(
  0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u,
  0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u,
  0x00000u, 0x00000u, 0x003c0u, 0x007e0u, 0x00f30u, 0x01e18u, 0x01e18u, 0x01e18u,
  0x01f38u, 0x00ff0u, 0x007e0u, 0x003c0u, 0x00000u, 0x00000u, 0x00000u, 0x00000u,
  0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u
);

var<private> ALPACA_WHITE: array<u32, 39> = array<u32, 39>(
  0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u,
  0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u,
  0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x000c0u, 0x001e0u, 0x001e0u, 0x001e0u,
  0x000c0u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u,
  0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u, 0x00000u
);

// Layer depth positions along Z (spanning 3.30m of 3D optical depth)
var<private> LAYER_Z: array<f32, 9> = array<f32, 9>(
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

// Returns pixel class at canonical square UV p in [-1, 1] x [-1, 1] (y up):
// 0 = outside square frame, 1 = Lime Green bg, 2 = Pink face, 3 = Yellow ribbon, 4 = Black eye, 5 = White eye highlight
fn prism_sample_class(p: vec2f) -> u32 {
  if (abs(p.x) > 1.0 || abs(p.y) > 1.0) {
    return 0u;
  }
  // Map [-1, 1] onto a 51x51 square grid (matching exact icon margins: 9px left/right, 6px top/bottom)
  let gx = i32(floor((p.x * 0.5 + 0.5) * 51.0));
  let gy = i32(floor((0.5 - p.y * 0.5) * 51.0));

  let col = gx - 9;
  let row = gy - 6;
  if (col < 0 || col >= 33 || row < 0 || row >= 39) {
    return 1u; // Outer lime-green square field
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

// Evaluate pure-primary emission (rgb) and opacity (a) of layer k at canonical plane coord p in [-1, 1]^2
// Exact linear RGB decomposition of owner's icon:
//   G (Lime #AAE167)  -> lin (0.415, 0.765, 0.140)
//   P (Pink #CB80B7)  -> lin (0.615, 0.220, 0.490)
//   Y (Yellow #F9F15F)-> lin (0.955, 0.890, 0.115)
//   K (Black #040406) -> occluder blocks behind layers
//   W (White #FFFFFF) -> lin (1.060, 1.060, 1.060) in front of occluder!
fn prism_eval_layer(layerIdx: i32, p: vec2f, align: f32, time: f32) -> vec4f {
  let cls = prism_sample_class(p);
  if (cls == 0u) {
    return vec4f(0.0);
  }

  // Subtle pixel-cell micro-bevel when scattered, melting into razor-crisp pixel art at alignment=1
  let gridUv = fract((p * 0.5 + vec2f(0.5)) * 51.0) - vec2f(0.5);
  let cellEdge = smoothstep(0.49, 0.37, max(abs(gridUv.x), abs(gridUv.y)));
  let voxelRelief = mix(0.84 + 0.22 * cellEdge, 1.0, smoothstep(0.75, 0.99, align));

  // Delicate translucent optical glass plate border visible when viewing from oblique angle
  let frameDist = abs(max(abs(p.x), abs(p.y)) - 0.992);
  let frameLine = smoothstep(0.014, 0.002, frameDist) * (1.0 - smoothstep(0.82, 0.985, align));
  let cornerTick = smoothstep(0.025, 0.004, frameDist) * step(0.84, min(abs(p.x), abs(p.y))) * (1.0 - smoothstep(0.86, 0.99, align));

  // Subtle luminous shimmer wave along layers when scattered
  let shimmer = 1.0 + sin(time * 2.1 + f32(layerIdx) * 0.95 + p.x * 2.5) * 0.06 * (1.0 - align);
  // Slight separation boost when scattered so pure R/G/B panels read vibrantly against dark studio
  let scatterBoost = mix(1.24, 1.0, smoothstep(0.60, 0.98, align));
  // Subtle completion radiance when aligned
  let alignBoost = 1.0 + smoothstep(0.92, 1.0, align) * 0.08;

  var emit = vec3f(0.0);
  var alpha = 0.0; // > 0 means light-occluding obsidian block

  if (layerIdx == 0) {
    // L0: Pure GREEN — Lime background field + subtle face green
    var g = 0.0;
    if (cls == 1u) { g = 0.765; }
    else if (cls == 2u) { g = 0.220; }
    emit = vec3f(0.0, g, 0.0) * voxelRelief * shimmer * alignBoost;
    emit += vec3f(0.0, 0.58, 0.14) * (frameLine * 0.42 + cornerTick * 0.85);
  } else if (layerIdx == 1) {
    // L1: Pure RED — Face red + lime background warm red
    var r = 0.0;
    if (cls == 2u) { r = 0.615; }
    else if (cls == 1u) { r = 0.415; }
    // When scattered, emphasize the bold red circular alpaca head silhouette over the faint red bg
    let rVis = select(r, r * mix(0.24, 1.0, smoothstep(0.22, 0.94, align)), cls == 1u);
    emit = vec3f(rVis, 0.0, 0.0) * voxelRelief * shimmer * scatterBoost * alignBoost;
    emit += vec3f(0.88, 0.08, 0.08) * (frameLine * 0.48 + cornerTick * 0.95);
  } else if (layerIdx == 2) {
    // L2: Pure BLUE — Face blue (R + B = Pink!) + subtle bg blue
    var b = 0.0;
    if (cls == 2u) { b = 0.490; }
    else if (cls == 1u) { b = 0.140; }
    let bVis = select(b, b * mix(0.18, 1.0, smoothstep(0.25, 0.94, align)), cls == 1u);
    emit = vec3f(0.0, 0.0, bVis) * voxelRelief * shimmer * scatterBoost * alignBoost;
    emit += vec3f(0.10, 0.32, 1.00) * (frameLine * 0.52 + cornerTick * 0.95);
  } else if (layerIdx == 3) {
    // L3: Pure RED — Yellow ribbon red
    if (cls == 3u) {
      emit = vec3f(0.955, 0.0, 0.0) * voxelRelief * shimmer * scatterBoost * alignBoost;
    }
    emit += vec3f(0.95, 0.12, 0.08) * (frameLine * 0.30 + cornerTick * 0.72);
  } else if (layerIdx == 4) {
    // L4: Pure GREEN — Yellow ribbon green (R + G = Yellow!)
    if (cls == 3u) {
      emit = vec3f(0.0, 0.890, 0.0) * voxelRelief * shimmer * scatterBoost * alignBoost;
    }
    emit += vec3f(0.08, 0.92, 0.18) * (frameLine * 0.30 + cornerTick * 0.72);
  } else if (layerIdx == 5) {
    // L5: OBSIDIAN SHADOW / OCCLUDER BLOCK — Jet-black eye rings (and behind white catchlights)
    if (cls == 4u || cls == 5u) {
      alpha = 0.992;
      // Subtle specular graphite bevel visible only when oblique so the black blocks look sculptural
      let edgeRim = (1.0 - cellEdge) * (1.0 - smoothstep(0.75, 0.98, align));
      emit = vec3f(0.012, 0.014, 0.020) + vec3f(0.10, 0.13, 0.18) * edgeRim;
    }
    emit += vec3f(0.32, 0.36, 0.44) * (frameLine * 0.20 + cornerTick * 0.55);
  } else if (layerIdx == 6) {
    // L6: Pure RED — White eye catchlight red
    if (cls == 5u) {
      emit = vec3f(1.04, 0.0, 0.0) * voxelRelief * scatterBoost * alignBoost;
    }
    emit += vec3f(0.95, 0.10, 0.08) * (frameLine * 0.22 + cornerTick * 0.60);
  } else if (layerIdx == 7) {
    // L7: Pure GREEN — White eye catchlight green
    if (cls == 5u) {
      emit = vec3f(0.0, 1.04, 0.0) * voxelRelief * scatterBoost * alignBoost;
    }
    emit += vec3f(0.08, 0.95, 0.18) * (frameLine * 0.22 + cornerTick * 0.60);
  } else {
    // L8: Pure BLUE — White eye catchlight blue (R+G+B = Pure White!) + ribbon micro blue
    var b = 0.0;
    if (cls == 5u) { b = 1.04; }
    else if (cls == 3u) { b = 0.115 * smoothstep(0.55, 0.96, align); }
    emit = vec3f(0.0, 0.0, b) * voxelRelief * scatterBoost * alignBoost;
    emit += vec3f(0.10, 0.35, 1.00) * (frameLine * 0.24 + cornerTick * 0.62);
  }

  return vec4f(emit, alpha);
}

// Trace a ray through all 9 perspective-calibrated optical layers in back-to-front order
// Includes subtle 3D optical slab thickness echoes when oblique!
fn trace_prism_stack(ro: vec3f, rd: vec3f, align: f32, time: f32, isRefl: bool) -> vec3f {
  let dRef = 4.25;
  let iconHalf = 1.18;
  var acc = vec3f(0.0);

  if (abs(rd.z) < 0.004) {
    return acc;
  }

  // Determine traversal order from back to front relative to ray direction
  let forwardRay = rd.z < 0.0;
  let thickness = select(0.042 * (1.0 - smoothstep(0.72, 0.98, align)), 0.0, isRefl);

  for (var stepIdx = 0; stepIdx < 9; stepIdx = stepIdx + 1) {
    let k = select(8 - stepIdx, stepIdx, forwardRay);
    let zk = LAYER_Z[k];

    // Primary optical plane intersection
    let tHit = (zk - ro.z) / rd.z;
    if (tHit <= 0.08 || tHit > 18.0) {
      continue;
    }

    let scaleK = (dRef - zk) / dRef;
    let invHalf = 1.0 / max(iconHalf * scaleK, 0.05);

    let hp = ro + rd * tHit;
    let pLocal = hp.xy * invHalf;

    // 3D extruded glass-voxel slab volume feel when viewing from an oblique angle
    var layerSample = prism_eval_layer(k, pLocal, align, time);
    if (thickness > 0.002 && max(abs(pLocal.x), abs(pLocal.y)) < 1.08) {
      let tBack = (zk - thickness - ro.z) / rd.z;
      if (tBack > 0.08) {
        let pBack = (ro + rd * tBack).xy * invHalf;
        let backSample = prism_eval_layer(k, pBack, align, time);
        // Subtle extruded bevel body behind front voxel face
        layerSample = vec4f(
          max(layerSample.rgb, backSample.rgb * 0.52) + backSample.rgb * 0.14 * (1.0 - align),
          max(layerSample.a, backSample.a * 0.92)
        );
      }
    }

    // Physical light transport: occluder absorbs behind-light, pure-RGB layers emit additively!
    acc = acc * (1.0 - layerSample.a) + layerSample.rgb;
  }

  return acc;
}

// Volumetric RGB projector cone glow shining from 3 optical emitters toward the center sculpture
fn eval_rgb_beams(ro: vec3f, rd: vec3f, align: f32, time: f32) -> vec3f {
  // 3 optical RGB emitters positioned above/around the dark studio
  let emitR = vec3f(-3.4, 2.5, -1.6);
  let emitG = vec3f( 0.0, 3.6, -1.2);
  let emitB = vec3f( 3.4, 2.5,  1.6);
  let targetR = vec3f(0.0, 0.0, -0.75);
  let targetG = vec3f(0.0, 0.0, -0.25);
  let targetB = vec3f(0.0, 0.0,  0.55);

  var beamAcc = vec3f(0.0);
  // 8 coarse volumetric steps along ray near the sculpture volume
  for (var i = 0; i < 8; i = i + 1) {
    let t = 1.6 + f32(i) * 0.68;
    let p = ro + rd * t;

    // Red cone
    let dR = normalize(targetR - emitR);
    let vR = p - emitR;
    let projR = dot(vR, dR);
    if (projR > 0.2 && projR < 6.5) {
      let perpR = length(vR - dR * projR);
      let coneR = 0.24 + projR * 0.22;
      let densR = exp(-pow(perpR / coneR, 2.0) * 1.8) * exp(-projR * 0.22);
      beamAcc += vec3f(0.95, 0.08, 0.06) * densR;
    }

    // Green cone
    let dG = normalize(targetG - emitG);
    let vG = p - emitG;
    let projG = dot(vG, dG);
    if (projG > 0.2 && projG < 6.5) {
      let perpG = length(vG - dG * projG);
      let coneG = 0.24 + projG * 0.22;
      let densG = exp(-pow(perpG / coneG, 2.0) * 1.8) * exp(-projG * 0.22);
      beamAcc += vec3f(0.06, 0.92, 0.14) * densG;
    }

    // Blue cone
    let dB = normalize(targetB - emitB);
    let vB = p - emitB;
    let projB = dot(vB, dB);
    if (projB > 0.2 && projB < 6.5) {
      let perpB = length(vB - dB * projB);
      let coneB = 0.24 + projB * 0.22;
      let densB = exp(-pow(perpB / coneB, 2.0) * 1.8) * exp(-projB * 0.22);
      beamAcc += vec3f(0.08, 0.24, 1.00) * densB;
    }
  }

  let pulse = 0.90 + 0.10 * sin(time * 1.6);
  // Gently quiet the ambient beams as the icon locks into pure alignment so the icon shines cleanly
  return beamAcc * 0.032 * pulse * mix(1.0, 0.35, smoothstep(0.75, 1.0, align));
}

export fn renderPrismZone(
  uv: vec2f,
  aspect: f32,
  time: f32,
  prismYaw: f32,
  prismPitch: f32,
  prismAlign: f32,
  pulse0: vec4f
) -> vec3f {
  // Orbit camera around origin (0, 0, 0) at exact calibration distance D_REF = 4.25
  let dRef = 4.25;
  let cy = cos(prismYaw);
  let sy = sin(prismYaw);
  let cp = cos(prismPitch);
  let sp = sin(prismPitch);

  // At yaw=0, pitch=0: ro = (0, 0, 4.25), looking straight down -Z!
  let ro = vec3f(sy * cp * dRef, sp * dRef, cy * cp * dRef);
  let fwd = normalize(-ro);
  let worldUp = vec3f(0.0, 1.0, 0.0);
  let right = normalize(cross(fwd, worldUp));
  let up = cross(right, fwd);

  let ndc = vec2f(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0);
  // Portrait-adaptive FOV: keeps 0.44 on desktop landscape while fitting all 9 scattered RGB layers on portrait phones
  let tanHalfFov = max(0.44, 0.60 / max(aspect, 0.32));
  let fovScale = tanHalfFov / 0.44;
  let rd = normalize(fwd + right * (ndc.x * aspect * tanHalfFov) + up * (ndc.y * tanHalfFov));

  // 1. Serene obsidian optical studio atmosphere
  let rad = length(ndc * vec2f(aspect, 1.0)) * fovScale;
  var col = mix(vec3f(0.018, 0.022, 0.036), vec3f(0.005, 0.007, 0.014), clamp(rad * 0.65, 0.0, 1.0));

  // Subtle architectural alignment crosshair ring on back optical wall (converges as align -> 1)
  let ringTarget = 0.56 + (1.0 - prismAlign) * 0.16;
  let ringDist = abs(rad - ringTarget);
  let ringGlow = exp(-ringDist * ringDist * 1800.0) * (0.08 + smoothstep(0.85, 1.0, prismAlign) * 0.24);
  col += mix(vec3f(0.28, 0.58, 0.92), vec3f(0.68, 0.96, 0.54), prismAlign) * ringGlow;

  // 2. Dark polished obsidian studio floor at y = -1.68 with real RGB mirror reflection!
  if (rd.y < -0.004) {
    let tFloor = (-1.68 - ro.y) / rd.y;
    if (tFloor > 0.2 && tFloor < 28.0) {
      let fp = ro + rd * tFloor;
      let fDist = length(fp.xz);
      let floorFade = exp(-fDist * 0.18);

      // Subtle concentric optical calibration rings etched into dark stone floor
      let ringEtch = exp(-pow(fract(fDist * 0.62) - 0.5, 2.0) * 900.0) * 0.045;
      let axisEtch = exp(-pow(min(abs(fp.x), abs(fp.z)) * 28.0, 2.0)) * 0.055;
      var floorCol = vec3f(0.010, 0.013, 0.022) + vec3f(0.18, 0.24, 0.34) * (ringEtch + axisEtch) * floorFade;

      // Mirror-reflected RGB light stack across the studio floor!
      let reflRo = fp + vec3f(0.0, 0.01, 0.0);
      let reflRd = normalize(vec3f(rd.x, abs(rd.y), rd.z));
      let reflStack = trace_prism_stack(reflRo, reflRd, prismAlign, time, true);
      let fresnel = 0.22 + 0.52 * pow(1.0 - clamp(-rd.y, 0.0, 1.0), 2.8);
      floorCol += reflStack * fresnel * 0.42 * floorFade;

      col = mix(col, floorCol, clamp(floorFade * 0.95, 0.0, 1.0));
    }
  }

  // 3. Volumetric RGB projector cones
  col += eval_rgb_beams(ro, rd, prismAlign, time);

  // 4. Primary 9-layer RGB additive optical sculpture!
  let sculpture = trace_prism_stack(ro, rd, prismAlign, time, false);

  // Subtle ambient halo behind the completed Alpaca icon when 100% aligned!
  let lockFactor = smoothstep(0.90, 1.0, prismAlign);
  if (lockFactor > 0.01) {
    let iconGlow = exp(-rad * rad * 2.8) * lockFactor * 0.14;
    col += vec3f(0.45, 0.85, 0.38) * iconGlow;
  }

  // Composite sculpture cleanly over studio backdrop
  // Note: When aligned, let the sculpture replace dark background cleanly inside the square frame
  // while keeping additive luminescence when scattered!
  let tCenter = (0.0 - ro.z) / select(rd.z, -0.001, abs(rd.z) < 0.001);
  var inAlignedSquare = 0.0;
  if (tCenter > 0.0) {
    let cp0 = (ro + rd * tCenter).xy / 1.18;
    if (abs(cp0.x) <= 1.0 && abs(cp0.y) <= 1.0) {
      inAlignedSquare = lockFactor;
    }
  }
  col = col * (1.0 - inAlignedSquare * 0.96) + sculpture;

  // 5. Resonant RGB alignment lock pulse wave
  if (pulse0.w > 0.001) {
    let dVec = (uv - pulse0.xy) * vec2f(aspect, 1.0) * fovScale;
    let d = length(dVec);
    let rR = exp(-pow((d - pulse0.z * 1.04) * 58.0, 2.0));
    let rG = exp(-pow((d - pulse0.z * 1.00) * 58.0, 2.0));
    let rB = exp(-pow((d - pulse0.z * 0.96) * 58.0, 2.0));
    col += vec3f(rR, rG, rB) * pulse0.w * 0.58;
  }

  return max(col, vec3f(0.0));
}
