import { CREATOR_INFO, PORTAL_ZONES, type ExhibitId, type ZoneId } from "../data/pavilion.ts";
import type { PavilionSnapshot } from "../state/pavilion-store.ts";

export interface HudCallbacks {
  onEnterZone: (zone: ExhibitId) => void;
  onReturnHall: () => void;
  onToggleMap: () => void;
  onToggleSound: () => void;
  onToggleRoomLight: () => void;
}

const ZONE_LABELS: Record<ZoneId, string> = {
  hall: "MAIN HALL",
  ocean: "01 · DIVE TO BLUE",
  surge: "02 · 32K SURGE",
  afterglow: "03 · AFTERGLOW",
  lightroom: "04 · LIGHT ROOM",
};

export class PavilionHud {
  private readonly root: HTMLElement;
  private readonly cb: HudCallbacks;

  private readonly zonePill: HTMLElement;
  private readonly hallBtn: HTMLButtonElement;
  private readonly mapBtn: HTMLButtonElement;
  private readonly soundBtn: HTMLButtonElement;

  private readonly portalLayer: HTMLElement;
  private readonly portalCards: HTMLButtonElement[] = [];

  private readonly hallGuide: HTMLElement;
  private readonly oceanTag: HTMLElement;
  private readonly oceanHint: HTMLElement;
  private readonly surgeHud: HTMLElement;
  private readonly surgeScoreEl: HTMLElement;
  private readonly surgeComboEl: HTMLElement;
  private readonly surgeBarFill: HTMLElement;
  private readonly afterglowHint: HTMLElement;
  private readonly lightroomHud: HTMLElement;
  private readonly lightroomRightLabel: HTMLElement;
  private readonly lightroomToggleBtn: HTMLButtonElement;
  private readonly lightroomSplitLine: HTMLElement;

  private readonly mapModal: HTMLElement;
  private readonly mapZoneButtons = new Map<ZoneId, HTMLButtonElement>();
  private readonly mapSvgNodes = new Map<ZoneId, SVGElement>();

  constructor(root: HTMLElement, cb: HudCallbacks) {
    this.root = root;
    this.cb = cb;

    this.root.innerHTML = `
      <header class="hud-topbar">
        <div class="brand-cluster">
          <span class="brand-title">${CREATOR_INFO.pavilionTitle}</span>
          <span class="brand-sep" aria-hidden="true">·</span>
          <span class="zone-pill" data-role="zone-pill">MAIN HALL</span>
        </div>
        <nav class="hud-actions" aria-label="Pavilion controls">
          <button type="button" class="hud-btn hud-btn-primary" data-role="btn-hall" hidden>
            HALL <kbd>ESC</kbd>
          </button>
          <button type="button" class="hud-btn" data-role="btn-map" aria-expanded="false">
            MAP / INFO <kbd>I</kbd>
          </button>
          <button type="button" class="hud-btn" data-role="btn-sound" aria-pressed="false">
            SOUND <kbd>M</kbd>
          </button>
        </nav>
      </header>

      <div class="portal-layer" data-role="portal-layer" aria-label="Exhibition portals"></div>

      <div class="hall-guide" data-role="hall-guide">
        <span>WASD / DRAG TO LOOK</span>
        <span class="guide-dot" aria-hidden="true">·</span>
        <span>CLICK PORTAL TO ENTER</span>
      </div>

      <div class="ocean-specimen-tag" data-role="ocean-tag" hidden>
        <div class="specimen-dot" aria-hidden="true"></div>
        <div class="specimen-body">
          <div class="specimen-title">GREEN SEA TURTLE · <em>Chelonia mydas</em></div>
          <div class="specimen-meta">DEPTH 18M · 32,768 BIOLUMINESCENT PLANKTON</div>
        </div>
      </div>

      <div class="exhibit-whisper" data-role="ocean-hint" hidden>
        MOVE POINTER TO GUIDE LIGHT · CLICK TURTLE FOR CAUSTIC RIPPLE
      </div>

      <div class="surge-hud" data-role="surge-hud" hidden>
        <div class="surge-metrics">
          <div class="surge-metric">
            <span class="surge-k">SCORE</span>
            <span class="surge-v" data-role="surge-score">0</span>
          </div>
          <div class="surge-metric">
            <span class="surge-k">COMBO</span>
            <span class="surge-v" data-role="surge-combo">×0</span>
          </div>
          <div class="surge-metric surge-od">
            <span class="surge-k">OVERDRIVE</span>
            <div class="surge-bar"><div class="surge-bar-fill" data-role="surge-bar-fill"></div></div>
          </div>
        </div>
        <div class="surge-sub">MOVE TO VORTEX · CLICK / SPACE TO PULSE</div>
      </div>

      <div class="exhibit-whisper" data-role="afterglow-hint" hidden>
        03 · AFTERGLOW — CLICK SKY OR WATER FOR OPTICAL SHOCKWAVE
      </div>

      <div class="lightroom-hud" data-role="lightroom-hud" hidden>
        <div class="lr-split-handle" data-role="lr-split-line" aria-hidden="true">
          <span class="lr-handle-knob">↔</span>
        </div>
        <div class="lr-labels">
          <span class="lr-badge lr-badge-left">RAW AR</span>
          <button type="button" class="lr-toggle-btn" data-role="lr-toggle">2550K NIGHT · PRESS L</button>
          <span class="lr-badge lr-badge-right" data-role="lr-right-label">VGPU RELIGHT · 2550K</span>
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
            <button type="button" class="map-close-btn" data-role="map-close">CLOSE <kbd>ESC</kbd></button>
          </div>

          <div class="map-grid">
            <section class="map-plan-card" aria-label="Interactive Floor Map">
              <div class="map-card-label">PAVILION FLOOR MAP — SELECT ZONE TO TELEPORT</div>
              <svg class="floor-svg" viewBox="0 0 460 270" role="img" aria-label="Pavilion architectural floor plan">
                <defs>
                  <linearGradient id="hallGrad" x1="0" y1="0" x2="0" y2="1">
                    <stop offset="0%" stop-color="#e2e8f0" stop-opacity="0.22" />
                    <stop offset="100%" stop-color="#94a3b8" stop-opacity="0.06" />
                  </linearGradient>
                </defs>
                <path d="M 48 165 A 182 145 0 0 1 412 165 L 380 236 L 80 236 Z" fill="url(#hallGrad)" stroke="rgba(226,232,240,0.34)" stroke-width="1.5" />
                <ellipse cx="230" cy="175" rx="64" ry="30" fill="none" stroke="rgba(226,232,240,0.22)" stroke-dasharray="4 4" />
                <line x1="230" y1="186" x2="96" y2="106" stroke="rgba(34,211,238,0.38)" stroke-width="1.2" />
                <line x1="230" y1="186" x2="178" y2="62" stroke="rgba(56,189,248,0.38)" stroke-width="1.2" />
                <line x1="230" y1="186" x2="282" y2="62" stroke="rgba(245,158,11,0.38)" stroke-width="1.2" />
                <line x1="230" y1="186" x2="364" y2="106" stroke="rgba(251,146,60,0.38)" stroke-width="1.2" />

                <g class="svg-zone" data-svg-zone="ocean" tabindex="0">
                  <rect x="34" y="76" width="106" height="48" rx="8" fill="rgba(14,116,144,0.36)" stroke="#22d3ee" stroke-width="1.4" />
                  <text x="87" y="96" text-anchor="middle" fill="#f8fafc" font-size="10" font-weight="600">01 DIVE TO BLUE</text>
                  <text x="87" y="112" text-anchor="middle" fill="#bae6fd" font-size="8.5">SEA TURTLES · 32K</text>
                </g>
                <g class="svg-zone" data-svg-zone="surge" tabindex="0">
                  <rect x="122" y="22" width="102" height="48" rx="8" fill="rgba(2,132,199,0.34)" stroke="#38bdf8" stroke-width="1.4" />
                  <text x="173" y="42" text-anchor="middle" fill="#f8fafc" font-size="10" font-weight="600">02 32K SURGE</text>
                  <text x="173" y="58" text-anchor="middle" fill="#bae6fd" font-size="8.5">SHATTER ARENA</text>
                </g>
                <g class="svg-zone" data-svg-zone="afterglow" tabindex="0">
                  <rect x="236" y="22" width="102" height="48" rx="8" fill="rgba(180,83,9,0.34)" stroke="#f59e0b" stroke-width="1.4" />
                  <text x="287" y="42" text-anchor="middle" fill="#f8fafc" font-size="10" font-weight="600">03 AFTERGLOW</text>
                  <text x="287" y="58" text-anchor="middle" fill="#fde68a" font-size="8.5">TWILIGHT THEATER</text>
                </g>
                <g class="svg-zone" data-svg-zone="lightroom" tabindex="0">
                  <rect x="320" y="76" width="106" height="48" rx="8" fill="rgba(194,65,12,0.34)" stroke="#fb923c" stroke-width="1.4" />
                  <text x="373" y="96" text-anchor="middle" fill="#f8fafc" font-size="10" font-weight="600">04 LIGHT ROOM</text>
                  <text x="373" y="112" text-anchor="middle" fill="#fed7aa" font-size="8.5">SDF RELIGHTING</text>
                </g>
                <g class="svg-zone" data-svg-zone="hall" tabindex="0">
                  <rect x="170" y="168" width="120" height="44" rx="22" fill="rgba(248,250,252,0.16)" stroke="#f8fafc" stroke-width="1.4" />
                  <text x="230" y="187" text-anchor="middle" fill="#f8fafc" font-size="10" font-weight="700">MAIN HALL</text>
                  <text x="230" y="201" text-anchor="middle" fill="#cbd5e1" font-size="8.5">ATRIUM FOYER</text>
                </g>
              </svg>

              <div class="map-zone-list">
                <button type="button" class="map-zone-btn" data-map-zone="hall">
                  <span class="mzb-code">00</span>
                  <span class="mzb-name">MAIN HALL</span>
                  <span class="mzb-sub">Atrium Foyer</span>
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
                <div>ZERO EXTERNAL MESHES · ZERO IMAGES · NON-SCROLLING SPATIAL PAVILION</div>
              </div>
            </section>
          </div>
        </div>
      </div>
    `;

    this.zonePill = this.q("[data-role='zone-pill']");
    this.hallBtn = this.q<HTMLButtonElement>("[data-role='btn-hall']");
    this.mapBtn = this.q<HTMLButtonElement>("[data-role='btn-map']");
    this.soundBtn = this.q<HTMLButtonElement>("[data-role='btn-sound']");

    this.portalLayer = this.q("[data-role='portal-layer']");
    this.hallGuide = this.q("[data-role='hall-guide']");
    this.oceanTag = this.q("[data-role='ocean-tag']");
    this.oceanHint = this.q("[data-role='ocean-hint']");
    this.surgeHud = this.q("[data-role='surge-hud']");
    this.surgeScoreEl = this.q("[data-role='surge-score']");
    this.surgeComboEl = this.q("[data-role='surge-combo']");
    this.surgeBarFill = this.q("[data-role='surge-bar-fill']");
    this.afterglowHint = this.q("[data-role='afterglow-hint']");
    this.lightroomHud = this.q("[data-role='lightroom-hud']");
    this.lightroomRightLabel = this.q("[data-role='lr-right-label']");
    this.lightroomToggleBtn = this.q<HTMLButtonElement>("[data-role='lr-toggle']");
    this.lightroomSplitLine = this.q("[data-role='lr-split-line']");
    this.mapModal = this.q("[data-role='map-modal']");

    // Create 4 projected 3D portal cards in MAIN HALL
    for (const z of PORTAL_ZONES) {
      const btn = document.createElement("button");
      btn.type = "button";
      btn.className = "portal-card";
      btn.dataset.portal = z.id;
      btn.innerHTML = `
        <span class="portal-plate">
          <span class="portal-code" style="background:${z.accent}"></span>
          <span class="portal-text">
            <span class="portal-title">${z.code} · ${z.title}</span>
            <span class="portal-sub">${z.subtitle}</span>
          </span>
          <span class="portal-enter">ENTER ↗</span>
        </span>
      `;
      btn.addEventListener("click", (ev) => {
        ev.stopPropagation();
        this.cb.onEnterZone(z.id);
      });
      this.portalLayer.appendChild(btn);
      this.portalCards.push(btn);
    }

    this.hallBtn.addEventListener("click", (ev) => {
      ev.stopPropagation();
      this.cb.onReturnHall();
    });
    this.mapBtn.addEventListener("click", (ev) => {
      ev.stopPropagation();
      this.cb.onToggleMap();
    });
    this.soundBtn.addEventListener("click", (ev) => {
      ev.stopPropagation();
      this.cb.onToggleSound();
    });
    this.lightroomToggleBtn.addEventListener("click", (ev) => {
      ev.stopPropagation();
      this.cb.onToggleRoomLight();
    });

    this.q("[data-role='map-close']").addEventListener("click", (ev) => {
      ev.stopPropagation();
      this.cb.onToggleMap();
    });
    this.q("[data-role='map-backdrop']").addEventListener("click", () => {
      this.cb.onToggleMap();
    });

    // Wire floor map buttons & SVG rooms
    const allZones: ZoneId[] = ["hall", "ocean", "surge", "afterglow", "lightroom"];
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
    // Theme & shatter suppression
    const isLight = snap.lightMode > 0.5 && !snap.mapOpen;
    this.root.dataset.theme = isLight ? "light" : "dark";
    this.root.dataset.shattering = snap.isShattering ? "true" : "false";

    this.zonePill.textContent = ZONE_LABELS[snap.activeZone];
    this.hallBtn.hidden = snap.activeZone === "hall" && snap.pendingZone === null;
    this.mapBtn.setAttribute("aria-expanded", snap.mapOpen ? "true" : "false");
    this.soundBtn.setAttribute("aria-pressed", snap.soundEnabled ? "true" : "false");
    this.soundBtn.innerHTML = snap.soundEnabled
      ? 'SOUND ON <kbd>M</kbd>'
      : 'SOUND <kbd>M</kbd>';

    // Projected 3D Hall Portals
    const showPortals =
      snap.activeZone === "hall" &&
      snap.pendingZone === null &&
      !snap.mapOpen &&
      snap.projectedPortals.length === 4;
    this.portalLayer.hidden = !showPortals;
    this.hallGuide.hidden = !showPortals;

    if (showPortals) {
      for (let i = 0; i < 4; i += 1) {
        const proj = snap.projectedPortals[i];
        const card = this.portalCards[i];
        if (!proj.visible) {
          card.hidden = true;
          continue;
        }
        card.hidden = false;
        card.dataset.hovered = proj.hovered ? "true" : "false";
        // Anchor the crisp dark museum plaque cleanly beneath each portal plinth
        // with clear breathing room between all 4 plaques and zero obstruction of live previews!
        const leftPct = proj.x * 100;
        const topPx = proj.y * window.innerHeight + proj.heightPx * 0.56;
        card.style.left = `${leftPct.toFixed(2)}%`;
        card.style.top = `${Math.min(window.innerHeight - 92, topPx).toFixed(1)}px`;
      }
    }

    // ZONE 01: DIVE TO BLUE
    const inOcean = snap.activeZone === "ocean" && snap.zoneWeights0[1] > 0.7 && !snap.mapOpen;
    this.oceanHint.hidden = !inOcean;
    this.oceanTag.hidden = !snap.specimenTag.visible;
    if (snap.specimenTag.visible) {
      this.oceanTag.style.left = `${(snap.specimenTag.x * 100).toFixed(1)}%`;
      this.oceanTag.style.top = `${(snap.specimenTag.y * 100).toFixed(1)}%`;
      this.oceanTag.style.opacity = snap.specimenTag.opacity.toFixed(3);
    }

    // ZONE 02: 32K SURGE
    const inSurge =
      snap.activeZone === "surge" && !snap.isShattering && snap.zoneWeights0[2] > 0.7 && !snap.mapOpen;
    this.surgeHud.hidden = !inSurge;
    if (inSurge) {
      this.surgeScoreEl.textContent = snap.surgeScore.toLocaleString("en-US");
      this.surgeComboEl.textContent = `×${snap.surgeCombo}`;
      this.surgeBarFill.style.width = `${Math.round(snap.surgeOverdrive * 100)}%`;
      this.surgeBarFill.dataset.hot = snap.surgeOverdrive > 0.72 ? "true" : "false";
    }

    // ZONE 03: AFTERGLOW
    this.afterglowHint.hidden =
      !(snap.activeZone === "afterglow" && snap.zoneWeights0[3] > 0.7 && !snap.mapOpen);

    // ZONE 04: LIGHT ROOM
    const inLightRoom =
      snap.activeZone === "lightroom" && snap.zoneWeights1[0] > 0.7 && !snap.mapOpen;
    this.lightroomHud.hidden = !inLightRoom;
    if (inLightRoom) {
      const pct = (snap.roomSplitX * 100).toFixed(2);
      this.lightroomSplitLine.style.left = `${pct}%`;
      this.lightroomRightLabel.textContent = snap.roomNightTarget
        ? "VGPU RELIGHT · 2550K"
        : "VGPU RELIGHT · DAYLIGHT";
      this.lightroomToggleBtn.textContent = snap.roomNightTarget
        ? "2550K NIGHT · PRESS L"
        : "DAYLIGHT · PRESS L";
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
