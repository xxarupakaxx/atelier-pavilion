// 32,768-particle WebGPU Compute Shader for YOSHIKI ATELIER PAVILION
// Single unified storage buffer updating 100% of 32,768 particles every frame across all 5 spaces:
// - MAIN HALL:       quiet sunlit dust motes floating through the oculus beams
// - DIVE TO BLUE:    glowing bioluminescent plankton, rising micro-bubbles & shoaling currents
// - GLASS SHATTER:   high-velocity radial stardust streaming out from behind breaking glass
// - 32K SURGE:       full-power 32,768-particle gravity vortex, crystal core eddies & shockwaves
// - AFTERGLOW:       rising twilight golden embers responding to optical shockwaves
// - LIGHT ROOM:      quiet internal circulation (visually suppressed during render)

struct Particle {
  pos_vel: vec4f, // xy = world pos (aspect-scaled), zw = velocity xy
  state: vec4f,   // x = depth z (0.12..2.6), y = energy (0..2.5), z = hueKind (0..1), w = seed
}

struct SimParams {
  time_dt_speed_aspect: vec4f,
  zoneWeights0: vec4f, // x = hall, y = ocean, z = surge, w = afterglow
  zoneWeights1: vec4f, // x = lightroom, y = shatter, z = overdrive, w = unused
  pointer: vec4f,      // xy = world pointer, zw = pointer velocity
  pulse0: vec4f,       // xy = origin, z = ring radius, w = force
  pulse1: vec4f,
  target0: vec4f,      // xy = world pos, z = hp (0..1), w = hitFlash
  target1: vec4f,
  target2: vec4f,
  target3: vec4f,
  target4: vec4f,
  target5: vec4f,
}

@group(0) @binding(0) var<storage, read_write> particles: array<Particle>;
@group(0) @binding(1) var<uniform> u: SimParams;

fn hash11(p_in: f32) -> f32 {
  var p = fract(p_in * 0.1031);
  p = p * (p + 33.33);
  p = p * (p + p);
  return fract(p);
}

fn hash21(p: f32) -> vec2f {
  return vec2f(hash11(p * 1.13 + 0.17), hash11(p * 2.71 + 4.31));
}

fn applyPulse(
  pos: vec2f,
  vel_in: vec2f,
  energy_in: f32,
  pulse: vec4f,
  dt: f32,
  oceanMode: f32
) -> vec3f {
  if (pulse.w <= 0.001) {
    return vec3f(vel_in, energy_in);
  }
  let delta = pos - pulse.xy;
  let dist = length(delta) + 0.0005;
  let ringDiff = abs(dist - pulse.z);
  let band = exp(-ringDiff * ringDiff * 36.0);
  let corePush = exp(-dist * dist * 4.5) * 0.55;
  let dir = delta / dist;
  let tangent = vec2f(-dir.y, dir.x);
  let force = (band * 6.8 + corePush * 3.2) * pulse.w;
  // In DIVE TO BLUE, clicks also loft buoyant bubbles upward!
  let buoy = vec2f(0.0, (band * 2.4 + corePush * 3.6) * pulse.w * oceanMode);
  let newVel = vel_in + (dir * force + tangent * band * pulse.w * 2.0 + buoy) * dt;
  let newEnergy = min(2.5, energy_in + (band * 1.85 + corePush * 0.85) * pulse.w);
  return vec3f(newVel, newEnergy);
}

fn applyCrystalCore(
  pos: vec2f,
  vel_in: vec2f,
  energy_in: f32,
  node: vec4f,
  dt: f32
) -> vec3f {
  if (node.z <= 0.001) {
    return vec3f(vel_in, energy_in);
  }
  let delta = node.xy - pos;
  let dist = length(delta) + 0.001;
  if (dist > 0.78) {
    return vec3f(vel_in, energy_in);
  }
  let dir = delta / dist;
  let tangent = vec2f(-dir.y, dir.x);
  let falloff = exp(-dist * 3.4);
  let swirl = tangent * (2.6 + node.w * 2.2) * falloff;
  let radial = dir * (dist - 0.15) * 3.5 * falloff;
  let newVel = vel_in + (swirl + radial) * dt;
  let newEnergy = min(2.5, energy_in + falloff * (1.15 + node.w * 0.9) * dt * 6.0);
  return vec3f(newVel, newEnergy);
}

@compute @workgroup_size(128)
fn cs_main(@builtin(global_invocation_id) gid: vec3u) {
  let idx = gid.x;
  let count = arrayLength(&particles);
  if (idx >= count) {
    return;
  }

  let time = u.time_dt_speed_aspect.x;
  let dt = clamp(u.time_dt_speed_aspect.y, 0.001, 0.045);
  let forwardSpeed = u.time_dt_speed_aspect.z;
  let aspect = max(0.5, u.time_dt_speed_aspect.w);

  let wHall = u.zoneWeights0.x;
  let wOcean = u.zoneWeights0.y;
  let wSurge = u.zoneWeights0.z;
  let wAfterglow = u.zoneWeights0.w;

  let wLightRoom = u.zoneWeights1.x;
  let shatter = u.zoneWeights1.y;
  let overdrive = u.zoneWeights1.z;
  let isShatter = smoothstep(0.01, 0.15, shatter) * (1.0 - smoothstep(0.88, 0.99, shatter));

  let ptrPos = u.pointer.xy;
  let ptrVel = u.pointer.zw;

  var p = particles[idx];
  var pos = p.pos_vel.xy;
  var vel = p.pos_vel.zw;
  var z = p.state.x;
  var energy = p.state.y;
  let hueKind = p.state.z;
  let seed = p.state.w;

  let angleSeed = seed * 6.2831853 + time * (0.28 + hueKind * 0.35);

  // 1. MAIN HALL: Gentle sunlit architectural dust motes drifting across the oculus beam
  if (wHall > 0.01) {
    let drift = vec2f(cos(angleSeed) * 0.14 + 0.04, sin(angleSeed * 0.72) * 0.10 + 0.05);
    vel = mix(vel, drift, dt * 1.9 * wHall);
    z = mix(z, 0.65 + fract(seed * 7.3) * 1.65, dt * 1.4 * wHall);
    energy = mix(energy, 0.28 + 0.12 * sin(time * 1.5 + seed * 14.0), dt * 2.2 * wHall);
  }

  // 2. ZONE 01 (DIVE TO BLUE): 32,768 bioluminescent plankton, rising bubbles & shoaling currents!
  if (wOcean > 0.01) {
    // 3 distinct aquatic behaviors partitioned cleanly across hueKind:
    //   hueKind < 0.62: glowing deep-sea plankton drifting gently in sinusoidal ocean currents
    //   hueKind 0.62..0.85: buoyant rising micro-bubbles shimmering upward toward Snell's window
    //   hueKind >= 0.85: coordinated shimmering light-fish / krill ribbon shoaling across mid-water
    var targetVel = vec2f(0.0);
    if (hueKind < 0.62) {
      let current = vec2f(
        0.16 + sin(pos.y * 2.4 + time * 0.65 + seed * 5.0) * 0.14,
        cos(pos.x * 1.9 - time * 0.55 + seed * 7.0) * 0.10 + 0.03
      );
      targetVel = current;
    } else if (hueKind < 0.85) {
      // Rising effervescent bubbles
      let wobble = sin(time * 3.8 + seed * 42.0) * 0.16;
      targetVel = vec2f(wobble, 0.34 + fract(seed * 11.3) * 0.32);
    } else {
      // Graceful shoaling school weaving across the underwater tunnel
      let ribbonY = sin(pos.x * 1.45 + time * 0.48) * 0.42 + 0.12;
      let toRibbon = ribbonY - pos.y;
      targetVel = vec2f(0.58 + 0.18 * sin(time * 0.9 + seed * 6.0), toRibbon * 1.6 + sin(time * 2.2 + pos.x * 4.0) * 0.12);
    }

    // Gentle attraction & luminous curl following the visitor's pointer
    let toPtr = ptrPos - pos;
    let dPtr = length(toPtr) + 0.001;
    let ptrPull = exp(-dPtr * 1.85);
    let dirPtr = toPtr / dPtr;
    let swirlPtr = vec2f(-dirPtr.y, dirPtr.x);
    let ptrForce = (dirPtr * 0.38 + swirlPtr * 0.62) * ptrPull + ptrVel * 0.75 * ptrPull;

    vel = mix(vel, targetVel + ptrForce, dt * 2.6 * wOcean);
    // Gentle ocean depth circulation
    z -= (0.04 + hueKind * 0.06) * dt * wOcean;
    energy = mix(energy, 0.42 + ptrPull * 0.95 + 0.25 * sin(time * 2.2 + seed * 19.0), dt * 2.8 * wOcean);
  }

  // 3. VORONOI GLASS SHATTER: radial stardust explosion streaming out of obsidian chasm
  if (isShatter > 0.01) {
    let zSpeed = (1.2 + forwardSpeed * 2.4) * isShatter;
    z -= zSpeed * dt;
    let outDir = normalize(pos + vec2f(0.0001, -0.0001));
    let swirlDir = vec2f(-outDir.y, outDir.x);
    vel += (outDir * sin(shatter * 3.14159) * 2.8 + swirlDir * 1.25) * dt * isShatter;
    vel *= pow(0.36, dt * isShatter);
    energy = mix(energy, 0.74 + forwardSpeed * 0.45, dt * 4.2 * isShatter);
  }

  // 4. ZONE 02 (32K SURGE): Full-power 32,768-particle gravity vortex & crystal core eddies
  if (wSurge > 0.01) {
    let targetZ = 0.64 + fract(seed * 7.13) * 0.86;
    z = mix(z, targetZ, dt * 2.8 * wSurge);

    let toShip = ptrPos - pos;
    let distShip = length(toShip) + 0.001;
    let dirShip = toShip / distShip;
    let tanShip = vec2f(-dirShip.y, dirShip.x);

    let nearWell = exp(-distShip * 1.15);
    let midWell = exp(-distShip * 0.36);
    let orbitSpin = 5.6 + overdrive * 4.8;
    let pullStrength = (2.85 + overdrive * 2.3) * midWell;
    let coreRepel = exp(-distShip * distShip * 42.0) * 5.6;

    let flow = vec2f(
      sin(pos.y * 2.5 + time * 1.1 + seed * 3.0),
      cos(pos.x * 2.3 - time * 0.95 + hueKind * 4.0)
    ) * (0.55 + overdrive * 0.55);

    vel += (dirShip * (pullStrength - coreRepel) + tanShip * orbitSpin * nearWell + ptrVel * 1.9 * nearWell + flow) * dt * wSurge;

    var r0 = applyCrystalCore(pos, vel, energy, u.target0, dt * wSurge);
    vel = r0.xy; energy = r0.z;
    var r1 = applyCrystalCore(pos, vel, energy, u.target1, dt * wSurge);
    vel = r1.xy; energy = r1.z;
    var r2 = applyCrystalCore(pos, vel, energy, u.target2, dt * wSurge);
    vel = r2.xy; energy = r2.z;
    var r3 = applyCrystalCore(pos, vel, energy, u.target3, dt * wSurge);
    vel = r3.xy; energy = r3.z;
    var r4 = applyCrystalCore(pos, vel, energy, u.target4, dt * wSurge);
    vel = r4.xy; energy = r4.z;
    var r5 = applyCrystalCore(pos, vel, energy, u.target5, dt * wSurge);
    vel = r5.xy; energy = r5.z;

    vel *= pow(0.24, dt * wSurge);
    energy = mix(energy, 0.40 + nearWell * 1.05 + overdrive * 0.68, dt * 3.2 * wSurge);
  }

  // 5. ZONE 03 (AFTERGLOW): Poetic rising twilight embers
  if (wAfterglow > 0.01) {
    let rise = vec2f(sin(angleSeed) * 0.16, 0.16 + hueKind * 0.14);
    let toPtr = pos - ptrPos;
    let dPtr = length(toPtr) + 0.001;
    let wake = exp(-dPtr * 3.4) * (toPtr / dPtr) * 0.48;
    vel = mix(vel, rise + wake, dt * 2.2 * wAfterglow);
    z = mix(z, 0.75 + fract(seed * 5.7) * 1.2, dt * 1.6 * wAfterglow);
    energy = mix(energy, 0.36 + 0.24 * sin(time * 1.8 + seed * 12.0), dt * 2.4 * wAfterglow);
  }

  // 6. ZONE 04 (LIGHT ROOM): Gentle circulation so GPU simulation stays 100% live
  if (wLightRoom > 0.01) {
    let orbit = vec2f(-pos.y, pos.x) * 0.22;
    vel = mix(vel, orbit, dt * 1.8 * wLightRoom);
  }

  // High-pressure Shockwave / Underwater Bubble Pulses
  let p0Res = applyPulse(pos, vel, energy, u.pulse0, dt, wOcean);
  vel = p0Res.xy;
  energy = p0Res.z;
  let p1Res = applyPulse(pos, vel, energy, u.pulse1, dt, wOcean);
  vel = p1Res.xy;
  energy = p1Res.z;

  let speedMag = length(vel);
  if (speedMag > 6.5) {
    vel = vel * (6.5 / speedMag);
  }

  pos += vel * dt;

  // Respawn particles leaving view bounds
  let boundX = aspect * 1.65 + 0.35;
  let boundY = 1.65;
  if (z < 0.12 || z > 2.85 || abs(pos.x) > boundX || abs(pos.y) > boundY) {
    let rnd = hash21(f32(idx) * 0.0137 + fract(time * 0.173) * 97.3);
    if (wOcean > 0.45) {
      // Respawn bubbles at ocean floor, shoaling fish at left edge, plankton throughout volume
      if (hueKind >= 0.62 && hueKind < 0.85) {
        pos = vec2f((rnd.x - 0.5) * 2.4 * aspect, -1.25 - rnd.y * 0.25);
        vel = vec2f(0.0, 0.35 + rnd.y * 0.25);
      } else if (hueKind >= 0.85) {
        pos = vec2f(-aspect * 1.45, (rnd.y - 0.5) * 1.6);
        vel = vec2f(0.55, 0.0);
      } else {
        pos = vec2f((rnd.x - 0.5) * 2.6 * aspect, (rnd.y - 0.5) * 2.2);
        vel = vec2f(0.12, 0.04);
      }
      z = 0.55 + fract(rnd.x * 13.7 + rnd.y * 5.3) * 1.85;
    } else if (wSurge > 0.45) {
      let ang = rnd.x * 6.2831853;
      let rr = 0.52 + rnd.y * 1.18;
      pos = vec2f(cos(ang) * rr * aspect * 0.88, sin(ang) * rr * 0.88);
      vel = vec2f(-sin(ang), cos(ang)) * 0.36;
      z = 0.68 + fract(rnd.x * 9.1) * 0.82;
    } else {
      let ang = rnd.x * 6.2831853;
      let rr = 0.18 + pow(rnd.y, 0.72) * 1.42;
      pos = vec2f(cos(ang) * rr * aspect * 0.85, sin(ang) * rr * 0.85);
      vel = vec2f(cos(ang), sin(ang)) * 0.14;
      z = 1.65 + fract(rnd.y * 5.3) * 0.85;
    }
    energy = 0.30;
  }

  particles[idx] = Particle(
    vec4f(pos, vel),
    vec4f(z, clamp(energy, 0.05, 2.5), hueKind, seed)
  );
}
