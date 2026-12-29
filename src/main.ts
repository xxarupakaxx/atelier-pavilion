import "./styles/main.css";
import { CREATOR_INFO, type ExhibitId } from "./data/pavilion.ts";
import { PavilionAudio } from "./engine/audio.ts";
import { PavilionGpuEngine } from "./engine/pavilion-gpu.ts";
import { PavilionStore, type PavilionSnapshot } from "./state/pavilion-store.ts";
import { PavilionHud } from "./ui/pavilion-hud.ts";

declare global {
  interface Window {
    __PAVILION__?: {
      getSnapshot: () => PavilionSnapshot | null;
      enterZone: (zone: ExhibitId, immediate?: boolean) => void;
      returnToHall: (immediate?: boolean) => void;
      toggleMap: (open?: boolean) => void;
      toggleRoomLight: () => void;
      setDebugShatter: (amount: number | null) => void;
      setPrismAngle: (yaw: number, pitch: number) => void;
    };
  }
}

function showFallback(reason: string): void {
  const el = document.getElementById("fallback-root");
  const hud = document.getElementById("hud-root");
  if (hud) hud.hidden = true;
  if (!el) return;
  el.hidden = false;
  el.innerHTML = `
    <div class="fallback-card">
      <h1>${CREATOR_INFO.pavilionTitle}</h1>
      <p>This interactive digital pavilion requires <strong>WebGPU</strong> to run real-time WGSL 3D raymarching and 32,768 Compute Shader particles.</p>
      <p>Please open in a WebGPU-enabled browser (Chrome, Edge, or Safari 18+ with WebGPU enabled).</p>
      <p style="font-size:12px;color:#94a3b8;">Detail: ${reason}</p>
      <div class="fallback-links">
        <a href="${CREATOR_INFO.githubUrl}" target="_blank" rel="noopener noreferrer">GitHub (${CREATOR_INFO.githubLabel}) ↗</a>
        <a href="${CREATOR_INFO.xUrl}" target="_blank" rel="noopener noreferrer">X (${CREATOR_INFO.xLabel}) ↗</a>
      </div>
    </div>
  `;
}

async function bootstrap(): Promise<void> {
  const canvas = document.getElementById("gpu-canvas") as HTMLCanvasElement | null;
  const hudRoot = document.getElementById("hud-root");
  if (!canvas || !hudRoot) {
    throw new Error("Missing #gpu-canvas or #hud-root in index.html");
  }

  const audio = new PavilionAudio();
  const store = new PavilionStore(audio);
  let latestSnap: PavilionSnapshot | null = null;

  const hud = new PavilionHud(hudRoot, {
    onEnterZone: (zone) => store.enterZone(zone),
    onReturnHall: () => store.returnToHall(),
    onToggleMap: () => store.toggleMap(),
    onToggleSound: () => store.toggleSound(),
    onToggleRoomLight: () => store.toggleRoomLight(),
  });

  window.__PAVILION__ = {
    getSnapshot: () => latestSnap,
    enterZone: (zone, immediate) => store.enterZone(zone, immediate),
    returnToHall: (immediate) => store.returnToHall(immediate),
    toggleMap: (open) => store.toggleMap(open),
    toggleRoomLight: () => store.toggleRoomLight(),
    setDebugShatter: (amount) => store.setDebugShatter(amount),
    setPrismAngle: (yaw, pitch) => store.setPrismAngle(yaw, pitch),
  };

  let engine: PavilionGpuEngine;
  try {
    engine = await PavilionGpuEngine.create(canvas);
  } catch (err) {
    const msg = err instanceof Error ? err.message : String(err);
    showFallback(msg);
    return;
  }

  const normPos = (ev: PointerEvent): [number, number] => [
    ev.clientX / Math.max(1, window.innerWidth),
    ev.clientY / Math.max(1, window.innerHeight),
  ];

  canvas.addEventListener("pointermove", (ev) => {
    const [nx, ny] = normPos(ev);
    store.handlePointerMove(nx, ny);
  });

  canvas.addEventListener("pointerdown", (ev) => {
    if (ev.button !== 0) return;
    const [nx, ny] = normPos(ev);
    store.handlePointerDown(nx, ny);
  });

  window.addEventListener("pointerup", () => {
    store.handlePointerUp();
  });

  window.addEventListener("keydown", (ev) => {
    if (
      ev.code === "ArrowUp" ||
      ev.code === "ArrowDown" ||
      ev.code === "ArrowLeft" ||
      ev.code === "ArrowRight" ||
      ev.code === "Space"
    ) {
      ev.preventDefault();
    }
    if (
      ev.repeat &&
      (ev.code === "KeyI" ||
        ev.code === "KeyM" ||
        ev.code === "KeyL" ||
        ev.code === "Escape" ||
        ev.code === "Enter")
    ) {
      return;
    }
    store.setKey(ev.code, true);

    if (ev.code === "Escape") {
      if (latestSnap?.mapOpen) {
        store.toggleMap(false);
      } else if (latestSnap && latestSnap.activeZone !== "hall") {
        store.returnToHall();
      }
      return;
    }
    if (ev.code === "KeyI") {
      store.toggleMap();
      return;
    }
    if (ev.code === "KeyM") {
      store.toggleSound();
      return;
    }
    if (ev.code === "KeyL" && latestSnap?.activeZone === "lightroom") {
      store.toggleRoomLight();
      return;
    }
    if (ev.code === "Space") {
      store.triggerSpaceAction();
      return;
    }
    if (ev.code === "Enter") {
      store.triggerEnterAction();
    }
  });

  window.addEventListener("keyup", (ev) => {
    store.setKey(ev.code, false);
  });

  engine.start((dt) => {
    const snap = store.tick(dt, window.innerWidth, window.innerHeight);
    latestSnap = snap;
    hud.update(snap);
    // Subtle cursor affordance when hovering a 3D portal or aligned prism icon
    if (snap.activeZone === "hall" && snap.hoverPortalIdx >= 0) {
      canvas.style.cursor = "pointer";
    } else if (snap.activeZone === "prism" && snap.prismAligned) {
      canvas.style.cursor = "pointer";
    } else {
      canvas.style.cursor = "grab";
    }
    return snap;
  });

  window.addEventListener("beforeunload", () => {
    engine.dispose();
    audio.dispose();
  });
}

void bootstrap();
