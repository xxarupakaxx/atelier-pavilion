import {
  compute,
  draw,
  effect,
  frameLoop,
  initFromDevice,
  sampler,
  storage,
  surface,
  target,
  texture,
  type Compute,
  type Draw,
  type Effect,
  type FrameLoopHandle,
  type Gpu,
  type StorageBuffer,
  type Surface,
  type Target,
  type Texture,
} from "vgpu";
import particlesSimShader from "../shaders/particles-sim.wgsl";
import particlesRenderShader from "../shaders/particles-render.wgsl";
import zonePrismShader from "../shaders/zone-prism.wgsl";
import zoneHallShader from "../shaders/zone-hall.wgsl";
import zoneOceanShader from "../shaders/zone-ocean.wgsl";
import zoneSurgeShader from "../shaders/zone-surge.wgsl";
import zoneShatterShader from "../shaders/zone-shatter.wgsl";
import zoneAfterglowShader from "../shaders/zone-afterglow.wgsl";
import zoneLightroomShader from "../shaders/zone-lightroom.wgsl";
import zoneChronicleShader from "../shaders/zone-chronicle.wgsl";
import bloomBlurShader from "../shaders/bloom-blur.wgsl";
import compositeShader from "../shaders/composite.wgsl";
import { buildChronicleAtlas } from "./chronicle-atlas.ts";
import type { ZoneId } from "../data/pavilion.ts";
import type { PavilionSnapshot } from "../state/pavilion-store.ts";

export const DESKTOP_PARTICLE_COUNT = 32768;
export const MOBILE_PARTICLE_COUNT = 12288;
const WORKGROUP_SIZE = 128;
const PARTICLE_STRIDE_FLOATS = 8; // 32 bytes per particle

type ZonePipelineKey = ZoneId | "shatter";

interface WebGpuDeviceLike {
  readonly features: { has(feature: string): boolean };
  readonly limits: { readonly maxTextureDimension2D?: number };
  readonly queue: {
    writeTexture(
      destination: { readonly texture: unknown },
      data: BufferSource,
      dataLayout: { readonly bytesPerRow: number; readonly rowsPerImage?: number },
      size: readonly [number, number]
    ): void;
  };
  readonly lost: Promise<{ readonly message?: string; readonly reason?: string }>;
  destroy(): void;
}

interface WebGpuAdapterLike {
  readonly features: { has(feature: string): boolean };
  requestDevice(desc?: { readonly requiredFeatures?: readonly string[] }): Promise<WebGpuDeviceLike>;
}

interface WebGpuEntry {
  requestAdapter(opts?: { readonly powerPreference?: "low-power" | "high-performance" }): Promise<WebGpuAdapterLike | null>;
}

const ZONE_SHADERS: Record<ZonePipelineKey, typeof zonePrismShader> = {
  prism: zonePrismShader,
  hall: zoneHallShader,
  ocean: zoneOceanShader,
  surge: zoneSurgeShader,
  shatter: zoneShatterShader,
  afterglow: zoneAfterglowShader,
  lightroom: zoneLightroomShader,
  chronicle: zoneChronicleShader as unknown as typeof zonePrismShader,
};

function createInitialParticleData(count: number, aspect: number): Float32Array<ArrayBuffer> {
  const data = new Float32Array(count * PARTICLE_STRIDE_FLOATS);
  let seed = 2026;
  const nextRand = () => {
    seed = (seed * 1664525 + 1013904223) >>> 0;
    return seed / 4294967296;
  };

  for (let i = 0; i < count; i += 1) {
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

export interface PavilionGpuMetrics {
  readonly hdrFormat: "rg11b10ufloat" | "rgba16float";
  readonly canvasSize: readonly [number, number];
  readonly hdrSize: readonly [number, number];
  readonly bloomSize: readonly [number, number];
  readonly drsScale: number;
  readonly maxParticles: number;
  readonly activeParticles: number;
  readonly gpuPasses: number;
  readonly fps: number;
  readonly emaFrameMs: number;
  readonly offscreenVramBytes: number;
  readonly particleBufferBytes: number;
  readonly compiledZones: readonly string[];
  readonly isCompactTouch: boolean;
  readonly initMs: number;
}

export interface PavilionGpuCreateOptions {
  readonly onDeviceLost?: (reason: string) => void;
}

export class PavilionGpuEngine {
  private readonly gpu: Gpu;
  private readonly rawDevice: WebGpuDeviceLike;
  private readonly surf: Surface;
  private readonly samp: ReturnType<typeof sampler>;
  private readonly particleBuf: StorageBuffer;
  private readonly simCompute: Compute;
  private readonly particleDraw: Draw;
  private readonly bloomHFx: Effect;
  private readonly bloomVFx: Effect;
  private readonly compFx: Effect;

  private readonly zoneEffects = new Map<ZonePipelineKey, Effect>();
  private readonly zoneCompilePromises = new Map<ZonePipelineKey, Promise<void>>();
  private readonly compiledZones = new Set<ZonePipelineKey>();
  private readonly idleTimers: number[] = [];

  private readonly hdrFormat: "rg11b10ufloat" | "rgba16float";
  private readonly hdrBytesPerPixel: number;
  private readonly isCompactTouch: boolean;
  private readonly maxParticles: number;
  private readonly qualityScalar: number;
  private initMs: number;

  private hdrTarget: Target;
  private bloomA: Target;
  private bloomB: Target;
  private bloomDummy: Target;
  private chronicleAtlasTex: Texture | null = null;
  private loopHandle: FrameLoopHandle | null = null;
  private particlesReady = false;
  private disposed = false;

  private canvasWidth: number;
  private canvasHeight: number;
  private hdrWidth: number;
  private hdrHeight: number;
  private bloomWidth: number;
  private bloomHeight: number;

  // Dynamic resolution guard (keeps mobile & throttled GPUs smooth without stutter/crash)
  private drsScale = 1.0;
  private emaFrameMs = 16.6;
  private slowStreak = 0;
  private fastStreak = 0;
  private frameCounter = 0;
  private lastDrsAdjustMs = 0;

  private fps = 60;
  private lastPerfMs = 0;
  private fpsSmooth = 60;
  private lastActiveParticles = 0;
  private lastGpuPasses = 0;

  private constructor(
    gpu: Gpu,
    rawDevice: WebGpuDeviceLike,
    surf: Surface,
    canvasWidth: number,
    canvasHeight: number,
    hdrFormat: "rg11b10ufloat" | "rgba16float",
    isCompactTouch: boolean,
    initMs: number
  ) {
    this.gpu = gpu;
    this.rawDevice = rawDevice;
    this.surf = surf;
    this.canvasWidth = canvasWidth;
    this.canvasHeight = canvasHeight;
    this.hdrFormat = hdrFormat;
    this.hdrBytesPerPixel = hdrFormat === "rg11b10ufloat" ? 4 : 8;
    this.isCompactTouch = isCompactTouch;
    this.maxParticles = isCompactTouch ? MOBILE_PARTICLE_COUNT : DESKTOP_PARTICLE_COUNT;
    this.qualityScalar = isCompactTouch ? 0.0 : 1.0;
    this.initMs = initMs;

    this.samp = sampler(gpu, {
      minFilter: "linear",
      magFilter: "linear",
      addressModeU: "clamp-to-edge",
      addressModeV: "clamp-to-edge",
    });

    const aspect = canvasWidth / Math.max(1, canvasHeight);
    this.particleBuf = storage(gpu, this.maxParticles * PARTICLE_STRIDE_FLOATS * 4, {
      access: "read-write",
    });
    this.particleBuf.write(createInitialParticleData(this.maxParticles, aspect));

    const [hw, hh] = this.computeHdrSize(canvasWidth, canvasHeight, this.drsScale);
    this.hdrWidth = hw;
    this.hdrHeight = hh;
    this.bloomWidth = Math.max(48, Math.round(hw / 6));
    this.bloomHeight = Math.max(48, Math.round(hh / 6));

    this.hdrTarget = target(gpu, { size: [hw, hh], format: hdrFormat });
    this.bloomA = target(gpu, { size: [this.bloomWidth, this.bloomHeight], format: hdrFormat });
    this.bloomB = target(gpu, { size: [this.bloomWidth, this.bloomHeight], format: hdrFormat });
    this.bloomDummy = target(gpu, { size: [2, 2], format: hdrFormat });

    this.simCompute = compute(gpu, particlesSimShader, { label: "pavilion-sim" });
    this.particleDraw = draw(gpu, {
      shader: particlesRenderShader,
      vertices: 6,
      instances: this.maxParticles,
      blend: "additive",
      label: "pavilion-particles",
    });
    this.bloomHFx = effect(gpu, bloomBlurShader, { label: "pavilion-bloom-h" });
    this.bloomVFx = effect(gpu, bloomBlurShader, { label: "pavilion-bloom-v" });
    this.compFx = effect(gpu, compositeShader, { label: "pavilion-composite" });

    // Create ONLY the lightweight startup PRISM zone pipeline (370 lines vs 3,201-line uber-shader!)
    this.getOrCreateZone("prism");
  }

  private computeHdrSize(cw: number, ch: number, drs: number): [number, number] {
    const maxPixels = this.isCompactTouch ? 520_000 : 2_350_000;
    const rawPixels = Math.max(1, cw * ch);
    const budgetScale = rawPixels > maxPixels ? Math.sqrt(maxPixels / rawPixels) : 1.0;
    const effScale = Math.max(0.45, Math.min(1.0, budgetScale * drs));
    const maxDim = Math.min(this.rawDevice.limits.maxTextureDimension2D || 4096, 4096);
    const hw = Math.min(maxDim, Math.max(240, Math.round(cw * effScale)));
    const hh = Math.min(maxDim, Math.max(180, Math.round(ch * effScale)));
    return [hw, hh];
  }

  private ensureChronicleAtlas(): Texture {
    if (this.chronicleAtlasTex) {
      return this.chronicleAtlasTex;
    }
    const atlas = buildChronicleAtlas(this.isCompactTouch);
    const tex = texture(this.gpu, {
      kind: "2d",
      size: [atlas.width, atlas.height],
      format: "rgba8unorm",
      usage: ["texture_binding", "copy_dst"],
      label: "pavilion-chronicle-atlas",
    });
    this.rawDevice.queue.writeTexture(
      { texture: tex.gpu },
      atlas.rgba,
      { bytesPerRow: atlas.width * 4, rowsPerImage: atlas.height },
      [atlas.width, atlas.height]
    );
    this.chronicleAtlasTex = tex;
    return tex;
  }

  private getOrCreateZone(key: ZonePipelineKey): Effect {
    let fx = this.zoneEffects.get(key);
    if (!fx) {
      fx = effect(this.gpu, ZONE_SHADERS[key], {
        blend: "alpha",
        label: `pavilion-zone-${key}`,
      });
      this.zoneEffects.set(key, fx);
    }
    return fx;
  }

  /**
   * Asynchronously compiles a zone's standalone pipeline via WebGPU createRenderPipelineAsync
   * so mobile Safari/Metal never suffers a main-thread compile freeze or memory spike.
   */
  precompileZone(key: ZonePipelineKey): Promise<void> {
    if (this.disposed || this.compiledZones.has(key)) {
      return Promise.resolve();
    }
    const existing = this.zoneCompilePromises.get(key);
    if (existing) {
      return existing;
    }
    const fx = this.getOrCreateZone(key);
    const promise = fx
      .compile(this.hdrTarget)
      .then(() => {
        if (!this.disposed) {
          this.compiledZones.add(key);
        }
      })
      .catch((err) => {
        console.error(`[vgpu] async compile failed for zone ${key}:`, err);
      });
    this.zoneCompilePromises.set(key, promise);
    return promise;
  }

  private scheduleIdlePrecompiles(): void {
    // Stagger background compilation of remaining lightweight zone shaders one-by-one
    // after 1st PRISM frame is safely painted. Chronicle's texture atlas stays strictly on-demand
    // (0 extra startup VRAM / 0 startup time regression).
    const queue: ZonePipelineKey[] = ["hall", "surge", "shatter", "ocean", "afterglow", "lightroom", "chronicle"];
    let idx = 0;
    const step = () => {
      if (this.disposed || idx >= queue.length) return;
      const key = queue[idx++];
      void this.precompileZone(key).finally(() => {
        if (!this.disposed && idx < queue.length) {
          const t = window.setTimeout(step, this.isCompactTouch ? 420 : 180);
          this.idleTimers.push(t);
        }
      });
    };
    const firstTimer = window.setTimeout(step, this.isCompactTouch ? 650 : 280);
    this.idleTimers.push(firstTimer);
  }

  static async create(
    canvas: HTMLCanvasElement,
    opts: PavilionGpuCreateOptions = {}
  ): Promise<PavilionGpuEngine> {
    const t0 = performance.now();
    const navGpu = (typeof navigator !== "undefined" ? (navigator as Navigator & { gpu?: WebGpuEntry }).gpu : undefined);
    if (!navGpu) {
      throw new Error("WebGPU is not supported in this browser.");
    }

    const isCompactTouch =
      typeof window !== "undefined" &&
      (window.matchMedia?.("(pointer: coarse)").matches ||
        Math.min(window.innerWidth, window.innerHeight) <= 820);

    // Safe adapter acquisition: avoid forcing high-performance on mobile Safari/iOS WebGPU
    let adapter: WebGpuAdapterLike | null = null;
    if (isCompactTouch) {
      adapter =
        (await navGpu.requestAdapter()) ??
        (await navGpu.requestAdapter({ powerPreference: "low-power" }));
    } else {
      adapter =
        (await navGpu.requestAdapter({ powerPreference: "high-performance" })) ??
        (await navGpu.requestAdapter());
    }
    if (!adapter) {
      throw new Error("No compatible WebGPU adapter found on this device.");
    }

    // Use compact 32-bit HDR (rg11b10ufloat) when renderable — cuts offscreen VRAM & bandwidth 50%!
    const supportsRg11 = adapter.features.has("rg11b10ufloat-renderable");
    const requiredFeatures: string[] = supportsRg11 ? ["rg11b10ufloat-renderable"] : [];
    const hdrFormat: "rg11b10ufloat" | "rgba16float" = supportsRg11
      ? "rg11b10ufloat"
      : "rgba16float";

    let rawDevice: WebGpuDeviceLike;
    try {
      rawDevice = await adapter.requestDevice(
        requiredFeatures.length > 0 ? { requiredFeatures } : undefined
      );
    } catch {
      // Retry without optional features if device creation rejects them
      rawDevice = await adapter.requestDevice();
    }

    const effectiveFormat: "rg11b10ufloat" | "rgba16float" = rawDevice.features.has(
      "rg11b10ufloat-renderable"
    )
      ? hdrFormat
      : "rgba16float";

    const gpu = await initFromDevice(rawDevice as Parameters<typeof initFromDevice>[0]);
    let loggedErrors = 0;
    gpu.onError((err) => {
      loggedErrors += 1;
      if (loggedErrors <= 8) {
        console.error("[vgpu]", err);
      }
    });

    const dpr = Math.min(window.devicePixelRatio || 1, isCompactTouch ? 1.5 : 2);
    const width = Math.max(320, Math.round(canvas.clientWidth * dpr));
    const height = Math.max(240, Math.round(canvas.clientHeight * dpr));
    canvas.width = width;
    canvas.height = height;

    const surf = surface(gpu, canvas, { dpr });
    const engine = new PavilionGpuEngine(
      gpu,
      rawDevice,
      surf,
      width,
      height,
      effectiveFormat,
      isCompactTouch,
      0
    );

    // Subscribe to WebGPU device.lost for safe recovery UI on mobile Safari backgrounding / GPU reset
    void gpu.lost.then((info) => {
      if (engine.disposed) return;
      engine.loopHandle?.stop();
      engine.loopHandle = null;
      const reason = info?.message || info?.reason || "WebGPU context was lost.";
      opts.onDeviceLost?.(reason);
    });

    // Compile ONLY the tiny startup pipelines in parallel via createRenderPipelineAsync!
    await Promise.all([
      engine.precompileZone("prism"),
      engine.bloomHFx.compile(engine.bloomA),
      engine.bloomVFx.compile(engine.bloomB),
      engine.compFx.compile(engine.surf),
    ]);

    // Compile particle pipelines asynchronously without blocking frame 1
    void Promise.all([
      engine.simCompute.compile(),
      engine.particleDraw.compile(engine.hdrTarget),
    ])
      .then(() => {
        if (!engine.disposed) {
          engine.particlesReady = true;
        }
      })
      .catch((err) => {
        console.error("[vgpu] particle async compile failed:", err);
      });

    engine.initMs = +(performance.now() - t0).toFixed(1);

    surf.onResize(({ width: nextW, height: nextH }) => {
      engine.handleResize(nextW, nextH);
    });

    return engine;
  }

  private resizeOffscreenTargets(): void {
    const [hw, hh] = this.computeHdrSize(this.canvasWidth, this.canvasHeight, this.drsScale);
    if (hw === this.hdrWidth && hh === this.hdrHeight) return;
    this.hdrWidth = hw;
    this.hdrHeight = hh;
    this.bloomWidth = Math.max(48, Math.round(hw / 6));
    this.bloomHeight = Math.max(48, Math.round(hh / 6));

    this.hdrTarget.resize([hw, hh]);
    this.bloomA.resize([this.bloomWidth, this.bloomHeight]);
    this.bloomB.resize([this.bloomWidth, this.bloomHeight]);
  }

  private handleResize(nextW: number, nextH: number): void {
    if (this.disposed || nextW < 64 || nextH < 64) return;
    if (nextW === this.canvasWidth && nextH === this.canvasHeight) return;
    this.canvasWidth = nextW;
    this.canvasHeight = nextH;
    this.resizeOffscreenTargets();
  }

  private updateDynamicResolution(rawFrameMs: number, now: number): void {
    this.frameCounter += 1;
    // Ignore initial warmup frames and background-tab resume spikes
    if (this.frameCounter < 24 || rawFrameMs > 180) return;

    this.emaFrameMs += (rawFrameMs - this.emaFrameMs) * 0.12;

    if (this.emaFrameMs > 24.0) {
      this.slowStreak += 1;
      this.fastStreak = 0;
      if (this.slowStreak >= 18 && this.drsScale > 0.62 && now - this.lastDrsAdjustMs > 1200) {
        this.drsScale = Math.max(0.62, +(this.drsScale - 0.10).toFixed(2));
        this.slowStreak = 0;
        this.lastDrsAdjustMs = now;
        this.resizeOffscreenTargets();
      }
    } else if (this.emaFrameMs < 14.0) {
      this.fastStreak += 1;
      this.slowStreak = 0;
      if (this.fastStreak >= 50 && this.drsScale < 1.0 && now - this.lastDrsAdjustMs > 2000) {
        this.drsScale = Math.min(1.0, +(this.drsScale + 0.08).toFixed(2));
        this.fastStreak = 0;
        this.lastDrsAdjustMs = now;
        this.resizeOffscreenTargets();
      }
    } else {
      this.slowStreak = Math.max(0, this.slowStreak - 1);
      this.fastStreak = Math.max(0, this.fastStreak - 1);
    }
  }

  private computeActiveParticles(snap: PavilionSnapshot): number {
    const [wHall, wOcean, wSurge, wAfterglow] = snap.zoneWeights0;
    const [wLightRoom, shatter] = snap.zoneWeights1;
    const wPrism = snap.prismWeight;
    const wChronicle = snap.chronicleWeight;
    const isShatter = shatter > 0.06 && shatter < 0.99;

    // Skip Compute + Particle Draw completely in LIGHT ROOM (particles are invisible!)
    if (wLightRoom > 0.985) {
      return 0;
    }
    if (wSurge > 0.05 || wOcean > 0.05 || isShatter) {
      return this.maxParticles;
    }
    if (wChronicle > 0.05) {
      if (snap.chronicleMode === 0) {
        return this.isCompactTouch ? 1536 : 3072;
      }
      return this.isCompactTouch ? 6144 : 16384;
    }
    if (wAfterglow > 0.05) {
      return this.isCompactTouch ? 3072 : 6144;
    }
    if (wPrism > 0.05) {
      return this.isCompactTouch ? 2048 : 4096;
    }
    if (wHall > 0.05) {
      return this.isCompactTouch ? 1536 : 2560;
    }
    return 0;
  }

  getMetrics(): PavilionGpuMetrics {
    const offscreenVramBytes =
      this.hdrWidth * this.hdrHeight * this.hdrBytesPerPixel +
      this.bloomWidth * this.bloomHeight * this.hdrBytesPerPixel * 2;
    return {
      hdrFormat: this.hdrFormat,
      canvasSize: [this.canvasWidth, this.canvasHeight],
      hdrSize: [this.hdrWidth, this.hdrHeight],
      bloomSize: [this.bloomWidth, this.bloomHeight],
      drsScale: this.drsScale,
      maxParticles: this.maxParticles,
      activeParticles: this.lastActiveParticles,
      gpuPasses: this.lastGpuPasses,
      fps: this.fps,
      emaFrameMs: +this.emaFrameMs.toFixed(2),
      offscreenVramBytes,
      particleBufferBytes: this.maxParticles * PARTICLE_STRIDE_FLOATS * 4,
      compiledZones: Array.from(this.compiledZones),
      isCompactTouch: this.isCompactTouch,
      initMs: this.initMs,
    };
  }

  start(onTick: (dt: number, stats: PavilionGpuStats) => PavilionSnapshot): void {
    this.lastPerfMs = performance.now();
    this.scheduleIdlePrecompiles();

    this.loopHandle = frameLoop(this.gpu, (f) => {
      const now = performance.now();
      const rawMs = Math.max(1.0, now - this.lastPerfMs);
      const dt = Math.min(0.05, rawMs / 1000);
      this.lastPerfMs = now;

      this.updateDynamicResolution(rawMs, now);

      const instFps = 1 / dt;
      this.fpsSmooth += (instFps - this.fpsSmooth) * 0.08;
      this.fps = Math.round(this.fpsSmooth);

      const snap = onTick(dt, {
        particleCount: this.lastActiveParticles,
        fps: this.fps,
        width: this.hdrWidth,
        height: this.hdrHeight,
      });

      // Kick off async compilation for any pending transition target zone immediately
      if (snap.pendingZone) {
        void this.precompileZone(snap.pendingZone);
        if (snap.pendingZone === "surge") {
          void this.precompileZone("shatter");
        }
      }

      const aspect = this.canvasWidth / Math.max(1, this.canvasHeight);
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
      const wChronicle = snap.chronicleWeight;
      const prismVec: [number, number, number, number] = [
        wPrism,
        snap.prismYaw,
        snap.prismPitch,
        snap.prismAlign,
      ];
      const chronicleVec: [number, number, number, number] = [
        wChronicle,
        snap.chronicleMode,
        snap.chronicleBoost,
        snap.chronicleArchFlash,
      ];

      // 1. Determine active zones & bind only their tiny standalone zone shaders
      const isShatter = shatter > 0.002 && shatter < 0.995;
      const activeZoneDraws: Effect[] = [];

      if (isShatter) {
        const fx = this.getOrCreateZone("shatter");
        fx.set({
          u: {
            time_aspect_speed_shatter: [snap.time, aspect, snap.speed, shatter],
            overdrive_alpha_unused: [overdrive, 1.0, 0.0, 0.0],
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
        this.compiledZones.add("shatter");
        activeZoneDraws.push(fx);
      } else {
        const weighted: Array<{ key: ZoneId; w: number }> = [];
        if (wPrism > 0.002) weighted.push({ key: "prism", w: wPrism });
        if (wHall > 0.002) weighted.push({ key: "hall", w: wHall });
        if (wOcean > 0.002) weighted.push({ key: "ocean", w: wOcean });
        if (wSurge > 0.002) weighted.push({ key: "surge", w: wSurge });
        if (wAfterglow > 0.002) weighted.push({ key: "afterglow", w: wAfterglow });
        if (wLightRoom > 0.002) weighted.push({ key: "lightroom", w: wLightRoom });
        if (wChronicle > 0.002) weighted.push({ key: "chronicle", w: wChronicle });

        if (weighted.length === 0) {
          weighted.push({ key: snap.activeZone, w: 1.0 });
        }

        let accumW = 0;
        for (const item of weighted) {
          accumW += item.w;
          const alpha = accumW > 0 ? item.w / accumW : 1.0;
          const fx = this.getOrCreateZone(item.key);
          this.compiledZones.add(item.key);

          if (item.key === "prism") {
            fx.set({
              u: {
                time_aspect_align_alpha: [snap.time, aspect, snap.prismAlign, alpha],
                yaw_pitch_quality_unused: [snap.prismYaw, snap.prismPitch, this.qualityScalar, 0.0],
                pulse0: [snap.pulses[0].x, snap.pulses[0].y, snap.pulses[0].radius, snap.pulses[0].force],
              },
            });
          } else if (item.key === "hall") {
            fx.set({
              u: {
                time_aspect_fov_alpha: [snap.time, aspect, snap.fov, alpha],
                camPos_yaw: [snap.camPos[0], snap.camPos[1], snap.camPos[2], snap.camYaw],
                camPitch_hover_quality_unused: [snap.camPitch, hoverIdx, this.qualityScalar, 0.0],
              },
            });
          } else if (item.key === "ocean") {
            fx.set({
              u: {
                time_aspect_quality_alpha: [snap.time, aspect, this.qualityScalar, alpha],
                camPos_yaw: [snap.camPos[0], snap.camPos[1], snap.camPos[2], snap.camYaw],
                camPitch_ptrX_ptrY_unused: [snap.camPitch, snap.pointerX, snap.pointerY, 0.0],
                pulse0: [snap.pulses[0].x, snap.pulses[0].y, snap.pulses[0].radius, snap.pulses[0].force],
                pulse1: [snap.pulses[1].x, snap.pulses[1].y, snap.pulses[1].radius, snap.pulses[1].force],
              },
            });
          } else if (item.key === "surge") {
            fx.set({
              u: {
                time_aspect_overdrive_alpha: [snap.time, aspect, overdrive, alpha],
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
          } else if (item.key === "afterglow") {
            fx.set({
              u: {
                time_aspect_quality_alpha: [snap.time, aspect, this.qualityScalar, alpha],
                pointer: [snap.pointerX, snap.pointerY, snap.pointerVx, snap.pointerVy],
                pulse0: [snap.pulses[0].x, snap.pulses[0].y, snap.pulses[0].radius, snap.pulses[0].force],
                pulse1: [snap.pulses[1].x, snap.pulses[1].y, snap.pulses[1].radius, snap.pulses[1].force],
              },
            });
          } else if (item.key === "chronicle") {
            const atlasTex = this.ensureChronicleAtlas();
            fx.set({
              atlasTex,
              samp: this.samp,
              u: {
                time_aspect_mode_alpha: [snap.time, aspect, snap.chronicleMode, alpha],
                camYaw_pitch_fov_quality: [
                  snap.chronicleYaw,
                  snap.chroniclePitch,
                  snap.chronicleFov,
                  this.qualityScalar,
                ],
                focusCol_tier_blend_boost: [
                  snap.chronicleFocusCol,
                  snap.chronicleFocusTier,
                  snap.chronicleFocusBlend,
                  snap.chronicleBoost,
                ],
                coasterS_diveY_archFlash_unused: [
                  snap.chronicleCoasterS,
                  snap.chronicleDiveDepth,
                  snap.chronicleArchFlash,
                  snap.chronicleScrollAccum,
                ],
                pulse0: [snap.pulses[0].x, snap.pulses[0].y, snap.pulses[0].radius, snap.pulses[0].force],
              },
            });
          } else {
            fx.set({
              u: {
                time_aspect_mood_splitX: [snap.time, aspect, snap.roomMood, snap.roomSplitX],
                ptrX_ptrY_quality_alpha: [snap.pointerX, snap.pointerY, this.qualityScalar, alpha],
              },
            });
          }
          activeZoneDraws.push(fx);
        }
      }

      // 2. Skip Compute + Particle Draw completely when unused (e.g. LIGHT ROOM) or before async particle compile settles
      const activeParticles = this.particlesReady ? this.computeActiveParticles(snap) : 0;
      this.lastActiveParticles = activeParticles;

      if (activeParticles > 0) {
        const sizeBoost =
          this.isCompactTouch && (wOcean > 0.05 || wSurge > 0.05 || isShatter) ? 1.24 : 1.0;

        this.simCompute.set({
          particles: this.particleBuf,
          u: {
            time_dt_speed_aspect: [snap.time, snap.dt, snap.speed, aspect],
            zoneWeights0: [wHall, wOcean, wSurge, wAfterglow],
            zoneWeights1: [wLightRoom, shatter, overdrive, wPrism],
            prismParams: prismVec,
            chronicleParams: chronicleVec,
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

        this.particleDraw.set({
          particles: this.particleBuf,
          u: {
            time_aspect_fov_speed: [snap.time, aspect, snap.fov, snap.speed],
            zoneWeights0: [wHall, wOcean, wSurge, wAfterglow],
            zoneWeights1: [wLightRoom, shatter, overdrive, sizeBoost],
            prismParams: prismVec,
            chronicleParams: chronicleVec,
            pointer: [ptrWorldX, ptrWorldY, ptrWorldVx, ptrWorldVy],
          },
        });
      }

      // 3. Adaptive HDR Bloom (completely skipped in LIGHT ROOM where bloomAmt < 0.012!)
      const shardSuppress = shatter > 0.004 && shatter < 0.96 ? 1.0 - shatter * 0.40 : 0.0;
      const prismAlignedSuppress = wPrism * snap.prismAlign * 0.85;
      const brightSuppress = Math.max(snap.lightMode, shardSuppress, wLightRoom * 0.94, prismAlignedSuppress);
      const bloomThreshold = 0.80 + brightSuppress * 0.78 + wChronicle * 0.14;
      const anamorphic =
        (1.0 - brightSuppress) * (0.28 + wSurge * 0.28 + wOcean * 0.16 + wPrism * 0.22 + wChronicle * (0.18 + snap.chronicleBoost * 0.24) + overdrive * 0.26);
      const rawBloomAmt =
        (0.42 * (1.0 - brightSuppress * 0.80) + wSurge * overdrive * 0.14 + wOcean * 0.08 + wChronicle * (0.04 + snap.chronicleBoost * 0.10) + wPrism * (1.0 - snap.prismAlign) * 0.12) *
        (1.0 - wLightRoom * 0.68);
      const runBloom = rawBloomAmt >= 0.018 && wLightRoom < 0.92;
      const bloomAmt = runBloom ? rawBloomAmt : 0.0;

      if (runBloom) {
        this.bloomHFx.set({
          srcTex: this.hdrTarget,
          samp: this.samp,
          u: {
            texel_dir: [this.hdrTarget.texelSize[0] * 1.4, this.hdrTarget.texelSize[1] * 1.4, 1.0, 0.0],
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
      }

      // 4. Final Film Composite (keep crisp text in Chronicle Theater with minimal chroma!)
      const chronicleChroma = wChronicle * (snap.chronicleMode === 0 ? 0.94 : 0.55 - snap.chronicleBoost * 0.35);
      const chromaScale =
        (1.0 - wLightRoom * 0.98) *
        (1.0 - wHall * 0.85) *
        (1.0 - wPrism * 0.98) *
        (1.0 - Math.max(0, chronicleChroma)) *
        (shatter > 0.008 && shatter < 0.96 ? 0.45 : 0.88);
      const prismColorMode = wPrism * Math.min(1.0, Math.max(0.0, (snap.prismAlign - 0.35) / 0.65));

      this.compFx.set({
        sceneTex: this.hdrTarget,
        bloomTex: runBloom ? this.bloomB : this.bloomDummy,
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

      // 5. Submit minimal GPU pass sequence (merged World+Particles into ONE TBDR tile pass!)
      let passes = 0;
      if (activeParticles > 0) {
        f.computePass((cp) => {
          cp.dispatch(this.simCompute, Math.ceil(activeParticles / WORKGROUP_SIZE));
        });
        passes += 1;
      }

      f.pass(this.hdrTarget, (p) => {
        for (const zfx of activeZoneDraws) {
          p.draw(zfx);
        }
        if (activeParticles > 0) {
          p.draw(this.particleDraw, { instances: activeParticles });
        }
      });
      passes += 1;

      if (runBloom) {
        f.pass(this.bloomA, this.bloomHFx);
        f.pass(this.bloomB, this.bloomVFx);
        passes += 2;
      }

      f.pass(this.surf, this.compFx);
      passes += 1;
      this.lastGpuPasses = passes;
    });
  }

  dispose(): void {
    if (this.disposed) return;
    this.disposed = true;
    for (const t of this.idleTimers) {
      window.clearTimeout(t);
    }
    this.idleTimers.length = 0;
    this.loopHandle?.stop();
    this.loopHandle = null;
    if (this.chronicleAtlasTex) {
      this.chronicleAtlasTex.destroy();
      this.chronicleAtlasTex = null;
    }
    this.gpu.dispose();
    try {
      this.rawDevice.destroy();
    } catch {
      // Ignore already-destroyed device
    }
  }
}
