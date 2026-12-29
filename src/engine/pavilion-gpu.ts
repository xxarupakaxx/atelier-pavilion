import {
  compute,
  draw,
  effect,
  frameLoop,
  init,
  sampler,
  storage,
  surface,
  target,
  type Compute,
  type Draw,
  type Effect,
  type FrameLoopHandle,
  type Gpu,
  type StorageBuffer,
  type Surface,
  type Target,
} from "vgpu";
import particlesSimShader from "../shaders/particles-sim.wgsl";
import particlesRenderShader from "../shaders/particles-render.wgsl";
import pavilionWorldShader from "../shaders/pavilion-world.wgsl";
import bloomBlurShader from "../shaders/bloom-blur.wgsl";
import compositeShader from "../shaders/composite.wgsl";
import type { PavilionSnapshot } from "../state/pavilion-store.ts";

export const PARTICLE_COUNT = 32768;
const WORKGROUP_SIZE = 128;
const PARTICLE_STRIDE_FLOATS = 8; // 32 bytes per particle

function createInitialParticleData(aspect: number): Float32Array<ArrayBuffer> {
  const data = new Float32Array(PARTICLE_COUNT * PARTICLE_STRIDE_FLOATS);
  let seed = 2026;
  const nextRand = () => {
    seed = (seed * 1664525 + 1013904223) >>> 0;
    return seed / 4294967296;
  };

  for (let i = 0; i < PARTICLE_COUNT; i += 1) {
    const base = i * PARTICLE_STRIDE_FLOATS;
    const ang = nextRand() * Math.PI * 2;
    const radius = 0.12 + Math.pow(nextRand(), 0.72) * 1.45;
    data[base + 0] = Math.cos(ang) * radius * aspect * 0.9;
    data[base + 1] = Math.sin(ang) * radius * 0.9;
    data[base + 2] = -Math.sin(ang) * 0.12;
    data[base + 3] = Math.cos(ang) * 0.12;
    data[base + 4] = 0.35 + nextRand() * 2.1;
    data[base + 5] = 0.30 + nextRand() * 0.4;
    data[base + 6] = nextRand();
    data[base + 7] = nextRand();
  }
  return data;
}

export interface PavilionGpuStats {
  readonly particleCount: number;
  readonly fps: number;
  readonly width: number;
  readonly height: number;
}

export class PavilionGpuEngine {
  private readonly gpu: Gpu;
  private readonly surf: Surface;
  private readonly samp: ReturnType<typeof sampler>;
  private readonly particleBuf: StorageBuffer;
  private readonly simCompute: Compute;
  private readonly worldFx: Effect;
  private readonly particleDraw: Draw;
  private readonly bloomHFx: Effect;
  private readonly bloomVFx: Effect;
  private readonly compFx: Effect;

  private hdrTarget: Target;
  private bloomA: Target;
  private bloomB: Target;
  private loopHandle: FrameLoopHandle | null = null;

  private width: number;
  private height: number;
  private fps = 60;
  private lastPerfMs = 0;
  private fpsSmooth = 60;

  private constructor(gpu: Gpu, surf: Surface, width: number, height: number) {
    this.gpu = gpu;
    this.surf = surf;
    this.width = width;
    this.height = height;

    this.samp = sampler(gpu, {
      minFilter: "linear",
      magFilter: "linear",
      addressModeU: "clamp-to-edge",
      addressModeV: "clamp-to-edge",
    });

    const aspect = width / Math.max(1, height);
    this.particleBuf = storage(gpu, PARTICLE_COUNT * PARTICLE_STRIDE_FLOATS * 4, {
      access: "read-write",
    });
    this.particleBuf.write(createInitialParticleData(aspect));

    this.hdrTarget = target(gpu, { size: [width, height], format: "rgba16float" });
    this.bloomA = target(gpu, {
      size: [Math.max(64, Math.round(width / 4)), Math.max(64, Math.round(height / 4))],
      format: "rgba16float",
    });
    this.bloomB = target(gpu, {
      size: [Math.max(64, Math.round(width / 4)), Math.max(64, Math.round(height / 4))],
      format: "rgba16float",
    });

    this.simCompute = compute(gpu, particlesSimShader, { label: "pavilion-sim-32k" });
    this.worldFx = effect(gpu, pavilionWorldShader, { label: "pavilion-world" });
    this.particleDraw = draw(gpu, {
      shader: particlesRenderShader,
      vertices: 6,
      instances: PARTICLE_COUNT,
      blend: "additive",
      label: "pavilion-particles-32k",
    });
    this.bloomHFx = effect(gpu, bloomBlurShader, { label: "pavilion-bloom-h" });
    this.bloomVFx = effect(gpu, bloomBlurShader, { label: "pavilion-bloom-v" });
    this.compFx = effect(gpu, compositeShader, { label: "pavilion-composite" });
  }

  static async create(canvas: HTMLCanvasElement): Promise<PavilionGpuEngine> {
    if (typeof navigator === "undefined" || !("gpu" in navigator)) {
      throw new Error("WebGPU is not supported in this browser.");
    }

    const gpu = await init({ powerPreference: "high-performance", label: "atelier-pavilion" });
    gpu.onError((err) => {
      console.error("[vgpu]", err);
    });

    const isCompactTouch =
      typeof window !== "undefined" &&
      (window.matchMedia?.("(pointer: coarse)").matches ||
        Math.min(window.innerWidth, window.innerHeight) <= 820);
    const dpr = Math.min(window.devicePixelRatio || 1, isCompactTouch ? 1.5 : 2);
    const width = Math.max(320, Math.round(canvas.clientWidth * dpr));
    const height = Math.max(240, Math.round(canvas.clientHeight * dpr));
    canvas.width = width;
    canvas.height = height;

    const surf = surface(gpu, canvas, { dpr });
    const engine = new PavilionGpuEngine(gpu, surf, width, height);

    surf.onResize(({ width: nextW, height: nextH }) => {
      engine.handleResize(nextW, nextH);
    });

    return engine;
  }

  private handleResize(nextW: number, nextH: number): void {
    if (nextW < 64 || nextH < 64) return;
    if (nextW === this.width && nextH === this.height) return;
    this.width = nextW;
    this.height = nextH;

    this.hdrTarget.resize([nextW, nextH]);
    this.bloomA.resize([
      Math.max(64, Math.round(nextW / 4)),
      Math.max(64, Math.round(nextH / 4)),
    ]);
    this.bloomB.resize([
      Math.max(64, Math.round(nextW / 4)),
      Math.max(64, Math.round(nextH / 4)),
    ]);
  }

  start(onTick: (dt: number, stats: PavilionGpuStats) => PavilionSnapshot): void {
    this.lastPerfMs = performance.now();

    this.loopHandle = frameLoop(this.gpu, (f) => {
      const now = performance.now();
      const dt = Math.min(0.05, Math.max(0.001, (now - this.lastPerfMs) / 1000));
      this.lastPerfMs = now;

      const instFps = 1 / dt;
      this.fpsSmooth += (instFps - this.fpsSmooth) * 0.08;
      this.fps = Math.round(this.fpsSmooth);

      const snap = onTick(dt, {
        particleCount: PARTICLE_COUNT,
        fps: this.fps,
        width: this.width,
        height: this.height,
      });

      const aspect = this.width / Math.max(1, this.height);
      const ptrWorldX = (snap.pointerX - 0.5) * 2.0 * aspect;
      const ptrWorldY = (0.5 - snap.pointerY) * 2.0;
      const ptrWorldVx = snap.pointerVx * 2.0 * aspect;
      const ptrWorldVy = -snap.pointerVy * 2.0;

      const toWorldPulse = (p: (typeof snap.pulses)[number]): [number, number, number, number] => [
        (p.x - 0.5) * 2.0 * aspect,
        (0.5 - p.y) * 2.0,
        p.radius * 2.0,
        p.force,
      ];

      const toWorldTarget = (idx: number): [number, number, number, number] => {
        const c = snap.crystalCores[idx];
        if (!c || c.hp <= 0) return [0, 0, 0, 0];
        return [(c.x - 0.5) * 2.0 * aspect, (0.5 - c.y) * 2.0, c.hp, c.hitFlash];
      };

      const toUvTarget = (idx: number): [number, number, number, number] => {
        const c = snap.crystalCores[idx];
        if (!c || c.hp <= 0) return [0.5, 0.5, 0, 0];
        return [c.x, c.y, c.hp, c.hitFlash];
      };

      const [wHall, wOcean, wSurge, wAfterglow] = snap.zoneWeights0;
      const [wLightRoom, shatter, hoverIdx, overdrive] = snap.zoneWeights1;
      const wPrism = snap.prismWeight;
      const prismVec: [number, number, number, number] = [
        wPrism,
        snap.prismYaw,
        snap.prismPitch,
        snap.prismAlign,
      ];

      // 1. Update 32,768-particle Compute Shader
      this.simCompute.set({
        particles: this.particleBuf,
        u: {
          time_dt_speed_aspect: [snap.time, snap.dt, snap.speed, aspect],
          zoneWeights0: [wHall, wOcean, wSurge, wAfterglow],
          zoneWeights1: [wLightRoom, shatter, overdrive, wPrism],
          prismParams: prismVec,
          pointer: [ptrWorldX, ptrWorldY, ptrWorldVx, ptrWorldVy],
          pulse0: toWorldPulse(snap.pulses[0]),
          pulse1: toWorldPulse(snap.pulses[1]),
          target0: toWorldTarget(0),
          target1: toWorldTarget(1),
          target2: toWorldTarget(2),
          target3: toWorldTarget(3),
          target4: toWorldTarget(4),
          target5: toWorldTarget(5),
        },
      });

      // 2. Update Master Pavilion World Shader
      this.worldFx.set({
        u: {
          time_aspect_fov_speed: [snap.time, aspect, snap.fov, snap.speed],
          camPos_yaw: [snap.camPos[0], snap.camPos[1], snap.camPos[2], snap.camYaw],
          camPitch_roomMood_splitX_unused: [snap.camPitch, snap.roomMood, snap.roomSplitX, 0.0],
          zoneWeights0: [wHall, wOcean, wSurge, wAfterglow],
          zoneWeights1: [wLightRoom, shatter, hoverIdx, overdrive],
          prismParams: prismVec,
          pointer: [snap.pointerX, snap.pointerY, snap.pointerVx, snap.pointerVy],
          pulse0: [snap.pulses[0].x, snap.pulses[0].y, snap.pulses[0].radius, snap.pulses[0].force],
          pulse1: [snap.pulses[1].x, snap.pulses[1].y, snap.pulses[1].radius, snap.pulses[1].force],
          target0: toUvTarget(0),
          target1: toUvTarget(1),
          target2: toUvTarget(2),
          target3: toUvTarget(3),
          target4: toUvTarget(4),
          target5: toUvTarget(5),
        },
      });

      // 3. Update 32,768-particle instanced renderer
      this.particleDraw.set({
        particles: this.particleBuf,
        u: {
          time_aspect_fov_speed: [snap.time, aspect, snap.fov, snap.speed],
          zoneWeights0: [wHall, wOcean, wSurge, wAfterglow],
          zoneWeights1: [wLightRoom, shatter, overdrive, 0.0],
          prismParams: prismVec,
          pointer: [ptrWorldX, ptrWorldY, ptrWorldVx, ptrWorldVy],
        },
      });

      // 4. Adaptive HDR Bloom (strictly suppresses whiteout in MAIN HALL, Shatter, LIGHT ROOM & aligned PRISM)
      const shardSuppress = shatter > 0.004 && shatter < 0.96 ? 1.0 - shatter * 0.40 : 0.0;
      const prismAlignedSuppress = wPrism * snap.prismAlign * 0.85;
      const brightSuppress = Math.max(snap.lightMode, shardSuppress, wLightRoom * 0.94, prismAlignedSuppress);
      const bloomThreshold = 0.80 + brightSuppress * 0.78;
      const anamorphic =
        (1.0 - brightSuppress) * (0.28 + wSurge * 0.28 + wOcean * 0.16 + wPrism * 0.22 + overdrive * 0.26);

      this.bloomHFx.set({
        srcTex: this.hdrTarget,
        samp: this.samp,
        u: {
          texel_dir: [this.hdrTarget.texelSize[0], this.hdrTarget.texelSize[1], 1.0, 0.0],
          threshold_knee_anamorphic_mode: [bloomThreshold, 0.28, anamorphic, 0.0],
        },
      });

      this.bloomVFx.set({
        srcTex: this.bloomA,
        samp: this.samp,
        u: {
          texel_dir: [this.bloomA.texelSize[0], this.bloomA.texelSize[1], 0.0, 1.0],
          threshold_knee_anamorphic_mode: [0.0, 0.0, 0.0, 1.0],
        },
      });

      // 5. Final Film Composite
      const bloomAmt =
        (0.42 * (1.0 - brightSuppress * 0.80) + wSurge * overdrive * 0.14 + wOcean * 0.08 + wPrism * (1.0 - snap.prismAlign) * 0.12) *
        (1.0 - wLightRoom * 0.68);
      const chromaScale =
        (1.0 - wLightRoom * 0.98) *
        (1.0 - wHall * 0.85) *
        (1.0 - wPrism * 0.98) *
        (shatter > 0.008 && shatter < 0.96 ? 0.45 : 0.88);
      const prismColorMode = wPrism * Math.min(1.0, Math.max(0.0, (snap.prismAlign - 0.35) / 0.65));

      this.compFx.set({
        sceneTex: this.hdrTarget,
        bloomTex: this.bloomB,
        samp: this.samp,
        u: {
          time_aspect_bloom_chroma: [snap.time, aspect, bloomAmt, chromaScale],
          lightMode_speed_overdrive_grain: [
            snap.lightMode,
            snap.speed,
            overdrive,
            0.007 + (1.0 - snap.lightMode) * (1.0 - wLightRoom * 0.6) * (1.0 - wPrism * 0.6) * 0.006,
          ],
          prismColorMode_unused: [prismColorMode, 0.0, 0.0, 0.0],
          pulse0: [snap.pulses[0].x, snap.pulses[0].y, snap.pulses[0].radius, snap.pulses[0].force],
          pulse1: [snap.pulses[1].x, snap.pulses[1].y, snap.pulses[1].radius, snap.pulses[1].force],
        },
      });

      f.computePass((cp) => {
        cp.dispatch(this.simCompute, PARTICLE_COUNT / WORKGROUP_SIZE);
      });
      f.pass(this.hdrTarget, this.worldFx);
      f.pass({ target: this.hdrTarget, clear: false }, this.particleDraw);
      f.pass(this.bloomA, this.bloomHFx);
      f.pass(this.bloomB, this.bloomVFx);
      f.pass(this.surf, this.compFx);
    });
  }

  dispose(): void {
    this.loopHandle?.stop();
    this.loopHandle = null;
    this.gpu.dispose();
  }
}
