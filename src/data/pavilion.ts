export type ZoneId = "prism" | "hall" | "ocean" | "surge" | "afterglow" | "lightroom";

export type ExhibitId = Exclude<ZoneId, "hall">;

export interface PortalZoneSpec {
  readonly index: number;
  readonly id: ExhibitId;
  readonly code: string;
  readonly title: string;
  readonly subtitle: string;
  readonly hint: string;
  readonly accent: string;
  // Must match portal_center() & portal_yaw() in src/shaders/zone-hall.wgsl
  readonly worldPos: readonly [number, number, number];
  readonly yaw: number;
  readonly halfWidth: number;
  readonly halfHeight: number;
}

export const PORTAL_ZONES: readonly PortalZoneSpec[] = [
  {
    index: 0,
    id: "prism",
    code: "00",
    title: "PRISM ARUPAKA",
    subtitle: "RGB Light Sculpture",
    hint: "DRAG OR ←→↑↓ TO ALIGN RGB LAYERS",
    accent: "#a3e635",
    worldPos: [-4.72, 1.65, -1.95],
    yaw: 0.46,
    halfWidth: 0.74,
    halfHeight: 1.24,
  },
  {
    index: 1,
    id: "ocean",
    code: "01",
    title: "DIVE TO BLUE",
    subtitle: "Ocean Ecosystem · 32K",
    hint: "↑↓←→ SWIM · DRAG LOOK · CLICK FOR RIPPLE",
    accent: "#22d3ee",
    worldPos: [-2.42, 1.65, -3.38],
    yaw: 0.22,
    halfWidth: 0.74,
    halfHeight: 1.24,
  },
  {
    index: 2,
    id: "surge",
    code: "02",
    title: "32K SURGE",
    subtitle: "Glass Shatter · GPU Game",
    hint: "MOVE TO VORTEX · CLICK / SPACE TO PULSE",
    accent: "#38bdf8",
    worldPos: [0.00, 1.65, -3.88],
    yaw: 0.00,
    halfWidth: 0.74,
    halfHeight: 1.24,
  },
  {
    index: 3,
    id: "afterglow",
    code: "03",
    title: "AFTERGLOW",
    subtitle: "Twilight Panorama",
    hint: "CLICK SKY OR OCEAN FOR OPTICAL WAVE",
    accent: "#f59e0b",
    worldPos: [2.42, 1.65, -3.38],
    yaw: -0.22,
    halfWidth: 0.74,
    halfHeight: 1.24,
  },
  {
    index: 4,
    id: "lightroom",
    code: "04",
    title: "LIGHT ROOM",
    subtitle: "WebAR SDF Relighting",
    hint: "DRAG DIVIDER TO COMPARE · PRESS L FOR DAY/2550K",
    accent: "#fb923c",
    worldPos: [4.72, 1.65, -1.95],
    yaw: -0.46,
    halfWidth: 0.74,
    halfHeight: 1.24,
  },
] as const;

export const CREATOR_INFO = {
  monogram: "YOSHIKI / arupaka",
  pavilionTitle: "YOSHIKI ATELIER PAVILION",
  now: "LayerX",
  previously: "ex-DeNA",
  roots: "Tokyo Tech / traP",
  githubUrl: "https://github.com/xxarupakaxx",
  githubLabel: "github.com/xxarupakaxx",
  xUrl: "https://x.com/arupaka03254",
  xLabel: "@arupaka03254",
} as const;
