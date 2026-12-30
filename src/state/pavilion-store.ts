import {
  CHRONICLE_ERAS,
  PORTAL_ZONES,
  type ChronicleMode,
  type ExhibitId,
  type ZoneId,
} from "../data/pavilion.ts";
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
  readonly prismWeight: number;
  readonly prismYaw: number;
  readonly prismPitch: number;
  readonly prismAlign: number;
  readonly prismAligned: boolean;
  readonly hasWalkedInHall: boolean;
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
  readonly chronicleWeight: number;
  readonly chronicleMode: ChronicleMode;
  readonly chronicleYaw: number;
  readonly chroniclePitch: number;
  readonly chronicleFov: number;
  readonly chronicleFocusCol: number;
  readonly chronicleFocusTier: number;
  readonly chronicleFocusBlend: number;
  readonly chronicleBoost: number;
  readonly chronicleCoasterS: number;
  readonly chronicleCoasterKmh: number;
  readonly chronicleCoasterG: number;
  readonly chronicleDiveDepth: number;
  readonly chronicleDiveMps: number;
  readonly chronicleArchFlash: number;
  readonly chronicleScrollAccum: number;
  readonly chronicleEraLabel: string;
  readonly mapOpen: boolean;
  readonly soundEnabled: boolean;
  readonly projectedPortals: readonly ProjectedPortal[];
}

const HALL_SPAWN_POS: readonly [number, number, number] = [0.0, 1.62, 5.45];
const OCEAN_SPAWN_POS: readonly [number, number, number] = [0.0, 0.20, 0.92];
const HALL_FOV_RAD = 1.06;
const PRISM_INIT_YAW = 0.64;
const PRISM_INIT_PITCH = 0.22;
const CHRONICLE_ARCH_SPACING = 26.0;
const CHRONICLE_DIVE_ERA_SPAN = 16.0;

function clamp(v: number, lo: number, hi: number): number {
  return Math.max(lo, Math.min(hi, v));
}

function hallBaseFov(aspect: number): number {
  if (aspect >= 1.0) return HALL_FOV_RAD;
  const desiredTan = clamp(0.45 / Math.max(aspect, 0.32), Math.tan(HALL_FOV_RAD * 0.5), 0.98);
  return 2 * Math.atan(desiredTan);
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
  // Start inside flagship PRISM ARUPAKA experience!
  private activeZone: ZoneId = "prism";
  private pendingZone: ZoneId | null = null;
  private transitionPhase: "idle" | "walk_to_portal" | "shatter" | "return_hall" | "fade_zone" = "idle";
  private transitionT = 0;

  // First-person camera state (shared between MAIN HALL walkthrough & DIVE TO BLUE free-swim)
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
  private walkBobPhase = 0;
  private hasWalkedInHall = false;

  // PRISM ARUPAKA interactive RGB optical alignment state
  private prismYaw = PRISM_INIT_YAW;
  private prismPitch = PRISM_INIT_PITCH;
  private prismTargetYaw = PRISM_INIT_YAW;
  private prismTargetPitch = PRISM_INIT_PITCH;
  private prismAlign = 0;
  private prismAligned = false;
  private prismLockCooldown = 0;

  // Movement & pointer drag state
  private readonly keysDown = new Set<string>();
  private isDraggingView = false;
  private isDraggingSplit = false;
  private isDraggingSurge = false;
  private dragMoved = false;
  private lastDragX = 0;
  private lastDragY = 0;
  private downClientX = 0;
  private downClientY = 0;
  private downPointerType = "mouse";
  private lastPointerType = "mouse";
  private lastAspect = 1.6;

  // Blended zone weights
  private wPrism = 1;
  private wHall = 0;
  private wOcean = 0;
  private wSurge = 0;
  private wAfterglow = 0;
  private wLightRoom = 0;
  private wChronicle = 0;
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

  // Pulses (Prism lock pulse + Ocean caustic wave + Surge shockwave + Afterglow wave)
  private readonly pulses: [ShockPulse, ShockPulse] = [
    { x: 0.5, y: 0.5, radius: 0, force: 0, active: false },
    { x: 0.5, y: 0.5, radius: 0, force: 0, active: false },
  ];
  private nextPulseSlot = 0;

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

  // ZONE 05: CHRONICLE state (360° Theater / Rail Coaster / Cylinder Dive)
  private chronicleMode: ChronicleMode = 0;
  private chronicleYaw = 0.14;
  private chroniclePitch = 0.04;
  private chronicleTargetYaw = 0.14;
  private chronicleTargetPitch = 0.04;
  private chronicleFov = 1.08;
  private chronicleFocusCol = -1;
  private chronicleFocusTier = 1;
  private chronicleFocusBlend = 0;
  private chronicleScrollAccum = 0;
  private chronicleBoost = 0;
  private chroniclePointerHold = false;
  private chronicleManualBoost = false;
  private chronicleCoasterS = 14.0;
  private chronicleCoasterKmh = 98;
  private chronicleCoasterG = 1.1;
  private chronicleDiveDepth = 4.0;
  private chronicleDiveMps = 1.4;
  private chronicleArchFlash = 0;
  private chronicleLastArchIdx = 0;
  private chronicleLastDiveBand = 0;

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
    if (this.mapOpen) {
      this.clearTouchMoveKeys();
    }
  }

  private clearTouchMoveKeys(): void {
    this.keysDown.delete("TouchForward");
    this.keysDown.delete("TouchBackward");
  }

  toggleRoomLight(): void {
    this.roomNightTarget = !this.roomNightTarget;
  }

  setChronicleMode(mode: ChronicleMode): void {
    if (this.chronicleMode === mode) return;
    this.chronicleMode = mode;
    this.chronicleFocusCol = -1;
    this.chronicleFocusBlend = 0;
    this.chroniclePointerHold = false;
    this.chronicleBoost = 0;
    if (mode === 0) {
      this.chronicleTargetYaw = 0.14;
      this.chronicleTargetPitch = 0.04;
    } else if (mode === 1) {
      this.chronicleYaw = 0;
      this.chroniclePitch = 0;
      this.chronicleTargetYaw = 0;
      this.chronicleTargetPitch = 0;
      this.chronicleCoasterS = 15.5;
      this.chronicleLastArchIdx = Math.floor(this.chronicleCoasterS / CHRONICLE_ARCH_SPACING);
    } else {
      this.chronicleTargetYaw = 0.22;
      this.chronicleTargetPitch = -0.10;
      this.chronicleDiveDepth = 4.5;
      this.chronicleLastDiveBand = Math.floor(this.chronicleDiveDepth / CHRONICLE_DIVE_ERA_SPAN);
    }
    this.firePulse(0.5, 0.5, 0.85);
    this.audio.playChronicleSwitch(mode);
  }

  setChronicleFocus(col: number, tier = 1): void {
    if (col < 0) {
      this.chronicleFocusCol = -1;
      return;
    }
    this.chronicleFocusCol = ((col % 12) + 12) % 12;
    this.chronicleFocusTier = clamp(Math.round(tier), 0, 2);
    this.chronicleFocusBlend = 1.0;
  }

  setChronicleView(yaw: number, pitch: number): void {
    this.chronicleYaw = yaw;
    this.chronicleTargetYaw = yaw;
    this.chroniclePitch = clamp(pitch, -0.78, 0.78);
    this.chronicleTargetPitch = this.chroniclePitch;
  }

  setChronicleBoost(active: boolean): void {
    this.chronicleManualBoost = active;
    if (active) {
      this.chronicleBoost = Math.max(this.chronicleBoost, 0.85);
    }
  }

  setChronicleProgress(coasterS?: number, diveDepth?: number): void {
    if (typeof coasterS === "number" && Number.isFinite(coasterS)) {
      this.chronicleCoasterS = coasterS;
      this.chronicleLastArchIdx = Math.floor(coasterS / CHRONICLE_ARCH_SPACING);
    }
    if (typeof diveDepth === "number" && Number.isFinite(diveDepth)) {
      this.chronicleDiveDepth = diveDepth;
      this.chronicleLastDiveBand = Math.floor(diveDepth / CHRONICLE_DIVE_ERA_SPAN);
    }
  }

  toggleSound(): boolean {
    return this.audio.toggle();
  }

  /**
   * Deterministic angle setter for PRISM ARUPAKA (used by verification and replay reset).
   */
  setPrismAngle(yaw: number, pitch: number): void {
    this.prismYaw = clamp(yaw, -1.25, 1.25);
    this.prismPitch = clamp(pitch, -0.68, 0.68);
    this.prismTargetYaw = this.prismYaw;
    this.prismTargetPitch = this.prismPitch;
    const err = Math.hypot(this.prismYaw, this.prismPitch);
    if (err < 0.025) {
      this.prismYaw = 0;
      this.prismPitch = 0;
      this.prismTargetYaw = 0;
      this.prismTargetPitch = 0;
      this.prismAlign = 1.0;
      if (!this.prismAligned) {
        this.prismAligned = true;
        this.firePulse(0.5, 0.5, 0.95);
      }
    } else {
      this.prismAligned = false;
      this.prismAlign = clamp(1.0 - Math.hypot(this.prismYaw / 0.78, this.prismPitch / 0.52), 0, 1);
    }
  }

  private resetZoneCamera(zone: ZoneId): void {
    if (zone === "hall") {
      this.camPos = [...HALL_SPAWN_POS];
      this.baseYaw = 0;
      this.basePitch = -0.02;
      this.camYaw = 0;
      this.camPitch = -0.02;
      this.fov = hallBaseFov(this.lastAspect);
    } else if (zone === "ocean") {
      this.camPos = [...OCEAN_SPAWN_POS];
      this.baseYaw = 0;
      this.basePitch = 0.01;
      this.camYaw = 0;
      this.camPitch = 0.01;
    } else if (zone === "prism") {
      this.prismYaw = PRISM_INIT_YAW;
      this.prismPitch = PRISM_INIT_PITCH;
      this.prismTargetYaw = PRISM_INIT_YAW;
      this.prismTargetPitch = PRISM_INIT_PITCH;
      this.prismAligned = false;
      this.prismAlign = 0;
      this.prismLockCooldown = 0;
    } else if (zone === "chronicle") {
      this.chronicleFocusCol = -1;
      this.chronicleFocusBlend = 0;
      this.chroniclePointerHold = false;
      this.chronicleManualBoost = false;
      this.chronicleBoost = 0;
      this.chronicleArchFlash = 0;
      if (this.chronicleMode === 0) {
        this.chronicleYaw = 0.14;
        this.chroniclePitch = 0.04;
        this.chronicleTargetYaw = 0.14;
        this.chronicleTargetPitch = 0.04;
      } else if (this.chronicleMode === 1) {
        this.chronicleYaw = 0;
        this.chroniclePitch = 0;
        this.chronicleTargetYaw = 0;
        this.chronicleTargetPitch = 0;
      } else {
        this.chronicleYaw = 0.22;
        this.chroniclePitch = -0.10;
        this.chronicleTargetYaw = 0.22;
        this.chronicleTargetPitch = -0.10;
      }
    }
  }

  enterZone(zone: ExhibitId, immediate = false): void {
    this.mapOpen = false;
    this.clearTouchMoveKeys();
    this.frozenShatter = null;
    const spec = PORTAL_ZONES.find((z) => z.id === zone);
    if (!spec) return;

    if (immediate) {
      this.activeZone = zone;
      this.pendingZone = null;
      this.transitionPhase = "idle";
      this.transitionT = 0;
      this.shatter = 0;
      this.wPrism = zone === "prism" ? 1 : 0;
      this.wHall = 0;
      this.wOcean = zone === "ocean" ? 1 : 0;
      this.wSurge = zone === "surge" ? 1 : 0;
      this.wAfterglow = zone === "afterglow" ? 1 : 0;
      this.wLightRoom = zone === "lightroom" ? 1 : 0;
      this.wChronicle = zone === "chronicle" ? 1 : 0;
      this.resetZoneCamera(zone);
      return;
    }

    if (this.activeZone === zone && this.transitionPhase === "idle") {
      return;
    }

    this.pendingZone = zone;

    if (this.activeZone !== "hall") {
      if (zone === "surge") {
        this.activeZone = "surge";
        this.transitionPhase = "shatter";
        this.transitionT = 0;
        this.shatter = 0.02;
        this.wPrism = 0;
        this.wHall = 0;
        this.wOcean = 0;
        this.wSurge = 1;
        this.wAfterglow = 0;
        this.wLightRoom = 0;
        this.wChronicle = 0;
        this.audio.playShatter();
        this.firePulse(0.5, 0.5, 1.15);
      } else {
        this.enterZone(zone, true);
        this.audio.playPortalEnter(spec.index);
      }
      return;
    }

    // Starting from MAIN HALL: walk & zoom smoothly straight into the selected 3D portal!
    this.camStartPos = [...this.camPos];
    this.camStartYaw = this.camYaw;
    const [px, py, pz] = spec.worldPos;
    const dx = px - this.camPos[0];
    const dz = pz - this.camPos[2];
    let targetYaw = Math.atan2(dx, -dz);
    // Shortest angular path from current camYaw
    while (targetYaw - this.camStartYaw > Math.PI) targetYaw -= Math.PI * 2;
    while (targetYaw - this.camStartYaw < -Math.PI) targetYaw += Math.PI * 2;
    this.camTargetYaw = targetYaw;

    const stopBack = zone === "surge" ? 1.15 : 0.45;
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
    this.clearTouchMoveKeys();
    this.frozenShatter = null;
    if (this.activeZone === "hall" && this.transitionPhase === "idle") {
      return;
    }
    this.resetZoneCamera("hall");
    this.shatter = 0;

    if (immediate) {
      this.activeZone = "hall";
      this.pendingZone = null;
      this.transitionPhase = "idle";
      this.transitionT = 0;
      this.wPrism = 0;
      this.wHall = 1;
      this.wOcean = 0;
      this.wSurge = 0;
      this.wAfterglow = 0;
      this.wLightRoom = 0;
      this.wChronicle = 0;
      return;
    }

    this.pendingZone = "hall";
    this.transitionPhase = "return_hall";
    this.transitionT = 0;
    this.audio.playReturnHall();
  }

  setDebugShatter(amount: number | null): void {
    if (amount === null) {
      this.frozenShatter = null;
      return;
    }
    this.mapOpen = false;
    this.activeZone = "surge";
    this.pendingZone = null;
    this.transitionPhase = "idle";
    this.wPrism = 0;
    this.wHall = 0;
    this.wOcean = 0;
    this.wSurge = 1;
    this.wAfterglow = 0;
    this.wLightRoom = 0;
    this.wChronicle = 0;
    this.frozenShatter = clamp(amount, 0, 1);
    this.shatter = this.frozenShatter;
    this.firePulse(0.5, 0.5, 1.0);
  }

  handlePointerMove(nx: number, ny: number, clientX = nx * 1000, clientY = ny * 1000): void {
    this.pointerX = clamp(nx, 0, 1);
    this.pointerY = clamp(ny, 0, 1);

    if (this.isDraggingSplit && this.activeZone === "lightroom") {
      this.roomSplitX = clamp(nx, 0.08, 0.92);
      return;
    }

    const moveThresholdPx = this.downPointerType === "touch" ? 12 : 7;
    if (
      (this.isDraggingView || this.isDraggingSurge) &&
      Math.hypot(clientX - this.downClientX, clientY - this.downClientY) > moveThresholdPx
    ) {
      this.dragMoved = true;
    }

    if (this.isDraggingSurge && this.activeZone === "surge") {
      this.lastDragX = this.pointerX;
      this.lastDragY = this.pointerY;
      return;
    }

    if (this.isDraggingView && this.transitionPhase === "idle") {
      const dx = nx - this.lastDragX;
      const dy = ny - this.lastDragY;

      if (this.activeZone === "prism") {
        // Orbit around the 3D RGB light sculpture!
        if (this.prismAligned && Math.hypot(dx, dy) > 0.016) {
          this.prismAligned = false;
          this.prismLockCooldown = 0.55;
        }
        this.prismTargetYaw = clamp(this.prismTargetYaw - dx * 2.45, -1.22, 1.22);
        this.prismTargetPitch = clamp(this.prismTargetPitch + dy * 1.65, -0.64, 0.64);
      } else if (this.activeZone === "hall") {
        this.baseYaw -= dx * 1.95;
        this.basePitch = clamp(this.basePitch - dy * 1.15, -0.42, 0.52);
      } else if (this.activeZone === "ocean") {
        this.baseYaw -= dx * 1.85;
        this.basePitch = clamp(this.basePitch - dy * 1.25, -0.68, 0.72);
      } else if (this.activeZone === "chronicle") {
        if (this.chronicleMode === 1) {
          this.chronicleTargetYaw = clamp(this.chronicleTargetYaw - dx * 1.85, -1.05, 1.05);
          this.chronicleTargetPitch = clamp(this.chronicleTargetPitch - dy * 1.15, -0.48, 0.56);
        } else {
          // Unrestricted 360° look-around in 360° Theater & Cylinder Dive!
          this.chronicleTargetYaw -= dx * 2.25;
          this.chronicleTargetPitch = clamp(this.chronicleTargetPitch - dy * 1.35, -0.78, 0.78);
        }
      }

      this.lastDragX = nx;
      this.lastDragY = ny;
    }
  }

  handlePointerDown(
    nx: number,
    ny: number,
    clientX = nx * 1000,
    clientY = ny * 1000,
    pointerType = "mouse"
  ): void {
    this.pointerX = clamp(nx, 0, 1);
    this.pointerY = clamp(ny, 0, 1);
    this.lastDragX = this.pointerX;
    this.lastDragY = this.pointerY;
    this.downClientX = clientX;
    this.downClientY = clientY;
    this.downPointerType = pointerType;
    this.lastPointerType = pointerType;
    this.dragMoved = false;

    if (this.mapOpen) return;

    if (this.activeZone === "lightroom") {
      this.isDraggingSplit = true;
      this.roomSplitX = clamp(nx, 0.08, 0.92);
      return;
    }

    if (this.activeZone === "prism" && this.transitionPhase === "idle") {
      this.isDraggingView = true;
      return;
    }

    if (this.activeZone === "hall" && this.transitionPhase === "idle") {
      this.isDraggingView = true;
      return;
    }

    if (this.activeZone === "ocean" && this.transitionPhase === "idle") {
      this.isDraggingView = true;
      return;
    }

    if (this.activeZone === "chronicle" && this.transitionPhase === "idle") {
      this.isDraggingView = true;
      if (this.chronicleMode !== 0) {
        this.chroniclePointerHold = true;
      }
      return;
    }

    if (this.activeZone === "surge") {
      if (pointerType === "touch") {
        // Touch: drag steers 32K vortex smoothly, short tap fires shockwave pulse on pointerup
        this.isDraggingSurge = true;
      } else {
        this.fireSurgePulse(this.pointerX, this.pointerY);
      }
      return;
    }

    if (this.activeZone === "afterglow") {
      this.firePulse(this.pointerX, this.pointerY, 1.0);
      this.audio.playOceanRipple();
    }
  }

  handlePointerUp(): void {
    const wasViewClick =
      this.isDraggingView && !this.dragMoved && !this.mapOpen && this.transitionPhase === "idle";
    const wasSurgeTap =
      this.isDraggingSurge && !this.dragMoved && !this.mapOpen && this.transitionPhase === "idle";
    this.isDraggingView = false;
    this.isDraggingSplit = false;
    this.isDraggingSurge = false;
    this.chroniclePointerHold = false;

    if (wasSurgeTap && this.activeZone === "surge") {
      this.fireSurgePulse(this.pointerX, this.pointerY);
      return;
    }

    if (!wasViewClick) return;

    if (this.activeZone === "chronicle") {
      if (this.chronicleMode === 0) {
        this.toggleTheaterMonitorAt(this.pointerX, this.pointerY);
      } else {
        this.firePulse(this.pointerX, this.pointerY, 0.95);
      }
      return;
    }

    if (this.activeZone === "hall") {
      const hitPortal = this.hitTestPortal(this.pointerX, this.pointerY);
      if (hitPortal) {
        this.enterZone(hitPortal.id);
      }
      return;
    }

    if (this.activeZone === "ocean") {
      // Beautiful underwater caustic ripple + bubble burst ONLY (zero floating specimen card!)
      this.firePulse(this.pointerX, this.pointerY, 1.10);
      this.audio.playOceanRipple();
      return;
    }

    if (this.activeZone === "prism" && this.prismAligned) {
      // Clicking the aligned glowing Alpaca Icon sweeps straight into MAIN HALL!
      this.returnToHall();
    }
  }

  private toggleTheaterMonitorAt(nx: number, ny: number): void {
    const aspect = Math.max(0.32, this.lastAspect);
    const ndcX = nx * 2 - 1;
    const ndcY = 1 - ny * 2;
    const cy = Math.cos(this.chronicleYaw);
    const sy = Math.sin(this.chronicleYaw);
    const cp = Math.cos(this.chroniclePitch);
    const sp = Math.sin(this.chroniclePitch);
    const fwd: [number, number, number] = [sy * cp, sp, -cy * cp];
    const right: [number, number, number] = [cy, 0, sy];
    const up: [number, number, number] = [
      right[1] * fwd[2] - right[2] * fwd[1],
      right[2] * fwd[0] - right[0] * fwd[2],
      right[0] * fwd[1] - right[1] * fwd[0],
    ];
    const tanHalf = Math.tan(this.chronicleFov * 0.5);
    const rdx = fwd[0] + right[0] * ndcX * aspect * tanHalf + up[0] * ndcY * tanHalf;
    const rdy = fwd[1] + right[1] * ndcX * aspect * tanHalf + up[1] * ndcY * tanHalf;
    const rdz = fwd[2] + right[2] * ndcX * aspect * tanHalf + up[2] * ndcY * tanHalf;
    const rLen = Math.hypot(rdx, rdy, rdz) || 1;
    const dx = rdx / rLen;
    const dy = rdy / rLen;
    const dz = rdz / rLen;

    const a = dx * dx + dz * dz;
    if (a < 1e-5) {
      this.chronicleFocusCol = -1;
      return;
    }

    // Check focused inner panel first so clicking it again smoothly releases focus
    const hitCell = (radius: number): [number, number] | null => {
      const t = radius / Math.sqrt(a);
      const hx = dx * t;
      const hy = 1.62 + dy * t;
      const hz = dz * t;
      let tier = -1;
      if (hy >= 0.18 && hy <= 1.46) tier = 0;
      else if (hy >= 1.58 && hy <= 3.04) tier = 1;
      else if (hy >= 3.16 && hy <= 4.44) tier = 2;
      if (tier < 0) return null;
      let ang = Math.atan2(hx, -hz);
      if (ang < 0) ang += Math.PI * 2;
      const col = Math.floor(ang / ((Math.PI * 2) / 12)) % 12;
      return [col, tier];
    };

    if (this.chronicleFocusCol >= 0 && this.chronicleFocusBlend > 0.25) {
      const rFoc = lerp(4.6, 3.32, this.chronicleFocusBlend);
      const hitF = hitCell(rFoc);
      if (hitF && hitF[0] === this.chronicleFocusCol && hitF[1] === this.chronicleFocusTier) {
        this.chronicleFocusCol = -1;
        this.audio.playMonitorFocus(false);
        return;
      }
    }

    const hit = hitCell(4.6);
    if (!hit) {
      if (this.chronicleFocusCol >= 0) {
        this.chronicleFocusCol = -1;
        this.audio.playMonitorFocus(false);
      }
      return;
    }

    const [col, tier] = hit;
    if (col === this.chronicleFocusCol && tier === this.chronicleFocusTier) {
      this.chronicleFocusCol = -1;
      this.audio.playMonitorFocus(false);
    } else {
      this.chronicleFocusCol = col;
      this.chronicleFocusTier = tier;
      this.firePulse(nx, ny, 0.72);
      this.audio.playMonitorFocus(true);
    }
  }

  triggerSpaceAction(): void {
    if (this.mapOpen) return;
    if (this.activeZone === "prism" && this.prismAligned) {
      this.returnToHall();
    } else if (this.activeZone === "chronicle") {
      if (this.chronicleMode === 0) {
        if (this.chronicleFocusCol >= 0) {
          this.chronicleFocusCol = -1;
          this.audio.playMonitorFocus(false);
        } else {
          this.toggleTheaterMonitorAt(0.5, 0.5);
        }
      } else {
        this.firePulse(0.5, 0.5, 0.95);
      }
    } else if (this.activeZone === "surge") {
      this.fireSurgePulse(this.smoothPtrX, this.smoothPtrY);
    } else if (this.activeZone === "ocean") {
      this.firePulse(0.5, 0.5, 1.15);
      this.audio.playOceanRipple();
    } else if (this.activeZone === "afterglow") {
      this.firePulse(this.smoothPtrX, this.smoothPtrY, 1.0);
    }
  }

  triggerEnterAction(): void {
    if (this.mapOpen) return;
    if (this.activeZone === "prism") {
      this.returnToHall();
    } else if (this.activeZone === "hall" && this.hoverPortalIdx >= 0) {
      const spec = PORTAL_ZONES[this.hoverPortalIdx];
      if (spec) this.enterZone(spec.id);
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
    const padX = this.downPointerType === "touch" ? 0.62 : 0.55;
    const padY = this.downPointerType === "touch" ? 0.62 : 0.58;
    for (const p of this.lastProjectedPortals) {
      if (!p.visible) continue;
      const hw = (p.widthPx / Math.max(1, window.innerWidth)) * padX;
      const hh = (p.heightPx / Math.max(1, window.innerHeight)) * padY;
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

    const fwd: [number, number, number] = [sy * cp, sp, -cy * cp];
    const right: [number, number, number] = [cy, 0, sy];
    const up: [number, number, number] = [
      right[1] * fwd[2] - right[2] * fwd[1],
      right[2] * fwd[0] - right[0] * fwd[2],
      right[0] * fwd[1] - right[1] * fwd[0],
    ];
    const tanHalfFov = Math.tan(this.fov * 0.5);

    const out: ProjectedPortal[] = [];
    for (const spec of PORTAL_ZONES) {
      // Aim projection center at doorway center (y = worldPos.y - 0.26)
      const dx = spec.worldPos[0] - this.camPos[0];
      const dy = spec.worldPos[1] - 0.26 - this.camPos[1];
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

      const projH = ((spec.halfHeight * 2) / (zCam * tanHalfFov)) * 0.5 * viewH;
      const projW = ((spec.halfWidth * 2) / (zCam * aspect * tanHalfFov)) * 0.5 * viewW;
      const visible = sx > -0.15 && sx < 1.15 && sy2 > -0.15 && sy2 < 1.15;

      out.push({
        index: spec.index,
        id: spec.id,
        x: sx,
        y: sy2,
        widthPx: Math.max(70, projW),
        heightPx: Math.max(110, projH),
        visible,
        hovered: false,
      });
    }

    let nextHover = -1;
    if (this.activeZone === "hall" && this.transitionPhase === "idle" && !this.mapOpen) {
      // 1. Direct cursor hover over any 3D portal aperture
      for (const p of out) {
        if (!p.visible) continue;
        const hw = (p.widthPx / Math.max(1, viewW)) * 0.55;
        const hh = (p.heightPx / Math.max(1, viewH)) * 0.58;
        if (Math.abs(this.pointerX - p.x) <= hw && Math.abs(this.pointerY - p.y) <= hh) {
          nextHover = p.index;
          break;
        }
      }
      // 2. Proximity gaze highlight when walking close to a portal!
      if (nextHover < 0) {
        let closestD = 2.95;
        for (const spec of PORTAL_ZONES) {
          const dx = spec.worldPos[0] - this.camPos[0];
          const dz = spec.worldPos[2] - this.camPos[2];
          const d = Math.hypot(dx, dz);
          if (d < closestD) {
            const dotFwd = (dx * fwd[0] + dz * fwd[2]) / Math.max(d, 0.001);
            if (dotFwd > 0.72) {
              closestD = d;
              nextHover = spec.index;
            }
          }
        }
      }
    }
    this.hoverPortalIdx = nextHover;
    return out.map((p) => ({ ...p, hovered: p.index === nextHover }));
  }

  /**
   * Resolves rotunda wall & stone pier collisions in MAIN HALL, and returns a portal ID
   * if the visitor physically walked into a doorway threshold!
   */
  private resolveHallCollisionsAndWalkIn(prevX: number, prevZ: number): ExhibitId | null {
    // 1. Circular rotunda perimeter wall (center z=1.35, radius=8.45, keep player within r=7.15)
    const cx = this.camPos[0];
    const cz = this.camPos[2] - 1.35;
    const r = Math.hypot(cx, cz);
    if (r > 7.15) {
      this.camPos[0] = (cx / r) * 7.15;
      this.camPos[2] = 1.35 + (cz / r) * 7.15;
    }

    // 2. Check all 5 portal monolith piers: walk-in doorway vs solid side piers
    for (const spec of PORTAL_ZONES) {
      const dx = this.camPos[0] - spec.worldPos[0];
      const dz = this.camPos[2] - spec.worldPos[2];
      const c = Math.cos(spec.yaw);
      const s = Math.sin(spec.yaw);
      // Match hall_rot_y(p - pc, yaw)
      const lx = c * dx + s * dz;
      const lz = -s * dx + c * dz;

      // Walk-in doorway entry! Stepping into the open aperture triggers seamless entry!
      if (Math.abs(lx) < 0.82 && lz < 0.90 && lz > -0.60) {
        const pdx = prevX - spec.worldPos[0];
        const pdz = prevZ - spec.worldPos[2];
        const prevLz = -s * pdx + c * pdz;
        if (lz < prevLz || lz < 0.68) {
          return spec.id;
        }
      }

      // Solid stone pier collision outside doorway opening
      if (Math.abs(lx) < 1.18 && Math.abs(lz) < 0.56) {
        const pushZ = lz >= 0 ? 0.56 : -0.56;
        const nLx = lx;
        const nLz = pushZ;
        // Inverse rotate back to world XZ
        this.camPos[0] = spec.worldPos[0] + c * nLx - s * nLz;
        this.camPos[2] = spec.worldPos[2] + s * nLx + c * nLz;
      }
    }

    return null;
  }

  tick(dt: number, viewW: number, viewH: number): PavilionSnapshot {
    this.time += dt;
    const aspect = viewW / Math.max(1, viewH);
    this.lastAspect = aspect;
    const baseHallFov = hallBaseFov(aspect);

    // Smooth pointer & velocity
    const prevX = this.smoothPtrX;
    const prevY = this.smoothPtrY;
    const ptrAlpha = 1 - Math.exp(-dt * 12);
    this.smoothPtrX += (this.pointerX - this.smoothPtrX) * ptrAlpha;
    this.smoothPtrY += (this.pointerY - this.smoothPtrY) * ptrAlpha;
    this.pointerVx = (this.smoothPtrX - prevX) / Math.max(dt, 0.001);
    this.pointerVy = (this.smoothPtrY - prevY) / Math.max(dt, 0.001);

    let speed = 0.16;

    // 1. Update active space exploration & transitions
    if (this.frozenShatter !== null) {
      this.shatter = this.frozenShatter;
      speed = 1.65;
    } else if (this.transitionPhase === "idle") {
      if (this.activeZone === "prism" && !this.mapOpen) {
        if (this.prismLockCooldown > 0) {
          this.prismLockCooldown = Math.max(0, this.prismLockCooldown - dt);
        }

        // Arrow keys / WASD rotate view smoothly around the RGB optical sculpture!
        const keyTurnYaw =
          (this.keysDown.has("ArrowRight") || this.keysDown.has("KeyD") ? 1 : 0) -
          (this.keysDown.has("ArrowLeft") || this.keysDown.has("KeyA") ? 1 : 0);
        const keyTurnPitch =
          (this.keysDown.has("ArrowUp") || this.keysDown.has("KeyW") ? 1 : 0) -
          (this.keysDown.has("ArrowDown") || this.keysDown.has("KeyS") ? 1 : 0);

        if (keyTurnYaw !== 0 || keyTurnPitch !== 0) {
          if (this.prismAligned) {
            this.prismAligned = false;
            this.prismLockCooldown = 0.45;
          }
          this.prismTargetYaw = clamp(this.prismTargetYaw + keyTurnYaw * 1.15 * dt, -1.22, 1.22);
          this.prismTargetPitch = clamp(this.prismTargetPitch + keyTurnPitch * 0.85 * dt, -0.64, 0.64);
        }

        // Magnetic alignment assist when close to sweet spot (0, 0) — feels effortlessly crisp!
        const rawErr = Math.hypot(this.prismTargetYaw, this.prismTargetPitch);
        if (!this.isDraggingView && this.prismLockCooldown <= 0 && rawErr < 0.145) {
          this.prismTargetYaw = lerp(this.prismTargetYaw, 0, 1 - Math.exp(-dt * 9.5));
          this.prismTargetPitch = lerp(this.prismTargetPitch, 0, 1 - Math.exp(-dt * 9.5));
          if (!this.prismAligned && Math.hypot(this.prismYaw, this.prismPitch) < 0.035) {
            this.prismAligned = true;
            this.prismYaw = 0;
            this.prismPitch = 0;
            this.prismTargetYaw = 0;
            this.prismTargetPitch = 0;
            this.firePulse(0.5, 0.5, 1.05);
            this.audio.playPrismAlign();
          }
        }

        const smoothK = 1 - Math.exp(-dt * 11);
        this.prismYaw = lerp(this.prismYaw, this.prismTargetYaw, smoothK);
        this.prismPitch = lerp(this.prismPitch, this.prismTargetPitch, smoothK);

        if (this.prismAligned) {
          // Subtle micro-shimmer while locked on the exact icon
          this.prismAlign = 1.0;
        } else {
          const normErr = Math.hypot(this.prismYaw / 0.78, this.prismPitch / 0.52);
          this.prismAlign = clamp(1.0 - normErr, 0, 0.99);
        }
      } else if (this.activeZone === "hall" && !this.mapOpen) {
        // True 1st-person museum walkthrough!
        // ArrowLeft / ArrowRight: smooth turning; ArrowUp / ArrowDown & W/S: walk forward/back; A/D: strafe!
        const turnInput =
          (this.keysDown.has("ArrowRight") ? 1 : 0) -
          (this.keysDown.has("ArrowLeft") ? 1 : 0);
        if (turnInput !== 0) {
          this.baseYaw += turnInput * 1.55 * dt;
          this.hasWalkedInHall = true;
        }

        const fwdX = Math.sin(this.baseYaw);
        const fwdZ = -Math.cos(this.baseYaw);
        const rightX = Math.cos(this.baseYaw);
        const rightZ = Math.sin(this.baseYaw);

        let mx = 0;
        let mz = 0;
        if (
          this.keysDown.has("KeyW") ||
          this.keysDown.has("ArrowUp") ||
          this.keysDown.has("TouchForward")
        ) {
          mx += fwdX;
          mz += fwdZ;
        }
        if (
          this.keysDown.has("KeyS") ||
          this.keysDown.has("ArrowDown") ||
          this.keysDown.has("TouchBackward")
        ) {
          mx -= fwdX;
          mz -= fwdZ;
        }
        if (this.keysDown.has("KeyD")) {
          mx += rightX;
          mz += rightZ;
        }
        if (this.keysDown.has("KeyA")) {
          mx -= rightX;
          mz -= rightZ;
        }

        const mLen = Math.hypot(mx, mz);
        const prevCamX = this.camPos[0];
        const prevCamZ = this.camPos[2];
        if (mLen > 0.001) {
          const moveSpeed = 3.85 * dt;
          this.camPos[0] += (mx / mLen) * moveSpeed;
          this.camPos[2] += (mz / mLen) * moveSpeed;
          this.walkBobPhase += dt * 8.2;
          this.camPos[1] = 1.62 + Math.sin(this.walkBobPhase) * 0.024;
          this.hasWalkedInHall = true;
          speed = 0.65;

          // Collision + Walk-in portal entry!
          const enteredPortal = this.resolveHallCollisionsAndWalkIn(prevCamX, prevCamZ);
          if (enteredPortal) {
            this.enterZone(enteredPortal);
          }
        } else {
          this.camPos[1] = lerp(this.camPos[1], 1.62, 1 - Math.exp(-dt * 8));
        }

        const useParallax = !this.isDraggingView && this.lastPointerType !== "touch";
        const parallaxYaw = useParallax ? (this.smoothPtrX - 0.5) * 0.09 : 0;
        const parallaxPitch = useParallax ? (0.5 - this.smoothPtrY) * 0.045 : 0;
        this.camYaw = lerp(this.camYaw, this.baseYaw + parallaxYaw, 1 - Math.exp(-dt * 10));
        this.camPitch = lerp(this.camPitch, clamp(this.basePitch + parallaxPitch, -0.45, 0.55), 1 - Math.exp(-dt * 10));
        this.fov = lerp(this.fov, baseHallFov, 1 - Math.exp(-dt * 7));
      } else if (this.activeZone === "ocean" && !this.mapOpen) {
        // Free underwater swimming & 360-look (look up to Snell's window, down to coral seabed!)
        const turnInput =
          (this.keysDown.has("ArrowRight") ? 1 : 0) -
          (this.keysDown.has("ArrowLeft") ? 1 : 0);
        if (turnInput !== 0) {
          this.baseYaw += turnInput * 1.25 * dt;
        }
        const swimFwd =
          (this.keysDown.has("KeyW") ||
          this.keysDown.has("ArrowUp") ||
          this.keysDown.has("TouchForward")
            ? 1
            : 0) -
          (this.keysDown.has("KeyS") ||
          this.keysDown.has("ArrowDown") ||
          this.keysDown.has("TouchBackward")
            ? 1
            : 0);
        const swimStrafe =
          (this.keysDown.has("KeyD") ? 1 : 0) -
          (this.keysDown.has("KeyA") ? 1 : 0);

        if (swimFwd !== 0 || swimStrafe !== 0) {
          const cy = Math.cos(this.baseYaw);
          const sy = Math.sin(this.baseYaw);
          const cp = Math.cos(this.basePitch);
          const sp = Math.sin(this.basePitch);
          const swimSpeed = 1.85 * dt;
          this.camPos[0] = clamp(this.camPos[0] + (sy * cp * swimFwd + cy * swimStrafe) * swimSpeed, -2.2, 2.2);
          this.camPos[1] = clamp(this.camPos[1] + sp * swimFwd * swimSpeed, -0.75, 1.35);
          this.camPos[2] = clamp(this.camPos[2] + (-cy * cp * swimFwd + sy * swimStrafe) * swimSpeed, -1.6, 2.4);
          speed = 0.45;
        }

        const useParallax = !this.isDraggingView && this.lastPointerType !== "touch";
        const parallaxYaw = useParallax ? (this.smoothPtrX - 0.5) * 0.16 : 0;
        const parallaxPitch = useParallax ? (0.5 - this.smoothPtrY) * 0.11 : 0;
        this.camYaw = lerp(this.camYaw, this.baseYaw + parallaxYaw, 1 - Math.exp(-dt * 8));
        this.camPitch = lerp(this.camPitch, clamp(this.basePitch + parallaxPitch, -0.72, 0.76), 1 - Math.exp(-dt * 8));
      } else if (this.activeZone === "chronicle" && !this.mapOpen) {
        const keyTurnYaw =
          (this.keysDown.has("ArrowRight") || this.keysDown.has("KeyD") ? 1 : 0) -
          (this.keysDown.has("ArrowLeft") || this.keysDown.has("KeyA") ? 1 : 0);
        const keyTurnPitch =
          (this.keysDown.has("ArrowUp") || this.keysDown.has("KeyW") ? 1 : 0) -
          (this.keysDown.has("ArrowDown") || this.keysDown.has("KeyS") ? 1 : 0);

        const mobileFovLift = aspect < 1.0 ? clamp(0.46 / Math.max(aspect, 0.34), 0.58, 0.94) : Math.tan(1.08 * 0.5);
        const baseChronicleFov = aspect < 1.0 ? 2 * Math.atan(mobileFovLift) : 1.08;

        if (this.chronicleMode === 0) {
          // Pattern 1: 360° Monitor Theater
          if (keyTurnYaw !== 0) {
            this.chronicleTargetYaw += keyTurnYaw * 1.45 * dt;
          }
          if (keyTurnPitch !== 0) {
            this.chronicleTargetPitch = clamp(this.chronicleTargetPitch + keyTurnPitch * 0.95 * dt, -0.62, 0.72);
          }
          const focusTarget = this.chronicleFocusCol >= 0 ? 1.0 : 0.0;
          this.chronicleFocusBlend = lerp(this.chronicleFocusBlend, focusTarget, 1 - Math.exp(-dt * 8.5));
          // Slow down focused monitor waterfall smoothly to 0.16x for effortless reading
          const scrollRate = lerp(1.0, 0.16, this.chronicleFocusBlend);
          this.chronicleScrollAccum += dt * scrollRate;
          this.chronicleBoost = lerp(this.chronicleBoost, 0.0, 1 - Math.exp(-dt * 8));
          this.chronicleFov = lerp(this.chronicleFov, baseChronicleFov - this.chronicleFocusBlend * 0.12, 1 - Math.exp(-dt * 7));
          speed = 0.22;
        } else if (this.chronicleMode === 1) {
          // Pattern 2: Rail Coaster front-row ride!
          if (keyTurnYaw !== 0) {
            this.chronicleTargetYaw = clamp(this.chronicleTargetYaw + keyTurnYaw * 1.35 * dt, -1.05, 1.05);
          } else if (!this.isDraggingView) {
            // Gently self-center look angle when not dragging so rider faces the rushing track
            this.chronicleTargetYaw = lerp(this.chronicleTargetYaw, 0, 1 - Math.exp(-dt * 2.6));
            this.chronicleTargetPitch = lerp(this.chronicleTargetPitch, 0, 1 - Math.exp(-dt * 2.6));
          }
          const wantBoost =
            this.chroniclePointerHold ||
            this.chronicleManualBoost ||
            this.keysDown.has("Space") ||
            this.keysDown.has("ArrowUp") ||
            this.keysDown.has("KeyW");
          this.chronicleBoost = lerp(this.chronicleBoost, wantBoost ? 1.0 : 0.0, 1 - Math.exp(-dt * 5.2));

          // Gravity-assisted coaster velocity (faster on drops, thrilling pull on climbs!)
          const sNow = this.chronicleCoasterS;
          const dyDs =
            4.8 * 0.068 * Math.cos(sNow * 0.068) - 2.1 * 0.136 * Math.sin(sNow * 0.136 - 0.6);
          const gravityFactor = clamp(1.0 - dyDs * 0.55, 0.68, 1.42);
          const mps = (13.2 + this.chronicleBoost * 21.5) * gravityFactor;
          this.chronicleCoasterS += mps * dt;
          this.chronicleCoasterKmh = Math.round(mps * 6.8);

          const dx2 =
            -11.5 * 0.044 * 0.044 * Math.sin(sNow * 0.044) -
            4.8 * 0.098 * 0.098 * Math.sin(sNow * 0.098 + 0.9);
          const latG = Math.abs(dx2) * (mps * mps) * 0.032;
          const targetG = clamp(1.0 + latG + Math.max(0, -dyDs) * 1.15 + this.chronicleBoost * 0.65, 0.6, 3.8);
          this.chronicleCoasterG = lerp(this.chronicleCoasterG, targetG, 1 - Math.exp(-dt * 6));

          // Detect passing through monumental Career Milestone Arches
          const archIdx = Math.floor(this.chronicleCoasterS / CHRONICLE_ARCH_SPACING);
          if (archIdx !== this.chronicleLastArchIdx) {
            this.chronicleLastArchIdx = archIdx;
            this.chronicleArchFlash = 1.0;
            this.firePulse(0.5, 0.5, 0.95);
            this.audio.playArchWhoosh();
          }
          this.chronicleArchFlash = Math.max(0, this.chronicleArchFlash - dt * 2.4);
          this.chronicleFov = lerp(this.chronicleFov, baseChronicleFov + this.chronicleBoost * 0.24, 1 - Math.exp(-dt * 5.5));
          speed = 0.85 + this.chronicleBoost * 1.35;
        } else {
          // Pattern 3: Cylinder Dive (360° Monitor Cylinder Vertical Coaster!)
          if (keyTurnYaw !== 0) {
            this.chronicleTargetYaw += keyTurnYaw * 1.45 * dt;
          }
          if (this.keysDown.has("ArrowDown") || this.keysDown.has("KeyS")) {
            this.chronicleTargetPitch = clamp(this.chronicleTargetPitch - 0.95 * dt, -0.78, 0.78);
          }
          const wantDive =
            this.chroniclePointerHold ||
            this.chronicleManualBoost ||
            this.keysDown.has("Space") ||
            this.keysDown.has("ArrowUp") ||
            this.keysDown.has("KeyW");
          this.chronicleBoost = lerp(this.chronicleBoost, wantDive ? 1.0 : 0.0, 1 - Math.exp(-dt * 4.8));

          const diveMps = 1.45 + this.chronicleBoost * 18.5;
          this.chronicleDiveMps = diveMps;
          this.chronicleDiveDepth += diveMps * dt;
          const diveBand = Math.floor(this.chronicleDiveDepth / CHRONICLE_DIVE_ERA_SPAN);
          if (diveBand !== this.chronicleLastDiveBand) {
            this.chronicleLastDiveBand = diveBand;
            this.chronicleArchFlash = 0.85;
            this.firePulse(0.5, 0.5, 0.85);
            this.audio.playArchWhoosh();
          }
          this.chronicleArchFlash = Math.max(0, this.chronicleArchFlash - dt * 2.2);
          this.chronicleFov = lerp(this.chronicleFov, baseChronicleFov + this.chronicleBoost * 0.28, 1 - Math.exp(-dt * 5.5));
          speed = 0.35 + this.chronicleBoost * 1.55;
        }

        const cSmooth = 1 - Math.exp(-dt * 10);
        this.chronicleYaw = lerp(this.chronicleYaw, this.chronicleTargetYaw, cSmooth);
        this.chroniclePitch = lerp(this.chroniclePitch, this.chronicleTargetPitch, cSmooth);
      }
    } else if (this.transitionPhase === "walk_to_portal" && this.pendingZone) {
      const targetIsSurge = this.pendingZone === "surge";
      const dur = targetIsSurge ? 0.34 : 0.65;
      this.transitionT = Math.min(1, this.transitionT + dt / dur);
      const ease = smoothstep(0, 1, this.transitionT);
      this.camPos[0] = lerp(this.camStartPos[0], this.camTargetPos[0], ease);
      this.camPos[1] = lerp(this.camStartPos[1], this.camTargetPos[1], ease);
      this.camPos[2] = lerp(this.camStartPos[2], this.camTargetPos[2], ease);
      this.camYaw = lerp(this.camStartYaw, this.camTargetYaw, ease);
      this.camPitch = lerp(this.camPitch, 0.0, ease);
      this.fov = lerp(baseHallFov, targetIsSurge ? baseHallFov + 0.08 : baseHallFov + 0.18, ease);
      speed = 1.45;

      if (!targetIsSurge) {
        const blend = smoothstep(0.45, 1.0, this.transitionT);
        this.wHall = 1 - blend;
        this.wPrism = this.pendingZone === "prism" ? blend : 0;
        this.wOcean = this.pendingZone === "ocean" ? blend : 0;
        this.wSurge = 0;
        this.wAfterglow = this.pendingZone === "afterglow" ? blend : 0;
        this.wLightRoom = this.pendingZone === "lightroom" ? blend : 0;
        this.wChronicle = this.pendingZone === "chronicle" ? blend : 0;
      }

      if (this.transitionT >= 1) {
        if (targetIsSurge) {
          this.activeZone = "surge";
          this.transitionPhase = "shatter";
          this.transitionT = 0;
          this.shatter = 0.02;
          this.wPrism = 0;
          this.wHall = 0;
          this.wOcean = 0;
          this.wSurge = 1;
          this.wAfterglow = 0;
          this.wLightRoom = 0;
          this.wChronicle = 0;
          this.audio.playShatter();
          this.firePulse(0.5, 0.5, 1.25);
        } else {
          const nextZone = this.pendingZone;
          this.activeZone = nextZone;
          this.pendingZone = null;
          this.transitionPhase = "idle";
          this.transitionT = 0;
          this.wPrism = nextZone === "prism" ? 1 : 0;
          this.wHall = 0;
          this.wOcean = nextZone === "ocean" ? 1 : 0;
          this.wAfterglow = nextZone === "afterglow" ? 1 : 0;
          this.wLightRoom = nextZone === "lightroom" ? 1 : 0;
          this.wChronicle = nextZone === "chronicle" ? 1 : 0;
          this.resetZoneCamera(nextZone);
        }
      }
    } else if (this.transitionPhase === "shatter") {
      this.transitionT = Math.min(1, this.transitionT + dt / 1.18);
      this.shatter = smoothstep(0, 1, this.transitionT);
      this.fov = lerp(baseHallFov + 0.10, baseHallFov, this.shatter);
      speed = 1.85 * (1 - this.shatter * 0.5);
      if (this.transitionT >= 1) {
        this.shatter = 0;
        this.pendingZone = null;
        this.transitionPhase = "idle";
        this.transitionT = 0;
      }
    } else if (this.transitionPhase === "return_hall") {
      this.transitionT = Math.min(1, this.transitionT + dt / 0.48);
      const blend = smoothstep(0, 1, this.transitionT);
      this.wHall = blend;
      this.wPrism *= 1 - blend;
      this.wOcean *= 1 - blend;
      this.wSurge *= 1 - blend;
      this.wAfterglow *= 1 - blend;
      this.wLightRoom *= 1 - blend;
      this.wChronicle *= 1 - blend;
      if (this.transitionT >= 1) {
        this.activeZone = "hall";
        this.pendingZone = null;
        this.transitionPhase = "idle";
        this.transitionT = 0;
        this.wPrism = 0;
        this.wHall = 1;
        this.wOcean = 0;
        this.wSurge = 0;
        this.wAfterglow = 0;
        this.wLightRoom = 0;
        this.wChronicle = 0;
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

    // 3. Update ZONE 02 (32K SURGE) crystal cores & combo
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

        c.x += c.vx * dt;
        c.y += c.vy * dt;
        if (c.x < 0.14 || c.x > 0.86) c.vx = -c.vx;
        if (c.y < 0.16 || c.y > 0.84) c.vy = -c.vy;
        c.x = clamp(c.x, 0.14, 0.86);
        c.y = clamp(c.y, 0.16, 0.84);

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

    // 4. Smooth Light Room Day <-> 2550K Night mood
    const targetMood = this.roomNightTarget ? 1.0 : 0.0;
    this.roomMood += (targetMood - this.roomMood) * (1 - Math.exp(-dt * 4.5));

    // 5. Project 3D hall portals purely for direct canvas click & GPU hover-lighting (ZERO HTML plates!)
    this.lastProjectedPortals = this.projectPortals(aspect, viewW, viewH);

    const isShattering = this.shatter > 0.004 && this.shatter < 0.992;
    const lightMode = this.wHall * (1 - (isShattering ? 1 : 0));

    let chronicleEraIdx = 3; // Default NOW · LAYERX
    if (this.chronicleMode === 1) {
      const nextArch = Math.floor((this.chronicleCoasterS + 1.2) / CHRONICLE_ARCH_SPACING) + 1;
      chronicleEraIdx = ((nextArch % 5) + 5) % 5;
    } else if (this.chronicleMode === 2) {
      const band = Math.floor(this.chronicleDiveDepth / CHRONICLE_DIVE_ERA_SPAN);
      chronicleEraIdx = ((band % 5) + 5) % 5;
    } else if (this.chronicleFocusCol >= 0) {
      chronicleEraIdx = ((this.chronicleFocusCol + this.chronicleFocusTier) % 5 + 5) % 5;
    }
    const chronicleEraLabel = CHRONICLE_ERAS[chronicleEraIdx] ?? CHRONICLE_ERAS[3];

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
      prismWeight: this.wPrism,
      prismYaw: this.prismYaw,
      prismPitch: this.prismPitch,
      prismAlign: this.prismAlign,
      prismAligned: this.prismAligned,
      hasWalkedInHall: this.hasWalkedInHall,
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
      chronicleWeight: this.wChronicle,
      chronicleMode: this.chronicleMode,
      chronicleYaw: this.chronicleYaw,
      chroniclePitch: this.chroniclePitch,
      chronicleFov: this.chronicleFov,
      chronicleFocusCol: this.chronicleFocusCol,
      chronicleFocusTier: this.chronicleFocusTier,
      chronicleFocusBlend: this.chronicleFocusBlend,
      chronicleBoost: this.chronicleBoost,
      chronicleCoasterS: this.chronicleCoasterS,
      chronicleCoasterKmh: this.chronicleCoasterKmh,
      chronicleCoasterG: +this.chronicleCoasterG.toFixed(1),
      chronicleDiveDepth: this.chronicleDiveDepth,
      chronicleDiveMps: +this.chronicleDiveMps.toFixed(1),
      chronicleArchFlash: this.chronicleArchFlash,
      chronicleScrollAccum: this.chronicleScrollAccum,
      chronicleEraLabel,
      mapOpen: this.mapOpen,
      soundEnabled: this.audio.isEnabled,
      projectedPortals: this.lastProjectedPortals,
    };
  }
}
