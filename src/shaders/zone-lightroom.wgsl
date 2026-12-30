// ZONE 04: LIGHT ROOM (Spatial Relighting Booth — Standalone Optimized)
// Optimizations (100% identical visuals):
// - Standalone fragment shader (separated from monolithic uber-shader)
// - Guarded Day/Night surface evaluation: avoids computing both oak & walnut 4-octave FBM when settled
// - Per-pixel ray-sphere culling for sofa, coffee table, and plant (3-bit furnMask)
// - AABB early-out in soft shadows + 4-tap tetrahedron normal

struct LightRoomParams {
  time_aspect_mood_splitX: vec4f, // x = time, y = aspect, z = roomMood (0 Day..1 Night), w = splitX
  ptrX_ptrY_quality_alpha: vec4f, // x = ptr.x, y = ptr.y, z = quality, w = blendAlpha
}

@group(0) @binding(0) var<uniform> u: LightRoomParams;

fn lr_hash21(p_in: vec2f) -> f32 {
  var p = fract(p_in * vec2f(123.34, 456.21));
  p = p + dot(p, p + 45.32);
  return fract(p.x * p.y);
}

fn lr_value_noise(p: vec2f) -> f32 {
  let i = floor(p);
  let f = fract(p);
  let u2 = f * f * (3.0 - 2.0 * f);
  let a = lr_hash21(i);
  let b = lr_hash21(i + vec2f(1.0, 0.0));
  let c = lr_hash21(i + vec2f(0.0, 1.0));
  let d = lr_hash21(i + vec2f(1.0, 1.0));
  return mix(mix(a, b, u2.x), mix(c, d, u2.x), u2.y);
}

fn lr_fbm(p_in: vec2f) -> f32 {
  var v = 0.0;
  var amp = 0.5;
  var p = p_in;
  for (var i = 0; i < 4; i = i + 1) {
    v = v + amp * lr_value_noise(p);
    p = p * 2.03 + vec2f(17.1, 31.7);
    amp = amp * 0.5;
  }
  return v;
}

fn lr_sd_round_box(p: vec3f, b: vec3f, r: f32) -> f32 {
  let q = abs(p) - max(b - vec3f(r), vec3f(0.001));
  return length(max(q, vec3f(0.0))) + min(max(q.x, max(q.y, q.z)), 0.0) - r;
}

fn lr_sd_tapered_leg(p: vec3f, a: vec3f, b: vec3f, r_bot: f32, r_top: f32) -> f32 {
  let pa = p - a;
  let ba = b - a;
  let h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
  let r = mix(r_bot, r_top, h);
  return length(pa - ba * h) - r;
}

fn lr_sd_cylinder(p: vec3f, r: f32, h: f32) -> f32 {
  let d = abs(vec2f(length(p.xz), p.y)) - vec2f(r, h);
  return min(max(d.x, d.y), 0.0) + length(max(d, vec2f(0.0)));
}

fn lr_sd_ellipsoid(p: vec3f, r: vec3f) -> f32 {
  let k0 = length(p / r);
  let k1 = length(p / (r * r));
  return k0 * (k0 - 1.0) / max(k1, 1e-5);
}

fn lr_smin(a: f32, b: f32, k: f32) -> f32 {
  let h = max(k - abs(a - b), 0.0) / k;
  return min(a, b) - h * h * k * 0.25;
}

fn lr_union_mat(a: vec2f, b: vec2f) -> vec2f {
  if (a.x < b.x) {
    return a;
  }
  return b;
}

fn lr_rot_y(p: vec3f, angle: f32) -> vec3f {
  let c = cos(angle);
  let s = sin(angle);
  return vec3f(c * p.x + s * p.z, p.y, -s * p.x + c * p.z);
}

fn lr_rot_x(p: vec3f, angle: f32) -> vec3f {
  let c = cos(angle);
  let s = sin(angle);
  return vec3f(p.x, c * p.y - s * p.z, s * p.y + c * p.z);
}

fn lr_ray_aabb(ro: vec3f, rd: vec3f, bmin: vec3f, bmax: vec3f) -> vec2f {
  let inv = 1.0 / select(rd, vec3f(1e-6), abs(rd) < vec3f(1e-6));
  let t0 = (bmin - ro) * inv;
  let t1 = (bmax - ro) * inv;
  let tmin = min(t0, t1);
  let tmax = max(t0, t1);
  return vec2f(max(max(tmin.x, tmin.y), tmin.z), min(min(tmax.x, tmax.y), tmax.z));
}

fn lr_ray_hits_sphere(ro: vec3f, rd: vec3f, c: vec3f, r: f32) -> bool {
  let oc = ro - c;
  let b = dot(oc, rd);
  let h = b * b - (dot(oc, oc) - r * r);
  if (h < 0.0) {
    return false;
  }
  return (-b + sqrt(h)) > 0.0;
}

fn lr_sd_sofa(p: vec3f) -> vec2f {
  let hw = 0.91;
  let h = 0.78;
  let hd = 0.42;

  let leg_h = 0.14;
  let lx = hw - 0.11;
  let lz = hd - 0.11;
  let sym_xz = vec3f(abs(p.x), p.y, abs(p.z));
  let leg_d = lr_sd_tapered_leg(
    sym_xz,
    vec3f(lx + 0.025, 0.0, lz + 0.02),
    vec3f(lx, leg_h + 0.015, lz),
    0.017,
    0.026
  );
  var res = vec2f(leg_d, 2.0);

  let deck_h = 0.11;
  let deck_d = lr_sd_round_box(p - vec3f(0.0, leg_h + deck_h * 0.5, 0.0), vec3f(hw - 0.02, deck_h * 0.5, hd - 0.03), 0.025);
  res = lr_union_mat(res, vec2f(deck_d, 1.0));

  let arm_w = 0.145;
  let arm_h = h * 0.62 - leg_h;
  let arm_p = vec3f(abs(p.x) - (hw - arm_w * 0.5), p.y - (leg_h + arm_h * 0.5), p.z + 0.01);
  let arm_d = lr_sd_round_box(arm_p, vec3f(arm_w * 0.5, arm_h * 0.5, hd - 0.03), 0.048);
  res = lr_union_mat(res, vec2f(arm_d, 1.0));

  let inner_w = hw - arm_w + 0.01;
  let back_shell_h = h - leg_h - 0.05;
  let back_shell_d = lr_sd_round_box(
    vec3f(p.x, p.y - (leg_h + back_shell_h * 0.5), p.z + hd - 0.09),
    vec3f(hw - 0.02, back_shell_h * 0.5, 0.075),
    0.04
  );
  res = lr_union_mat(res, vec2f(back_shell_d, 1.0));

  let seat_w = inner_w * 0.5 - 0.008;
  let seat_h = 0.155;
  let seat_y = leg_h + deck_h + seat_h * 0.45;
  let sx = abs(p.x) - (seat_w + 0.008);
  let seat_local = vec3f(sx, p.y - seat_y, p.z - 0.05);
  let sNorm = seat_local.xz / vec2f(seat_w, hd * 0.7);
  let crown = 0.016 * max(0.0, 1.0 - dot(sNorm, sNorm));
  let seat_d = lr_sd_round_box(seat_local - vec3f(0.0, crown, 0.0), vec3f(seat_w, seat_h * 0.5, hd - 0.11), 0.045);
  res = lr_union_mat(res, vec2f(seat_d, 1.0));

  let bc_h = h - (seat_y + seat_h * 0.35);
  let bc_center = vec3f(abs(p.x) - (seat_w + 0.008), p.y - (seat_y + seat_h * 0.42 + bc_h * 0.48), p.z + hd - 0.245);
  let bc_rot = lr_rot_x(bc_center, -0.16);
  let bcNorm = bc_rot.xy / vec2f(seat_w, bc_h * 0.5);
  let bc_crown = 0.015 * max(0.0, 1.0 - dot(bcNorm, bcNorm));
  let bc_d = lr_sd_round_box(bc_rot - vec3f(0.0, 0.0, bc_crown), vec3f(seat_w - 0.006, bc_h * 0.5, 0.092), 0.052);
  res = lr_union_mat(res, vec2f(bc_d, 1.0));

  let pil_p = p - vec3f(-inner_w + 0.20, seat_y + seat_h * 0.5 + 0.145, -hd * 0.24);
  let pil_r = lr_rot_y(lr_rot_x(pil_p, -0.24), 0.42);
  let pilNorm = pil_r.xy / vec2f(0.18, 0.18);
  let pil_puff = 0.022 * max(0.0, 1.0 - dot(pilNorm, pilNorm));
  let pil_d = lr_sd_round_box(pil_r, vec3f(0.165, 0.165, 0.042 + pil_puff), 0.038);
  res = lr_union_mat(res, vec2f(pil_d, 3.0));

  return res;
}

fn lr_sd_coffee_table(p: vec3f) -> vec2f {
  let hw = 0.49;
  let h = 0.39;
  let hd = 0.26;
  let top_t = 0.028;

  let top_d = lr_sd_round_box(p - vec3f(0.0, h - top_t * 0.5, 0.0), vec3f(hw, top_t * 0.5, hd), 0.012);
  var res = vec2f(top_d, 4.0);

  let sym = vec3f(abs(p.x), p.y, abs(p.z));
  let leg_d = lr_sd_tapered_leg(
    sym,
    vec3f(hw - 0.075, 0.0, hd - 0.065),
    vec3f(hw - 0.105, h - top_t, hd - 0.085),
    0.015,
    0.023
  );
  res = lr_union_mat(res, vec2f(leg_d, 2.0));
  return res;
}

fn lr_sd_plant(p: vec3f) -> vec2f {
  let pot_h = 0.34;
  let t_pot = clamp(p.y / pot_h, 0.0, 1.0);
  let pot_r = mix(0.115, 0.165, t_pot);
  let pot_outer = lr_sd_cylinder(p - vec3f(0.0, pot_h * 0.5, 0.0), pot_r, pot_h * 0.5) - 0.012;
  let pot_hollow = lr_sd_cylinder(p - vec3f(0.0, pot_h + 0.02, 0.0), 0.14, 0.06);
  var res = vec2f(max(pot_outer, -pot_hollow), 5.0);

  let soil_d = lr_sd_cylinder(p - vec3f(0.0, pot_h - 0.035, 0.0), 0.145, 0.02);
  res = lr_union_mat(res, vec2f(soil_d, 6.0));

  let tr1 = lr_sd_tapered_leg(p, vec3f(0.0, pot_h - 0.03, 0.0), vec3f(-0.02, 0.78, 0.01), 0.024, 0.016);
  let tr2 = lr_sd_tapered_leg(p, vec3f(-0.02, 0.76, 0.01), vec3f(0.03, 1.18, -0.02), 0.016, 0.008);
  let br1 = lr_sd_tapered_leg(p, vec3f(-0.01, 0.72, 0.01), vec3f(-0.16, 1.00, 0.09), 0.013, 0.006);
  let br2 = lr_sd_tapered_leg(p, vec3f(0.0, 0.84, 0.0), vec3f(0.17, 1.08, 0.08), 0.012, 0.006);
  let br3 = lr_sd_tapered_leg(p, vec3f(-0.01, 0.80, -0.01), vec3f(-0.06, 1.05, -0.16), 0.012, 0.006);
  res = lr_union_mat(res, vec2f(min(min(tr1, tr2), min(br1, min(br2, br3))), 6.0));

  // Skip 8-leaf canopy evaluation when below branches
  if (p.y > 0.72) {
    var leaf_d = 1e5;
    let l1 = lr_rot_x(lr_rot_y(p - vec3f(0.02, 1.32, 0.01), 0.2), -0.35);
    let l2 = lr_rot_x(lr_rot_y(p - vec3f(-0.14, 1.18, 0.10), -0.9), -0.45);
    let l3 = lr_rot_x(lr_rot_y(p - vec3f(0.16, 1.22, 0.08), 0.85), -0.40);
    let l4 = lr_rot_x(lr_rot_y(p - vec3f(-0.08, 1.20, -0.13), 2.4), -0.45);
    let l5 = lr_rot_x(lr_rot_y(p - vec3f(0.12, 1.04, -0.14), 2.1), -0.50);
    let l6 = lr_rot_x(lr_rot_y(p - vec3f(-0.19, 0.99, -0.04), -1.6), -0.52);
    let l7 = lr_rot_x(lr_rot_y(p - vec3f(0.06, 1.06, 0.17), 0.35), -0.48);
    let l8 = lr_rot_x(lr_rot_y(p - vec3f(-0.05, 1.40, -0.02), -0.4), -0.22);

    leaf_d = lr_smin(leaf_d, lr_sd_ellipsoid(l1, vec3f(0.13, 0.048, 0.16)), 0.025);
    leaf_d = lr_smin(leaf_d, lr_sd_ellipsoid(l2, vec3f(0.12, 0.044, 0.17)), 0.025);
    leaf_d = lr_smin(leaf_d, lr_sd_ellipsoid(l3, vec3f(0.13, 0.045, 0.17)), 0.025);
    leaf_d = lr_smin(leaf_d, lr_sd_ellipsoid(l4, vec3f(0.12, 0.045, 0.16)), 0.025);
    leaf_d = lr_smin(leaf_d, lr_sd_ellipsoid(l5, vec3f(0.12, 0.042, 0.16)), 0.025);
    leaf_d = lr_smin(leaf_d, lr_sd_ellipsoid(l6, vec3f(0.11, 0.042, 0.16)), 0.025);
    leaf_d = lr_smin(leaf_d, lr_sd_ellipsoid(l7, vec3f(0.12, 0.044, 0.16)), 0.025);
    leaf_d = lr_smin(leaf_d, lr_sd_ellipsoid(l8, vec3f(0.09, 0.038, 0.13)), 0.025);
    leaf_d = leaf_d + sin(p.x * 36.0 + p.z * 28.0) * sin(p.y * 32.0) * 0.006;

    res = lr_union_mat(res, vec2f(leaf_d, 7.0));
  }
  return res;
}

fn lr_eval_furniture(p: vec3f, furnMask: u32) -> vec2f {
  var res = vec2f(1e5, 0.0);

  if ((furnMask & 1u) != 0u) {
    let p_sofa = lr_rot_y(p - vec3f(-0.18, 0.0, -0.88), -0.06);
    let d_sofa_bound = length(p_sofa - vec3f(0.0, 0.40, 0.0)) - 1.25;
    if (d_sofa_bound < res.x) {
      res = lr_union_mat(res, lr_sd_sofa(p_sofa));
    }
  }

  if ((furnMask & 2u) != 0u) {
    let p_tbl = lr_rot_y(p - vec3f(-0.10, 0.0, 0.08), 0.04);
    let d_tbl_bound = length(p_tbl - vec3f(0.0, 0.22, 0.0)) - 0.72;
    if (d_tbl_bound < res.x) {
      res = lr_union_mat(res, lr_sd_coffee_table(p_tbl));
    }
  }

  if ((furnMask & 4u) != 0u) {
    let p_plt = p - vec3f(1.14, 0.0, -0.86);
    let d_plt_bound = length(p_plt - vec3f(0.0, 0.72, 0.0)) - 0.92;
    if (d_plt_bound < res.x) {
      res = lr_union_mat(res, lr_sd_plant(p_plt));
    }
  }

  return res;
}

fn lr_calc_normal(p: vec3f, furnMask: u32) -> vec3f {
  let e = 0.0022;
  let k1 = vec3f(1.0, -1.0, -1.0);
  let k2 = vec3f(-1.0, -1.0, 1.0);
  let k3 = vec3f(-1.0, 1.0, -1.0);
  let k4 = vec3f(1.0, 1.0, 1.0);
  return normalize(
    k1 * lr_eval_furniture(p + k1 * e, furnMask).x +
    k2 * lr_eval_furniture(p + k2 * e, furnMask).x +
    k3 * lr_eval_furniture(p + k3 * e, furnMask).x +
    k4 * lr_eval_furniture(p + k4 * e, furnMask).x
  );
}

fn lr_soft_shadow(ro: vec3f, rd: vec3f, t_min: f32, t_max: f32, k: f32) -> f32 {
  let hitBox = lr_ray_aabb(ro, rd, vec3f(-1.45, -0.02, -1.60), vec3f(1.75, 1.62, 0.68));
  if (hitBox.y < max(hitBox.x, t_min)) {
    return 1.0;
  }
  var res = 1.0;
  var t = max(t_min, hitBox.x);
  let tEnd = min(t_max, hitBox.y);
  for (var i = 0; i < 16; i = i + 1) {
    let h = lr_eval_furniture(ro + rd * t, 7u).x;
    if (h < 0.0014) {
      return 0.0;
    }
    res = min(res, k * h / t);
    t = t + clamp(h, 0.032, 0.24);
    if (t > tEnd) {
      break;
    }
  }
  return clamp(res, 0.0, 1.0);
}

fn lr_calc_ao(p: vec3f, n: vec3f, furnMask: u32) -> f32 {
  var occ = 0.0;
  var w = 1.0;
  for (var i = 1; i <= 4; i = i + 1) {
    let dist = 0.042 * f32(i);
    let d_furn = lr_eval_furniture(p + n * dist, furnMask).x;
    let d_floor = p.y + n.y * dist;
    occ = occ + (dist - min(d_furn, d_floor)) * w;
    w = w * 0.56;
  }
  return clamp(1.0 - occ * 2.35, 0.20, 1.0);
}

fn lr_floor_contact_ao(p: vec3f) -> f32 {
  let d1 = lr_eval_furniture(p + vec3f(0.0, 0.04, 0.0), 7u).x;
  let d2 = lr_eval_furniture(p + vec3f(0.0, 0.18, 0.0), 7u).x;
  let d3 = lr_eval_furniture(p + vec3f(0.0, 0.38, 0.0), 7u).x;
  return mix(0.15, 1.0, smoothstep(0.0, 0.14, d1))
    * mix(0.46, 1.0, smoothstep(0.0, 0.34, d2))
    * mix(0.76, 1.0, smoothstep(0.0, 0.72, d3));
}

fn lr_wood_plank(xz: vec2f, plank_w: f32, plank_l: f32, base_a: vec3f, base_b: vec3f) -> vec3f {
  let row = floor(xz.x / plank_w);
  let stagger = fract(sin(row * 78.233) * 43758.5453) * plank_l;
  let col = floor((xz.y + stagger) / plank_l);
  let fx = fract(xz.x / plank_w);
  let fy = fract((xz.y + stagger) / plank_l);

  let plank_id = lr_hash21(vec2f(row, col));
  let grain_coord = vec2f(xz.x * 24.0 + plank_id * 13.0, xz.y * 2.6 + plank_id * 7.0);
  let g1 = lr_fbm(grain_coord);
  let ring = sin(grain_coord.x * 1.4 + g1 * 5.0) * 0.5 + 0.5;
  let fine = lr_value_noise(vec2f(xz.x * 92.0, xz.y * 12.0));

  var col_wood = mix(base_a, base_b, plank_id * 0.65 + ring * 0.35);
  col_wood = col_wood * (0.93 + 0.12 * fine);

  let seam_x = smoothstep(0.0, 0.022, fx) * smoothstep(0.0, 0.022, 1.0 - fx);
  let seam_y = smoothstep(0.0, 0.008, fy) * smoothstep(0.0, 0.008, 1.0 - fy);
  return col_wood * mix(0.64, 1.0, seam_x * seam_y);
}

fn lr_plaster_wall(xy: vec2f, base_col: vec3f) -> vec3f {
  let n = lr_fbm(xy * 3.6);
  let micro = lr_value_noise(xy * 36.0);
  return base_col * (0.96 + 0.05 * n + 0.02 * micro);
}

fn lr_eval_room_surface(ro: vec3f, rd: vec3f, nightMix: f32) -> vec4f {
  let half_w = 2.40;
  let half_d = 2.20;
  let rh = 2.75;

  var t_hit = 1e6;
  var surface_id = 0;

  if (rd.y < -1e-5) {
    let t = (0.0 - ro.y) / rd.y;
    if (t > 0.0 && t < t_hit) { t_hit = t; surface_id = 0; }
  }
  if (rd.y > 1e-5) {
    let t = (rh - ro.y) / rd.y;
    if (t > 0.0 && t < t_hit) { t_hit = t; surface_id = 4; }
  }
  if (rd.z < -1e-5) {
    let t = (-half_d - ro.z) / rd.z;
    if (t > 0.0 && t < t_hit) { t_hit = t; surface_id = 1; }
  }
  if (rd.x < -1e-5) {
    let t = (-half_w - ro.x) / rd.x;
    if (t > 0.0 && t < t_hit) { t_hit = t; surface_id = 2; }
  }
  if (rd.x > 1e-5) {
    let t = (half_w - ro.x) / rd.x;
    if (t > 0.0 && t < t_hit) { t_hit = t; surface_id = 3; }
  }

  let p = ro + rd * t_hit;

  let dx_wall = min(abs(p.x + half_w), abs(half_w - p.x));
  let dz_wall = abs(p.z + half_d);
  let dy_floor = max(p.y, 0.0);
  let dy_ceil = max(rh - p.y, 0.0);
  let corner_ao = mix(0.66, 1.0, smoothstep(0.0, 0.42, dy_floor + min(dx_wall, dz_wall) * 1.1))
    * mix(0.75, 1.0, smoothstep(0.0, 0.55, dx_wall + dz_wall))
    * mix(0.82, 1.0, smoothstep(0.0, 0.45, dy_ceil + min(dx_wall, dz_wall)));

  let evalDay = nightMix < 0.998;
  let evalNight = nightMix > 0.002;

  let sun_col = vec3f(1.06, 0.99, 0.89);
  let sky_fill = vec3f(0.76, 0.85, 0.96);
  var day_col = vec3f(0.0);

  let lamp_pos = vec3f(half_w - 0.52, 1.48, -half_d + 0.55);
  let warm_lamp = vec3f(1.52, 0.72, 0.26);
  let cove_col = vec3f(1.18, 0.56, 0.22);
  let night_amb = vec3f(0.085, 0.075, 0.105);
  let to_lamp = lamp_pos - p;
  let d_lamp = length(to_lamp);
  let lamp_att = 1.0 / (0.42 + d_lamp * d_lamp * 0.62);
  let cove_falloff = exp(-max(rh - p.y, 0.0) * 1.12) * exp(-max(p.z + half_d, 0.0) * 0.42);
  var night_col = vec3f(0.0);

  if (surface_id == 0) {
    if (evalDay) {
      let oak = lr_wood_plank(p.xz, 0.16, 1.25, vec3f(0.45, 0.32, 0.20), vec3f(0.35, 0.23, 0.13));
      let beam_x = smoothstep(-half_w, -half_w + 0.14, p.x) * (1.0 - smoothstep(0.65, 1.35, p.x));
      let beam_z = smoothstep(-half_d + 0.35, -half_d + 0.70, p.z) * (1.0 - smoothstep(1.35, 1.85, p.z));
      let mullion = 1.0 - 0.30 * exp(-pow((p.z - 0.15) * 6.0, 2.0));
      let sun_patch = beam_x * beam_z * mullion;
      let win_prox = exp(-max(p.x + half_w, 0.0) * 0.42);
      let day_light = sky_fill * (0.46 + 0.26 * win_prox) + sun_col * (0.34 + 0.52 * sun_patch);
      let refl_win = pow(max(0.0, 1.0 - abs(p.x + half_w * 0.35) * 0.45), 2.0) * smoothstep(0.0, 0.5, -rd.y);
      day_col = oak * day_light * corner_ao + sky_fill * 0.04 * refl_win;
    }
    if (evalNight) {
      let walnut = lr_wood_plank(p.xz, 0.15, 1.20, vec3f(0.24, 0.15, 0.095), vec3f(0.16, 0.095, 0.06));
      let ndotl_l = max(0.0, to_lamp.y / max(d_lamp, 0.001));
      let floor_glow = warm_lamp * lamp_att * (0.55 + 0.78 * ndotl_l) + cove_col * 0.24 * exp(-max(p.z + half_d, 0.0) * 0.35);
      let refl = reflect(rd, vec3f(0.0, 1.0, 0.0));
      let spec = pow(max(dot(refl, normalize(to_lamp)), 0.0), 18.0) * 0.20 * lamp_att;
      night_col = walnut * (night_amb + floor_glow) * corner_ao + warm_lamp * spec;
    }
  } else if (surface_id == 1) {
    let plasterFactor = 0.96 + 0.05 * lr_fbm(p.xy * 3.6) + 0.02 * lr_value_noise(p.xy * 36.0);
    var wall_day = vec3f(0.80, 0.78, 0.74) * plasterFactor;
    var wall_night = vec3f(0.54, 0.50, 0.46) * plasterFactor;
    if (p.y < 0.085) {
      wall_day = vec3f(0.86, 0.85, 0.82);
      wall_night = vec3f(0.22, 0.17, 0.14);
    }

    let art_c = vec2f(-0.18, 1.56);
    let art_q = abs(p.xy - art_c);
    if (art_q.x < 0.46 && art_q.y < 0.32) {
      var art_col = vec3f(0.88, 0.86, 0.82);
      if (art_q.x > 0.435 || art_q.y > 0.295) {
        art_col = vec3f(0.20, 0.15, 0.11);
      } else if (art_q.x > 0.37 || art_q.y > 0.235) {
        art_col = vec3f(0.91, 0.90, 0.87);
      } else {
        let ap = (p.xy - art_c) / vec2f(0.37, 0.235);
        let circle = smoothstep(0.46, 0.42, length(ap - vec2f(-0.18, 0.08)));
        let hill = smoothstep(-0.12, -0.18, ap.y - sin(ap.x * 2.5) * 0.16);
        art_col = mix(vec3f(0.84, 0.81, 0.76), vec3f(0.66, 0.54, 0.42), circle * 0.65);
        art_col = mix(art_col, vec3f(0.32, 0.38, 0.34), hill * 0.58);
      }
      wall_day = art_col;
      wall_night = art_col * 0.78;
    }

    if (evalDay) {
      let grad_left = mix(0.74, 1.06, smoothstep(half_w, -half_w, p.x));
      let sun_splash = smoothstep(-0.3, -half_w + 0.2, p.x) * smoothstep(0.2, 1.4, p.y) * 0.14;
      day_col = wall_day * ((sky_fill * 0.44 + sun_col * 0.50) * grad_left + sun_col * sun_splash) * corner_ao;
    }
    if (evalNight) {
      let cove_strip = exp(-pow((rh - 0.08 - p.y) * 5.2, 2.0)) * 1.35;
      let cove_wash = exp(-max(rh - p.y, 0.0) * 1.08) * 0.68;
      let lamp_glow_2d = exp(-length(p.xy - vec2f(half_w - 0.50, 1.44)) * 1.32) * 0.95;
      night_col = wall_night * (night_amb + cove_col * (cove_wash + cove_strip) + warm_lamp * (lamp_att * 0.68 + lamp_glow_2d)) * corner_ao;
    }

    let shade_q = p.xy - vec2f(half_w - 0.48, 1.44);
    if (abs(shade_q.x) < 0.16 && abs(shade_q.y) < 0.145) {
      let shade_glow = 1.0 - abs(shade_q.x) / 0.16 * 0.25;
      night_col = vec3f(1.62, 0.88, 0.38) * shade_glow;
      day_col = mix(day_col, vec3f(0.84, 0.81, 0.75), 0.92);
    } else if (abs(p.x - (half_w - 0.48)) < 0.012 && p.y < 1.30 && p.y > 0.02) {
      night_col = vec3f(0.08, 0.07, 0.07);
      day_col = vec3f(0.18, 0.17, 0.16);
    }
  } else if (surface_id == 2) {
    let in_win = p.y > 0.18 && p.y < 2.28 && p.z > -half_d + 0.45 && p.z < half_d - 0.55;
    if (in_win) {
      let frame_edge = p.y < 0.24 || p.y > 2.22 || p.z < -half_d + 0.52 || p.z > half_d - 0.62 || abs(p.z - 0.05) < 0.032;
      if (frame_edge) {
        day_col = vec3f(0.14, 0.15, 0.16);
        night_col = vec3f(0.06, 0.06, 0.07);
      } else {
        let sky_t = smoothstep(0.2, 2.1, p.y);
        if (evalDay) {
          let ext_sky = mix(vec3f(0.92, 0.96, 1.02), vec3f(0.72, 0.84, 0.98), sky_t);
          let foliage = smoothstep(0.95, 0.35, p.y + lr_fbm(p.zy * 2.4) * 0.35);
          day_col = mix(ext_sky, vec3f(0.44, 0.56, 0.40), foliage * 0.45) * 1.25;
        }
        if (evalNight) {
          let n_sky = mix(vec3f(0.05, 0.08, 0.16), vec3f(0.02, 0.04, 0.09), sky_t);
          let bokeh = smoothstep(0.955, 1.0, lr_value_noise(p.zy * 9.0)) * vec3f(0.75, 0.52, 0.24) * 0.5;
          night_col = n_sky + bokeh;
        }
      }
    } else {
      let pf = 0.96 + 0.05 * lr_fbm(p.zy * 3.6) + 0.02 * lr_value_noise(p.zy * 36.0);
      var w_d = vec3f(0.76, 0.75, 0.72) * pf;
      var w_n = vec3f(0.48, 0.44, 0.41) * pf;
      if (p.y < 0.085) { w_d = vec3f(0.82, 0.81, 0.78); w_n = vec3f(0.20, 0.16, 0.13); }
      if (evalDay) { day_col = w_d * (sky_fill * 0.46 + sun_col * 0.34) * corner_ao; }
      if (evalNight) { night_col = w_n * (night_amb + warm_lamp * lamp_att * 0.52 + cove_col * cove_falloff * 0.42) * corner_ao; }
    }
  } else if (surface_id == 3) {
    let pf = 0.96 + 0.05 * lr_fbm(p.zy * 3.6) + 0.02 * lr_value_noise(p.zy * 36.0);
    var w_d = vec3f(0.79, 0.77, 0.73) * pf;
    var w_n = vec3f(0.52, 0.48, 0.44) * pf;
    if (p.y < 0.085) { w_d = vec3f(0.84, 0.83, 0.80); w_n = vec3f(0.22, 0.17, 0.14); }
    if (evalDay) {
      let bounce = 0.72 + 0.28 * smoothstep(-half_d, half_d * 0.6, p.z);
      day_col = w_d * (sky_fill * 0.44 + sun_col * 0.50) * bounce * corner_ao;
    }
    if (evalNight) {
      night_col = w_n * (night_amb + warm_lamp * lamp_att * 1.18 + cove_col * cove_falloff * 0.45) * corner_ao;
    }
  } else {
    let pf = 0.96 + 0.05 * lr_fbm(p.xz * 3.6) + 0.02 * lr_value_noise(p.xz * 36.0);
    if (evalDay) {
      let win_glow = 0.78 + 0.24 * smoothstep(half_w, -half_w, p.x);
      day_col = vec3f(0.88, 0.88, 0.87) * pf * (sky_fill * 0.48 + sun_col * 0.42) * win_glow * corner_ao;
    }
    if (evalNight) {
      let cove_ceil = exp(-max(p.z + half_d, 0.0) * 0.88) * 0.78;
      night_col = vec3f(0.56, 0.53, 0.50) * pf * (night_amb + cove_col * cove_ceil + warm_lamp * lamp_att * 0.65) * corner_ao;
    }
  }

  let room_lin = mix(day_col, night_col, nightMix);
  return vec4f(room_lin, select(0.0, t_hit, surface_id == 0));
}

@fragment
fn fs_main(@location(0) uv: vec2f) -> @location(0) vec4f {
  let _t = u.time_aspect_mood_splitX.x;
  let aspect = max(0.32, u.time_aspect_mood_splitX.y);
  let nightMix = clamp(u.time_aspect_mood_splitX.z, 0.0, 1.0);
  let splitX = u.time_aspect_mood_splitX.w;
  let ptr = u.ptrX_ptrY_quality_alpha.xy;
  let quality = u.ptrX_ptrY_quality_alpha.z;
  let blendAlpha = u.ptrX_ptrY_quality_alpha.w;

  let camX = (ptr.x - 0.5) * 0.36;
  let camY = 1.24 + (0.5 - ptr.y) * 0.16;
  let ro = vec3f(camX, camY, 2.38);
  let lookAt = vec3f(0.08, 0.68, -0.78);
  let camFwd = normalize(lookAt - ro);
  let camRight = normalize(cross(camFwd, vec3f(0.0, 1.0, 0.0)));
  let camUp = cross(camRight, camFwd);

  let tanHalfFov = clamp(0.42 / aspect, 0.44, 0.92);
  let ndc = vec2f(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0);
  let rd = normalize(
    camFwd +
    camRight * (ndc.x * aspect * tanHalfFov) +
    camUp * (ndc.y * tanHalfFov)
  );

  let isBefore = uv.x < splitX;
  let relightMix = select(1.0, 0.0, isBefore);

  // Per-pixel furniture sphere culling (skips raymarch loop completely on room wall/ceiling pixels!)
  var furnMask = 0u;
  if (lr_ray_hits_sphere(ro, rd, vec3f(-0.18, 0.40, -0.88), 1.28)) { furnMask |= 1u; }
  if (lr_ray_hits_sphere(ro, rd, vec3f(-0.10, 0.22,  0.08), 0.74)) { furnMask |= 2u; }
  if (lr_ray_hits_sphere(ro, rd, vec3f( 1.14, 0.72, -0.86), 0.94)) { furnMask |= 4u; }

  var hitT = -1.0;
  var hitMat = 0.0;

  if (furnMask != 0u) {
    let hitBox = lr_ray_aabb(ro, rd, vec3f(-1.45, -0.02, -1.60), vec3f(1.75, 1.62, 0.68));
    if (hitBox.y > max(hitBox.x, 0.0)) {
      var t = max(hitBox.x, 0.08);
      let tEnd = hitBox.y;
      let maxSteps = select(48, 60, quality > 0.5);
      for (var i = 0; i < 60; i = i + 1) {
        if (i >= maxSteps) {
          break;
        }
        let pos = ro + rd * t;
        let dm = lr_eval_furniture(pos, furnMask);
        if (dm.x < 0.0020) {
          hitT = t;
          hitMat = dm.y;
          break;
        }
        t = t + dm.x * 0.95;
        if (t > tEnd) {
          break;
        }
      }
    }
  }

  let keyDirDay = normalize(vec3f(-0.76, 0.56, 0.34));
  let keyDirNight = normalize(vec3f(0.72, 0.56, -0.36));
  let lDir = normalize(mix(keyDirDay, keyDirNight, nightMix));

  let envCol = mix(vec3f(0.84, 0.90, 0.98), vec3f(1.32, 0.68, 0.30), nightMix);
  let floorBounce = mix(vec3f(0.44, 0.31, 0.19), vec3f(0.32, 0.18, 0.09), nightMix);
  let wallTint = mix(vec3f(0.82, 0.80, 0.76), vec3f(0.68, 0.38, 0.20), nightMix);
  let keyInt = mix(1.05, 1.28, nightMix);
  let ambInt = mix(0.68, 0.38, nightMix);
  let expMatch = mix(0.95, 0.78, nightMix);

  var outCol = vec3f(0.0);

  if (hitT < 0.0) {
    // Only evaluate room surface when ray did NOT hit opaque furniture!
    let roomRes = lr_eval_room_surface(ro, rd, nightMix);
    outCol = roomRes.rgb;
    let floorT = roomRes.w;

    if (floorT > 0.0 && floorT < 16.0 && relightMix > 0.5) {
      let fp = ro + rd * floorT;
      if (fp.x > -1.8 && fp.x < 2.1 && fp.z > -1.9 && fp.z < 1.2) {
        let contactAo = lr_floor_contact_ao(fp);
        let dropSh = lr_soft_shadow(fp + vec3f(0.0, 0.02, 0.0), lDir, 0.035, 3.2, 3.0);
        let combined = contactAo * mix(0.30, 1.0, dropSh);
        let ambTint = mix(vec3f(0.86, 0.90, 0.98), vec3f(0.55, 0.32, 0.18), nightMix);
        outCol = outCol * mix(ambTint * 0.22, vec3f(1.0), combined);
      }
    }
  } else {
    let hp = ro + rd * hitT;
    let n = lr_calc_normal(hp, furnMask);
    let v = -rd;

    var albedo = vec3f(0.64, 0.62, 0.58);
    var rough = 0.82;
    var sheen = 0.0;
    var sss = 0.0;
    var specS = 0.20;

    if (hitMat < 1.5) {
      let w1 = sin(hp.x * 240.0) * sin(hp.z * 240.0) * 0.022;
      let w2 = lr_fbm(hp.xz * 22.0 + hp.y * 16.0);
      albedo = vec3f(0.68, 0.64, 0.58) * (0.94 + 0.11 * w2 + w1);
      rough = 0.88;
      sheen = 0.44;
      specS = 0.14;
    } else if (hitMat < 2.5) {
      let grain = lr_fbm(vec2f(hp.y * 18.0, (hp.x + hp.z) * 44.0));
      albedo = vec3f(0.28, 0.18, 0.10) * (0.86 + 0.24 * grain);
      rough = 0.42;
      specS = 0.40;
    } else if (hitMat < 3.5) {
      let weave = lr_value_noise(hp.xy * 110.0 + hp.z * 75.0);
      albedo = vec3f(0.56, 0.24, 0.16) * (0.93 + 0.12 * weave);
      rough = 0.84;
      sheen = 0.34;
      specS = 0.16;
    } else if (hitMat < 4.5) {
      let g = lr_fbm(vec2f(hp.x * 5.0, hp.z * 24.0));
      let ring = sin(hp.z * 30.0 + g * 5.0) * 0.5 + 0.5;
      albedo = vec3f(0.36, 0.24, 0.14) * (0.86 + 0.24 * ring);
      rough = 0.38;
      specS = 0.46;
    } else if (hitMat < 5.5) {
      let speck = lr_value_noise(hp.xz * 65.0 + hp.y * 40.0);
      albedo = vec3f(0.74, 0.71, 0.66) * (0.94 + 0.08 * speck);
      rough = 0.44;
      specS = 0.42;
    } else if (hitMat < 6.5) {
      let bark = lr_fbm(vec2f(hp.y * 28.0, hp.x * 46.0));
      albedo = vec3f(0.16, 0.11, 0.075) * (0.85 + 0.30 * bark);
      rough = 0.88;
      specS = 0.12;
    } else {
      let vein = lr_fbm(hp.xy * 18.0 + hp.z * 18.0);
      albedo = vec3f(0.11, 0.28, 0.13) * (0.82 + 0.34 * vein) * mix(0.85, 1.15, smoothstep(0.65, 1.35, hp.y));
      rough = 0.48;
      sss = 0.42;
      specS = 0.30;
    }

    if (relightMix < 0.5) {
      let flatL = normalize(vec3f(0.18, 0.85, 0.50));
      let flatNdotL = max(dot(n, flatL), 0.0);
      let flatH = normalize(flatL + v);
      let flatSpec = pow(max(dot(n, flatH), 0.0), 14.0) * 0.08;
      outCol = albedo * (0.48 + 0.72 * flatNdotL) + vec3f(flatSpec);
    } else {
      let ndotl = max(dot(n, lDir), 0.0);
      let ndotv = max(dot(n, v), 0.001);
      let hVec = normalize(lDir + v);
      let ndoth = max(dot(n, hVec), 0.0);

      let selfSh = lr_soft_shadow(hp + n * 0.026, lDir, 0.04, 2.2, 3.6);
      let ao = lr_calc_ao(hp, n, furnMask);

      let keyCol = mix(vec3f(1.0), envCol * 1.24, 0.82) * keyInt;
      let diff = albedo * keyCol * ndotl * mix(0.36, 1.0, selfSh);

      let shininess = mix(92.0, 8.0, rough * rough);
      let fresnel = 0.04 + 0.96 * pow(1.0 - ndotv, 5.0);
      let specNorm = (shininess + 8.0) / 25.13;
      let spec = keyCol * specS * fresnel * pow(ndoth, shininess) * specNorm * 0.14 * ndotl * selfSh;

      let sheenTerm = sheen * pow(1.0 - ndotv, 3.2) * (envCol * 0.55 + keyCol * 0.35) * mix(0.45, 1.0, ao);
      let wrapNdotL = max(0.0, (dot(n, lDir) + 0.45) / 1.45);
      let sssTerm = sss * albedo * vec3f(1.15, 1.28, 0.75) * keyCol * wrapNdotL * 0.45;

      let upW = clamp(n.y * 0.5 + 0.5, 0.0, 1.0);
      let downW = clamp(-n.y * 0.5 + 0.5, 0.0, 1.0);
      let sideW = 1.0 - abs(n.y);
      let envHemi = envCol * upW * 0.56 + wallTint * sideW * 0.46 + floorBounce * downW * 0.74;
      let groundProx = exp(-max(hp.y, 0.0) * 2.4);
      let bounceFill = floorBounce * groundProx * 0.24 * (0.4 + 0.6 * downW);
      let ambient = albedo * (envHemi * ambInt + bounceFill) * ao;

      outCol = (diff + spec + sheenTerm + sssTerm + ambient) * expMatch;
    }
  }

  let splitDist = abs(uv.x - splitX);
  let splitLine = smoothstep(0.0018, 0.0004, splitDist);
  let splitShadow = smoothstep(0.006, 0.0012, splitDist) * 0.35;
  outCol = outCol * (1.0 - splitShadow);
  outCol = mix(outCol, vec3f(1.05, 1.02, 0.96), splitLine * 0.92);

  return vec4f(max(outCol, vec3f(0.0)), blendAlpha);
}
