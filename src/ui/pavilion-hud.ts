import {
  CHRONICLE_MODES,
  CREATOR_INFO,
  PORTAL_ZONES,
  type ChronicleMode,
  type ExhibitId,
  type ZoneId,
} from "../data/pavilion.ts";
import type { PavilionSnapshot } from "../state/pavilion-store.ts";

export interface HudCallbacks {
  onEnterZone: (zone: ExhibitId) => void;
  onReturnHall: () => void;
  onToggleMap: () => void;
  onToggleSound: () => void;
  onToggleRoomLight: () => void;
  onSelectChronicleMode: (mode: ChronicleMode) => void;
  onTouchMove: (dir: "forward" | "backward", active: boolean) => void;
}

const ZONE_LABELS: Record<ZoneId, string> = {
  prism: "00 PRISM ARUPAKA",
  hall: "MAIN HALL",
  ocean: "01 DIVE TO BLUE",
  surge: "02 32K SURGE",
  afterglow: "03 AFTERGLOW",
  lightroom: "04 LIGHT ROOM",
  chronicle: "05 CHRONICLE",
};

export class PavilionHud {
  private readonly root: HTMLElement;
  private readonly cb: HudCallbacks;

  private readonly zoneLabel: HTMLElement;
  private readonly hallLink: HTMLButtonElement;
  private readonly mapLink: HTMLButtonElement;
  private readonly soundLink: HTMLButtonElement;

  private readonly prismHud: HTMLElement;
  private readonly prismPctEl: HTMLElement;
  private readonly prismFillEl: HTMLElement;
  private readonly prismPromptEl: HTMLElement;
  private readonly prismEnterBtn: HTMLButtonElement;

  private readonly hallGuide: HTMLElement;
  private readonly oceanHint: HTMLElement;
  private readonly touchWalkDock: HTMLElement;
  private readonly touchFwdBtn: HTMLButtonElement;
  private readonly touchFwdLabel: HTMLElement;
  private readonly touchBackBtn: HTMLButtonElement;
  private readonly surgeHud: HTMLElement;
  private readonly surgeScoreEl: HTMLElement;
  private readonly surgeComboEl: HTMLElement;
  private readonly surgeBarFill: HTMLElement;
  private readonly afterglowHint: HTMLElement;
  private readonly lightroomHud: HTMLElement;
  private readonly lightroomRightLabel: HTMLElement;
  private readonly lightroomToggleBtn: HTMLButtonElement;
  private readonly lightroomSplitMarker: HTMLElement;

  private readonly chronicleHud: HTMLElement;
  private readonly chronicleTelemetry: HTMLElement;
  private readonly chronicleWhisperDesktop: HTMLElement;
  private readonly chronicleWhisperTouch: HTMLElement;
  private readonly chronicleModeBtns = new Map<ChronicleMode, HTMLButtonElement>();

  private readonly mapModal: HTMLElement;
  private readonly mapZoneButtons = new Map<ZoneId, HTMLButtonElement>();
  private readonly mapSvgNodes = new Map<ZoneId, SVGElement>();

  constructor(root: HTMLElement, cb: HudCallbacks) {
    this.root = root;
    this.cb = cb;

    this.root.innerHTML = `
      <header class="hud-topbar">
        <div class="hud-brand">
          <span class="brand-name">YOSHIKI ATELIER</span>
          <span class="hud-sep" aria-hidden="true">/</span>
          <span class="zone-name" data-role="zone-label">00 PRISM ARUPAKA</span>
        </div>
        <nav class="hud-nav" aria-label="Pavilion navigation">
          <button type="button" class="nav-link" data-role="btn-hall">ENTER HALL</button>
          <button type="button" class="nav-link" data-role="btn-map" aria-expanded="false">MAP</button>
          <button type="button" class="nav-link" data-role="btn-sound" aria-pressed="false">SOUND</button>
        </nav>
      </header>

      <div class="prism-hud" data-role="prism-hud" hidden>
        <div class="prism-status">
          <span class="prism-k">RGB ALIGNMENT</span>
          <span class="prism-v" data-role="prism-pct">0%</span>
        </div>
        <div class="prism-hairline" aria-hidden="true">
          <div class="prism-hairline-fill" data-role="prism-fill"></div>
        </div>
        <div class="prism-prompt" data-role="prism-prompt">
          <span class="hint-desktop">DRAG OR ←→↑↓ TO ALIGN RGB LAYERS</span>
          <span class="hint-touch">DRAG TO ALIGN RGB LAYERS</span>
        </div>
        <button type="button" class="prism-enter-link" data-role="prism-enter" hidden>
          ARUPAKA ALIGNED · ENTER MAIN HALL ↗
        </button>
      </div>

      <div class="hall-guide" data-role="hall-guide" hidden>
        <span class="hint-desktop">↑↓←→ WALK · DRAG LOOK · WALK INTO PORTAL</span>
        <span class="hint-touch">DRAG LOOK · TAP PORTAL</span>
      </div>

      <div class="exhibit-whisper" data-role="ocean-hint" hidden>
        <span class="hint-desktop">↑↓←→ SWIM · DRAG LOOK · CLICK FOR CAUSTIC RIPPLE</span>
        <span class="hint-touch">DRAG LOOK · TAP FOR RIPPLE</span>
      </div>

      <div class="touch-walk-dock" data-role="touch-walk-dock" aria-label="Touch movement controls" hidden>
        <button type="button" class="touch-move-link" data-role="touch-fwd" aria-label="Move forward">
          <span class="touch-arrow" aria-hidden="true">↑</span>
          <span data-role="touch-fwd-label">WALK</span>
        </button>
        <span class="hud-sep" aria-hidden="true">/</span>
        <button type="button" class="touch-move-link" data-role="touch-back" aria-label="Move backward">
          <span class="touch-arrow" aria-hidden="true">↓</span>
          <span>BACK</span>
        </button>
      </div>

      <div class="surge-hud" data-role="surge-hud" hidden>
        <div class="surge-row">
          <span class="surge-item"><span class="surge-k">SCORE</span> <span class="surge-v" data-role="surge-score">0</span></span>
          <span class="hud-sep" aria-hidden="true">·</span>
          <span class="surge-item"><span class="surge-k">COMBO</span> <span class="surge-v" data-role="surge-combo">×0</span></span>
          <span class="hud-sep" aria-hidden="true">·</span>
          <span class="surge-item surge-od">
            <span class="surge-k">OVERDRIVE</span>
            <span class="surge-bar"><span class="surge-bar-fill" data-role="surge-bar-fill"></span></span>
          </span>
        </div>
        <div class="surge-sub">
          <span class="hint-desktop">MOVE TO VORTEX · CLICK OR SPACE TO PULSE</span>
          <span class="hint-touch">DRAG VORTEX · TAP TO PULSE</span>
        </div>
      </div>

      <div class="exhibit-whisper" data-role="afterglow-hint" hidden>
        <span class="hint-desktop">CLICK SKY OR OCEAN FOR OPTICAL WAVE</span>
        <span class="hint-touch">TAP SKY OR OCEAN FOR OPTICAL WAVE</span>
      </div>

      <div class="lightroom-hud" data-role="lightroom-hud" hidden>
        <div class="lr-split-marker" data-role="lr-split-marker" aria-hidden="true">‹ ›</div>
        <div class="lr-labels">
          <span class="lr-text">RAW AR</span>
          <button type="button" class="nav-link lr-toggle-link" data-role="lr-toggle">2550K NIGHT</button>
          <span class="lr-text" data-role="lr-right-label">VGPU RELIGHT · 2550K</span>
        </div>
      </div>

      <div class="chronicle-hud" data-role="chronicle-hud" hidden>
        <div class="chronicle-telemetry" data-role="chronicle-telemetry">360° MONITOR THEATER</div>
        <nav class="chronicle-modes" aria-label="Chronicle mode selector">
          ${CHRONICLE_MODES.map(
            (m, i) => `
            ${i > 0 ? '<span class="hud-sep" aria-hidden="true">/</span>' : ""}
            <button type="button" class="chronicle-mode-link" data-chronicle-mode="${m.mode}" aria-pressed="${m.mode === 0 ? "true" : "false"}">
              <span class="cm-code">${m.code}</span>
              <span class="cm-label">${m.label}</span>
            </button>`
          ).join("")}
        </nav>
        <div class="chronicle-whisper">
          <span class="hint-desktop" data-role="chronicle-whisper-desktop">DRAG / ←→↑↓ LOOK 360° · CLICK MONITOR TO FOCUS · 1 / 2 / 3 SWITCH</span>
          <span class="hint-touch" data-role="chronicle-whisper-touch">DRAG 360° LOOK · TAP MONITOR TO FOCUS</span>
        </div>
      </div>

      <div class="map-modal" data-role="map-modal" hidden role="dialog" aria-modal="true" aria-label="Pavilion Floor Map and Information">
        <div class="map-backdrop" data-role="map-backdrop"></div>
        <div class="map-sheet">
          <div class="map-header">
            <div>
              <div class="map-kicker">ARCHITECTURAL FLOOR PLAN &amp; PROFILE</div>
              <h1 class="map-heading">${CREATOR_INFO.pavilionTitle}</h1>
            </div>
            <button type="button" class="map-close-link" data-role="map-close">CLOSE <span class="kbd-only">[ESC]</span></button>
          </div>

          <div class="map-grid">
            <section class="map-plan-card" aria-label="Interactive Floor Map">
              <div class="map-card-label">PAVILION FLOOR MAP — SELECT ZONE TO ENTER</div>
              <svg class="floor-svg" viewBox="0 0 480 296" role="img" aria-label="Pavilion 6-portal architectural floor plan">
                <defs>
                  <linearGradient id="hallGrad" x1="0" y1="0" x2="0" y2="1">
                    <stop offset="0%" stop-color="#e2e8f0" stop-opacity="0.20" />
                    <stop offset="100%" stop-color="#94a3b8" stop-opacity="0.05" />
                  </linearGradient>
                </defs>
                <circle cx="240" cy="192" r="102" fill="url(#hallGrad)" stroke="rgba(226,232,240,0.28)" stroke-width="1.2" />
                <circle cx="240" cy="192" r="46" fill="none" stroke="rgba(226,232,240,0.20)" stroke-dasharray="3 4" />
                <line x1="240" y1="192" x2="58" y2="155" stroke="rgba(163,230,53,0.42)" stroke-width="1.1" />
                <line x1="240" y1="192" x2="96" y2="85" stroke="rgba(34,211,238,0.42)" stroke-width="1.1" />
                <line x1="240" y1="192" x2="184" y2="37" stroke="rgba(56,189,248,0.42)" stroke-width="1.1" />
                <line x1="240" y1="192" x2="296" y2="37" stroke="rgba(245,158,11,0.42)" stroke-width="1.1" />
                <line x1="240" y1="192" x2="384" y2="85" stroke="rgba(251,146,60,0.42)" stroke-width="1.1" />
                <line x1="240" y1="192" x2="422" y2="155" stroke="rgba(56,232,255,0.48)" stroke-width="1.1" />

                <g class="svg-zone" data-svg-zone="prism" tabindex="0">
                  <rect x="8" y="134" width="100" height="42" rx="4" fill="rgba(77,124,15,0.34)" stroke="#a3e635" stroke-width="1.3" />
                  <text x="58" y="152" text-anchor="middle" fill="#f8fafc" font-size="9" font-weight="600">00 PRISM ARUPAKA</text>
                  <text x="58" y="166" text-anchor="middle" fill="#d9f99d" font-size="7.5">RGB SCULPTURE</text>
                </g>
                <g class="svg-zone" data-svg-zone="ocean" tabindex="0">
                  <rect x="46" y="64" width="100" height="42" rx="4" fill="rgba(14,116,144,0.36)" stroke="#22d3ee" stroke-width="1.3" />
                  <text x="96" y="82" text-anchor="middle" fill="#f8fafc" font-size="9" font-weight="600">01 DIVE TO BLUE</text>
                  <text x="96" y="96" text-anchor="middle" fill="#bae6fd" font-size="7.5">OCEAN ECOSYSTEM</text>
                </g>
                <g class="svg-zone" data-svg-zone="surge" tabindex="0">
                  <rect x="136" y="16" width="96" height="42" rx="4" fill="rgba(2,132,199,0.34)" stroke="#38bdf8" stroke-width="1.3" />
                  <text x="184" y="34" text-anchor="middle" fill="#f8fafc" font-size="9" font-weight="600">02 32K SURGE</text>
                  <text x="184" y="48" text-anchor="middle" fill="#bae6fd" font-size="7.5">SHATTER ARENA</text>
                </g>
                <g class="svg-zone" data-svg-zone="afterglow" tabindex="0">
                  <rect x="248" y="16" width="96" height="42" rx="4" fill="rgba(180,83,9,0.34)" stroke="#f59e0b" stroke-width="1.3" />
                  <text x="296" y="34" text-anchor="middle" fill="#f8fafc" font-size="9" font-weight="600">03 AFTERGLOW</text>
                  <text x="296" y="48" text-anchor="middle" fill="#fde68a" font-size="7.5">TWILIGHT THEATER</text>
                </g>
                <g class="svg-zone" data-svg-zone="lightroom" tabindex="0">
                  <rect x="334" y="64" width="100" height="42" rx="4" fill="rgba(194,65,12,0.34)" stroke="#fb923c" stroke-width="1.3" />
                  <text x="384" y="82" text-anchor="middle" fill="#f8fafc" font-size="9" font-weight="600">04 LIGHT ROOM</text>
                  <text x="384" y="96" text-anchor="middle" fill="#fed7aa" font-size="7.5">SDF RELIGHTING</text>
                </g>
                <g class="svg-zone" data-svg-zone="chronicle" tabindex="0">
                  <rect x="372" y="134" width="100" height="42" rx="4" fill="rgba(8,145,178,0.38)" stroke="#38e8ff" stroke-width="1.3" />
                  <text x="422" y="152" text-anchor="middle" fill="#f8fafc" font-size="9" font-weight="600">05 CHRONICLE</text>
                  <text x="422" y="166" text-anchor="middle" fill="#a5f3fc" font-size="7.5">360° · RAIL · DIVE</text>
                </g>
                <g class="svg-zone" data-svg-zone="hall" tabindex="0">
                  <rect x="180" y="178" width="120" height="42" rx="4" fill="rgba(248,250,252,0.14)" stroke="#f8fafc" stroke-width="1.3" />
                  <text x="240" y="196" text-anchor="middle" fill="#f8fafc" font-size="10" font-weight="700">MAIN HALL</text>
                  <text x="240" y="210" text-anchor="middle" fill="#cbd5e1" font-size="8">6-PORTAL ATRIUM</text>
                </g>
              </svg>

              <div class="map-zone-list">
                <button type="button" class="map-zone-btn map-zone-btn--hall" data-map-zone="hall">
                  <span class="mzb-code">ATRIUM</span>
                  <span class="mzb-name">MAIN HALL</span>
                  <span class="mzb-sub">6-Portal 1st-Person Museum Walk</span>
                </button>
                ${PORTAL_ZONES.map(
                  (z) => `
                  <button type="button" class="map-zone-btn" data-map-zone="${z.id}">
                    <span class="mzb-code" style="color:${z.accent}">${z.code}</span>
                    <span class="mzb-name">${z.title}</span>
                    <span class="mzb-sub">${z.subtitle}</span>
                  </button>`
                ).join("")}
              </div>
            </section>

            <section class="map-info-card" aria-label="Creator Information">
              <div class="map-card-label">CREATOR &amp; ARCHITECTURE</div>
              <div class="creator-name">${CREATOR_INFO.monogram}</div>
              <dl class="creator-meta">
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

              <div class="creator-links">
                <a class="ext-link" href="${CREATOR_INFO.githubUrl}" target="_blank" rel="noopener noreferrer">
                  <span>GitHub</span>
                  <span class="ext-handle">${CREATOR_INFO.githubLabel} ↗</span>
                </a>
                <a class="ext-link" href="${CREATOR_INFO.xUrl}" target="_blank" rel="noopener noreferrer">
                  <span>X</span>
                  <span class="ext-handle">${CREATOR_INFO.xLabel} ↗</span>
                </a>
              </div>

              <div class="tech-footnote">
                <div>ENGINE: vgpu@0.7.1 · Pure WGSL 3D SDF &amp; 32,768 Compute Particles</div>
                <div>ZERO EXTERNAL MESHES · ZERO FLOATING CHROME · WALKABLE SPATIAL PAVILION</div>
              </div>
            </section>
          </div>
        </div>
      </div>
    `;

    this.zoneLabel = this.q("[data-role='zone-label']");
    this.hallLink = this.q<HTMLButtonElement>("[data-role='btn-hall']");
    this.mapLink = this.q<HTMLButtonElement>("[data-role='btn-map']");
    this.soundLink = this.q<HTMLButtonElement>("[data-role='btn-sound']");

    this.prismHud = this.q("[data-role='prism-hud']");
    this.prismPctEl = this.q("[data-role='prism-pct']");
    this.prismFillEl = this.q("[data-role='prism-fill']");
    this.prismPromptEl = this.q("[data-role='prism-prompt']");
    this.prismEnterBtn = this.q<HTMLButtonElement>("[data-role='prism-enter']");

    this.hallGuide = this.q("[data-role='hall-guide']");
    this.oceanHint = this.q("[data-role='ocean-hint']");
    this.touchWalkDock = this.q("[data-role='touch-walk-dock']");
    this.touchFwdBtn = this.q<HTMLButtonElement>("[data-role='touch-fwd']");
    this.touchFwdLabel = this.q("[data-role='touch-fwd-label']");
    this.touchBackBtn = this.q<HTMLButtonElement>("[data-role='touch-back']");
    this.surgeHud = this.q("[data-role='surge-hud']");
    this.surgeScoreEl = this.q("[data-role='surge-score']");
    this.surgeComboEl = this.q("[data-role='surge-combo']");
    this.surgeBarFill = this.q("[data-role='surge-bar-fill']");
    this.afterglowHint = this.q("[data-role='afterglow-hint']");
    this.lightroomHud = this.q("[data-role='lightroom-hud']");
    this.lightroomRightLabel = this.q("[data-role='lr-right-label']");
    this.lightroomToggleBtn = this.q<HTMLButtonElement>("[data-role='lr-toggle']");
    this.lightroomSplitMarker = this.q("[data-role='lr-split-marker']");
    this.chronicleHud = this.q("[data-role='chronicle-hud']");
    this.chronicleTelemetry = this.q("[data-role='chronicle-telemetry']");
    this.chronicleWhisperDesktop = this.q("[data-role='chronicle-whisper-desktop']");
    this.chronicleWhisperTouch = this.q("[data-role='chronicle-whisper-touch']");
    this.mapModal = this.q("[data-role='map-modal']");

    for (const m of CHRONICLE_MODES) {
      const btn = this.root.querySelector<HTMLButtonElement>(`[data-chronicle-mode="${m.mode}"]`);
      if (btn) {
        this.chronicleModeBtns.set(m.mode, btn);
        btn.addEventListener("click", (ev) => {
          ev.stopPropagation();
          this.cb.onSelectChronicleMode(m.mode);
        });
      }
    }

    this.hallLink.addEventListener("click", (ev) => {
      ev.stopPropagation();
      this.cb.onReturnHall();
    });
    this.prismEnterBtn.addEventListener("click", (ev) => {
      ev.stopPropagation();
      this.cb.onReturnHall();
    });
    this.mapLink.addEventListener("click", (ev) => {
      ev.stopPropagation();
      this.cb.onToggleMap();
    });
    this.soundLink.addEventListener("click", (ev) => {
      ev.stopPropagation();
      this.cb.onToggleSound();
    });
    this.lightroomToggleBtn.addEventListener("click", (ev) => {
      ev.stopPropagation();
      this.cb.onToggleRoomLight();
    });

    const bindTouchHold = (btn: HTMLButtonElement, dir: "forward" | "backward") => {
      const release = () => {
        btn.dataset.pressed = "false";
        this.cb.onTouchMove(dir, false);
      };
      btn.addEventListener("pointerdown", (ev) => {
        ev.preventDefault();
        ev.stopPropagation();
        try {
          btn.setPointerCapture(ev.pointerId);
        } catch {
          // Ignore pointer capture errors on synthetic events
        }
        btn.dataset.pressed = "true";
        this.cb.onTouchMove(dir, true);
      });
      btn.addEventListener("pointerup", (ev) => {
        ev.stopPropagation();
        release();
      });
      btn.addEventListener("pointercancel", release);
      btn.addEventListener("lostpointercapture", release);
    };
    bindTouchHold(this.touchFwdBtn, "forward");
    bindTouchHold(this.touchBackBtn, "backward");

    this.q("[data-role='map-close']").addEventListener("click", (ev) => {
      ev.stopPropagation();
      this.cb.onToggleMap();
    });
    this.q("[data-role='map-backdrop']").addEventListener("click", () => {
      this.cb.onToggleMap();
    });

    const allZones: ZoneId[] = ["hall", "prism", "ocean", "surge", "afterglow", "lightroom", "chronicle"];
    for (const zid of allZones) {
      const btn = this.root.querySelector<HTMLButtonElement>(`[data-map-zone="${zid}"]`);
      if (btn) {
        this.mapZoneButtons.set(zid, btn);
        btn.addEventListener("click", (ev) => {
          ev.stopPropagation();
          if (zid === "hall") {
            this.cb.onReturnHall();
          } else {
            this.cb.onEnterZone(zid);
          }
        });
      }
      const svgEl = this.root.querySelector<SVGElement>(`[data-svg-zone="${zid}"]`);
      if (svgEl) {
        this.mapSvgNodes.set(zid, svgEl);
        svgEl.addEventListener("click", (ev) => {
          ev.stopPropagation();
          if (zid === "hall") {
            this.cb.onReturnHall();
          } else {
            this.cb.onEnterZone(zid);
          }
        });
      }
    }
  }

  private q<T extends HTMLElement = HTMLElement>(selector: string): T {
    const el = this.root.querySelector<T>(selector);
    if (!el) {
      throw new Error(`Missing HUD element: ${selector}`);
    }
    return el;
  }

  update(snap: PavilionSnapshot): void {
    const isLight = snap.lightMode > 0.5 && !snap.mapOpen;
    this.root.dataset.theme = isLight ? "light" : "dark";
    this.root.dataset.shattering = snap.isShattering ? "true" : "false";

    this.zoneLabel.textContent = ZONE_LABELS[snap.activeZone];

    const showHallLink = snap.activeZone !== "hall" || snap.pendingZone !== null;
    this.hallLink.hidden = !showHallLink;
    this.hallLink.textContent = snap.activeZone === "prism" ? "ENTER HALL" : "HALL";

    this.mapLink.setAttribute("aria-expanded", snap.mapOpen ? "true" : "false");
    this.soundLink.setAttribute("aria-pressed", snap.soundEnabled ? "true" : "false");
    this.soundLink.textContent = snap.soundEnabled ? "SOUND ON" : "SOUND";

    // ZONE 00: PRISM ARUPAKA minimal hairline telemetry
    const inPrism = snap.activeZone === "prism" && snap.prismWeight > 0.65 && !snap.mapOpen;
    this.prismHud.hidden = !inPrism;
    if (inPrism) {
      const pct = Math.round(snap.prismAlign * 100);
      this.prismPctEl.textContent = `${pct}%`;
      this.prismFillEl.style.width = `${pct}%`;
      this.prismHud.dataset.aligned = snap.prismAligned ? "true" : "false";
      this.prismPromptEl.hidden = snap.prismAligned;
      this.prismEnterBtn.hidden = !snap.prismAligned;
    }

    // MAIN HALL: zero portal HTML cards! Only a whisper-light walking hint at bottom edge
    const inHall =
      snap.activeZone === "hall" &&
      snap.pendingZone === null &&
      !snap.mapOpen &&
      snap.zoneWeights0[0] > 0.7;
    this.hallGuide.hidden = !inHall;
    if (inHall) {
      this.hallGuide.dataset.dimmed = snap.hasWalkedInHall ? "true" : "false";
    }

    // ZONE 01: DIVE TO BLUE (zero floating turtle card!)
    const inOcean =
      snap.activeZone === "ocean" &&
      snap.zoneWeights0[1] > 0.7 &&
      !snap.mapOpen;
    this.oceanHint.hidden = !inOcean;

    // Touch-only ultra-thin hairline movement dock (CSS hides strictly on desktop > 820px / fine pointer)
    const showTouchDock = (inHall || inOcean) && !snap.isShattering && snap.pendingZone === null;
    this.touchWalkDock.hidden = !showTouchDock;
    if (showTouchDock) {
      this.touchFwdLabel.textContent = inOcean ? "SWIM" : "WALK";
    }

    // ZONE 02: 32K SURGE frameless numeric telemetry
    const inSurge =
      snap.activeZone === "surge" &&
      !snap.isShattering &&
      snap.zoneWeights0[2] > 0.7 &&
      !snap.mapOpen;
    this.surgeHud.hidden = !inSurge;
    if (inSurge) {
      this.surgeScoreEl.textContent = snap.surgeScore.toLocaleString("en-US");
      this.surgeComboEl.textContent = `×${snap.surgeCombo}`;
      this.surgeBarFill.style.width = `${Math.round(snap.surgeOverdrive * 100)}%`;
      this.surgeBarFill.dataset.hot = snap.surgeOverdrive > 0.72 ? "true" : "false";
    }

    // ZONE 03: AFTERGLOW
    this.afterglowHint.hidden = !(
      snap.activeZone === "afterglow" &&
      snap.zoneWeights0[3] > 0.7 &&
      !snap.mapOpen
    );

    // ZONE 04: LIGHT ROOM frameless hairline comparison labels
    const inLightRoom =
      snap.activeZone === "lightroom" && snap.zoneWeights1[0] > 0.7 && !snap.mapOpen;
    this.lightroomHud.hidden = !inLightRoom;
    if (inLightRoom) {
      this.lightroomSplitMarker.style.left = `${(snap.roomSplitX * 100).toFixed(2)}%`;
      this.lightroomRightLabel.textContent = snap.roomNightTarget
        ? "VGPU RELIGHT · 2550K"
        : "VGPU RELIGHT · DAYLIGHT";
      this.lightroomToggleBtn.innerHTML = snap.roomNightTarget
        ? '2550K NIGHT <span class="kbd-only">[L]</span>'
        : 'DAYLIGHT <span class="kbd-only">[L]</span>';
    }

    // ZONE 05: CHRONICLE frameless hairline 3-mode switcher & minimal telemetry
    const inChronicle =
      snap.activeZone === "chronicle" && snap.chronicleWeight > 0.65 && !snap.mapOpen;
    this.chronicleHud.hidden = !inChronicle;
    if (inChronicle) {
      for (const [mode, btn] of this.chronicleModeBtns) {
        const active = mode === snap.chronicleMode;
        btn.dataset.active = active ? "true" : "false";
        btn.setAttribute("aria-pressed", active ? "true" : "false");
      }
      if (snap.chronicleMode === 0) {
        const isFocused = snap.chronicleFocusCol >= 0;
        this.chronicleTelemetry.textContent = isFocused
          ? `FOCUSED MONITOR · ${snap.chronicleEraLabel}`
          : `360° MONITOR THEATER · ${snap.chronicleEraLabel}`;
        this.chronicleWhisperDesktop.textContent = isFocused
          ? "MONITOR LOCKED · CLICK AGAIN OR SPACE TO RELEASE · 1 / 2 / 3 SWITCH"
          : "DRAG / ←→↑↓ LOOK 360° · CLICK MONITOR TO FOCUS · 1 / 2 / 3 SWITCH";
        this.chronicleWhisperTouch.textContent = isFocused
          ? "MONITOR LOCKED · TAP TO RELEASE"
          : "DRAG 360° LOOK · TAP MONITOR TO FOCUS";
      } else if (snap.chronicleMode === 1) {
        const kmh = String(snap.chronicleCoasterKmh).padStart(3, "0");
        const gVal = snap.chronicleCoasterG.toFixed(1);
        this.chronicleTelemetry.textContent = `${kmh} KM/H · ${gVal} G · ${snap.chronicleEraLabel}`;
        this.chronicleWhisperDesktop.textContent =
          "HOLD CLICK / SPACE / ↑ BOOST · DRAG / ←→ LOOK · 1 / 2 / 3 SWITCH";
        this.chronicleWhisperTouch.textContent = "HOLD SCREEN TO BOOST · DRAG TO LOOK";
      } else {
        const depth = String(Math.round(snap.chronicleDiveDepth)).padStart(3, "0");
        const stateTag = snap.chronicleBoost > 0.35 ? "DIVE BOOST" : "HOVER";
        this.chronicleTelemetry.textContent = `DEPTH ${depth}M · ${stateTag} · ${snap.chronicleEraLabel}`;
        this.chronicleWhisperDesktop.textContent =
          "DRAG / ←→ LOOK 360° · HOLD CLICK / SPACE TO DIVE · 1 / 2 / 3 SWITCH";
        this.chronicleWhisperTouch.textContent = "DRAG 360° · HOLD TO VERTICAL DIVE";
      }
    }

    // MAP / INFO Modal
    this.mapModal.hidden = !snap.mapOpen;
    if (snap.mapOpen) {
      for (const [zid, btn] of this.mapZoneButtons) {
        btn.dataset.active = zid === snap.activeZone ? "true" : "false";
      }
      for (const [zid, svgEl] of this.mapSvgNodes) {
        svgEl.dataset.active = zid === snap.activeZone ? "true" : "false";
      }
    }
  }
}
