// ZONE 02: 32K SURGE — Standalone Obsidian GPU Compute Particle Arena & Geometric Light Cores

struct SurgeParams {
  time_aspect_overdrive_alpha: vec4f, // x = time, y = aspect, z = overdrive, w = blendAlpha
  pointer: vec4f,                     // xy = uv, zw = velocity
  pulse0: vec4f,
  pulse1: vec4f,
  target0: vec4f,
  target1: vec4f,
  target2: vec4f,
  target3: vec4f,
  target4: vec4f,
  target5: vec4f,
}

@group(0) @binding(0) var<uniform> u: SurgeParams;

fn sg_rot2(a: f32) -> mat2x2f {
  let c = cos(a);
  let s = sin(a);
  return mat2x2f(c, -s, s, c);
}

fn eval_crystal_core(p: vec2f, node: vec4f, aspect: f32, time: f32, overdrive: f32) -> vec3f {
  if (node.z <= 0.001) {
    return vec3f(0.0);
  }
  let tPos = vec2f((node.x - 0.5) * aspect, node.y - 0.5);
  let dVec = p - tPos;
  let dist2 = dot(dVec, dVec);
  // Early bounding skip when far from crystal core aura
  if (dist2 > 0.09) {
    return vec3f(0.0);
  }
  let dist = sqrt(dist2) + 0.0001;
  let hp = node.z;
  let hitFlash = node.w;

  let rp = sg_rot2(time * 1.15 + node.x * 7.0) * dVec;
  let rp2 = sg_rot2(-time * 0.85 + node.y * 5.0) * dVec;
  let octD = (abs(rp.x) + abs(rp.y)) * 0.7071;
  let octD2 = (abs(rp2.x) + abs(rp2.y)) * 0.7071;
  let baseR = 0.038 + (1.0 - hp) * 0.009 + sin(time * 4.5 + node.x * 11.0) * 0.0025;

  let f1 = (octD - baseR) * 220.0;
  let f2 = (octD2 - baseR * 1.34) * 250.0;
  let facetEdge1 = exp(-f1 * f1);
  let facetEdge2 = exp(-f2 * f2) * 0.65;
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

@fragment
fn fs_main(@location(0) uv: vec2f) -> @location(0) vec4f {
  let time = u.time_aspect_overdrive_alpha.x;
  let aspect = max(0.32, u.time_aspect_overdrive_alpha.y);
  let overdrive = u.time_aspect_overdrive_alpha.z;
  let blendAlpha = u.time_aspect_overdrive_alpha.w;

  let rawP = vec2f((uv.x - 0.5) * aspect, uv.y - 0.5);
  let ptrP = vec2f((u.pointer.x - 0.5) * aspect, u.pointer.y - 0.5);
  let r = length(rawP);
  let ang = atan2(rawP.y, rawP.x);

  var col = mix(vec3f(0.009, 0.014, 0.028), vec3f(0.002, 0.004, 0.009), clamp(r * 1.18, 0.0, 1.0));

  let rf = fract(r * 4.2 - time * (0.06 + overdrive * 0.14)) - 0.5;
  let af = fract((ang / 6.2831853 + 0.5) * 12.0) - 0.5;
  let polarRings = exp(-rf * rf * 1900.0);
  let polarRays = exp(-af * af * 2300.0);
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
  let sr = (dShip - (0.023 + overdrive * 0.007)) * 170.0;
  let shipRing = exp(-sr * sr);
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

  return vec4f(max(col, vec3f(0.0)), blendAlpha);
}
