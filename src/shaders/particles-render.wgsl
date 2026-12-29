// Instanced 32,768-particle HDR Renderer for YOSHIKI ATELIER PAVILION v2
// Reads directly from the Compute StorageBuffer and adapts shape, density & palette per space:
// - PRISM ARUPAKA: delicate R/G/B optical dust motes catching projector beams (receding on alignment)
// - MAIN HALL:     ultra-delicate golden-white skylight dust motes (sparse subset)
// - DIVE TO BLUE:  full 32,768 glowing bioluminescent plankton, crisp hollow bubbles & silver reef fish schools!
// - SHATTER:       radiant stardust streaming behind breaking glass shards
// - 32K SURGE:     full 32,768 jewel-toned cyan/blue/gold plasma vortex streaks
// - AFTERGLOW:     sparse warm twilight embers
// - LIGHT ROOM:    0 (keeps architectural SDF furniture & PBR lighting spotless)

struct Particle {
  pos_vel: vec4f,
  state: vec4f,
}

struct ParticleRenderParams {
  time_aspect_fov_speed: vec4f,
  zoneWeights0: vec4f, // x = hall, y = ocean, z = surge, w = afterglow
  zoneWeights1: vec4f, // x = lightroom, y = shatter, z = overdrive, w = unused
  prismParams: vec4f,  // x = wPrism, y = prismYaw, z = prismPitch, w = prismAlign
  pointer: vec4f,
}

@group(0) @binding(0) var<storage, read> particles: array<Particle>;
@group(0) @binding(1) var<uniform> u: ParticleRenderParams;

struct VsOut {
  @builtin(position) position: vec4f,
  @location(0) localUv: vec2f,
  @location(1) color: vec4f,
  @location(2) shapeMode: f32, // 0 = soft glow, 1 = crisp ocean bubble ring, 2 = sleek silver fish glint
}

@vertex
fn vs_main(
  @builtin(vertex_index) vid: u32,
  @builtin(instance_index) iid: u32
) -> VsOut {
  var out: VsOut;

  let time = u.time_aspect_fov_speed.x;
  let aspect = max(0.32, u.time_aspect_fov_speed.y);
  let fov = u.time_aspect_fov_speed.z;
  let forwardSpeed = u.time_aspect_fov_speed.w;

  let wHall = u.zoneWeights0.x;
  let wOcean = u.zoneWeights0.y;
  let wSurge = u.zoneWeights0.z;
  let wAfterglow = u.zoneWeights0.w;

  let wLightRoom = u.zoneWeights1.x;
  let shatter = u.zoneWeights1.y;
  let overdrive = u.zoneWeights1.z;
  let wPrism = u.prismParams.x;
  let prismAlign = u.prismParams.w;
  let isShatter = smoothstep(0.06, 0.25, shatter) * (1.0 - smoothstep(0.90, 0.99, shatter));

  let actAlpha = (
    wPrism * mix(0.24, 0.10, prismAlign)
    + wHall * 0.08
    + wOcean * 0.36
    + isShatter * 0.24
    + wSurge * 0.40
    + wAfterglow * 0.14
  ) * (1.0 - wLightRoom * 0.99);

  if (actAlpha < 0.004) {
    out.position = vec4f(2.0, 2.0, 0.0, 1.0);
    out.localUv = vec2f(0.0);
    out.color = vec4f(0.0);
    out.shapeMode = 0.0;
    return out;
  }

  let p = particles[iid];
  let worldPos = p.pos_vel.xy;
  let vel = p.pos_vel.zw;
  let z = max(0.14, p.state.x);
  let energy = p.state.y;
  let hueKind = p.state.z;
  let seed = p.state.w;

  // Keep PRISM, MAIN HALL and AFTERGLOW uncluttered by rendering a curated sparse subset
  if (wSurge < 0.25 && wOcean < 0.25 && isShatter < 0.25) {
    let keepThreshold = select(select(0.24, 0.12, wPrism > 0.5), 0.08, wHall > 0.5);
    if (seed > keepThreshold) {
      out.position = vec4f(2.0, 2.0, 0.0, 1.0);
      out.localUv = vec2f(0.0);
      out.color = vec4f(0.0);
      out.shapeMode = 0.0;
      return out;
    }
  }

  let invZ = fov / z;
  let screenPos = vec2f((worldPos.x * invZ) / aspect, worldPos.y * invZ);

  var corner = vec2f(0.0, 0.0);
  switch (vid) {
    case 0u: { corner = vec2f(-1.0, -1.0); }
    case 1u: { corner = vec2f( 1.0, -1.0); }
    case 2u: { corner = vec2f(-1.0,  1.0); }
    case 3u: { corner = vec2f(-1.0,  1.0); }
    case 4u: { corner = vec2f( 1.0, -1.0); }
    default: { corner = vec2f( 1.0,  1.0); }
  }

  let isBubble = wOcean > 0.45 && hueKind >= 0.48 && hueKind < 0.74;
  let isShoal = wOcean > 0.45 && hueKind >= 0.74;

  let radialWarp = worldPos * (forwardSpeed * isShatter * 1.1);
  let streakVec = vel * (0.14 + wSurge * 0.22 + select(0.0, 0.24, isShoal)) + radialWarp * 0.22;
  let streakLen = length(streakVec);
  let dir = select(vec2f(1.0, 0.0), streakVec / max(streakLen, 0.0001), streakLen > 0.001);
  let perp = vec2f(-dir.y, dir.x);

  var baseRadius = (0.00125 + 0.00135 * fract(seed * 13.7)) * clamp(invZ * 0.88, 0.35, 1.85);
  if (isBubble) {
    baseRadius *= 1.62;
  } else if (isShoal) {
    baseRadius *= 1.48;
  } else if (wOcean > 0.45) {
    baseRadius *= 1.05;
  }

  var stretchScale = 1.15 + clamp(streakLen * (6.8 + forwardSpeed * 3.8 + overdrive * 3.5), 0.0, 18.0);
  if (isBubble) {
    stretchScale = 1.10;
  } else if (isShoal) {
    stretchScale = 3.2;
  }

  let stretch = baseRadius * stretchScale;
  let thickness = baseRadius * select(select(0.72 + energy * 0.16, 0.92, isShoal), 1.06, isBubble);

  let offset = dir * (corner.x * stretch) + perp * (corner.y * thickness);
  let ndc = screenPos + vec2f(offset.x / aspect, offset.y);

  // Palette 0: PRISM ARUPAKA — pure primary Red / Green / Blue optical dust motes!
  var prismCol = vec3f(1.0, 0.14, 0.12);
  if (hueKind >= 0.33 && hueKind < 0.66) {
    prismCol = vec3f(0.14, 0.96, 0.24);
  } else if (hueKind >= 0.66) {
    prismCol = vec3f(0.18, 0.42, 1.00);
  }

  // Palette 1: 32K Surge jewel plasma
  let cCyan = vec3f(0.06, 0.80, 1.00);
  let cBlue = vec3f(0.14, 0.36, 0.98);
  let cAmber = vec3f(1.00, 0.62, 0.16);
  let cGold = vec3f(1.00, 0.86, 0.50);
  var surgeCol = mix(cCyan, cBlue, smoothstep(0.12, 0.66, hueKind));
  surgeCol = mix(surgeCol, cAmber, smoothstep(0.74, 0.95, hueKind));
  surgeCol = mix(surgeCol, cGold, clamp((energy - 1.2) * 0.52 + overdrive * 0.38, 0.0, 0.78));

  // Palette 2: DIVE TO BLUE glowing plankton, pearl-cyan bubbles & shimmering silver-aqua fish school
  var oceanCol = mix(vec3f(0.12, 0.84, 0.96), vec3f(0.45, 1.00, 0.90), fract(hueKind * 2.3));
  if (isBubble) {
    oceanCol = vec3f(0.72, 0.98, 1.08);
  } else if (isShoal) {
    oceanCol = mix(vec3f(0.62, 0.95, 1.05), vec3f(0.92, 0.98, 1.05), fract(seed * 7.1));
  }

  // Palette 3: Afterglow warm twilight embers & Hall sunlit motes
  let emberCol = mix(vec3f(1.0, 0.68, 0.30), vec3f(0.98, 0.44, 0.34), hueKind);
  let hallCol = vec3f(0.96, 0.92, 0.82);

  var col = prismCol * wPrism
    + surgeCol * (wSurge + isShatter)
    + oceanCol * wOcean
    + emberCol * wAfterglow
    + hallCol * wHall;
  let wTotal = max(0.001, wPrism + wSurge + isShatter + wOcean + wAfterglow + wHall);
  col = col / wTotal;

  let depthFade = smoothstep(2.65, 1.20, z) * smoothstep(0.14, 0.32, z);
  let twinkle = 0.70 + 0.30 * sin(time * 3.8 + seed * 31.4);
  let intensity = (0.38 + energy * 0.48 + overdrive * 0.24) * depthFade * twinkle * actAlpha;

  out.position = vec4f(ndc, 0.0, 1.0);
  out.localUv = corner;
  out.color = vec4f(col * intensity, intensity);
  out.shapeMode = select(select(0.0, 2.0, isShoal), 1.0, isBubble);
  return out;
}

@fragment
fn fs_main(in: VsOut) -> @location(0) vec4f {
  let r2 = dot(in.localUv, in.localUv);
  if (r2 > 1.0) {
    discard;
  }
  if (in.shapeMode > 1.5) {
    // Sleek shimmering silver reef fish body silhouette + subtle forked tail glint
    let fx = in.localUv.x;
    let fy = in.localUv.y;
    let body = smoothstep(0.55, 0.08, length(vec2f((fx - 0.14) * 1.1, fy * 2.1)));
    let tail = smoothstep(0.45, 0.12, length(vec2f((fx + 0.65) * 1.9, abs(fy) - 0.22)));
    let a = clamp(max(body, tail * 0.72), 0.0, 1.0);
    return vec4f(in.color.rgb * a * 1.12, in.color.a * a);
  }
  if (in.shapeMode > 0.5) {
    // Crisp translucent deep-sea bubble rim + sunlit specular pinpoint
    let r = sqrt(r2);
    let rim = exp(-pow((r - 0.72) * 5.2, 2.0)) * 0.95;
    let spec = exp(-dot(in.localUv - vec2f(-0.28, 0.32), in.localUv - vec2f(-0.28, 0.32)) * 22.0) * 0.85;
    let fill = (1.0 - r2) * 0.14;
    let a = clamp(rim + spec + fill, 0.0, 1.0);
    return vec4f(in.color.rgb * a * 1.15, in.color.a * a);
  }
  let glow = exp(-r2 * 6.2);
  let core = exp(-r2 * 22.0) * 0.55;
  let a = clamp(glow + core, 0.0, 1.0);
  return vec4f(in.color.rgb * a, in.color.a * glow);
}
