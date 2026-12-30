import { mkdirSync, writeFileSync } from "node:fs";
import { resolve } from "node:path";
import { deflateSync } from "node:zlib";
import { init, compute, draw, effect, frame, sampler, storage, target, texture } from "vgpu/node";
import { resolveShader } from "@vgpu/wgsl/runtime";
import { prepareShader } from "@vgpu/wgsl/prepare";

const PARTICLE_COUNT = 32768;
const WORKGROUP_SIZE = 128;
const STRIDE = 8;

function crc32(buf) {
  let c = 0xffffffff;
  for (let i = 0; i < buf.length; i += 1) {
    c ^= buf[i];
    for (let k = 0; k < 8; k += 1) {
      c = (c >>> 1) ^ (0xedb88320 & -(c & 1));
    }
  }
  return (c ^ 0xffffffff) >>> 0;
}

function pngChunk(type, data) {
  const len = Buffer.alloc(4);
  len.writeUInt32BE(data.length, 0);
  const typeBuf = Buffer.from(type, "ascii");
  const body = Buffer.concat([typeBuf, data]);
  const crc = Buffer.alloc(4);
  crc.writeUInt32BE(crc32(body), 0);
  return Buffer.concat([len, body, crc]);
}

function encodePngRgba(width, height, rgba) {
  const sig = Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]);
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(width, 0);
  ihdr.writeUInt32BE(height, 4);
  ihdr[8] = 8;
  ihdr[9] = 6;
  const stride = width * 4;
  const raw = Buffer.alloc((stride + 1) * height);
  for (let y = 0; y < height; y += 1) {
    raw[y * (stride + 1)] = 0;
    Buffer.from(rgba.buffer, rgba.byteOffset + y * stride, stride).copy(
      raw,
      y * (stride + 1) + 1
    );
  }
  const idat = deflateSync(raw, { level: 6 });
  return Buffer.concat([
    sig,
    pngChunk("IHDR", ihdr),
    pngChunk("IDAT", idat),
    pngChunk("IEND", Buffer.alloc(0)),
  ]);
}

function pixelStats(rgba) {
  const count = rgba.length / 4;
  let sumR = 0;
  let sumG = 0;
  let sumB = 0;
  let sumL = 0;
  let nonBlack = 0;
  for (let i = 0; i < rgba.length; i += 4) {
    const r = rgba[i];
    const g = rgba[i + 1];
    const b = rgba[i + 2];
    sumR += r;
    sumG += g;
    sumB += b;
    sumL += 0.2126 * r + 0.7152 * g + 0.0722 * b;
    if (r + g + b > 6) nonBlack += 1;
  }
  return {
    meanRgb: [+(sumR / count).toFixed(1), +(sumG / count).toFixed(1), +(sumB / count).toFixed(1)],
    meanLuma: +(sumL / count).toFixed(1),
    nonBlackRatio: +(nonBlack / count).toFixed(4),
  };
}

function meanAbsDiff(a, b) {
  let diff = 0;
  const count = a.length / 4;
  for (let i = 0; i < a.length; i += 4) {
    diff += Math.abs(a[i] - b[i]) + Math.abs(a[i + 1] - b[i + 1]) + Math.abs(a[i + 2] - b[i + 2]);
  }
  return +(diff / (count * 3)).toFixed(2);
}

function makeInitialParticles(aspect) {
  const data = new Float32Array(PARTICLE_COUNT * STRIDE);
  let seed = 2026;
  const rand = () => {
    seed = (seed * 1664525 + 1013904223) >>> 0;
    return seed / 4294967296;
  };
  for (let i = 0; i < PARTICLE_COUNT; i += 1) {
    const b = i * STRIDE;
    const ang = rand() * Math.PI * 2;
    const rad = 0.14 + Math.pow(rand(), 0.72) * 1.4;
    data[b + 0] = Math.cos(ang) * rad * aspect * 0.9;
    data[b + 1] = Math.sin(ang) * rad * 0.9;
    data[b + 2] = -Math.sin(ang) * 0.12;
    data[b + 3] = Math.cos(ang) * 0.12;
    data[b + 4] = 0.35 + rand() * 2.1;
    data[b + 5] = 0.35 + rand() * 0.4;
    data[b + 6] = rand();
    data[b + 7] = rand();
  }
  return data;
}

const root = process.cwd();
const outDir = resolve(root, "artifacts/node-verify");
mkdirSync(outDir, { recursive: true });

async function loadPrepared(relPath) {
  const abs = resolve(root, relPath);
  const resolved = await resolveShader({ entry: abs, validate: false });
  return prepareShader(resolved.wgsl);
}

const EMPTY_TARGETS = [
  [0.5, 0.5, 0, 0],
  [0.5, 0.5, 0, 0],
  [0.5, 0.5, 0, 0],
  [0.5, 0.5, 0, 0],
  [0.5, 0.5, 0, 0],
  [0.5, 0.5, 0, 0],
];

const SCENES = [
  {
    name: "v2-01-prism-scattered",
    zone: "prism",
    camPos: [0.0, 1.62, 5.15],
    camYaw: 0.0,
    camPitch: -0.02,
    zoneWeights0: [0, 0, 0, 0],
    zoneWeights1: [0, 0, -1, 0],
    prismParams: [1, 0.64, 0.22, 0.12],
    lightMode: 0.0,
    shatter: 0.0,
    overdrive: 0.0,
    speed: 0.16,
    fov: 1.06,
    roomMood: 1.0,
    splitX: 0.44,
    pulse0: [0.5, 0.5, 0, 0],
    targets: EMPTY_TARGETS,
    activeParticles: 4096,
  },
  {
    name: "v2-02-prism-aligned",
    zone: "prism",
    camPos: [0.0, 1.62, 5.15],
    camYaw: 0.0,
    camPitch: -0.02,
    zoneWeights0: [0, 0, 0, 0],
    zoneWeights1: [0, 0, -1, 0],
    prismParams: [1, 0.0, 0.0, 1.0],
    lightMode: 0.0,
    shatter: 0.0,
    overdrive: 0.0,
    speed: 0.16,
    fov: 1.06,
    roomMood: 1.0,
    splitX: 0.44,
    pulse0: [0.5, 0.5, 0, 0],
    targets: EMPTY_TARGETS,
    activeParticles: 4096,
  },
  {
    name: "v2-03-main-hall",
    zone: "hall",
    camPos: [0.0, 1.62, 5.15],
    camYaw: 0.0,
    camPitch: -0.02,
    zoneWeights0: [1, 0, 0, 0],
    zoneWeights1: [0, 0, -1, 0],
    prismParams: [0, 0, 0, 0],
    lightMode: 1.0,
    shatter: 0.0,
    overdrive: 0.0,
    speed: 0.16,
    fov: 1.06,
    roomMood: 1.0,
    splitX: 0.44,
    pulse0: [0.5, 0.5, 0, 0],
    targets: EMPTY_TARGETS,
    activeParticles: 2560,
  },
  {
    name: "v2-04-ocean-ecosystem",
    zone: "ocean",
    camPos: [0.0, 0.20, 0.92],
    camYaw: 0.0,
    camPitch: 0.01,
    zoneWeights0: [0, 1, 0, 0],
    zoneWeights1: [0, 0, -1, 0],
    prismParams: [0, 0, 0, 0],
    lightMode: 0.0,
    shatter: 0.0,
    overdrive: 0.0,
    speed: 0.25,
    fov: 1.06,
    roomMood: 1.0,
    splitX: 0.44,
    pulse0: [0.48, 0.48, 0.18, 0.85],
    targets: EMPTY_TARGETS,
    activeParticles: PARTICLE_COUNT,
  },
  {
    name: "v2-05-32k-surge",
    zone: "surge",
    camPos: [0.0, 1.62, 5.15],
    camYaw: 0.0,
    camPitch: -0.02,
    zoneWeights0: [0, 0, 1, 0],
    zoneWeights1: [0, 0, -1, 0.92],
    prismParams: [0, 0, 0, 0],
    lightMode: 0.0,
    shatter: 0.0,
    overdrive: 0.92,
    speed: 0.95,
    fov: 1.06,
    roomMood: 1.0,
    splitX: 0.44,
    pulse0: [0.52, 0.50, 0.26, 1.3],
    targets: [
      [0.28, 0.34, 0.90, 0.6],
      [0.72, 0.34, 0.85, 0.2],
      [0.32, 0.66, 0.70, 0.8],
      [0.70, 0.64, 1.0, 0.0],
      [0.50, 0.28, 0.95, 0.1],
      [0.5, 0.5, 0, 0],
    ],
    activeParticles: PARTICLE_COUNT,
  },
  {
    name: "v2-06-lightroom",
    zone: "lightroom",
    camPos: [0.0, 1.62, 5.15],
    camYaw: 0.0,
    camPitch: -0.02,
    zoneWeights0: [0, 0, 0, 0],
    zoneWeights1: [1, 0, -1, 0],
    prismParams: [0, 0, 0, 0],
    lightMode: 0.0,
    shatter: 0.0,
    overdrive: 0.0,
    speed: 0.16,
    fov: 1.06,
    roomMood: 1.0,
    splitX: 0.44,
    pulse0: [0.5, 0.5, 0, 0],
    targets: EMPTY_TARGETS,
    activeParticles: 0,
  },
  {
    name: "v3-07-chronicle-theater",
    zone: "chronicle",
    camPos: [0.0, 1.62, 0.0],
    camYaw: 0.14,
    camPitch: 0.04,
    zoneWeights0: [0, 0, 0, 0],
    zoneWeights1: [0, 0, -1, 0],
    prismParams: [0, 0, 0, 0],
    chronicleParams: [1, 0, 0.0, 0.0],
    chronicleFocus: [-1, 1, 0.0, 0.0],
    chronicleState: [15.5, 4.5, 0.0, 2.4],
    lightMode: 0.0,
    shatter: 0.0,
    overdrive: 0.0,
    speed: 0.22,
    fov: 1.08,
    roomMood: 1.0,
    splitX: 0.44,
    pulse0: [0.5, 0.5, 0, 0],
    targets: EMPTY_TARGETS,
    activeParticles: 3072,
  },
  {
    name: "v3-08-chronicle-coaster",
    zone: "chronicle",
    camPos: [0.0, 1.62, 0.0],
    camYaw: 0.0,
    camPitch: 0.0,
    zoneWeights0: [0, 0, 0, 0],
    zoneWeights1: [0, 0, -1, 0],
    prismParams: [0, 0, 0, 0],
    chronicleParams: [1, 1, 0.85, 0.45],
    chronicleFocus: [-1, 1, 0.0, 0.85],
    chronicleState: [17.0, 4.5, 0.45, 2.4],
    lightMode: 0.0,
    shatter: 0.0,
    overdrive: 0.0,
    speed: 1.85,
    fov: 1.24,
    roomMood: 1.0,
    splitX: 0.44,
    pulse0: [0.5, 0.5, 0, 0],
    targets: EMPTY_TARGETS,
    activeParticles: 16384,
  },
  {
    name: "v3-09-chronicle-dive",
    zone: "chronicle",
    camPos: [0.0, 1.62, 0.0],
    camYaw: 0.22,
    camPitch: -0.10,
    zoneWeights0: [0, 0, 0, 0],
    zoneWeights1: [0, 0, -1, 0],
    prismParams: [0, 0, 0, 0],
    chronicleParams: [1, 2, 0.80, 0.25],
    chronicleFocus: [-1, 1, 0.0, 0.80],
    chronicleState: [17.0, 12.0, 0.25, 2.4],
    lightMode: 0.0,
    shatter: 0.0,
    overdrive: 0.0,
    speed: 1.55,
    fov: 1.26,
    roomMood: 1.0,
    splitX: 0.44,
    pulse0: [0.5, 0.5, 0, 0],
    targets: EMPTY_TARGETS,
    activeParticles: 16384,
  },
];

function buildProceduralAtlasRgba(size) {
  const buf = new Uint8Array(size * size * 4);
  for (let y = 0; y < size; y += 1) {
    const v = y / size;
    for (let x = 0; x < size; x += 1) {
      const u = x / size;
      const idx = (y * size + x) * 4;
      const col = Math.floor(u * 4);
      const isBanner = v >= 0.75;
      const stripe = Math.sin(y * 0.22 + col * 1.4) * 0.5 + 0.5;
      const grid = (x % 32 < 2 || y % 32 < 2) ? 1 : 0;
      const textBand = (!isBanner && ((y % 96) > 18 && (y % 96) < 42) && ((x % 128) > 14 && (x % 128) < 112)) ? 1 : 0;
      const bannerBar = (isBanner && ((y % 85) > 22 && (y % 85) < 58) && ((x % 256) > 24 && (x % 256) < 232)) ? 1 : 0;
      const accentR = col === 2 ? 245 : col === 3 ? 45 : 34;
      const accentG = col === 2 ? 158 : col === 3 ? 212 : 211;
      const accentB = col === 2 ? 11 : col === 3 ? 191 : 238;
      buf[idx + 0] = Math.min(255, Math.round(6 + grid * 18 + textBand * accentR * 0.85 + bannerBar * 240));
      buf[idx + 1] = Math.min(255, Math.round(12 + grid * 38 + textBand * accentG * 0.85 + bannerBar * 245 + stripe * 28));
      buf[idx + 2] = Math.min(255, Math.round(24 + grid * 54 + textBand * accentB * 0.90 + bannerBar * 255 + stripe * 42));
      buf[idx + 3] = 255;
    }
  }
  return buf;
}

async function main() {
  const width = 512;
  const height = 320;
  const aspect = width / height;

  const [
    simSrc,
    renderSrc,
    prismSrc,
    hallSrc,
    oceanSrc,
    surgeSrc,
    lightroomSrc,
    chronicleSrc,
    bloomSrc,
    compSrc,
  ] = await Promise.all([
    loadPrepared("src/shaders/particles-sim.wgsl"),
    loadPrepared("src/shaders/particles-render.wgsl"),
    loadPrepared("src/shaders/zone-prism.wgsl"),
    loadPrepared("src/shaders/zone-hall.wgsl"),
    loadPrepared("src/shaders/zone-ocean.wgsl"),
    loadPrepared("src/shaders/zone-surge.wgsl"),
    loadPrepared("src/shaders/zone-lightroom.wgsl"),
    loadPrepared("src/shaders/zone-chronicle.wgsl"),
    loadPrepared("src/shaders/bloom-blur.wgsl"),
    loadPrepared("src/shaders/composite.wgsl"),
  ]);

  const gpu = await init();
  try {
    const samp = sampler(gpu, {
      minFilter: "linear",
      magFilter: "linear",
      addressModeU: "clamp-to-edge",
      addressModeV: "clamp-to-edge",
    });

    const initialParticles = makeInitialParticles(aspect);
    const particleBuf = storage(gpu, PARTICLE_COUNT * STRIDE * 4, { access: "read-write" });
    particleBuf.write(initialParticles);

    const bw = Math.max(48, Math.round(width / 6));
    const bh = Math.max(48, Math.round(height / 6));
    const hdrTarget = target(gpu, { size: [width, height], format: "rgba16float" });
    const bloomA = target(gpu, { size: [bw, bh], format: "rgba16float" });
    const bloomB = target(gpu, { size: [bw, bh], format: "rgba16float" });
    const bloomDummy = target(gpu, { size: [2, 2], format: "rgba16float" });
    const outTarget = target(gpu, { size: [width, height], format: "rgba8unorm" });
    const atlasSize = 512;
    const atlasTex = texture(gpu, {
      kind: "2d",
      size: [atlasSize, atlasSize],
      format: "rgba8unorm",
      usage: ["texture_binding", "copy_dst"],
      label: "node-chronicle-atlas",
    });
    gpu.gpu.queue.writeTexture(
      { texture: atlasTex.gpu },
      buildProceduralAtlasRgba(atlasSize),
      { bytesPerRow: atlasSize * 4, rowsPerImage: atlasSize },
      [atlasSize, atlasSize]
    );

    const simCompute = compute(gpu, simSrc, { label: "node-sim-32k" });
    const zoneFx = {
      prism: effect(gpu, prismSrc, { blend: "alpha", label: "node-zone-prism" }),
      hall: effect(gpu, hallSrc, { blend: "alpha", label: "node-zone-hall" }),
      ocean: effect(gpu, oceanSrc, { blend: "alpha", label: "node-zone-ocean" }),
      surge: effect(gpu, surgeSrc, { blend: "alpha", label: "node-zone-surge" }),
      lightroom: effect(gpu, lightroomSrc, { blend: "alpha", label: "node-zone-lightroom" }),
      chronicle: effect(gpu, chronicleSrc, { blend: "alpha", label: "node-zone-chronicle" }),
    };
    const particleDraw = draw(gpu, {
      shader: renderSrc,
      vertices: 6,
      instances: PARTICLE_COUNT,
      blend: "additive",
      label: "node-particles-32k",
    });
    const bloomHFx = effect(gpu, bloomSrc, { label: "node-bloom-h" });
    const bloomVFx = effect(gpu, bloomSrc, { label: "node-bloom-v" });
    const compFx = effect(gpu, compSrc, { label: "node-comp" });

    // 1. Verify Compute Shader physically updates 100% of 32,768 particles
    const beforeRaw = await particleBuf.read();
    const beforeF32 = new Float32Array(beforeRaw);

    for (let step = 0; step < 12; step += 1) {
      simCompute.set({
        particles: particleBuf,
        u: {
          time_dt_speed_aspect: [1.0 + step * 0.016, 0.016, 1.0, aspect],
          zoneWeights0: [0, 1, 0, 0],
          zoneWeights1: [0, 0, 0.6, 0],
          prismParams: [0, 0, 0, 0],
          chronicleParams: [0, 0, 0, 0],
          pointer: [0.25, 0.12, 0.6, -0.3],
          pulse0: [0.0, 0.0, 0.25 + step * 0.04, 1.25],
          pulse1: [0, 0, 0, 0],
          target0: [-0.6, 0.4, 0.9, 0.5],
          target1: [0.6, -0.3, 0.8, 0.2],
          target2: [0, 0, 0, 0],
          target3: [0, 0, 0, 0],
          target4: [0, 0, 0, 0],
          target5: [0, 0, 0, 0],
        },
      });
      frame(gpu, (f) => {
        f.computePass((cp) => cp.dispatch(simCompute, PARTICLE_COUNT / WORKGROUP_SIZE));
      });
    }

    const afterRaw = await particleBuf.read();
    const afterF32 = new Float32Array(afterRaw);

    let movedCount = 0;
    let sumDelta = 0;
    let maxDelta = 0;
    let nanCount = 0;
    for (let i = 0; i < PARTICLE_COUNT; i += 1) {
      const b = i * STRIDE;
      for (let k = 0; k < STRIDE; k += 1) {
        if (!Number.isFinite(afterF32[b + k])) nanCount += 1;
      }
      const dx = afterF32[b + 0] - beforeF32[b + 0];
      const dy = afterF32[b + 1] - beforeF32[b + 1];
      const dz = afterF32[b + 4] - beforeF32[b + 4];
      const d = Math.hypot(dx, dy, dz);
      if (d > 1e-5) movedCount += 1;
      sumDelta += d;
      if (d > maxDelta) maxDelta = d;
    }

    if (nanCount > 0) {
      throw new Error(`Compute shader produced ${nanCount} non-finite values!`);
    }
    if (movedCount < PARTICLE_COUNT * 0.99) {
      throw new Error(`Expected >=99% of 32,768 particles to update, got ${movedCount}`);
    }

    const computeProof = {
      particleCount: PARTICLE_COUNT,
      storageBytes: PARTICLE_COUNT * STRIDE * 4,
      dispatches: 12,
      workgroupsPerDispatch: PARTICLE_COUNT / WORKGROUP_SIZE,
      movedCount,
      movedRatio: +(movedCount / PARTICLE_COUNT).toFixed(4),
      meanDisplacement: +(sumDelta / PARTICLE_COUNT).toFixed(5),
      maxDisplacement: +maxDelta.toFixed(5),
      nonFiniteValues: nanCount,
    };

    // 2. Render & verify all scenes through the split zone + merged pass GPU pipeline
    const sceneStats = {};
    const sceneBuffers = {};
    const time = 2.4;

    for (const c of SCENES) {
      const [wHall, wOcean, wSurge, wAfterglow] = c.zoneWeights0;
      const [wLightRoom, shatter, hoverIdx, overdrive] = c.zoneWeights1;
      const [wPrism, prismYaw, prismPitch, prismAlign] = c.prismParams;
      const chronicleParams = c.chronicleParams ?? [0, 0, 0, 0];
      const worldTargets = c.targets.map(([x, y, hp, flash]) =>
        hp > 0 ? [(x - 0.5) * 2 * aspect, (0.5 - y) * 2, hp, flash] : [0, 0, 0, 0]
      );

      const activeFx = zoneFx[c.zone];
      if (c.zone === "prism") {
        activeFx.set({
          u: {
            time_aspect_align_alpha: [time, aspect, prismAlign, 1.0],
            yaw_pitch_quality_unused: [prismYaw, prismPitch, 1.0, 0.0],
            pulse0: c.pulse0,
          },
        });
      } else if (c.zone === "hall") {
        activeFx.set({
          u: {
            time_aspect_fov_alpha: [time, aspect, c.fov, 1.0],
            camPos_yaw: [c.camPos[0], c.camPos[1], c.camPos[2], c.camYaw],
            camPitch_hover_quality_unused: [c.camPitch, hoverIdx, 1.0, 0.0],
          },
        });
      } else if (c.zone === "ocean") {
        activeFx.set({
          u: {
            time_aspect_quality_alpha: [time, aspect, 1.0, 1.0],
            camPos_yaw: [c.camPos[0], c.camPos[1], c.camPos[2], c.camYaw],
            camPitch_ptrX_ptrY_unused: [c.camPitch, 0.52, 0.50, 0.0],
            pulse0: c.pulse0,
            pulse1: [0.5, 0.5, 0, 0],
          },
        });
      } else if (c.zone === "surge") {
        activeFx.set({
          u: {
            time_aspect_overdrive_alpha: [time, aspect, overdrive, 1.0],
            pointer: [0.52, 0.50, 0.08, -0.02],
            pulse0: c.pulse0,
            pulse1: [0.5, 0.5, 0, 0],
            target0: c.targets[0],
            target1: c.targets[1],
            target2: c.targets[2],
            target3: c.targets[3],
            target4: c.targets[4],
            target5: c.targets[5],
          },
        });
      } else if (c.zone === "chronicle") {
        activeFx.set({
          atlasTex,
          samp,
          u: {
            time_aspect_mode_alpha: [time, aspect, chronicleParams[1], 1.0],
            camYaw_pitch_fov_quality: [c.camYaw, c.camPitch, c.fov, 1.0],
            focusCol_tier_blend_boost: c.chronicleFocus ?? [-1, 1, 0, 0],
            coasterS_diveY_archFlash_unused: c.chronicleState ?? [15.5, 4.5, 0, time],
            pulse0: c.pulse0,
          },
        });
      } else {
        activeFx.set({
          u: {
            time_aspect_mood_splitX: [time, aspect, c.roomMood, c.splitX],
            ptrX_ptrY_quality_alpha: [0.52, 0.50, 1.0, 1.0],
          },
        });
      }

      if (c.activeParticles > 0) {
        simCompute.set({
          particles: particleBuf,
          u: {
            time_dt_speed_aspect: [time, 0.016, c.speed, aspect],
            zoneWeights0: [wHall, wOcean, wSurge, wAfterglow],
            zoneWeights1: [wLightRoom, shatter, overdrive, wPrism],
            prismParams: c.prismParams,
            chronicleParams,
            pointer: [0.18, -0.06, 0.35, 0.1],
            pulse0: [
              (c.pulse0[0] - 0.5) * 2 * aspect,
              (0.5 - c.pulse0[1]) * 2,
              c.pulse0[2] * 2,
              c.pulse0[3],
            ],
            pulse1: [0, 0, 0, 0],
            target0: worldTargets[0],
            target1: worldTargets[1],
            target2: worldTargets[2],
            target3: worldTargets[3],
            target4: worldTargets[4],
            target5: worldTargets[5],
          },
        });
        particleDraw.set({
          particles: particleBuf,
          u: {
            time_aspect_fov_speed: [time, aspect, c.fov, c.speed],
            zoneWeights0: [wHall, wOcean, wSurge, wAfterglow],
            zoneWeights1: [wLightRoom, shatter, overdrive, 1.0],
            prismParams: c.prismParams,
            chronicleParams,
            pointer: [0.18, -0.06, 0.35, 0.1],
          },
        });
      }

      const shardSuppress = shatter > 0.004 && shatter < 0.96 ? 1.0 - shatter * 0.40 : 0.0;
      const prismAlignedSuppress = wPrism * prismAlign * 0.85;
      const brightSuppress = Math.max(c.lightMode, shardSuppress, wLightRoom * 0.94, prismAlignedSuppress);
      const bloomThreshold = 0.80 + brightSuppress * 0.78;
      const anamorphic =
        (1.0 - brightSuppress) * (0.28 + wSurge * 0.28 + wOcean * 0.16 + wPrism * 0.22 + overdrive * 0.26);
      const rawBloomAmt =
        (0.42 * (1.0 - brightSuppress * 0.80) + wSurge * overdrive * 0.14 + wOcean * 0.08 + wPrism * (1.0 - prismAlign) * 0.12) *
        (1.0 - wLightRoom * 0.68);
      const runBloom = rawBloomAmt >= 0.018 && wLightRoom < 0.92;
      const bloomAmt = runBloom ? rawBloomAmt : 0.0;
      const chromaScale =
        (1.0 - wLightRoom * 0.98) *
        (1.0 - wHall * 0.85) *
        (1.0 - wPrism * 0.98) *
        (shatter > 0.008 && shatter < 0.96 ? 0.45 : 0.88);
      const prismColorMode = wPrism * Math.min(1.0, Math.max(0.0, (prismAlign - 0.35) / 0.65));

      if (runBloom) {
        bloomHFx.set({
          srcTex: hdrTarget,
          samp,
          u: {
            texel_dir: [hdrTarget.texelSize[0] * 1.4, hdrTarget.texelSize[1] * 1.4, 1.0, 0.0],
            threshold_knee_anamorphic_mode: [bloomThreshold, 0.28, anamorphic, 0.0],
          },
        });
        bloomVFx.set({
          srcTex: bloomA,
          samp,
          u: {
            texel_dir: [bloomA.texelSize[0], bloomA.texelSize[1], 0.0, 1.0],
            threshold_knee_anamorphic_mode: [0.0, 0.0, 0.0, 1.0],
          },
        });
      }
      compFx.set({
        sceneTex: hdrTarget,
        bloomTex: runBloom ? bloomB : bloomDummy,
        samp,
        u: {
          time_aspect_bloom_chroma: [time, aspect, bloomAmt, chromaScale],
          lightMode_speed_overdrive_grain: [c.lightMode, c.speed, overdrive, 0.009],
          prismColorMode_unused: [prismColorMode, 0, 0, 0],
          pulse0: c.pulse0,
          pulse1: [0.5, 0.5, 0, 0],
        },
      });

      frame(gpu, (f) => {
        if (c.activeParticles > 0) {
          f.computePass((cp) => cp.dispatch(simCompute, Math.ceil(c.activeParticles / WORKGROUP_SIZE)));
        }
        f.pass(hdrTarget, (p) => {
          p.draw(activeFx);
          if (c.activeParticles > 0) {
            p.draw(particleDraw, { instances: c.activeParticles });
          }
        });
        if (runBloom) {
          f.pass(bloomA, bloomHFx);
          f.pass(bloomB, bloomVFx);
        }
        f.pass(outTarget, compFx);
      });

      const pixels = await outTarget.color.read({ mipLevel: 0, region: "all" });
      const stats = pixelStats(pixels);

      // Measure pure GPU render time (averaged over 8 frames with full GPU completion sync)
      const benchRuns = 8;
      const tBench0 = performance.now();
      for (let r = 0; r < benchRuns; r += 1) {
        frame(gpu, (f) => {
          if (c.activeParticles > 0) {
            f.computePass((cp) => cp.dispatch(simCompute, Math.ceil(c.activeParticles / WORKGROUP_SIZE)));
          }
          f.pass(hdrTarget, (p) => {
            p.draw(activeFx);
            if (c.activeParticles > 0) {
              p.draw(particleDraw, { instances: c.activeParticles });
            }
          });
          if (runBloom) {
            f.pass(bloomA, bloomHFx);
            f.pass(bloomB, bloomVFx);
          }
          f.pass(outTarget, compFx);
        });
      }
      await gpu.gpu.queue.onSubmittedWorkDone();
      const gpuMs = +((performance.now() - tBench0) / benchRuns).toFixed(2);

      sceneStats[c.name] = { ...stats, gpuMs };
      sceneBuffers[c.name] = new Uint8Array(pixels);
      writeFileSync(resolve(outDir, `${c.name}.png`), encodePngRgba(width, height, pixels));

      if (stats.nonBlackRatio < 0.5) {
        throw new Error(`Scene ${c.name} rendered too dark: ${JSON.stringify(stats)}`);
      }
    }

    const diffs = {
      prism_scattered_vs_aligned: meanAbsDiff(
        sceneBuffers["v2-01-prism-scattered"],
        sceneBuffers["v2-02-prism-aligned"]
      ),
      prism_aligned_vs_hall: meanAbsDiff(
        sceneBuffers["v2-02-prism-aligned"],
        sceneBuffers["v2-03-main-hall"]
      ),
      hall_vs_ocean: meanAbsDiff(
        sceneBuffers["v2-03-main-hall"],
        sceneBuffers["v2-04-ocean-ecosystem"]
      ),
      ocean_vs_surge: meanAbsDiff(
        sceneBuffers["v2-04-ocean-ecosystem"],
        sceneBuffers["v2-05-32k-surge"]
      ),
      surge_vs_lightroom: meanAbsDiff(
        sceneBuffers["v2-05-32k-surge"],
        sceneBuffers["v2-06-lightroom"]
      ),
      chronicle_theater_vs_coaster: meanAbsDiff(
        sceneBuffers["v3-07-chronicle-theater"],
        sceneBuffers["v3-08-chronicle-coaster"]
      ),
      chronicle_coaster_vs_dive: meanAbsDiff(
        sceneBuffers["v3-08-chronicle-coaster"],
        sceneBuffers["v3-09-chronicle-dive"]
      ),
      chronicle_theater_vs_dive: meanAbsDiff(
        sceneBuffers["v3-07-chronicle-theater"],
        sceneBuffers["v3-09-chronicle-dive"]
      ),
    };

    if (sceneStats["v2-03-main-hall"].meanLuma < 115) {
      throw new Error(`MAIN HALL too dark: meanLuma=${sceneStats["v2-03-main-hall"].meanLuma}`);
    }
    for (const [k, v] of Object.entries(diffs)) {
      if (v < 14) {
        throw new Error(`Insufficient scene differentiation for ${k}: ${v}`);
      }
    }

    const report = {
      ok: true,
      resolution: [width, height],
      computeProof,
      scenes: sceneStats,
      pairwiseMeanAbsDiff: diffs,
    };
    writeFileSync(resolve(outDir, "node-verify-report.json"), JSON.stringify(report, null, 2));
    console.log(JSON.stringify(report, null, 2));
  } finally {
    gpu.dispose();
  }
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
