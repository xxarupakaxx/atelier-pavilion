import "./styles/main.css";
import { CREATOR_INFO, type ChronicleMode, type ExhibitId } from "./data/pavilion.ts";
import { PavilionAudio } from "./engine/audio.ts";
import { PavilionGpuEngine, type PavilionGpuMetrics } from "./engine/pavilion-gpu.ts";
import { PavilionStore, type PavilionSnapshot } from "./state/pavilion-store.ts";
import { PavilionHud } from "./ui/pavilion-hud.ts";

declare global {
  interface Window {
    __PAVILION__?: {
      getSnapshot: () => PavilionSnapshot | null;
      getMetrics: () => PavilionGpuMetrics | null;
      enterZone: (zone: ExhibitId, immediate?: boolean) => void;
      returnToHall: (immediate?: boolean) => void;
      toggleMap: (open?: boolean) => void;
      toggleRoomLight: () => void;
      setDebugShatter: (amount: number | null) => void;
      setPrismAngle: (yaw: number, pitch: number) => void;
      setChronicleMode: (mode: ChronicleMode) => void;
      setChronicleFocus: (col: number, tier?: number) => void;
      setChronicleView: (yaw: number, pitch: number) => void;
      setChronicleBoost: (active: boolean) => void;
      setChronicleProgress: (coasterS?: number, diveDepth?: number) => void;
    };
  }
}

function escapeHtml(raw: string): string {
  return raw
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;");
}

function showFallback(reason: string, opts: { isDeviceLost?: boolean; canRetry?: boolean } = {}): void {
  const el = document.getElementById("fallback-root");
  const hud = document.getElementById("hud-root");
  if (hud) hud.hidden = true;
  if (!el) return;
  el.hidden = false;

  const leadJa = opts.isDeviceLost
    ? `端末の省電力制御や GPU リセットにより <strong>WebGPU</strong> セッションが一時中断されました。再試行ボタンまたはページ再読み込みで再開できます。`
    : `この空間パビリオンは、リアルタイム WGSL 3D レイマーチングと Compute 粒子を描画するため <strong>WebGPU</strong> 対応ブラウザが必要です。`;
  const leadEn = opts.isDeviceLost
    ? `The WebGPU context was interrupted by the device GPU or OS memory manager. Tap retry below to re-initialize the pavilion.`
    : `This interactive 3D digital art pavilion runs pure WebGPU shaders. Please visit from a supported browser to enter the space:`;

  const retryBlock = opts.canRetry
    ? `<div class="fallback-actions">
        <button type="button" class="fallback-retry-btn" data-role="fallback-retry">再接続 · RETRY WEBGPU ↻</button>
      </div>`
    : "";

  el.innerHTML = `
    <main class="fallback-card" role="main" aria-label="Yoshiki Atelier Pavilion WebGPU notice and creator profile">
      <div class="fallback-top">
        <div class="fallback-emblem" aria-hidden="true">
          <svg viewBox="0 0 16 16" width="38" height="38" shape-rendering="crispEdges">
            <rect width="16" height="16" fill="#aae167" />
            <polygon points="5,2 8,4 11,2 11,5 5,5" fill="#f9f15f" />
            <circle cx="8" cy="9.5" r="4.8" fill="#cb80b7" />
            <circle cx="6.2" cy="9.2" r="1.3" fill="#050507" />
            <circle cx="9.8" cy="9.2" r="1.3" fill="#050507" />
            <circle cx="6.4" cy="9.0" r="0.5" fill="#ffffff" />
            <circle cx="9.6" cy="9.0" r="0.5" fill="#ffffff" />
          </svg>
        </div>
        <div>
          <div class="fallback-kicker">YOSHIKI ATELIER · xxarupakaxx.dev</div>
          <h1 class="fallback-title">${CREATOR_INFO.pavilionTitle}</h1>
        </div>
      </div>

      <div class="fallback-rgb-rule" aria-hidden="true"></div>

      <section class="fallback-notice">
        <p class="fallback-lead">${leadJa}</p>
        <p class="fallback-sub">${leadEn}</p>
        ${retryBlock}
        <ul class="fallback-browsers">
          <li><span>iOS / iPadOS</span><strong>Safari 26+ (iOS 26)</strong></li>
          <li><span>macOS / Windows</span><strong>Chrome · Edge · Safari 26+</strong></li>
          <li><span>Android</span><strong>Latest Chrome</strong></li>
        </ul>
      </section>

      <section class="fallback-profile" aria-label="Creator profile">
        <div class="fallback-section-label">CREATOR</div>
        <div class="fallback-monogram">${CREATOR_INFO.monogram}</div>
        <dl class="creator-meta fallback-meta">
          <div class="meta-row">
            <dt>Now</dt>
            <dd>${CREATOR_INFO.now}</dd>
          </div>
          <div class="meta-row">
            <dt>Previously</dt>
            <dd>${CREATOR_INFO.previously}</dd>
          </div>
          <div class="meta-row">
            <dt>Roots</dt>
            <dd>${CREATOR_INFO.roots}</dd>
          </div>
        </dl>

        <div class="creator-links fallback-links">
          <a class="ext-link" href="${CREATOR_INFO.githubUrl}" target="_blank" rel="noopener noreferrer">
            <span>GitHub</span>
            <span class="ext-handle">${CREATOR_INFO.githubLabel} ↗</span>
          </a>
          <a class="ext-link" href="${CREATOR_INFO.xUrl}" target="_blank" rel="noopener noreferrer">
            <span>X</span>
            <span class="ext-handle">${CREATOR_INFO.xLabel} ↗</span>
          </a>
        </div>
      </section>

      <footer class="fallback-footnote">
        STATUS: ${escapeHtml(reason)}
      </footer>
    </main>
  `;

  const retryBtn = el.querySelector<HTMLButtonElement>("[data-role='fallback-retry']");
  if (retryBtn) {
    retryBtn.addEventListener("click", () => {
      window.location.reload();
    });
  }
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
  let engineRef: PavilionGpuEngine | null = null;

  const enterZoneSafe = (zone: ExhibitId, immediate?: boolean) => {
    void engineRef?.precompileZone(zone);
    if (zone === "surge") {
      void engineRef?.precompileZone("shatter");
    }
    store.enterZone(zone, immediate);
  };

  const returnToHallSafe = (immediate?: boolean) => {
    void engineRef?.precompileZone("hall");
    store.returnToHall(immediate);
  };

  const hud = new PavilionHud(hudRoot, {
    onEnterZone: (zone) => enterZoneSafe(zone),
    onReturnHall: () => returnToHallSafe(),
    onToggleMap: () => store.toggleMap(),
    onToggleSound: () => store.toggleSound(),
    onToggleRoomLight: () => store.toggleRoomLight(),
    onSelectChronicleMode: (mode) => store.setChronicleMode(mode),
    onTouchMove: (dir, active) =>
      store.setKey(dir === "forward" ? "TouchForward" : "TouchBackward", active),
  });

  window.__PAVILION__ = {
    getSnapshot: () => latestSnap,
    getMetrics: () => engineRef?.getMetrics() ?? null,
    enterZone: (zone, immediate) => enterZoneSafe(zone, immediate),
    returnToHall: (immediate) => returnToHallSafe(immediate),
    toggleMap: (open) => store.toggleMap(open),
    toggleRoomLight: () => store.toggleRoomLight(),
    setDebugShatter: (amount) => {
      if (amount !== null) {
        void engineRef?.precompileZone("shatter");
      }
      store.setDebugShatter(amount);
    },
    setPrismAngle: (yaw, pitch) => store.setPrismAngle(yaw, pitch),
    setChronicleMode: (mode) => store.setChronicleMode(mode),
    setChronicleFocus: (col, tier) => store.setChronicleFocus(col, tier),
    setChronicleView: (yaw, pitch) => store.setChronicleView(yaw, pitch),
    setChronicleBoost: (active) => store.setChronicleBoost(active),
    setChronicleProgress: (coasterS, diveDepth) => store.setChronicleProgress(coasterS, diveDepth),
  };

  let engine: PavilionGpuEngine;
  try {
    engine = await PavilionGpuEngine.create(canvas, {
      onDeviceLost: (reason) => {
        showFallback(reason, { isDeviceLost: true, canRetry: true });
      },
    });
    engineRef = engine;
  } catch (err) {
    const msg = err instanceof Error ? err.message : String(err);
    const hasGpuApi = typeof navigator !== "undefined" && "gpu" in navigator && Boolean(navigator.gpu);
    showFallback(msg, { isDeviceLost: false, canRetry: hasGpuApi });
    return;
  }

  const normPos = (ev: PointerEvent): [number, number] => [
    ev.clientX / Math.max(1, window.innerWidth),
    ev.clientY / Math.max(1, window.innerHeight),
  ];

  let activePointerId: number | null = null;

  canvas.addEventListener("pointermove", (ev) => {
    if (activePointerId !== null && ev.pointerId !== activePointerId) return;
    const [nx, ny] = normPos(ev);
    store.handlePointerMove(nx, ny, ev.clientX, ev.clientY);
  });

  canvas.addEventListener("pointerdown", (ev) => {
    if (ev.pointerType !== "touch" && ev.button !== 0) return;
    if (activePointerId !== null && ev.pointerId !== activePointerId) return;
    activePointerId = ev.pointerId;
    const [nx, ny] = normPos(ev);
    store.handlePointerDown(nx, ny, ev.clientX, ev.clientY, ev.pointerType);
  });

  const endPointer = (ev: PointerEvent) => {
    if (activePointerId !== null && ev.pointerId !== activePointerId) return;
    activePointerId = null;
    store.handlePointerUp();
  };

  window.addEventListener("pointerup", endPointer);
  window.addEventListener("pointercancel", endPointer);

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
        returnToHallSafe();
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
    if (latestSnap?.activeZone === "chronicle" && !latestSnap.mapOpen) {
      if (ev.code === "Digit1" || ev.code === "Numpad1") {
        store.setChronicleMode(0);
        return;
      }
      if (ev.code === "Digit2" || ev.code === "Numpad2") {
        store.setChronicleMode(1);
        return;
      }
      if (ev.code === "Digit3" || ev.code === "Numpad3") {
        store.setChronicleMode(2);
        return;
      }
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
