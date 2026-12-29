import { PORTAL_ZONES, type ExhibitId, type ZoneId } from "../data/pavilion.ts";
import type { PavilionAudio } from "../engine/audio.ts";

export interface ShockPulse {
  x: number;
  y: number;
  radius: number;
  force: number;
  active: boolean;
}

export interface CrystalCore {
  x: number;
  y: number;
  vx: number;
  vy: number;
  hp: number;
  hitFlash: number;
  respawnTimer: number;
}

export interface ProjectedPortal {
  readonly index: number;
  readonly id: ExhibitId;
  readonly x: number; // 0..1 screen x
  readonly y: number; // 0..1 screen y
  readonly widthPx: number;
  readonly heightPx: number;
  readonly visible: boolean;
  readonly hovered: boolean;
}

export interface SpecimenTagState {
  readonly visible: boolean;
  readonly opacity: number;
  readonly x: number; // 0..1
  readonly y: number; // 0..1
}

export interface PavilionSnapshot {
  readonly time: number;
  readonly dt: number;
  readonly activeZone: ZoneId;
  readonly pendingZone: ZoneId | null;
  readonly isShattering: boolean;
  readonly shatter: number;
  readonly lightMode: number; // 1 = bright sunlit MAIN HALL, 0 = dark immersive exhibits
  readonly speed: number;
  readonly fov: number;
  readonly camPos: readonly [number, number, number];
  readonly camYaw: number;
  readonly camPitch: number;
  readonly zoneWeights0: readonly [number, number, number, number]; // hall, ocean, surge, afterglow
  readonly zoneWeights1: readonly [number, number, number, number]; // lightroom, shatter, hoverIdx, overdrive
  readonly hoverPortalIdx: number;
  readonly pointerX: number;
  readonly pointerY: number;
  readonly pointerVx: number;
  readonly pointerVy: number;
  readonly pulses: readonly [ShockPulse, ShockPulse];
  readonly crystalCores: readonly CrystalCore[];
  readonly surgeScore: number;
  readonly surgeCombo: number;
  readonly surgeOverdrive: number;
  readonly roomMood: number; // 0 = Daylight, 1 = 2550K Night
  readonly roomNightTarget: boolean;
  readonly roomSplitX: number;
  readonly mapOpen: boolean;
  readonly soundEnabled: boolean;
  readonly projectedPortals: readonly ProjectedPortal[];
  readonly specimenTag: SpecimenTagState;
}

const HALL_SPAWN_POS: readonly [number, number, number] = [0.0, 1.56, 3.85];
const HALL_FOV_RAD = 1.02;

function clamp(v: number, lo: number, hi: number): number {
  return Math.max(lo, Math.min(hi, v));
}

function lerp(a: number, b: number, t: number): number {
  return a + (b - a) * t;
}

function smoothstep(edge0: number, edge1: number, x: number): number {
  const t = clamp((x - edge0) / Math.max(edge1 - edge0, 1e-5), 0, 1);
  return t * t * (3 - 2 * t);
}

export class PavilionStore {
  private readonly audio: PavilionAudio;

  private time = 0;
  private activeZone: ZoneId = "hall";
  private pendingZone: ZoneId | null = null;
  private transitionPhase: "idle" | "walk_to_portal" | "shatter" | "return_hall" = "idle";
  private transitionT = 0;

  // Hall first-person camera state
  private camPos: [number, number, number] = [...HALL_SPAWN_POS];
  private camStartPos: [number, number, number] = [...HALL_SPAWN_POS];
  private camTargetPos: [number, number, number] = [...HALL_SPAWN_POS];
  private baseYaw = 0;
  private basePitch = -0.02;
  private camStartYaw = 0;
  private camTargetYaw = 0;
  private camYaw = 0;
  private camPitch = -0.02;
  private fov = HALL_FOV_RAD;

  // Movement keys
  private readonly keysDown = new Set<string>();
  private isDraggingHall = false;
  private isDraggingSplit = false;
  private lastDragX = 0;
  private lastDragY = 0;

  // Blended zone weights
  private wHall = 1;
  private wOcean = 0;
  private wSurge = 0;
  private wAfterglow = 0;
  private wLightRoom = 0;
  private shatter = 0;
  private frozenShatter: number | null = null;

  // Pointer & hover
  private pointerX = 0.5;
  private pointerY = 0.5;
  private smoothPtrX = 0.5;
  private smoothPtrY = 0.5;
  private pointerVx = 0;
  private pointerVy = 0;
  private hoverPortalIdx = -1;

  // Pulses (Ocean caustic wave + Surge shockwave + Afterglow wave)
  private readonly pulses: [ShockPulse, ShockPulse] = [
    { x: 0.5, y: 0.5, radius: 0, force: 0, active: false },
    { x: 0.5, y: 0.5, radius: 0, force: 0, active: false },
  ];
  private nextPulseSlot = 0;

  // ZONE 01: DIVE TO BLUE specimen callout timer
  private specimenTimer = 5.5;
  private specimenX = 0.46;
  private specimenY = 0.30;

  // ZONE 02: 32K SURGE game state
  private readonly crystalCores: CrystalCore[] = [];
  private surgeScore = 0;
  private surgeCombo = 0;
  private surgeComboTimer = 0;
  private surgeOverdrive = 0;

  // ZONE 04: LIGHT ROOM state
  private roomNightTarget = true;
  private roomMood = 1.0;
  private roomSplitX = 0.44;

  // Overlay
  private mapOpen = false;
  private lastProjectedPortals: ProjectedPortal[] = [];

  constructor(audio: PavilionAudio) {
    this.audio = audio;
    this.initCrystalCores();
  }

  private initCrystalCores(): void {
    this.crystalCores.length = 0;
    const seeds: readonly [number, number][] = [
      [0.24, 0.30],
      [0.76, 0.30],
      [0.28, 0.70],
      [0.74, 0.68],
      [0.50, 0.24],
      [0.50, 0.76],
    ];
    for (let i = 0; i < 6; i += 1) {
      const [sx, sy] = seeds[i];
      const ang = i * 1.15 + 0.4;
      this.crystalCores.push({
        x: sx,
        y: sy,
        vx: Math.cos(ang) * 0.055,
        vy: Math.sin(ang) * 0.045,
        hp: i < 5 ? 1.0 : 0.0,
        hitFlash: 0,
        respawnTimer: i < 5 ? 0 : 1.4,
      });
    }
  }

  setKey(code: string, down: boolean): void {
    if (down) {
      this.keysDown.add(code);
    } else {
      this.keysDown.delete(code);
    }
  }

  toggleMap(force?: boolean): void {
    this.mapOpen = typeof force === "boolean" ? force : !this.mapOpen;
  }

  toggleRoomLight(): void {
    this.roomNightTarget = !this.roomNightTarget;
  }

  toggleSound(): boolean {
    return this.audio.toggle();
  }

  enterZone(zone: ExhibitId, immediate = false): void {
    this.mapOpen = false;
    this.frozenShatter = null;
    const spec = PORTAL_ZONES.find((z) => z.id === zone);
    if (!spec) return;

    if (immediate) {
      this.activeZone = zone;
      this.pendingZone = null;
      this.transitionPhase = "idle";
      this.transitionT = 0;
      this.shatter = 0;
      this.wHall = 0;
      this.wOcean = zone === "ocean" ? 1 : 0;
      this.wSurge = zone === "surge" ? 1 : 0;
      this.wAfterglow = zone === "afterglow" ? 1 : 0;
      this.wLightRoom = zone === "lightroom" ? 1 : 0;
      if (zone === "ocean") {
        this.specimenTimer = 6.5;
      }
      return;
    }

    if (this.activeZone === zone && this.transitionPhase === "idle") {
      return;
    }

    this.pendingZone = zone;

    if (this.activeZone !== "hall") {
      // Teleport cleanly between exhibits (or trigger shatter if jumping to Surge)
      if (zone === "surge") {
        this.activeZone = "surge";
        this.transitionPhase = "shatter";
        this.transitionT = 0;
        this.shatter = 0.02;
        this.wHall = 0;
        this.wOcean = 0;
        this.wSurge = 1;
        this.wAfterglow = 0;
        this.wLightRoom = 0;
        this.audio.playShatter();
        this.firePulse(0.5, 0.5, 1.15);
      } else {
        this.enterZone(zone, true);
        this.audio.playPortalEnter(spec.index);
      }
      return;
    }

    // Starting from MAIN HALL: walk & zoom smoothly straight into the clicked 3D portal!
    this.camStartPos = [...this.camPos];
    this.camStartYaw = this.camYaw;
    const [px, py, pz] = spec.worldPos;
    const dx = px - this.camPos[0];
    const dz = pz - this.camPos[2];
    this.camTargetYaw = Math.atan2(dx, -dz);
    // Walk right up to the portal threshold
    const stopBack = zone === "surge" ? 1.15 : 0.42;
    const dist = Math.hypot(dx, dz) + 1e-4;
    this.camTargetPos = [
      px - (dx / dist) * stopBack,
      py,
      pz - (dz / dist) * stopBack,
    ];
    this.transitionPhase = "walk_to_portal";
    this.transitionT = 0;
    this.audio.playPortalEnter(spec.index);
  }

  returnToHall(immediate = false): void {
    this.mapOpen = false;
    this.frozenShatter = null;
    if (this.activeZone === "hall" && this.transitionPhase === "idle") {
      return;
    }
    this.camPos = [...HALL_SPAWN_POS];
    this.baseYaw = 0;
    this.basePitch = -0.02;
    this.camYaw = 0;
    this.camPitch = -0.02;
    this.shatter = 0;

    if (immediate) {
      this.activeZone = "hall";
      this.pendingZone = null;
      this.transitionPhase = "idle";
      this.transitionT = 0;
      this.wHall = 1;
      this.wOcean = 0;
      this.wSurge = 0;
      this.wAfterglow = 0;
      this.wLightRoom = 0;
      return;
    }

    this.pendingZone = "hall";
    this.transitionPhase = "return_hall";
    this.transitionT = 0;
    this.audio.playReturnHall();
  }

  /**
   * Used for deterministic visual inspection of the mid-shatter Voronoi crystal frame.
   */
  setDebugShatter(amount: number | null): void {
    if (amount === null) {
      this.frozenShatter = null;
      return;
    }
    this.mapOpen = false;
    this.activeZone = "surge";
    this.pendingZone = null;
    this.transitionPhase = "idle";
    this.wHall = 0;
    this.wOcean = 0;
    this.wSurge = 1;
    this.wAfterglow = 0;
    this.wLightRoom = 0;
    this.frozenShatter = clamp(amount, 0, 1);
    this.shatter = this.frozenShatter;
    this.firePulse(0.5, 0.5, 1.0);
  }

  handlePointerMove(nx: number, ny: number): void {
    this.pointerX = clamp(nx, 0, 1);
    this.pointerY = clamp(ny, 0, 1);

    if (this.isDraggingSplit && this.activeZone === "lightroom") {
      this.roomSplitX = clamp(nx, 0.08, 0.92);
      return;
    }

    if (this.isDraggingHall && this.activeZone === "hall" && this.transitionPhase === "idle") {
      const dx = nx - this.lastDragX;
      const dy = ny - this.lastDragY;
      this.baseYaw = clamp(this.baseYaw - dx * 1.65, -0.78, 0.78);
      this.basePitch = clamp(this.basePitch - dy * 0.95, -0.26, 0.34);
      this.lastDragX = nx;
      this.lastDragY = ny;
    }
  }

  handlePointerDown(nx: number, ny: number): void {
    this.pointerX = clamp(nx, 0, 1);
    this.pointerY = clamp(ny, 0, 1);
    this.lastDragX = this.pointerX;
    this.lastDragY = this.pointerY;

    if (this.mapOpen) return;

    if (this.activeZone === "lightroom") {
      this.isDraggingSplit = true;
      this.roomSplitX = clamp(nx, 0.08, 0.92);
      return;
    }

    if (this.activeZone === "hall" && this.transitionPhase === "idle") {
      // Check if clicking directly on any projected 3D portal
      const hitPortal = this.hitTestPortal(this.pointerX, this.pointerY);
      if (hitPortal) {
        this.enterZone(hitPortal.id);
        return;
      }
      this.isDraggingHall = true;
      return;
    }

    if (this.activeZone === "ocean") {
      this.firePulse(this.pointerX, this.pointerY, 1.05);
      this.audio.playOceanRipple();
      // Reveal Wonderia-style specimen callout gracefully above the hero sea turtle
      this.specimenTimer = 8.0;
      this.specimenX = clamp(this.pointerX * 0.25 + 0.46 * 0.75, 0.24, 0.72);
      this.specimenY = clamp(this.pointerY * 0.20 + 0.30 * 0.80, 0.22, 0.46);
      return;
    }

    if (this.activeZone === "surge") {
      this.fireSurgePulse(this.pointerX, this.pointerY);
      return;
    }

    if (this.activeZone === "afterglow") {
      this.firePulse(this.pointerX, this.pointerY, 1.0);
      this.audio.playOceanRipple();
    }
  }

  handlePointerUp(): void {
    this.isDraggingHall = false;
    this.isDraggingSplit = false;
  }

  triggerSpaceAction(): void {
    if (this.mapOpen) return;
    if (this.activeZone === "surge") {
      this.fireSurgePulse(this.smoothPtrX, this.smoothPtrY);
    } else if (this.activeZone === "ocean") {
      this.firePulse(0.48, 0.48, 1.15);
      this.audio.playOceanRipple();
      this.specimenTimer = 8.0;
    } else if (this.activeZone === "afterglow") {
      this.firePulse(this.smoothPtrX, this.smoothPtrY, 1.0);
    }
  }

  private firePulse(x: number, y: number, force: number): void {
    const slot = this.pulses[this.nextPulseSlot];
    this.nextPulseSlot = (this.nextPulseSlot + 1) % 2;
    slot.x = x;
    slot.y = y;
    slot.radius = 0.015;
    slot.force = force;
    slot.active = true;
  }

  private fireSurgePulse(x: number, y: number): void {
    const isOd = this.surgeOverdrive > 0.72;
    this.firePulse(x, y, isOd ? 1.55 : 1.15);
    this.audio.playPulse(isOd);
  }

  private hitTestPortal(nx: number, ny: number): ProjectedPortal | null {
    for (const p of this.lastProjectedPortals) {
      if (!p.visible) continue;
      // Generous normalized portal aperture hit-box matching 3D screen
      const hw = p.widthPx / Math.max(1, window.innerWidth) * 0.54;
      const hh = p.heightPx / Math.max(1, window.innerHeight) * 0.56;
      if (Math.abs(nx - p.x) <= hw && Math.abs(ny - p.y) <= hh) {
        return p;
      }
    }
    return null;
  }

  private projectPortals(aspect: number, viewW: number, viewH: number): ProjectedPortal[] {
    if (this.wHall < 0.25) {
      return [];
    }
    const cy = Math.cos(this.camYaw);
    const sy = Math.sin(this.camYaw);
    const cp = Math.cos(this.camPitch);
    const sp = Math.sin(this.camPitch);

    // Must match renderMainHall() in src/shaders/zone-hall.wgsl!
    const fwd: [number, number, number] = [sy * cp, sp, -cy * cp];
    const right: [number, number, number] = [cy, 0, sy];
    // up = cross(right, fwd)
    const up: [number, number, number] = [
      right[1] * fwd[2] - right[2] * fwd[1],
      right[2] * fwd[0] - right[0] * fwd[2],
      right[0] * fwd[1] - right[1] * fwd[0],
    ];
    const tanHalfFov = Math.tan(this.fov * 0.5);

    const out: ProjectedPortal[] = [];
    for (const spec of PORTAL_ZONES) {
      const dx = spec.worldPos[0] - this.camPos[0];
      const dy = spec.worldPos[1] - this.camPos[1];
      const dz = spec.worldPos[2] - this.camPos[2];

      const zCam = dx * fwd[0] + dy * fwd[1] + dz * fwd[2];
      if (zCam <= 0.35) {
        out.push({
          index: spec.index,
          id: spec.id,
          x: -1,
          y: -1,
          widthPx: 0,
          heightPx: 0,
          visible: false,
          hovered: false,
        });
        continue;
      }

      const xCam = dx * right[0] + dy * right[1] + dz * right[2];
      const yCam = dx * up[0] + dy * up[1] + dz * up[2];

      const ndcX = xCam / (zCam * aspect * tanHalfFov);
      const ndcY = yCam / (zCam * tanHalfFov);
      const sx = ndcX * 0.5 + 0.5;
      const sy2 = 0.5 - ndcY * 0.5;

      const projH = (spec.halfHeight * 2) / (zCam * tanHalfFov) * 0.5 * viewH;
      const projW = (spec.halfWidth * 2 * Math.cos(spec.yaw)) / (zCam * aspect * tanHalfFov) * 0.5 * viewW;
      const visible = sx > -0.15 && sx < 1.15 && sy2 > -0.15 && sy2 < 1.15;

      out.push({
        index: spec.index,
        id: spec.id,
        x: sx,
        y: sy2,
        widthPx: Math.max(80, projW),
        heightPx: Math.max(120, projH),
        visible,
        hovered: false,
      });
    }

    // Update hover state
    let nextHover = -1;
    if (this.activeZone === "hall" && this.transitionPhase === "idle" && !this.mapOpen) {
      for (const p of out) {
        if (!p.visible) continue;
        const hw = (p.widthPx / Math.max(1, viewW)) * 0.54;
        const hh = (p.heightPx / Math.max(1, viewH)) * 0.56;
        if (Math.abs(this.pointerX - p.x) <= hw && Math.abs(this.pointerY - p.y) <= hh) {
          nextHover = p.index;
          break;
        }
      }
    }
    this.hoverPortalIdx = nextHover;
    return out.map((p) => ({ ...p, hovered: p.index === nextHover }));
  }

  tick(dt: number, viewW: number, viewH: number): PavilionSnapshot {
    this.time += dt;
    const aspect = viewW / Math.max(1, viewH);

    // Smooth pointer & velocity
    const prevX = this.smoothPtrX;
    const prevY = this.smoothPtrY;
    const ptrAlpha = 1 - Math.exp(-dt * 12);
    this.smoothPtrX += (this.pointerX - this.smoothPtrX) * ptrAlpha;
    this.smoothPtrY += (this.pointerY - this.smoothPtrY) * ptrAlpha;
    this.pointerVx = (this.smoothPtrX - prevX) / Math.max(dt, 0.001);
    this.pointerVy = (this.smoothPtrY - prevY) / Math.max(dt, 0.001);

    let speed = 0.16;

    // 1. Update hall exploration / transitions
    if (this.frozenShatter !== null) {
      this.shatter = this.frozenShatter;
      speed = 1.65;
    } else if (this.transitionPhase === "idle") {
      if (this.activeZone === "hall") {
        // First-person WASD / Arrow walking in the atrium
        const moveSpeed = 2.45 * dt;
        const fwdX = Math.sin(this.baseYaw);
        const fwdZ = -Math.cos(this.baseYaw);
        const rightX = Math.cos(this.baseYaw);
        const rightZ = Math.sin(this.baseYaw);

        let mx = 0;
        let mz = 0;
        if (this.keysDown.has("KeyW") || this.keysDown.has("ArrowUp")) {
          mx += fwdX;
          mz += fwdZ;
        }
        if (this.keysDown.has("KeyS") || this.keysDown.has("ArrowDown")) {
          mx -= fwdX;
          mz -= fwdZ;
        }
        if (this.keysDown.has("KeyD") || this.keysDown.has("ArrowRight")) {
          mx += rightX;
          mz += rightZ;
        }
        if (this.keysDown.has("KeyA") || this.keysDown.has("ArrowLeft")) {
          mx -= rightX;
          mz -= rightZ;
        }
        const mLen = Math.hypot(mx, mz);
        if (mLen > 0.001) {
          this.camPos[0] = clamp(this.camPos[0] + (mx / mLen) * moveSpeed, -3.1, 3.1);
          this.camPos[2] = clamp(this.camPos[2] + (mz / mLen) * moveSpeed, -0.75, 4.35);
          speed = 0.6;
        }

        // Subtle pointer parallax on top of drag look
        const parallaxYaw = (this.smoothPtrX - 0.5) * 0.12;
        const parallaxPitch = (0.5 - this.smoothPtrY) * 0.06;
        const targetYaw = clamp(this.baseYaw + parallaxYaw, -0.9, 0.9);
        const targetPitch = clamp(this.basePitch + parallaxPitch, -0.32, 0.38);
        this.camYaw = lerp(this.camYaw, targetYaw, 1 - Math.exp(-dt * 8));
        this.camPitch = lerp(this.camPitch, targetPitch, 1 - Math.exp(-dt * 8));
        this.fov = lerp(this.fov, HALL_FOV_RAD, 1 - Math.exp(-dt * 7));
      }
    } else if (this.transitionPhase === "walk_to_portal" && this.pendingZone) {
      const targetIsSurge = this.pendingZone === "surge";
      const dur = targetIsSurge ? 0.34 : 0.68;
      this.transitionT = Math.min(1, this.transitionT + dt / dur);
      const ease = smoothstep(0, 1, this.transitionT);
      this.camPos[0] = lerp(this.camStartPos[0], this.camTargetPos[0], ease);
      this.camPos[1] = lerp(this.camStartPos[1], this.camTargetPos[1], ease);
      this.camPos[2] = lerp(this.camStartPos[2], this.camTargetPos[2], ease);
      this.camYaw = lerp(this.camStartYaw, this.camTargetYaw, ease);
      this.camPitch = lerp(this.camPitch, 0.0, ease);
      this.fov = lerp(HALL_FOV_RAD, targetIsSurge ? 1.12 : 1.24, ease);
      speed = 1.45;

      if (!targetIsSurge) {
        const blend = smoothstep(0.45, 1.0, this.transitionT);
        this.wHall = 1 - blend;
        this.wOcean = this.pendingZone === "ocean" ? blend : 0;
        this.wSurge = 0;
        this.wAfterglow = this.pendingZone === "afterglow" ? blend : 0;
        this.wLightRoom = this.pendingZone === "lightroom" ? blend : 0;
      }

      if (this.transitionT >= 1) {
        if (targetIsSurge) {
          // Trigger Voronoi 3D Glass Shatter into 32K SURGE!
          this.activeZone = "surge";
          this.transitionPhase = "shatter";
          this.transitionT = 0;
          this.shatter = 0.02;
          this.wHall = 0;
          this.wOcean = 0;
          this.wSurge = 1;
          this.wAfterglow = 0;
          this.wLightRoom = 0;
          this.audio.playShatter();
          this.firePulse(0.5, 0.5, 1.25);
        } else {
          this.activeZone = this.pendingZone;
          this.pendingZone = null;
          this.transitionPhase = "idle";
          this.transitionT = 0;
          this.wHall = 0;
          this.wOcean = this.activeZone === "ocean" ? 1 : 0;
          this.wAfterglow = this.activeZone === "afterglow" ? 1 : 0;
          this.wLightRoom = this.activeZone === "lightroom" ? 1 : 0;
          if (this.activeZone === "ocean") {
            this.specimenTimer = 6.5;
          }
        }
      }
    } else if (this.transitionPhase === "shatter") {
      this.transitionT = Math.min(1, this.transitionT + dt / 1.18);
      this.shatter = smoothstep(0, 1, this.transitionT);
      this.fov = lerp(1.16, 1.02, this.shatter);
      speed = 1.85 * (1 - this.shatter * 0.5);
      if (this.transitionT >= 1) {
        this.shatter = 0;
        this.pendingZone = null;
        this.transitionPhase = "idle";
        this.transitionT = 0;
      }
    } else if (this.transitionPhase === "return_hall") {
      this.transitionT = Math.min(1, this.transitionT + dt / 0.45);
      const blend = smoothstep(0, 1, this.transitionT);
      this.wHall = blend;
      this.wOcean *= 1 - blend;
      this.wSurge *= 1 - blend;
      this.wAfterglow *= 1 - blend;
      this.wLightRoom *= 1 - blend;
      if (this.transitionT >= 1) {
        this.activeZone = "hall";
        this.pendingZone = null;
        this.transitionPhase = "idle";
        this.transitionT = 0;
        this.wHall = 1;
        this.wOcean = 0;
        this.wSurge = 0;
        this.wAfterglow = 0;
        this.wLightRoom = 0;
      }
    }

    // 2. Update active pulses
    for (const p of this.pulses) {
      if (!p.active) continue;
      p.radius += dt * (this.wOcean > 0.5 ? 0.52 : 0.82);
      p.force *= Math.exp(-dt * 2.4);
      if (p.force < 0.015 || p.radius > 1.35) {
        p.active = false;
        p.force = 0;
      }
    }

    // 3. Update ZONE 01 specimen callout timer
    if (this.wOcean > 0.5 && this.specimenTimer > 0) {
      this.specimenTimer = Math.max(0, this.specimenTimer - dt);
    }

    // 4. Update ZONE 02 (32K SURGE) crystal cores & combo
    if (this.wSurge > 0.4) {
      if (this.surgeComboTimer > 0) {
        this.surgeComboTimer -= dt;
        if (this.surgeComboTimer <= 0) {
          this.surgeCombo = 0;
        }
      }
      this.surgeOverdrive = Math.max(0, this.surgeOverdrive - dt * 0.08);
      if (this.surgeOverdrive > 0.5) {
        speed = Math.max(speed, 0.85);
      }

      for (const c of this.crystalCores) {
        c.hitFlash = Math.max(0, c.hitFlash - dt * 3.8);
        if (c.hp <= 0) {
          c.respawnTimer -= dt;
          if (c.respawnTimer <= 0) {
            const ang = Math.random() * Math.PI * 2;
            const rad = 0.24 + Math.random() * 0.16;
            c.x = clamp(0.5 + Math.cos(ang) * rad, 0.16, 0.84);
            c.y = clamp(0.5 + Math.sin(ang) * rad, 0.18, 0.82);
            c.vx = -Math.sin(ang) * 0.06;
            c.vy = Math.cos(ang) * 0.05;
            c.hp = 1.0;
            c.hitFlash = 0.5;
          }
          continue;
        }

        // Gentle orbital drift inside arena
        c.x += c.vx * dt;
        c.y += c.vy * dt;
        if (c.x < 0.14 || c.x > 0.86) c.vx = -c.vx;
        if (c.y < 0.16 || c.y > 0.84) c.vy = -c.vy;
        c.x = clamp(c.x, 0.14, 0.86);
        c.y = clamp(c.y, 0.16, 0.84);

        // Check pulse shockwave hits!
        for (const p of this.pulses) {
          if (!p.active || p.force < 0.18) continue;
          const dist = Math.hypot((c.x - p.x) * aspect, c.y - p.y);
          if (Math.abs(dist - p.radius) < 0.065) {
            c.hp = Math.max(0, c.hp - dt * 4.8 * p.force);
            c.hitFlash = 1.0;
            if (c.hp <= 0) {
              this.surgeCombo += 1;
              this.surgeComboTimer = 4.2;
              this.surgeScore += 150 * this.surgeCombo;
              this.surgeOverdrive = clamp(this.surgeOverdrive + 0.26, 0, 1);
              c.respawnTimer = 1.35;
              this.audio.playCoreBreak(this.surgeCombo);
            }
          }
        }
      }
    }

    // 5. Smooth Light Room Day <-> 2550K Night mood
    const targetMood = this.roomNightTarget ? 1.0 : 0.0;
    this.roomMood += (targetMood - this.roomMood) * (1 - Math.exp(-dt * 4.5));

    // 6. Project 3D hall portals to 2D screen coordinates
    this.lastProjectedPortals = this.projectPortals(aspect, viewW, viewH);

    const isShattering = this.shatter > 0.004 && this.shatter < 0.992;
    const lightMode = this.wHall * (1 - (isShattering ? 1 : 0));

    return {
      time: this.time,
      dt,
      activeZone: this.activeZone,
      pendingZone: this.pendingZone,
      isShattering,
      shatter: this.shatter,
      lightMode,
      speed,
      fov: this.fov,
      camPos: [this.camPos[0], this.camPos[1], this.camPos[2]],
      camYaw: this.camYaw,
      camPitch: this.camPitch,
      zoneWeights0: [this.wHall, this.wOcean, this.wSurge, this.wAfterglow],
      zoneWeights1: [this.wLightRoom, this.shatter, this.hoverPortalIdx, this.surgeOverdrive],
      hoverPortalIdx: this.hoverPortalIdx,
      pointerX: this.smoothPtrX,
      pointerY: this.smoothPtrY,
      pointerVx: this.pointerVx,
      pointerVy: this.pointerVy,
      pulses: this.pulses,
      crystalCores: this.crystalCores,
      surgeScore: this.surgeScore,
      surgeCombo: this.surgeCombo,
      surgeOverdrive: this.surgeOverdrive,
      roomMood: this.roomMood,
      roomNightTarget: this.roomNightTarget,
      roomSplitX: this.roomSplitX,
      mapOpen: this.mapOpen,
      soundEnabled: this.audio.isEnabled,
      projectedPortals: this.lastProjectedPortals,
      specimenTag: {
        visible: this.wOcean > 0.7 && this.specimenTimer > 0.05 && !this.mapOpen,
        opacity: clamp(this.specimenTimer / 1.2, 0, 1),
        x: this.specimenX,
        y: this.specimenY,
      },
    };
  }
}
