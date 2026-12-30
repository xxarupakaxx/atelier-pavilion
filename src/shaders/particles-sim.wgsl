// 32,768-particle WebGPU Compute Shader for YOSHIKI ATELIER PAVILION v2
// Single unified storage buffer updating 100% of 32,768 particles every frame across all 6 spaces:
// - PRISM ARUPAKA:   delicate floating R/G/B optical dust drifting through projector cones
// - MAIN HALL:       quiet sunlit dust motes floating through the oculus beams
// - DIVE TO BLUE:    glowing plankton, rising bubble columns & 2 sinuous silver fish schools!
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
  zoneWeights0: vec4f,    // x = hall, y = ocean, z = surge, w = afterglow
  zoneWeights1: vec4f,    // x = lightroom, y = shatter, z = overdrive, w = wPrism
  prismParams: vec4f,     // x = wPrism, y = prismYaw, z = prismPitch, w = prismAlign
  chronicleParams: vec4f, // x = wChronicle, y = mode (0/1/2), z = boost (0..1), w = archFlash
  pointer: vec4f,         // xy = world pointer, zw = pointer velocity
  pulse0: vec4f,          // xy = origin, z = ring radius, w = force
  pulse1: vec4f,
  target0: vec4f,         // xy = world pos, z = hp (0..1), w = hitFlash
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
  // In DIVE TO BLUE, clicks loft a dramatic column of rising buoyant bubbles!
  let buoy = vec2f(0.0, (band * 2.8 + corePush * 4.5) * pulse.w * oceanMode);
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
  let aspect = max(0.32, u.time_dt_speed_aspect.w);

  let wHall = u.zoneWeights0.x;
  let wOcean = u.zoneWeights0.y;
  let wSurge = u.zoneWeights0.z;
  let wAfterglow = u.zoneWeights0.w;

  let wLightRoom = u.zoneWeights1.x;
  let shatter = u.zoneWeights1.y;
  let overdrive = u.zoneWeights1.z;
  let wPrism = u.prismParams.x;
  let prismAlign = u.prismParams.w;
  let wChronicle = u.chronicleParams.x;
  let chronicleMode = u.chronicleParams.y;
  let chronicleBoost = u.chronicleParams.z;
  let chronicleFlash = u.chronicleParams.w;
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

  // 0. PRISM ARUPAKA: Delicate optical R/G/B studio dust floating around the light sculpture
  if (wPrism > 0.01) {
    let rad = length(pos) + 0.001;
    let outDir = pos / rad;
    let swirl = vec2f(-outDir.y, outDir.x);
    let orbitVel = swirl * (0.12 + hueKind * 0.10) + vec2f(cos(angleSeed) * 0.06, sin(angleSeed * 0.8) * 0.05);
    // When icon aligns, gently sweep stray motes outward to frame the glowing icon cleanly!
    let clearCenter = outDir * smoothstep(0.75, 0.18, rad) * prismAlign * 0.55;
    vel = mix(vel, orbitVel + clearCenter, dt * 2.2 * wPrism);
    z = mix(z, 0.72 + fract(seed * 9.7) * 1.55, dt * 1.5 * wPrism);
    energy = mix(energy, 0.38 + prismAlign * 0.35 + 0.18 * sin(time * 2.2 + seed * 17.0), dt * 2.4 * wPrism);
  }

  // 1. MAIN HALL: Gentle sunlit architectural dust motes drifting across the oculus beam
  if (wHall > 0.01) {
    let drift = vec2f(cos(angleSeed) * 0.14 + 0.04, sin(angleSeed * 0.72) * 0.10 + 0.05);
    vel = mix(vel, drift, dt * 1.9 * wHall);
    z = mix(z, 0.65 + fract(seed * 7.3) * 1.65, dt * 1.4 * wHall);
    energy = mix(energy, 0.28 + 0.12 * sin(time * 1.5 + seed * 14.0), dt * 2.2 * wHall);
  }

  // 2. ZONE 01 (DIVE TO BLUE): Full 32,768 underwater ecosystem!
  //   hueKind < 0.48: glowing deep-sea plankton drifting gently in ocean currents
  //   hueKind 0.48..0.74: rising bubble columns ascending from reef vents & click bursts
  //   hueKind >= 0.74: 2 sinuous coordinated schools of shimmering silver reef fish!
  if (wOcean > 0.01) {
    var targetVel = vec2f(0.0);
    if (hueKind < 0.48) {
      targetVel = vec2f(
        0.15 + sin(pos.y * 2.4 + time * 0.65 + seed * 5.0) * 0.13,
        cos(pos.x * 1.9 - time * 0.55 + seed * 7.0) * 0.09 + 0.03
      );
    } else if (hueKind < 0.74) {
      // Rising effervescent bubble streams clustered near 3 underwater vent columns
      let ventX = select(select(-1.05, 0.18, seed > 0.33), 1.15, seed > 0.66);
      let pullVent = (ventX - pos.x) * 0.32;
      let wobble = sin(time * 4.2 + seed * 42.0 + pos.y * 3.0) * 0.15;
      targetVel = vec2f(wobble + pullVent, 0.38 + fract(seed * 11.3) * 0.34);
    } else {
      // Two opposing graceful schools of silver fish weaving through the water column!
      let upperSchool = seed > 0.5;
      let dirX = select(-1.0, 1.0, upperSchool);
      let ribbonY = select(
        cos(pos.x * 1.35 - time * 0.52) * 0.30 - 0.24,
        sin(pos.x * 1.55 + time * 0.58) * 0.36 + 0.34,
        upperSchool
      );
      let toRibbon = ribbonY - pos.y;
      targetVel = vec2f(
        dirX * (0.64 + 0.18 * sin(time * 1.1 + seed * 9.0)),
        toRibbon * 2.1 + sin(time * 2.8 + pos.x * 4.5) * 0.14
      );
    }

    let toPtr = ptrPos - pos;
    let dPtr = length(toPtr) + 0.001;
    let ptrPull = exp(-dPtr * 1.85);
    let dirPtr = toPtr / dPtr;
    let swirlPtr = vec2f(-dirPtr.y, dirPtr.x);
    let ptrForce = (dirPtr * 0.36 + swirlPtr * 0.58) * ptrPull + ptrVel * 0.70 * ptrPull;

    vel = mix(vel, targetVel + ptrForce, dt * 2.7 * wOcean);
    z -= (0.04 + hueKind * 0.06) * dt * wOcean;
    energy = mix(energy, 0.44 + ptrPull * 0.90 + 0.26 * sin(time * 2.2 + seed * 19.0), dt * 2.8 * wOcean);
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

  // 7. ZONE 05 (CHRONICLE):
  //   Mode 0 (360° Theater): delicate cyan/amber command-room holographic motes
  //   Mode 1 (Rail Coaster): high-velocity radial warp streaks bursting outward from ahead!
  //   Mode 2 (Cylinder Dive): spiraling upward rush streaks as camera plunges down the shaft!
  if (wChronicle > 0.01) {
    if (chronicleMode < 0.5) {
      let drift = vec2f(cos(angleSeed) * 0.08, -0.14 - hueKind * 0.12);
      vel = mix(vel, drift, dt * 2.2 * wChronicle);
      z = mix(z, 0.72 + fract(seed * 9.1) * 1.55, dt * 1.4 * wChronicle);
      energy = mix(energy, 0.36 + 0.18 * sin(time * 2.4 + seed * 15.0), dt * 2.4 * wChronicle);
    } else if (chronicleMode < 1.5) {
      let outDir = normalize(pos + vec2f(0.0001, -0.0001));
      let rush = 1.65 + chronicleBoost * 3.10 + chronicleFlash * 2.40;
      z -= rush * dt * wChronicle;
      vel = mix(vel, outDir * (0.85 + chronicleBoost * 2.15 + chronicleFlash * 1.8), dt * 4.5 * wChronicle);
      energy = mix(energy, 0.62 + chronicleBoost * 1.15 + chronicleFlash * 0.9, dt * 4.0 * wChronicle);
    } else {
      let rad = length(pos) + 0.001;
      let outDir = pos / rad;
      let swirl = vec2f(-outDir.y, outDir.x);
      let diveSpeed = 0.55 + chronicleBoost * 3.40;
      z -= diveSpeed * 0.85 * dt * wChronicle;
      vel = mix(vel, vec2f(swirl.x * 0.45, 0.42 + diveSpeed * 0.85) + outDir * (chronicleBoost * 0.75), dt * 3.2 * wChronicle);
      energy = mix(energy, 0.46 + chronicleBoost * 1.15, dt * 3.4 * wChronicle);
    }
  }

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

  let boundX = aspect * 1.65 + 0.35;
  let boundY = 1.65;
  if (z < 0.12 || z > 2.85 || abs(pos.x) > boundX || abs(pos.y) > boundY) {
    let rnd = hash21(f32(idx) * 0.0137 + fract(time * 0.173) * 97.3);
    if (wOcean > 0.45) {
      if (hueKind >= 0.48 && hueKind < 0.74) {
        let ventX = select(select(-1.05, 0.18, seed > 0.33), 1.15, seed > 0.66);
        pos = vec2f(ventX + (rnd.x - 0.5) * 0.55, -1.28 - rnd.y * 0.25);
        vel = vec2f(0.0, 0.38 + rnd.y * 0.28);
      } else if (hueKind >= 0.74) {
        let upperSchool = seed > 0.5;
        pos = vec2f(select(aspect * 1.45, -aspect * 1.45, upperSchool), (rnd.y - 0.5) * 1.4);
        vel = vec2f(select(-0.62, 0.62, upperSchool), 0.0);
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
